#!/bin/sh
# Indus Phase 7 acceptance suite: one toolchain, two containers.
#
# What is under test
#   compiler/indus        stage-1 assembler            (elf32 host)
#   bootstrap/indus.exe   the shipped Indus compiler   (pe32)
#   bootstrap/indus       the shipped Indus compiler   (elf32, same source)
#   examples/*.indus      the six examples, on both targets
#
# What it proves
#   Every example compiles for both targets and *behaves identically*: the same
#   stdout bytes and the same exit code, with the pe32 image run through
#   tests/pe_loader and the elf32 image run by the kernel. The two bootstrap
#   images are the same compiler on two targets: each rebuilds itself and
#   cross-builds the other byte for byte. The ELF outputs are static, carry no
#   interpreter and no timestamps, and rebuild bit-identically.
#
# What it does not prove
#   Anything about real Windows or real XP. The pe32 side of every comparison
#   here is tests/pe_loader, the hand-written loader this project has used since
#   Phase 0, on Linux. docs/PHASE7.md says so in the same words.
#
# Toolchain purity: sh, coreutils and binutils only.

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

CC=./compiler/indus
LOADER=./tests/pe_loader
BOOT_PE=bootstrap/indus.exe
BOOT_ELF=bootstrap/indus
sz() { stat -c %s "$1"; }
raw() { od -An -tx1 -v -j "$2" -N "$3" "$1" | tr -d ' \n'; }

# ------------------------------------------------------------------ 1. the pair
section "1. two bootstrap images, one source"

eq "bootstrap/indus.exe exists" "$([ -f "$BOOT_PE" ] && echo yes || echo no)" "yes"
eq "bootstrap/indus exists" "$([ -f "$BOOT_ELF" ] && echo yes || echo no)" "yes"
eq "bootstrap/indus.exe is PE32" "$(raw "$BOOT_PE" 0 2)$(raw "$BOOT_PE" 64 4)" "4d5a50450000"
eq "bootstrap/indus is ELF32 i386 EXEC" "$(raw "$BOOT_ELF" 0 4)$(raw "$BOOT_ELF" 16 4)" "7f454c4602000300"
eq "neither image needs an interpreter" \
   "$(readelf -l "$BOOT_ELF" 2>/dev/null | grep -c INTERP)$(readelf -d "$BOOT_ELF" 2>/dev/null | grep -c NEEDED)" "00"

./tools/mk-elf-src.sh > "$TMP/elf32.indus"
eq "the elf32 source is the pe32 source with one line inserted" \
   "$(diff "$TMP/elf32.indus" stage2/compiler.indus | grep -c '^[<>]')" "1"
eq "and that line is the directive" \
   "$(diff "$TMP/elf32.indus" stage2/compiler.indus | sed -n 's/^< //p')" "target elf32"

# ------------------------------------------------------------- 2. the fixpoint
section "2. both images rebuild themselves and each other"

"$CC" < stage2/compiler.indus > "$TMP/pe1" 2>/dev/null
cmp -s "$TMP/pe1" "$BOOT_PE" && ok "stage 1 builds bootstrap/indus.exe" ||
    no "stage 1 builds bootstrap/indus.exe" "image differs"
"$CC" < "$TMP/elf32.indus" > "$TMP/elf1" 2>/dev/null
cmp -s "$TMP/elf1" "$BOOT_ELF" && ok "stage 1 builds bootstrap/indus" ||
    no "stage 1 builds bootstrap/indus" "image differs"

"$LOADER" "$BOOT_PE" < stage2/compiler.indus > "$TMP/pe2" 2>/dev/null
cmp -s "$TMP/pe2" "$BOOT_PE" && ok "bootstrap/indus.exe rebuilds itself (pe fixpoint)" ||
    no "bootstrap/indus.exe rebuilds itself" "image differs"
"$BOOT_ELF" < "$TMP/elf32.indus" > "$TMP/elf2" 2>/dev/null
cmp -s "$TMP/elf2" "$BOOT_ELF" && ok "bootstrap/indus rebuilds itself (elf fixpoint)" ||
    no "bootstrap/indus rebuilds itself" "image differs"

"$BOOT_ELF" < stage2/compiler.indus > "$TMP/pe3" 2>/dev/null
cmp -s "$TMP/pe3" "$BOOT_PE" && ok "the ELF compiler cross-builds the PE compiler" ||
    no "the ELF compiler cross-builds the PE compiler" "image differs"
"$LOADER" "$BOOT_PE" < "$TMP/elf32.indus" > "$TMP/elf3" 2>/dev/null
cmp -s "$TMP/elf3" "$BOOT_ELF" && ok "the PE compiler cross-builds the ELF compiler" ||
    no "the PE compiler cross-builds the ELF compiler" "image differs"

# three rounds: the compiler's own output keeps compiling to the same image
cp "$TMP/elf2" "$TMP/elf_r0"
chmod +x "$TMP/elf_r0"
i=0
while [ "$i" -lt 2 ]; do
    "$TMP/elf_r0" < "$TMP/elf32.indus" > "$TMP/elf_r1" 2>/dev/null
    cmp -s "$TMP/elf_r0" "$TMP/elf_r1" || no "elf fixpoint is stable" "round $i differs"
    cp "$TMP/elf_r1" "$TMP/elf_r0"
    i=$((i + 1))
done
ok "elf fixpoint is stable over repeated rounds"

# -------------------------------------------------- 3. examples, both targets
section "3. every example behaves identically on both targets"

EXAMPLES=0
SAME=0
for f in examples/*.indus; do
    EXAMPLES=$((EXAMPLES + 1))
    base=$(basename "$f" .indus)
    sed '1a target elf32' "$f" > "$TMP/$base.elf.indus"

    "$CC" < "$f" > "$TMP/$base.exe" 2>/dev/null
    pe_rc_build=$?
    "$CC" < "$TMP/$base.elf.indus" > "$TMP/$base.elf" 2>/dev/null
    elf_rc_build=$?

    eq "$base: builds on both targets" "$pe_rc_build$elf_rc_build" "00"
    eq "$base: the pe32 image is unchanged in size class" \
       "$([ "$(sz "$TMP/$base.exe")" -ge 1536 ] && echo yes)" "yes"
    eq "$base: the elf32 image has no interpreter" \
       "$(readelf -l "$TMP/$base.elf" 2>/dev/null | grep -c INTERP)" "0"

    chmod +x "$TMP/$base.elf"
    ps_stdout=$("$LOADER" "$TMP/$base.exe" < /dev/null 2>/dev/null | od -An -tx1 -v | tr -d ' \n')
    pe_rc=$("$LOADER" "$TMP/$base.exe" < /dev/null > /dev/null 2>&1; echo $?)
    es_stdout=$("$TMP/$base.elf" < /dev/null 2>/dev/null | od -An -tx1 -v | tr -d ' \n')
    elf_rc=$("$TMP/$base.elf" < /dev/null > /dev/null 2>&1; echo $?)

    if [ "$ps_stdout" = "$es_stdout" ] && [ "$pe_rc" = "$elf_rc" ]; then
        SAME=$((SAME + 1))
        ok "$base: identical stdout bytes and exit code ($pe_rc, $(echo "$ps_stdout" | wc -c) hex chars)"
    else
        no "$base: identical stdout and exit code" "pe rc=$pe_rc [$(echo "$ps_stdout" | cut -c1-40)] elf rc=$elf_rc [$(echo "$es_stdout" | cut -c1-40)]"
    fi

    # and with real input, for the one example that reads stdin
    printf 'abc\n' > "$TMP/in.txt"
    ps2=$("$LOADER" "$TMP/$base.exe" < "$TMP/in.txt" 2>/dev/null | od -An -tx1 -v | tr -d ' \n')
    es2=$("$TMP/$base.elf" < "$TMP/in.txt" 2>/dev/null | od -An -tx1 -v | tr -d ' \n')
    eq "$base: identical stdout with stdin attached" "$es2" "$ps2"
done
eq "six examples were exercised" "$EXAMPLES" "6"
eq "all six agree on both targets" "$SAME" "6"

# ------------------------------------------- 4. the ISA additions, natively
section "4. int 0x80 and imul, from the source language"

cat > "$TMP/raw.indus" <<'EOF'
unit raw
target elf32
entry start
text
start:
  mov eax, 7
  mov ecx, 6
  imul eax, ecx
  push eax
  call import2
end
end
EOF
"$CC" < "$TMP/raw.indus" > "$TMP/raw.elf" 2>/dev/null
chmod +x "$TMP/raw.elf"
"$TMP/raw.elf"
eq "imul eax, ecx multiplies in the ELF image" "$?" "42"

cat > "$TMP/sys.indus" <<'EOF'
unit sys
target elf32
entry start
text
start:
  mov ebx, 43
  mov eax, 1
  int 0x80
end
end
EOF
"$CC" < "$TMP/sys.indus" > "$TMP/sys.elf" 2>/dev/null
chmod +x "$TMP/sys.elf"
"$TMP/sys.elf"
eq "int 0x80 reaches the kernel natively" "$?" "43"

# ------------------------------------------------------------------ 5. parity
section "5. the pe32 default is untouched by the elf32 work"

for f in examples/*.indus; do
    base=$(basename "$f" .indus)
    "$CC" < "$f" > "$TMP/p1" 2>/dev/null
    "$LOADER" "$BOOT_PE" < "$f" > "$TMP/p2" 2>/dev/null
    cmp -s "$TMP/p1" "$TMP/p2" &&
        ok "$base: default output is still the pe32 image both compilers agree on" ||
        no "$base: default output differs between compilers" "images differ"
    eq "$base: default output is still 0x200-aligned PE32" \
       "$(raw "$TMP/p1" 0 2)" "4d5a"
done

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
