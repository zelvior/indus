#!/bin/sh
# Windows-loader conformance predicates, shared by every phase's test suite.
#
# Sourced, never executed. The caller must provide:
#   $SEED     path to the PE32 image under inspection
#   le32/le16 od-based readers for $SEED
#   is...    nothing else; this file defines everything it needs
# and may define ok/no/check_rule formatting via ok/no.
#
# The predicates answer one question each: would the Windows loader accept this?
# They are reused by tests/phase0.sh (the seed, plus a mutation harness that
# proves each rule rejects a deliberately corrupted image) and by
# tests/phase1.sh (every executable the stage-1 compiler emits).

cf()     { printf '%d' "$((0x$(le32 "$1")))"; }
nsec()   { printf '%d' "$((0x$(le16 70)))"; }

# sec_fields <index> -> "vsize va rawsize rawptr chars"
sec_fields() {
    _b=$((0x138 + $1 * 40))
    echo "$(cf $((_b + 8))) $(cf $((_b + 12))) $(cf $((_b + 16))) $(cf $((_b + 20))) $(cf $((_b + 36)))"
}

r_filealign() { _v=$(cf 124); [ "$_v" -gt 0 ] && [ $(( _v & (_v - 1) )) -eq 0 ] && [ "$_v" -ge 512 ] && [ "$_v" -le 65536 ]; }
r_secalign()  { _s=$(cf 120); _f=$(cf 124); [ "$_s" -gt 0 ] && [ $(( _s & (_s - 1) )) -eq 0 ] && [ "$_s" -ge "$_f" ]; }
r_headers()   { _h=$(cf 148); _f=$(cf 124); [ $((_h % _f)) -eq 0 ] && [ "$_h" -ge $((0x138 + $(nsec) * 40)) ]; }
r_imagebase() { [ $(( $(cf 116) % 0x10000 )) -eq 0 ]; }

r_sections() {
    _f=$(cf 124); _s=$(cf 120); _size=$(stat -c %s "$SEED"); _i=0
    while [ "$_i" -lt "$(nsec)" ]; do
        # shellcheck disable=SC2046
        set -- $(sec_fields "$_i")
        [ $(($2 % _s)) -eq 0 ] || return 1
        [ $(($3 % _f)) -eq 0 ] || return 1
        [ $(($4 % _f)) -eq 0 ] || return 1
        [ $(($4 + $3)) -le "$_size" ] || return 1
        _i=$((_i + 1))
    done
    return 0
}

r_sizeofimage() {
    _s=$(cf 120); _i=0; _end=0
    while [ "$_i" -lt "$(nsec)" ]; do
        # shellcheck disable=SC2046
        set -- $(sec_fields "$_i")
        _e=$(( $2 + $1 ))
        _a=$(( ((_e + _s - 1) / _s) * _s ))
        [ "$_a" -gt "$_end" ] && _end=$_a
        _i=$((_i + 1))
    done
    [ "$(cf 144)" -eq "$_end" ]
}

r_filesize() {
    _sum=$(cf 148); _i=0
    while [ "$_i" -lt "$(nsec)" ]; do
        # shellcheck disable=SC2046
        set -- $(sec_fields "$_i")
        _sum=$((_sum + $3))
        _i=$((_i + 1))
    done
    [ "$(stat -c %s "$SEED")" -eq "$_sum" ]
}

# r_section_attr <rva> <mask> : the RVA must fall inside a section carrying <mask>
r_section_attr() {
    _i=0
    while [ "$_i" -lt "$(nsec)" ]; do
        _vs=$(sec_fields "$_i" | cut -d' ' -f1)
        _va=$(sec_fields "$_i" | cut -d' ' -f2)
        _ch=$(sec_fields "$_i" | cut -d' ' -f5)
        if [ "$1" -ge "$_va" ] && [ "$1" -lt $((_va + _vs)) ] && [ $((_ch & $2)) -ne 0 ]; then
            return 0
        fi
        _i=$((_i + 1))
    done
    return 1
}

r_entry_exec() { r_section_attr "$(cf 104)" 0x20000000; }
r_iat_write()  { r_section_attr "$(cf 280)" 0x80000000; }
r_imp_read()   { r_section_attr "$(cf 192)" 0x40000000; }

r_overlap() {
    _i=0
    : > "${TMP:-/tmp}/pe_rules_secs.txt"
    while [ "$_i" -lt "$(nsec)" ]; do
        # shellcheck disable=SC2046
        set -- $(sec_fields "$_i")
        echo "$2 $(( $2 + $1 ))" >> "${TMP:-/tmp}/pe_rules_secs.txt"
        _i=$((_i + 1))
    done
    sort -n "${TMP:-/tmp}/pe_rules_secs.txt" |
        awk 'NR > 1 && $1 < prev { bad = 1 } { prev = $2 } END { exit bad + 0 }'
}

# r_sec_bit <index> <bit> <want>: section <index>'s characteristics bit
# (29 = execute, 30 = read, 31 = write). Bit tests stay inside $(( )) because
# dash's `[` builtin rejects 0x80000000 as an operand.
r_sec_bit() {
    _ch=$(sec_fields "$1" | cut -d' ' -f5)
    [ $(((_ch >> $2) & 1)) -eq "$3" ]
}

# code must never be writable, and no non-code section may be executable
r_wx() {
    [ "$(nsec)" -ge 2 ] || return 1
    r_sec_bit 0 29 1 || return 1
    r_sec_bit 0 31 0 || return 1
    _i=1
    while [ "$_i" -lt "$(nsec)" ]; do
        r_sec_bit "$_i" 29 0 || return 1
        _i=$((_i + 1))
    done
    return 0
}

# a .data section, when present, must be writable and readable
r_data_rw() {
    [ "$(nsec)" -ge 3 ] || return 0
    r_sec_bit 2 31 1 && r_sec_bit 2 30 1
}

r_subsys()   { [ "$((0x$(le16 136)))" -lt 6 ]; }
r_machine()  { [ "$(le16 68)" = "014c" ] && [ "$(le16 88)" = "010b" ]; }

# run_all_rules: applies every rule for the current $SEED via ok/no
run_all_rules() {
    check_rule "FileAlignment is a power of two in [512, 65536]"        r_filealign
    check_rule "SectionAlignment is a power of two and >= FileAlignment" r_secalign
    check_rule "SizeOfHeaders covers the section table and is aligned"   r_headers
    check_rule "ImageBase is 64 KiB aligned"                             r_imagebase
    check_rule "sections are aligned and raw data fits the file"         r_sections
    check_rule "SizeOfImage equals the last section's aligned end"       r_sizeofimage
    check_rule "file is exactly headers + raw data (no trailing bytes)"  r_filesize
    check_rule "entry point lies in an executable section"               r_entry_exec
    check_rule "IAT lies in a writable section (the loader patches it)"  r_iat_write
    check_rule "import table lies in a readable section"                 r_imp_read
    check_rule "sections do not overlap in memory"                       r_overlap
    check_rule "subsystem version predates Vista (XP-compatible)"        r_subsys
    check_rule "PE32 magic matches the i386 machine type"                r_machine
    check_rule "code is executable but not writable, data not executable" r_wx
    check_rule ".data, when present, is writable and readable"            r_data_rw
}

check_rule() {  # <label> <predicate>
    if $2; then ok "$1"; else no "$1"; fi
}
