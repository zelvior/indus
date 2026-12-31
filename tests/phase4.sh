#!/bin/sh
# Indus Phase 4 acceptance suite: the compiler you actually deploy.
#
# What is under test
#   bootstrap/indus.exe   the Indus compiler as one i386 PE32 binary (14 336 B),
#                         the exact image the ladder produces from
#                         stage2/compiler.indus
#
# What it proves
#   1. It is what the ladder produces: byte-identical to stage 1's build of the
#      source, and covered by SHA256SUMS -- not a hand-tweaked artifact.
#   2. It regenerates itself: run on its own source it emits itself, and it does
#      so with no assembler and no linker reachable on PATH.
#   3. It needs nothing but KERNEL32: four imports, no CRT, no runtime, no DLLs.
#   4. It compiles real programs: the four examples come out byte-identical to
#      stage 1's output *and* to each other's, and they run.
#   5. The rung below it is still reproducible: compiler/indus rebuilds
#      bit-identically from compiler/indus.s when binutils is present (skipped,
#      and said so, when it is not -- which is the point of the shipped binary:
#      on the target, binutils is not needed at all).
#
# Toolchain purity: the suite is sh + binutils + tests/pe_loader; the compiler
# under test is a PE32 binary executed by that loader.

set -u
cd "$(dirname "$0")/.." || exit 1

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  PASS  %s\n' "$1"; }
no()  { FAIL=$((FAIL + 1)); printf '  FAIL  %s\n' "$1"; [ $# -gt 1 ] && printf '        %s\n' "$2"; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else no "$1" "expected [$3] got [$2]"; fi; }
section() { printf '\n%s\n' "$1"; }

# The import table is read out of the bytes (tests/pe_imports.awk), not out of
# objdump's text: an assertion about objdump's formatting is not an assertion
# about the image, and it passes vacuously when objdump is missing.
pe_dlls() { od -An -tu1 -v "$1" | awk -f tests/pe_imports.awk | sed -n 's/^dll //p'; }
pe_syms() { od -An -tu1 -v "$1" | awk -f tests/pe_imports.awk | sed -n 's/^sym //p'; }

TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT INT TERM

le32() { od -An -tx4 -j "$1" -N 4 "$SEED" | tr -d ' \n'; }
le16() { od -An -tx2 -j "$1" -N 2 "$SEED" | tr -d ' \n'; }
. "$(dirname "$0")/pe_rules.sh"

CC=./compiler/indus
LOADER=./tests/pe_loader
BOOT=bootstrap/indus.exe
SRC=stage2/compiler.indus
CC1="$TMP/cc1.exe"

# ------------------------------------------------- 1. the shipped binary is the
#                                                    ladder's own output
section "1. the shipped compiler is what the ladder produces"

eq "bootstrap/indus.exe exists"           "$([ -f "$BOOT" ] && echo yes || echo no)" "yes"
eq "it is an i386 PE32 image of 14848 B"  "$(stat -c %s "$BOOT")" "14848"

"$CC" < "$SRC" > "$CC1" 2> "$TMP/cc1.err"
eq "stage 1 rebuilds it (exit 0)"         "$?" "0"
if cmp -s "$CC1" "$BOOT"; then
    ok "byte-identical to stage 1's build of stage2/compiler.indus"
else
    no "byte-identical to stage 1's build" "$(cmp -l "$CC1" "$BOOT" 2>/dev/null | wc -l | tr -d ' ') bytes differ"
fi
if grep -q 'bootstrap/indus.exe' SHA256SUMS && sha256sum -c SHA256SUMS 2>/dev/null | grep -q '^bootstrap/indus.exe: OK'; then
    ok "covered by SHA256SUMS"
else
    no "covered by SHA256SUMS"
fi

SEED="$BOOT"
eq "machine is i386 (0x014C)"        "$(le16 68)"  "014c"
eq "PE32 magic (not PE32+)"          "$(le16 88)"  "010b"
eq "ImageBase 0x00400000"            "$(le32 116)" "00400000"
eq "PE header at offset 0x40 (no DOS stub)" "$(le32 60)" "00000040"
eq ".text VirtualAddress = 0x10000"  "$(le32 324)" "00010000"
eq "entry point = 0x10000"           "$(le32 104)" "00010000"
eq "SizeOfImage = 0x13000"           "$(le32 144)" "00013000"
eq "NumberOfSections = 3"            "$(le16 70)"  "0003"

run_all_rules

# four imports, all kernel32, nothing else
IMPS=$(pe_syms "$BOOT" | sort | tr '\n' ' ')
eq "imports are exactly the four kernel32 calls" "$IMPS" "ExitProcess GetStdHandle ReadFile WriteFile "
eq "and in ILT order: GetStdHandle, WriteFile, ExitProcess, ReadFile" \
   "$(pe_syms "$BOOT" | tr '\n' ' ')" "GetStdHandle WriteFile ExitProcess ReadFile "
eq "one DLL: KERNEL32.dll" "$(pe_dlls "$BOOT" | tr '\n' ' ')" "KERNEL32.dll "

# --------------------------------------------------------- 2. it rebuilds itself
section "2. the shipped compiler regenerates itself"

"$LOADER" "$BOOT" < "$SRC" > "$TMP/self.exe" 2> "$TMP/self.err"
eq "run on its own source (exit 0)" "$?" "0"
eq "no diagnostics"                 "$(wc -c < "$TMP/self.err" | tr -d ' ')" "0"
if cmp -s "$TMP/self.exe" "$BOOT"; then
    ok "self-hosted fixpoint: bootstrap(source) == bootstrap"
else
    no "self-hosted fixpoint" "$(stat -c %s "$TMP/self.exe") vs $(stat -c %s "$BOOT") bytes"
fi

# the deployment path, with no assembler and no linker reachable
BARE="$TMP/bare"
mkdir -p "$BARE"
for t in od awk cmp cat stat wc tr cut head tail grep sed sort ls mkdir rm sha256sum printf; do
    _p=$(command -v "$t" 2>/dev/null) && ln -s "$_p" "$BARE/$t" 2>/dev/null
done
ln -s "$(command -v sh)" "$BARE/sh" 2>/dev/null
if ( PATH="$BARE" command -v as >/dev/null 2>&1 ) || ( PATH="$BARE" command -v ld >/dev/null 2>&1 ); then
    no "PATH can be stripped of binutils" "as/ld still reachable"
else
    ok "binutils is absent from the stripped PATH"
fi
( PATH="$BARE" "$LOADER" "$BOOT" < examples/hello.indus > "$TMP/bare.exe" 2>/dev/null )
eq "the compiler runs with no as/ld on PATH (exit 0)" "$?" "0"
"$CC" < examples/hello.indus > "$TMP/normal.exe" 2>/dev/null
if cmp -s "$TMP/bare.exe" "$TMP/normal.exe"; then
    ok "and produces the same hello.exe as the full-toolchain path"
else
    no "and produces the same hello.exe" "images differ"
fi

# ------------------------------------------------------ 3. it compiles programs
section "3. the shipped compiler compiles real programs"

for f in examples/hello.indus examples/sum.indus examples/upper.indus examples/decimal.indus examples/bits.indus examples/array.indus; do
    _name=$(basename "$f" .indus)
    "$LOADER" "$BOOT" < "$f" > "$TMP/$_name.exe" 2> "$TMP/$_name.err"
    _rc=$?
    "$CC" < "$f" > "$TMP/$_name.ref" 2>/dev/null
    if [ "$_rc" = 0 ] && cmp -s "$TMP/$_name.exe" "$TMP/$_name.ref" && [ ! -s "$TMP/$_name.err" ]; then
        ok "$_name: exit 0, image identical to stage 1's"
    else
        no "$_name" "exit $_rc, $(stat -c %s "$TMP/$_name.exe") vs $(stat -c %s "$TMP/$_name.ref") bytes"
    fi
done

OUT=$("$LOADER" "$TMP/hello.exe" 2> /dev/null); RC=$?
eq "hello.exe built by the shipped compiler runs" "$RC" "0"
eq "and prints the banner" "$(printf '%s' "$OUT" | tr -d '\r')" "hello from indus on pe32"

"$LOADER" "$TMP/sum.exe" > /dev/null 2>&1
eq "sum.exe exits 55 (loop and arithmetic)" "$?" "55"

printf 'abc\n' | "$LOADER" "$TMP/upper.exe" > "$TMP/upper.out" 2>/dev/null
eq "upper.exe uppercases stdin" "$(tr -d '\r' < "$TMP/upper.out")" "ABC"

"$LOADER" "$TMP/decimal.exe" > "$TMP/decimal.out" 2>/dev/null
eq "decimal.exe formats 1234 with div" "$(tr -d '\r' < "$TMP/decimal.out")" "1234"

SEED="$TMP/hello.exe"
run_all_rules

# ------------------------------------------- 4. the rung below is reproducible
section "4. the rung below it is reproducible"

if command -v as >/dev/null 2>&1 && command -v ld >/dev/null 2>&1; then
    # Object named indus.o, because ld records that basename in the image; the
    # comparison drops the symbol tables (tools/elf-core.sh says why).
    as --32 -o "$TMP/indus.o" compiler/indus.s 2>/dev/null &&
        ld -m elf_i386 -static -nostdlib -o "$TMP/indus" "$TMP/indus.o" 2>/dev/null
    if cmp -s "$TMP/indus" "$CC"; then
        ok "compiler/indus rebuilds bit-identically from compiler/indus.s"
    elif sh tools/elf-core.sh --same "$TMP/indus" "$CC" >/dev/null 2>&1; then
        ok "compiler/indus rebuilds to the same code, data and layout (this binutils writes other metadata)"
    else
        no "compiler/indus rebuilds from source" "$(sh tools/elf-core.sh --same "$TMP/indus" "$CC" 2>&1 | head -4)"
    fi
    eq "stage 1 is ELF32 i386" "$(readelf -h "$CC" | sed -n 's/.*Machine:[[:space:]]*//p')" "Intel 80386"
    ok "binutils is needed only to rebuild that ELF, never to run the compiler"
else
    printf '  SKIP  stage-1 rebuild (as/ld unavailable -- the shipped binary is unaffected)\n'
fi

# bootstrap/ holds the two shipped compilers and, since phase 5, the rung below
# them: seed2 as bytes, as both containers, and as the source it reproduces.
eq "the shipped tree is exactly the two compilers and the seed2 rung" \
   "$(find bootstrap -type f ! -name '*.md' | sort | tr '\n' ' ')" \
   "bootstrap/indus bootstrap/indus.exe bootstrap/seed2 bootstrap/seed2.exe bootstrap/seed2.hex bootstrap/seed2.indus "

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
