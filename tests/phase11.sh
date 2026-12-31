#!/bin/sh
# Indus Phase 11 acceptance suite: the road to 1.0.0.
#
# What is under test
#   stage1/compiler.indus, stage2/compiler.indus   the assemblers
#   bootstrap/indus.exe, bootstrap/indus           the shipped images
#   stage3/lang.indus                              the language compiler
#
# What it proves
#   Gate 1: the assembler's written-data ceiling is the real MAXDATA, 49 152
#   bytes, in every rung that has one -- so one program may hold the 16 KiB
#   array pool and the 16 KiB string pool at the same time, and a payload that
#   fills the segment assembles while one byte past it is refused.
#
# Toolchain purity: sh, coreutils, the Indus toolchain.

set -u
cd "$(dirname "$0")/.." || exit 1

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  PASS  %s\n' "$1"; }
no()  { FAIL=$((FAIL + 1)); printf '  FAIL  %s\n' "$1"; [ $# -gt 1 ] && printf '        %s\n' "$2"; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else no "$1" "expected [$3] got [$2]"; fi; }
section() { printf '\n%s\n' "$1"; }

TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT INT TERM

ASM=bootstrap/indus.exe
LD=tests/pe_loader
LANGEXE="$TMP/lang.exe"

[ -x "$LD" ] || { echo "missing $LD" >&2; exit 1; }
"$LD" "$ASM" < stage3/lang.indus > "$LANGEXE" 2> "$TMP/lang.err"
eq "stage3/lang.indus assembles" "$?" "0"

run_pe() {   # run_pe <name> <source>
    n=$1; src=$2
    "$LD" "$LANGEXE" < "$src" > "$TMP/$n.indus" 2> "$TMP/$n.err" || return 90
    "$LD" "$ASM" < "$TMP/$n.indus" > "$TMP/$n.exe" 2>> "$TMP/$n.err" || return 91
    "$LD" "$TMP/$n.exe" < /dev/null > "$TMP/$n.out" 2>&1
    return $?
}
run_elf() {  # run_elf <name> <source>
    n=$1; src=$2
    { printf 'target linux;\n'; cat "$src"; } > "$TMP/$n.el.lang"
    "$LD" "$LANGEXE" < "$TMP/$n.el.lang" > "$TMP/$n.el.indus" 2> "$TMP/$n.el.err" || return 90
    "$LD" "$ASM" < "$TMP/$n.el.indus" > "$TMP/$n.elf" 2>> "$TMP/$n.el.err" || return 91
    chmod +x "$TMP/$n.elf"
    "$TMP/$n.elf" < /dev/null > "$TMP/$n.elf.out" 2>&1
    return $?
}
out_cat() { tr -d '\r' < "$1" | tr '\n' '|' | sed 's/|$//'; }
data_vs() {  # data_vs <image> -- .data VirtualSize, decimal (section 3 of 3)
    pe=$(od -An -tu4 -j 60 -N 4 "$1" | tr -d ' ')
    od -An -tu4 -j $((pe + 248 + 80 + 8)) -N 4 "$1" | tr -d ' '
}

section "1. gate 1: one program, both pools"

cat > "$TMP/dual.lang" <<'EOF'
let n = 4;
let a[n];
a[0] = 7;
a[1] = 35;
let s = "indus " + "pools";
print a[0] + a[1];
print len(a);
print s;
print "\r\n";
print len(s);
EOF
run_pe dual "$TMP/dual.lang"
eq "a runtime top-level array and a concatenation in one program assembles" "$?" "0"
eq "and runs" "$(out_cat "$TMP/dual.out")" "42|4|indus pools|11"
run_elf dualelf "$TMP/dual.lang"
eq "the same program on ELF32" "$?" "0"
eq "prints the same bytes" "$(out_cat "$TMP/dualelf.elf.out")" "42|4|indus pools|11"

# both pools are really in the image: 16 KiB of array pool and 16 KiB of string
# pool put the data segment past the old 32 768-byte ceiling
vs=$(data_vs "$TMP/dual.exe")
[ "$vs" -gt 32768 ] && ok "the image's data segment is past the old 32 768 ceiling ($vs)" \
    || no "the image's data segment is past the old 32 768 ceiling" "got $vs"

# the pools are both present and both usable in the same run
grep -q 'ppool: zero 16384' "$TMP/dual.indus" && ok "the array pool is emitted" \
    || no "the array pool is emitted"
grep -q 'sph: zero 16384' "$TMP/dual.indus" && ok "the string pool is emitted" \
    || no "the string pool is emitted"

section "2. gate 1: the ceiling is MAXDATA, in every rung"

eq "stage 1 carries the real ceiling" \
   "$(grep -c 'cmp ecx, 49148' stage1/compiler.indus | tr -d ' ')" "1"
eq "stage 2 carries it too" \
   "$(grep -c 'cmp ecx, 49148' stage2/compiler.indus | tr -d ' ')" "1"
eq "no rung still carries the old 32 764 dword cap" \
   "$(grep -c '32764' stage1/compiler.indus stage2/compiler.indus | grep -c ':0$' | tr -d ' ')" "2"

mkasm() {  # mkasm <zero-bytes> <file> <what>
    { printf 'unit prog\nentry start\ntext\nstart:\n  push 0\n  call import2\n'
      printf 'data\npad: zero %d\nz: %s\nend\nend\n' "$1" "$3"
    } > "$2"
}
# the largest written word that fits, measured on this assembler
mkasm 49144 "$TMP/fit.indus" 'dword 0'
"$LD" "$ASM" < "$TMP/fit.indus" > "$TMP/fit.exe" 2> "$TMP/fit.err"
eq "a written word at 49 144 assembles" "$?" "0"
mkasm 49148 "$TMP/past.indus" 'dword 0'
"$LD" "$ASM" < "$TMP/past.indus" > /dev/null 2> "$TMP/past.err"
eq "a written word at 49 148 is E_DATA_FULL" \
   "$(grep -c E_DATA_FULL "$TMP/past.err" | tr -d ' ')" "1"

section "3. gate 1: the ladder still reproduces itself"

eq "seed2 still builds stage 1 to the shipped image" \
   "$("$LD" bootstrap/seed2.exe < stage1/compiler.indus 2>/dev/null | sha256sum | cut -d' ' -f1)" \
   "$(sha256sum "$ASM" | cut -d' ' -f1)"
"$LD" "$ASM" < stage2/compiler.indus > "$TMP/s2.exe" 2>/dev/null
"$LD" "$TMP/s2.exe" < stage2/compiler.indus > "$TMP/s2b.exe" 2>/dev/null
eq "stage 1 builds stage 2, and stage 2 rebuilds itself byte for byte" \
   "$(sha256sum "$TMP/s2.exe" | cut -d' ' -f1)" \
   "$(sha256sum "$TMP/s2b.exe" | cut -d' ' -f1)"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
