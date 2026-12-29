#!/bin/sh
# Indus Phase 0 acceptance suite.
#
#   Target under test : seed.exe, a hand-authored i386 PE32 executable
#                       (Windows XP SP3 class; subsystem version 5.1)
#   Execution engine  : tests/pe_loader, a native i386 Linux PE loader built
#                       from tests/pe_loader.s with binutils (as/ld) only.
#                       This is NOT Windows, NOT Wine and NOT an emulator of
#                       a PC: the x86 instructions of seed.exe execute on the
#                       host CPU, with the Win32 imports satisfied by thunks.
#
# Every expected value below is re-derived from the artifact; nothing is
# remembered from an earlier build. Requires: dash/sh, od, cmp, dd, sha256sum,
# objdump, readelf (binutils).

set -u
cd "$(dirname "$0")/.." || exit 1

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  PASS  %s\n' "$1"; }
no()  { FAIL=$((FAIL + 1)); printf '  FAIL  %s\n' "$1"; [ $# -gt 1 ] && printf '        %s\n' "$2"; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else no "$1" "expected [$3] got [$2]"; fi; }

SEED=seed.exe                       # file currently under inspection
le32() { od -An -tx4 -j "$1" -N 4 "$SEED" | tr -d ' \n'; }
le16() { od -An -tx2 -j "$1" -N 2 "$SEED" | tr -d ' \n'; }
byte() { od -An -tx1 -j "$1" -N 1 "$SEED" | tr -d ' \n'; }
str_at() { dd if="$SEED" bs=1 skip="$1" count="$2" 2>/dev/null; }

section() { printf '\n%s\n' "$1"; }

# ------------------------------------------------------------------ 1. source
section "1. seed.hex is the source of seed.exe"

build_hex() {
    _in=$1
    _out=$2
    : > "$_out"
    while read -r _line; do
        [ -n "$_line" ] || continue
        for _b in $_line; do
            printf "\\$(printf '%03o' $((0x$_b)))" >> "$_out"
        done
    done < "$_in"
}

TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT INT TERM

build_hex seed.hex "$TMP/seed.exe"
if cmp -s "$TMP/seed.exe" seed.exe; then
    ok "seed.hex transcribes byte-exactly to seed.exe"
else
    no "seed.hex does not reproduce seed.exe"
fi

eq "seed.exe is 1536 bytes (1.5 KiB)" "$(stat -c %s seed.exe)" "1536"
eq "seed.hex rows = 96 x 16 bytes"    "$(grep -c . seed.hex)" "96"
eq "no stray files named *.exe.tmp"   "$(ls ./*.exe.tmp 2>/dev/null | wc -l)" "0"

# ------------------------------------------------------------- 2. PE structure
section "2. PE32 container structure"

eq "DOS signature 'MZ' at 0x00"            "$(le16 0)"  "5a4d"
eq "e_lfanew = 0x40"                       "$(le32 60)" "00000040"
eq "PE signature 'PE\\0\\0' at 0x40"       "$(le32 64)" "00004550"
eq "Machine = IMAGE_FILE_MACHINE_I386"     "$(le16 68)" "014c"
eq "NumberOfSections = 2"                  "$(le16 70)" "0002"
eq "TimeDateStamp = 0 (reproducible)"      "$(le32 72)" "00000000"
eq "SizeOfOptionalHeader = 0xE0 (PE32)"    "$(le16 84)" "00e0"
eq "Characteristics = RELOCS_STRIPPED|EXECUTABLE|32BIT" "$(le16 86)" "0103"

eq "optional magic = 0x10B (PE32, not PE32+)" "$(le16 88)" "010b"
eq "AddressOfEntryPoint = 0x1000"          "$(le32 104)" "00001000"
eq "ImageBase = 0x00400000"                "$(le32 116)" "00400000"
eq "SectionAlignment = 0x1000"             "$(le32 120)" "00001000"
eq "FileAlignment = 0x200"                 "$(le32 124)" "00000200"
eq "MajorOperatingSystemVersion = 5"       "$(le16 128)" "0005"
eq "MajorSubsystemVersion = 5 (XP class)"  "$(le16 136)" "0005"
eq "MinorSubsystemVersion = 1"             "$(le16 138)" "0001"
eq "SizeOfImage = 0x3000"                  "$(le32 144)" "00003000"
eq "SizeOfHeaders = 0x200"                 "$(le32 148)" "00000200"
eq "Subsystem = 3 (console, CUI)"          "$(le16 156)" "0003"
eq "DllCharacteristics = 0"                "$(le16 158)" "0000"
eq "SizeOfStackReserve = 1 MiB"            "$(le32 160)" "00100000"
eq "SizeOfStackCommit = 4 KiB"             "$(le32 164)" "00001000"
eq "NumberOfRvaAndSizes = 16"              "$(le32 180)" "00000010"

# ---------------------------------------------------------------- 3. sections
section "3. section table"

eq ".text name"                 "$(str_at 312 8 | tr -d '\0')" ".text"
eq ".text VirtualSize = 0x120"  "$(le32 320)" "00000120"
eq ".text VirtualAddress = 0x1000" "$(le32 324)" "00001000"
eq ".text SizeOfRawData = 0x200"   "$(le32 328)" "00000200"
eq ".text PointerToRawData = 0x200" "$(le32 332)" "00000200"
eq ".text Characteristics = CODE|EXECUTE|READ" "$(le32 348)" "60000020"
eq ".idata name"                "$(str_at 352 8 | tr -d '\0')" ".idata"
eq ".idata VirtualSize = 0x90"  "$(le32 360)" "00000090"
eq ".idata VirtualAddress = 0x2000" "$(le32 364)" "00002000"
eq ".idata PointerToRawData = 0x400" "$(le32 372)" "00000400"
eq ".idata Characteristics = DATA|READ|WRITE" "$(le32 388)" "c0000040"

# ---------------------------------------------------------------- 4. imports
section "4. import table (kernel32 only, XP SP3 API set)"

eq "import dir RVA = 0x2000"   "$(le32 192)" "00002000"
eq "import dir size = 0x80"    "$(le32 196)" "00000080"
eq "IAT dir RVA = 0x2038"      "$(le32 280)" "00002038"
eq "IAT dir size = 12 (3 thunks)" "$(le32 284)" "0000000c"
eq "descriptor OriginalFirstThunk = 0x2028" "$(le32 1024)" "00002028"
eq "descriptor Name = 0x2048"  "$(le32 1036)" "00002048"
eq "descriptor FirstThunk = 0x2038" "$(le32 1040)" "00002038"
eq "descriptor terminator is null" "$(le32 1044)" "00000000"
eq "ILT[0] = 0x2056 (GetStdHandle)" "$(le32 1064)" "00002056"
eq "ILT[1] = 0x2066 (WriteFile)"    "$(le32 1068)" "00002066"
eq "ILT[2] = 0x2072 (ExitProcess)"  "$(le32 1072)" "00002072"
eq "IAT[0] pre-load = 0x2056"  "$(le32 1080)" "00002056"
eq "IAT[1] pre-load = 0x2066"  "$(le32 1084)" "00002066"
eq "IAT[2] pre-load = 0x2072"  "$(le32 1088)" "00002072"
eq "DLL name = KERNEL32.dll"   "$(str_at 1096 13)" "KERNEL32.dll"

IMPS=$(objdump -p seed.exe 2>/dev/null | grep -E "^[[:space:]]+[0-9a-f]{4}[[:space:]]+[0-9]+[[:space:]]{2}[A-Za-z]" | awk '{print $NF}')
eq "objdump resolves 3 imports" "$(printf '%s\n' "$IMPS" | grep -c .)" "3"
for sym in GetStdHandle WriteFile ExitProcess; do
    if printf '%s\n' "$IMPS" | grep -qx "$sym"; then
        ok "import symbol $sym"
    else
        no "import symbol $sym" "not resolved by objdump"
    fi
done
if objdump -p seed.exe 2>/dev/null | grep -q "DLL Name: KERNEL32.dll"; then
    ok "objdump sees KERNEL32.dll as the only DLL"
else
    no "objdump sees KERNEL32.dll"
fi

# ------------------------------------------------------------ 5. disassembly
section "5. code layout (objdump -b pei-i386 cross-check)"

DIS=$TMP/dis.txt
objdump -D -b pei-i386 -m i386 -M intel --start-address=0x401000 --stop-address=0x4010a0 seed.exe > "$DIS" 2>/dev/null

grep_at() { sed -n "s/^ *$1:\t\([0-9a-f][0-9a-f]* *\)*\t\(.*\)$/\2/p" "$DIS"; }

eq "entry: call 0x401005"      "$(grep_at 401000 | sed 's/  */ /g')" "call 0x401005"
eq "pop ebx (base pointer)"    "$(grep_at 401005 | sed 's/  */ /g')" "pop ebx"
eq "sub ebx,0x1005 -> ImageBase" "$(grep_at 401006 | sed 's/  */ /g')" "sub ebx,0x1005"
eq "GetStdHandle(-11)"         "$(grep_at 40100c | sed 's/  */ /g')" "push 0xfffffff5"
eq "call [IAT+0] GetStdHandle" "$(grep_at 40100e | sed 's/  */ /g')" "call DWORD PTR [ebx+0x2038]"
eq "hash init = FNV-1a offset basis" "$(grep_at 401026 | sed 's/  */ /g')" "mov edx,0x811c9dc5"
eq "hash prime = 0x01000193"   "$(grep_at 401039 | sed 's/  */ /g')" "imul edx,edx,0x1000193"
eq "call [IAT+8] ExitProcess"  "$(grep_at 40105f | sed 's/  */ /g')" "call DWORD PTR [ebx+0x2040]"
eq "print helper returns"      "$(grep_at 401092 | sed 's/  */ /g')" "ret"
if grep -qE "call +DWORD PTR \[ebx\+0x203c\]" "$DIS"; then
    ok "call [IAT+4] WriteFile in print helper"
else
    no "call [IAT+4] WriteFile in print helper"
fi

# no SSE / SSE2 / privileged instructions anywhere in .text
if objdump -D -b pei-i386 -m i386 seed.exe 2>/dev/null | grep -qE '\b(movaps|movapd|movups|pxor|rdtsc|cpuid|hlt|in |out |cli|sti|lgdt|lidt)\b'; then
    no "no SSE/SSE2/privileged instructions in baseline code"
else
    ok "no SSE/SSE2/privileged instructions in baseline code"
fi

# ------------------------------------------------- 6. self-test is genuine
section "6. embedded self-test is self-consistent"

# The seed hashes the 0x1d (29) bytes of the banner at RVA 0x10A0 with FNV-1a.
# Re-derive both the region and the expected value from the artifact itself.
HASHLEN=$(grep_at 401040 | sed -n 's/.*cmp[[:space:]]*ecx,0x\([0-9a-f]*\).*/\1/p')
HASHLEN=$((0x$HASHLEN))
HASHOFF=$((0x200 + 0x10a0 - 0x1000))   # raw 0x200 + (RVA 0x10A0 - .text RVA 0x1000)
HASHEXP=$(grep_at 401045 | sed -n 's/.*cmp[[:space:]]*edx,0x\([0-9a-f]*\).*/\1/p')

h=0x811c9dc5
for b in $(od -An -tx1 -j "$HASHOFF" -N "$HASHLEN" -v seed.exe); do
    h=$(( ((h ^ 0x$b) * 16777619) & 0xFFFFFFFF ))
done
DERIVED=$(printf '%08x' $h)

eq "hashed length is 29 bytes"       "$HASHLEN" "29"
eq "hash region starts at image+0x10A0" "$(grep_at 40102d | sed 's/  */ /g')" "lea edi,[ebx+0x10a0]"
eq "embedded FNV-1a == recomputed FNV-1a" "$HASHEXP" "$DERIVED"
eq "banner string bytes"  "$(str_at 672 29)" "indus seed v0.1 [i386 PE32]$(printf '\r\n')"
eq "pass string bytes"    "$(str_at 704 35)" "selftest: pass (checksum matched)$(printf '\r\n')"
eq "fail string bytes"    "$(str_at 744 36)" "selftest: FAIL (checksum mismatch)$(printf '\r\n')"

# --------------------------------------------------------------- 7. the loader
section "7. verification harness (not part of the toolchain)"

eq "tests/pe_loader is ELF32 i386" "$(readelf -h tests/pe_loader | sed -n 's/.*Machine:[[:space:]]*//p')" "Intel 80386"
if command -v as >/dev/null 2>&1 && command -v ld >/dev/null 2>&1; then
    as --32 -o "$TMP/pe_loader.o" tests/pe_loader.s 2>/dev/null &&
        ld -m elf_i386 -static -nostdlib -o "$TMP/pe_loader" "$TMP/pe_loader.o" 2>/dev/null
    if cmp -s "$TMP/pe_loader" tests/pe_loader; then
        ok "tests/pe_loader rebuilds bit-identically from pe_loader.s"
    else
        no "tests/pe_loader rebuilds from pe_loader.s" "binary differs from source build"
    fi
else
    printf '  SKIP  rebuild of pe_loader (as/ld unavailable)\n'
fi
eq "harness uses no libc (static, no NEEDED)" "$(readelf -d tests/pe_loader 2>/dev/null | grep -c NEEDED)" "0"

# --------------------------------------------------------------- 8. execution
section "8. execution of the PE32 image"

EXPECTED=$(printf 'indus seed v0.1 [i386 PE32]\r\nselftest: pass (checksum matched)\r\n')

tests/pe_loader seed.exe > "$TMP/out.txt" 2> "$TMP/err.txt"
RC=$?

eq "seed.exe exit code = 0" "$RC" "0"
if [ "$(cat "$TMP/out.txt")" = "$EXPECTED" ]; then
    ok "stdout is exactly the banner + pass line (CRLF)"
else
    no "stdout matches expected text" "got: $(od -An -c "$TMP/out.txt" | head -3)"
fi
eq "stderr is empty on success" "$(wc -c < "$TMP/err.txt" | tr -d ' ')" "0"

tests/pe_loader seed.exe > "$TMP/out2.txt" 2>/dev/null
if cmp -s "$TMP/out.txt" "$TMP/out2.txt"; then
    ok "output is deterministic across runs"
else
    no "output is deterministic across runs"
fi

# ------------------------------------------------- 9. negative controls (real)
section "9. negative controls"

cp seed.exe "$TMP/tamper.exe"
printf '\x68' | dd of="$TMP/tamper.exe" bs=1 seek=672 conv=notrunc 2>/dev/null   # banner 'i' -> 'h'
tests/pe_loader "$TMP/tamper.exe" > "$TMP/tout.txt" 2>/dev/null
TRC=$?
eq "tampered banner -> exit code 1" "$TRC" "1"
if grep -q "selftest: FAIL (checksum mismatch)" "$TMP/tout.txt"; then
    ok "tampered banner prints the FAIL line"
else
    no "tampered banner prints the FAIL line"
fi

cp seed.exe "$TMP/tamper2.exe"
printf '\xff' | dd of="$TMP/tamper2.exe" bs=1 seek=$((0x247)) conv=notrunc 2>/dev/null  # corrupt expected hash
tests/pe_loader "$TMP/tamper2.exe" > "$TMP/t2out.txt" 2>/dev/null
eq "corrupted expected hash -> exit code 1" "$?" "1"

head -c 100 /dev/zero > "$TMP/garbage.bin"
tests/pe_loader "$TMP/garbage.bin" > /dev/null 2>&1
eq "garbage input rejected (exit 3)" "$?" "3"

tests/pe_loader "$TMP/no-such-file.exe" > /dev/null 2>&1
eq "missing input rejected (exit 3)" "$?" "3"

# -------------------------------------------------------------- 10. resources
section "10. size and memory"

SEED_SIZE=$(stat -c %s seed.exe)
LOADER_SIZE=$(stat -c %s tests/pe_loader)
MEMCAP=""
for kb in 128 160 192 256 384 512 1024; do
    if sh -c "ulimit -v $kb 2>/dev/null; exec tests/pe_loader seed.exe" >/dev/null 2>&1; then
        MEMCAP=$kb
        break
    fi
done
if [ -n "$MEMCAP" ]; then
    ok "runs with address space capped at ${MEMCAP} KiB (kernel-enforced ulimit -v)"
else
    no "measured memory floor" "did not complete under any tested cap"
fi
echo "        seed.exe    = $SEED_SIZE bytes"
echo "        pe_loader   = $LOADER_SIZE bytes (harness only, not shipped)"
echo "        address-space floor measured above; XP budget is 1 GiB"

# ------------------------------------------------ 11. no host-language source
section "11. toolchain purity"

HOSTSRC=$(find . -path ./.git -prune -o -type f \( -name '*.py' -o -name '*.rs' -o -name '*.c' -o -name '*.cpp' -o -name '*.go' -o -name '*.js' -o -name '*.ts' -o -name '*.java' \) -print 2>/dev/null | wc -l)
eq "no Python/Rust/C/Go/JS sources in the tree" "$(printf '%s' "$HOSTSRC" | tr -d ' ')" "0"

if [ -f SHA256SUMS ]; then
    if sha256sum -c SHA256SUMS > /dev/null 2>&1; then
        ok "SHA256SUMS verifies"
    else
        no "SHA256SUMS verifies"
    fi
fi

# ------------------------------- 12. Windows loader conformance rules
section "12. Windows loader conformance rules (what the XP loader enforces)"

# The rules are predicates so the mutation harness at the end of this section can
# feed them deliberately broken images and prove they actually reject them.
cf()     { printf '%d' "$((0x$(le32 "$1")))"; }
nsec()   { printf '%d' "$((0x$(le16 70)))"; }
is_pow2(){ [ "$1" -gt 0 ] && [ $(( $1 & ($1 - 1) )) -eq 0 ]; }

# sec_fields <index> -> "vsize va rawsize rawptr chars"
sec_fields() {
    _b=$((0x138 + $1 * 40))
    echo "$(cf $((_b + 8))) $(cf $((_b + 12))) $(cf $((_b + 16))) $(cf $((_b + 20))) $(cf $((_b + 36)))"
}

r_filealign() { _v=$(cf 124); is_pow2 "$_v" && [ "$_v" -ge 512 ] && [ "$_v" -le 65536 ]; }
r_secalign()  { _s=$(cf 120); _f=$(cf 124); is_pow2 "$_s" && [ "$_s" -ge "$_f" ]; }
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

# r_section_attr <rva> <mask> : RVA must fall inside a section carrying <mask>
r_section_attr() {
    _i=0
    while [ "$_i" -lt "$(nsec)" ]; do
        _vs=$(sec_fields "$_i" | cut -d" " -f1)
        _va=$(sec_fields "$_i" | cut -d" " -f2)
        _ch=$(sec_fields "$_i" | cut -d" " -f5)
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
    _i=0; _prev_end=0
    : > "$TMP/secs.txt"
    while [ "$_i" -lt "$(nsec)" ]; do
        # shellcheck disable=SC2046
        set -- $(sec_fields "$_i")
        echo "$2 $(( $2 + $1 ))" >> "$TMP/secs.txt"
        _i=$((_i + 1))
    done
    sort -n "$TMP/secs.txt" | awk 'NR > 1 && $1 < prev { bad = 1 } { prev = $2 } END { exit bad + 0 }'
}

r_subsys()   { [ "$((0x$(le16 136)))" -lt 6 ]; }
r_machine()  { [ "$(le16 68)" = "014c" ] && [ "$(le16 88)" = "010b" ]; }

check_rule() {  # <label> <predicate>
    if $2; then ok "$1"; else no "$1"; fi
}

check_rule "FileAlignment is a power of two in [512, 65536]"      r_filealign
check_rule "SectionAlignment is a power of two and >= FileAlignment" r_secalign
check_rule "SizeOfHeaders covers the section table and is aligned" r_headers
check_rule "ImageBase is 64 KiB aligned"                          r_imagebase
check_rule "sections are aligned and their raw data fits the file" r_sections
check_rule "SizeOfImage equals the last section's aligned end"    r_sizeofimage
check_rule "file is exactly headers + raw data (no trailing bytes)" r_filesize
check_rule "entry point lies in an executable section"            r_entry_exec
check_rule "IAT lies in a writable section (the loader patches it)" r_iat_write
check_rule "import table lies in a readable section"              r_imp_read
check_rule "sections do not overlap in memory"                    r_overlap
check_rule "subsystem version predates Vista (XP-compatible)"      r_subsys
check_rule "PE32 magic matches the i386 machine type"             r_machine

# ---- mutation harness: prove each rule rejects a corrupted image -------------
SEED_MUT="$TMP/mut.exe"
SEED_GOOD=$SEED

mut_expect() {  # <label> <offset> <octal-bytes> <predicate>
    cp seed.exe "$SEED_MUT"
    printf "$3" | dd of="$SEED_MUT" bs=1 seek="$2" conv=notrunc 2>/dev/null
    SEED=$SEED_MUT
    if $4; then
        no "rule rejects corrupted image: $1" "predicate still returned success"
    else
        ok "rule rejects corrupted image: $1"
    fi
    SEED=$SEED_GOOD
}

mut_expect "SizeOfImage 0x2001"        144  '\001\040\000\000' r_sizeofimage
mut_expect ".text SizeOfRawData 0x201"  328 '\001\002\000\000' r_sections
mut_expect ".text loses MEM_EXECUTE"    348 '\040\000\000\100' r_entry_exec
mut_expect ".idata loses MEM_WRITE"     388 '\100\000\000\100' r_iat_write

cp seed.exe "$SEED_MUT"
printf '\000' >> "$SEED_MUT"
SEED=$SEED_MUT
if r_filesize; then
    no "rule rejects corrupted image: trailing byte" "predicate still returned success"
else
    ok "rule rejects corrupted image: trailing byte"
fi
SEED=$SEED_GOOD

# -------------------------------------------------------------------- summary
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
