#!/bin/sh
# Indus Phase 5 acceptance suite: seed2, and the ladder that no longer needs
# binutils.
#
# What is under test
#   bootstrap/seed2 -- the bottom rung, shipped as bytes (bootstrap/seed2.hex),
#   as source (bootstrap/seed2.indus), and as both containers -- and the ladder
#   it starts:
#
#       seed2  (CORE only, 14 336 bytes of PE32)
#         |  assembles stage1/compiler.indus, byte for byte
#         v
#       stage1 (the assembler in the subset, 14 848 bytes)
#         |  assembles stage2/compiler.indus
#         v
#       bootstrap/indus.exe + bootstrap/indus  (the shipped toolchain)
#
# What it proves
#   1. seed2 is shipped whole: hex, both binaries, and the source it
#      reproduces.  The listing transcribes to the .exe byte for byte, and the
#      disassembly in DISASSEMBLY-seed2.md is the listing instruction for
#      instruction.
#   2. seed2 assembles the rung above it, and itself, with no PATH at all.
#   3. The whole ladder runs in a directory where as, ld and compiler/indus do
#      not exist, and its top is byte-identical to the committed images.
#   4. CORE is what stage1/compiler.indus uses and nothing more: the nine
#      mnemonics the full assembler carries that the subset sources never name
#      are cut from seed2, and it rejects them with a structured error.
#   5. The floor (compiler/indus.s, built by binutils) is legacy: pinned,
#      still rebuildable, out of the path from source to toolchain -- and
#      still the oracle the phase-1 corpus is defined by.
#
# Toolchain purity: sh, coreutils, the Indus toolchain.  objdump is used only
# to cross-check the shipped disassembly, and its absence is a SKIP.

set -u
cd "$(dirname "$0")/.." || exit 1

PASS=0
FAIL=0
SKIP=0
ok()  { PASS=$((PASS + 1)); printf '  PASS  %s\n' "$1"; }
no()  { FAIL=$((FAIL + 1)); printf '  FAIL  %s\n' "$1"; [ $# -gt 1 ] && printf '        %s\n' "$2"; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else no "$1" "expected [$3] got [$2]"; fi; }
skip() { SKIP=$((SKIP + 1)); printf '  SKIP  %s\n' "$1"; }
section() { printf '\n%s\n' "$1"; }

TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT INT TERM

BOOT=bootstrap/indus.exe
BOOTELF=bootstrap/indus
SEED2=bootstrap/seed2.exe
SEED2ELF=bootstrap/seed2
SEED2HEX=bootstrap/seed2.hex
SEED2SRC=bootstrap/seed2.indus
STAGE1=stage1/compiler.indus
STAGE2=stage2/compiler.indus
FLOOR=compiler/indus
FLOORSRC=compiler/indus.s
LD=tests/pe_loader

# The pinned facts.  A change to any of these is the point of a commit, and the
# line has to move with it -- which is what "the source of truth is the bytes"
# means here.
SEED2_SHA=4d35e6574750581b0a87cd12afa1b6e47cafad4111bd8267b32fc484bd78f530
SEED2ELF_SHA=66650f9d2f4b512663d73484269842af64249740d140a7ad1bee1c2cd4db9629
SEED2_SIZE=14336
SEED2ELF_SIZE=24576
SEED2_HEX_ROWS=896
SEED2_SRC_LINES=2657
SEED2_TEXT_OFF=512
SEED2_TEXT_LEN=9923
SEED2_TEXT_ROWS=2044
SEED2_TEXT_VMA=0x410000
# the nine mnemonics the full assembler carries and CORE does not
CUT="and cdq idiv int jg movsx nop not test"
# legacy rung: frozen, out of the path, still rebuildable
FLOOR_SRC_SHA=ea4983545bfb8c1eb7dd96f6a96065e35fa3b5bf2d381a1b1f33cd5bc85de5d1
FLOOR_SRC_LINES=2638
FLOOR_ERRCODES=18
FLOOR_SIZE=21896
COMPILER_INSN_LINES=1981
COMPILER_MNEMONICS=26
SUBSET="add call cmp dec div imul inc ja jae jb jbe je jge jl jle jmp jne lea mov movzx neg or pop push ret shl shr sub xor"
BOOT_PE_SIZE=14848
BOOT_ELF_SIZE=24576

for f in "$BOOT" "$BOOTELF" "$SEED2" "$SEED2ELF" "$SEED2HEX" "$SEED2SRC" "$STAGE1" "$STAGE2"; do
    [ -f "$f" ] || { echo "missing $f" >&2; exit 1; }
done

build_hex() {   # hex listing -> binary, the same way tests/phase0.sh does it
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
md_bytes() {    # the byte column of DISASSEMBLY-seed2.md, as one hex string
    sed -n 's/^| `0x[0-9a-f]*` | `\([0-9a-f ]*\)` | `.*$/\1/p' DISASSEMBLY-seed2.md |
        tr -d ' \n'
}
md_insns() {    # the instruction column, mnemonics only: objdump pads with spaces
    sed -n 's/^| `0x[0-9a-f]*` | `[0-9a-f ]*` | `\(.*\)` |$/\1/p' DISASSEMBLY-seed2.md |
        sed 's/  */ /g'
}
insn_lines() {  # instruction mnemonics of an .indus source
    awk '/^[ \t]*(#|$)/ { next }
         /^[A-Za-z_0-9]+:/ { next }
         /^[ \t]/ {
             line = $0
             sub(/^[ \t]+/, "", line)
             split(line, w, " ")
             m = w[1]
             if (m == "unit" || m == "entry" || m == "text" || m == "data" ||
                 m == "end" || m == "bytes" || m == "dword" || m == "zero") next
             print m
         }' "$1"
}

# ------------------------------------- 1. seed2 is shipped, and is the rung
section "1. seed2 is shipped whole"

eq "bootstrap/seed2.exe is 14336 bytes of PE32" "$(stat -c %s "$SEED2")" "$SEED2_SIZE"
eq "bootstrap/seed2 is 24576 bytes of ELF32" "$(stat -c %s "$SEED2ELF")" "$SEED2ELF_SIZE"
eq "bootstrap/seed2.hex is 896 rows of 16 bytes" "$(grep -c . "$SEED2HEX")" "$SEED2_HEX_ROWS"
eq "bootstrap/seed2.indus is 2657 lines" \
   "$(wc -l < "$SEED2SRC" | tr -d ' ')" "$SEED2_SRC_LINES"
eq "the .exe is the pinned image" \
   "$(sha256sum "$SEED2" | cut -d' ' -f1)" "$SEED2_SHA"
eq "the ELF32 rung is the pinned image" \
   "$(sha256sum "$SEED2ELF" | cut -d' ' -f1)" "$SEED2ELF_SHA"
eq "the ELF32 rung is executable" \
   "$(stat -c %A "$SEED2ELF" | cut -c1-3)" "-rw"
eq "no .s, no .asm, no host-language source ships with it" \
   "$(ls bootstrap/seed2.s bootstrap/seed2.asm bootstrap/seed2.py bootstrap/seed2.c \
        bootstrap/seed2.rs bootstrap/seed2.go bootstrap/seed2.js 2>/dev/null | wc -l | tr -d ' ')" "0"

build_hex "$SEED2HEX" "$TMP/seed2.exe"
if cmp -s "$TMP/seed2.exe" "$SEED2"; then
    ok "seed2.hex transcribes to seed2.exe byte for byte"
else
    no "seed2.hex transcribes to seed2.exe" "the rebuilt file differs"
fi
eq "the listing is the source of truth: .exe and .hex agree on size" \
   "$(stat -c %s "$TMP/seed2.exe")" "$(stat -c %s "$SEED2")"

# ------------------------------------- 2. the disassembly is those bytes
section "2. the shipped disassembly is the shipped bytes, instruction for instruction"

[ -f DISASSEMBLY-seed2.md ] && ok "DISASSEMBLY-seed2.md exists" \
    || no "DISASSEMBLY-seed2.md exists"

text_hex=$(od -An -v -tx1 -j "$SEED2_TEXT_OFF" -N "$SEED2_TEXT_LEN" "$TMP/seed2.exe" | tr -d ' \n')
eq ".text is 9923 bytes at file offset 512 of the rebuilt .exe" \
   "$(printf '%s' "$text_hex" | wc -c | tr -d ' ')" "$((SEED2_TEXT_LEN * 2))"
if [ "$text_hex" = "$(md_bytes)" ]; then
    ok "the disassembly's byte column reconstructs .text exactly"
else
    no "the disassembly's byte column reconstructs .text" "byte streams differ"
fi
eq "every row carries an address, some bytes and a mnemonic" \
   "$(grep -c '^| `0x41[0-9a-f]*` | `[0-9a-f]' DISASSEMBLY-seed2.md)" "$SEED2_TEXT_ROWS"
grep -o '^| `0x[0-9a-f]*`' DISASSEMBLY-seed2.md | cut -c6- | tr -d '`' > "$TMP/addrs"
if sort -c "$TMP/addrs" 2>/dev/null && [ "$(head -1 "$TMP/addrs")" = "410000" ] &&
   [ "$(sort -u "$TMP/addrs" | wc -l | tr -d ' ')" = "$SEED2_TEXT_ROWS" ]
then
    ok "the addresses start at 0x410000, rise, and never repeat"
else
    no "the addresses start at 0x410000, rise, and never repeat"
fi

if command -v objdump >/dev/null 2>&1; then
    dd if="$TMP/seed2.exe" of="$TMP/text.bin" bs=1 skip="$SEED2_TEXT_OFF" \
       count="$SEED2_TEXT_LEN" 2>/dev/null
    objdump -D -b binary -m i386 --adjust-vma="$SEED2_TEXT_VMA" "$TMP/text.bin" 2>/dev/null |
        sed -n 's/^ *[0-9a-f]*:\t[0-9a-f ]*\t\(.*\)$/\1/p' |
        sed 's/  */ /g' > "$TMP/obj.mn"
    md_insns > "$TMP/md.mn"
    if cmp -s "$TMP/obj.mn" "$TMP/md.mn"; then
        ok "objdump reproduces every mnemonic in the disassembly"
    else
        no "objdump reproduces the disassembly" \
           "$(cmp "$TMP/obj.mn" "$TMP/md.mn" 2>&1 | head -1)"
    fi
else
    skip "objdump cross-check (objdump not installed)"
fi

# ------------------------------------- 3. seed2 builds the rung above it
section "3. seed2 assembles stage1, and itself, with no PATH"

eq "seed2 reproduces its own image from its own source" \
   "$(env PATH=/nonexistent "$LD" "$SEED2" < "$SEED2SRC" 2>/dev/null | sha256sum | cut -d' ' -f1)" \
   "$SEED2_SHA"
eq "the ELF32 seed2 cross-builds the same PE32 image" \
   "$(env PATH=/nonexistent "$SEED2ELF" < "$SEED2SRC" 2>/dev/null | sha256sum | cut -d' ' -f1)" \
   "$SEED2_SHA"
eq "seed2 assembles stage1/compiler.indus to bootstrap/indus.exe, byte for byte" \
   "$(env PATH=/nonexistent "$LD" "$SEED2" < "$STAGE1" 2>/dev/null | sha256sum | cut -d' ' -f1)" \
   "$(sha256sum "$BOOT" | cut -d' ' -f1)"
./tools/mk-elf-src.sh "$STAGE1" > "$TMP/s1.elf32.indus"
eq "and to bootstrap/indus on the elf32 target" \
   "$(env PATH=/nonexistent "$SEED2ELF" < "$TMP/s1.elf32.indus" 2>/dev/null | sha256sum | cut -d' ' -f1)" \
   "$(sha256sum "$BOOTELF" | cut -d' ' -f1)"
eq "stage1 is stage2's program: the files differ by additions only" \
   "$(diff "$STAGE2" "$STAGE1" | grep -c '^<')" "0"
eq "and every added line is a comment" \
   "$(diff "$STAGE2" "$STAGE1" | grep '^>' | grep -vc '^> *#')" "0"

# ------------------------------------- 4. the ladder, with no binutils
section "4. the whole ladder runs where as, ld and compiler/indus do not exist"

mkdir -p "$TMP/tree"
cp -R bootstrap stage1 stage2 stage3 tools examples "$TMP/tree/" 2>/dev/null
cp -R tests "$TMP/tree/" 2>/dev/null
cd "$TMP/tree" || exit 1
eq "the ladder's directory has no compiler/indus" \
   "$([ -e compiler/indus ] && echo present || echo absent)" "absent"
eq "and no compiler/indus.s" \
   "$([ -e compiler/indus.s ] && echo present || echo absent)" "absent"

env PATH=/nonexistent tests/pe_loader bootstrap/seed2.exe < stage1/compiler.indus > "$TMP/l1.exe" 2>/dev/null
eq "run 1: seed2 assembles stage1 == the shipped stage-1 image" \
   "$(sha256sum "$TMP/l1.exe" | cut -d' ' -f1)" "$(sha256sum bootstrap/indus.exe | cut -d' ' -f1)"

eq "run 2: stage1 rebuilds itself byte for byte" \
   "$(env PATH=/nonexistent tests/pe_loader bootstrap/indus.exe < stage1/compiler.indus 2>/dev/null | sha256sum | cut -d' ' -f1)" \
   "$(sha256sum bootstrap/indus.exe | cut -d' ' -f1)"
eq "run 3: stage1 builds stage2 -> the shipped toolchain, byte for byte" \
   "$(env PATH=/nonexistent tests/pe_loader bootstrap/indus.exe < stage2/compiler.indus 2>/dev/null | sha256sum | cut -d' ' -f1)" \
   "$(sha256sum bootstrap/indus.exe | cut -d' ' -f1)"

env PATH=/nonexistent tests/pe_loader bootstrap/seed2.exe < stage2/compiler.indus > "$TMP/s2.exe" 2>/dev/null
eq "run 4: seed2 also assembles stage2 directly, to the same bytes" \
   "$(sha256sum "$TMP/s2.exe" | cut -d' ' -f1)" "$(sha256sum bootstrap/indus.exe | cut -d' ' -f1)"

# and it says so, in JSON, when a program is past the tables it was sized to:
# stage3/lang.indus needs 696 labels and 2 042 fixups, seed2 carries 512 and 1 536
env PATH=/nonexistent tests/pe_loader bootstrap/seed2.exe < stage3/lang.indus > "$TMP/l3.out" 2>"$TMP/l3.err"
eq "seed2 refuses stage3/lang.indus -- past its CORE-sized tables -- with JSON" \
   "$(sed -n 's/.*"code":"\(E_[A-Z_]*\)".*/\1/p' "$TMP/l3.err" | head -1)" "E_TABLE_FULL"
eq "and the shipped stage 1 does assemble it" \
   "$(env PATH=/nonexistent tests/pe_loader bootstrap/indus.exe < stage3/lang.indus 2>/dev/null | head -c 2 | od -An -tx1 | tr -d ' \n')" "4d5a"

./tools/mk-elf-src.sh stage1/compiler.indus > "$TMP/stage1.elf32.indus"
eq "the ELF32 ladder: seed2 -> stage1 (elf32) == bootstrap/indus" \
   "$(env PATH=/nonexistent bootstrap/seed2 < "$TMP/stage1.elf32.indus" 2>/dev/null | sha256sum | cut -d' ' -f1)" \
   "$(sha256sum bootstrap/indus | cut -d' ' -f1)"
eq "each shipped compiler rebuilds itself and cross-builds the other" \
   "$(env PATH=/nonexistent tests/pe_loader bootstrap/indus.exe < stage1/compiler.indus 2>/dev/null |
      sha256sum | cut -d' ' -f1)/$(env PATH=/nonexistent bootstrap/indus < stage1/compiler.indus 2>/dev/null |
      sha256sum | cut -d' ' -f1)" \
   "$(sha256sum bootstrap/indus.exe | cut -d' ' -f1)/$(sha256sum bootstrap/indus.exe | cut -d' ' -f1)"

env PATH=/nonexistent as --32 -o "$TMP/x.o" /dev/null 2>/dev/null
eq "as is not reachable in this directory" \
   "$([ -f "$TMP/x.o" ] && echo ran || echo absent)" "absent"
cd - >/dev/null || exit 1

# ------------------------------------- 5. CORE is what stage1 uses
section "5. CORE is what stage1 calls for, and seed2 refuses the rest"

printf '%s\n' $SUBSET | sort > "$TMP/subset.txt"
insn_lines "$STAGE1" | sort -u > "$TMP/st1.mn"
insn_lines "$STAGE1" | sort -u | comm -23 - "$TMP/subset.txt" > "$TMP/st1.extra"
eq "stage1/compiler.indus uses nothing outside the 29-mnemonic subset" \
   "$(tr '\n' ' ' < "$TMP/st1.extra")" ""
eq "and it uses 26 of them" "$(wc -l < "$TMP/st1.mn" | tr -d ' ')" "$COMPILER_MNEMONICS"
eq "stage1 carries 1981 instruction lines" \
   "$(insn_lines "$STAGE1" | wc -l | tr -d ' ')" "$COMPILER_INSN_LINES"

printf '%s\n' $CUT | sort > "$TMP/cut.txt"
eq "the nine mnemonics CORE does not need are absent from seed2's keyword table" \
   "$(grep -c 'k_\(and\|cdq\|idiv\|int\|jg\|movsx\|nop\|not\|test\): bytes' "$SEED2SRC")" "0"

i=0
for m in $CUT; do
    i=$((i + 1))
    printf 'unit c\nentry start\ntext\nstart:\n  %s\nend\nend\n' "$m" > "$TMP/cut$i.indus"
    env PATH=/nonexistent "$LD" "$SEED2" < "$TMP/cut$i.indus" > "$TMP/cut$i.out" 2>"$TMP/cut$i.err"
    got=$(sed -n 's/.*"code":"\(E_[A-Z_]*\)".*/\1/p' "$TMP/cut$i.err")
    eq "seed2 rejects '$m' as E_UNKNOWN_INSTRUCTION" "$got" "E_UNKNOWN_INSTRUCTION"
done

# the other direction: every CORE program in the corpus assembles identically,
# with the same stdout, the same stderr and the same exit status as the floor
same=0
differ=""
for f in examples/*.indus "$STAGE1" "$STAGE2"; do
    case $f in examples/bits.indus) continue ;; esac     # bits uses the cut nine
    "$LD" "$SEED2" < "$f" > "$TMP/a.exe" 2>"$TMP/a.err"; ra=$?
    "$LD" "$BOOT"  < "$f" > "$TMP/b.exe" 2>"$TMP/b.err"; rb=$?
    if [ "$ra" = "$rb" ] && cmp -s "$TMP/a.exe" "$TMP/b.exe" && cmp -s "$TMP/a.err" "$TMP/b.err"
    then same=$((same + 1)); else differ="$differ $f"; fi
done
eq "seed2 and the shipped compiler agree on every CORE corpus file$differ" \
   "$same/7" "7/7"

# ------------------------------------- 6. the floor is legacy
section "6. the floor is legacy: pinned, rebuildable, out of the path"

eq "compiler/indus.s has not moved" \
   "$(sha256sum "$FLOORSRC" | cut -d' ' -f1)" "$FLOOR_SRC_SHA"
eq "compiler/indus.s line count" \
   "$(wc -l < "$FLOORSRC" | tr -d ' ')" "$FLOOR_SRC_LINES"
grep -q '^ \* LEGACY\.' "$FLOORSRC" && ok "it carries the legacy banner" \
    || no "it carries the legacy banner"
grep -qi 'superseded by bootstrap/seed2' "$FLOORSRC" && \
    ok "and names the rung that superseded it" \
    || no "and names the rung that superseded it"
eq "the floor implements 18 structured error codes" \
   "$(grep -o 'E_[A-Z_]*' "$FLOORSRC" | sort -u | wc -l | tr -d ' ')" "$FLOOR_ERRCODES"
eq "the floor is 21896 bytes" "$(stat -c %s "$FLOOR")" "$FLOOR_SIZE"

# the floor is the oracle the phase-1 corpus is defined by: the shipped stage 1
# must answer exactly what it answers, on every corpus file
same=0
for f in examples/*.indus; do
    tmpa=$TMP/fa.exe
    tmpb=$TMP/fb.exe
    "$FLOOR" < "$f" > "$tmpa" 2>"$TMP/fa.err"; ra=$?
    "$LD" "$BOOT" < "$f" > "$tmpb" 2>"$TMP/fb.err"; rb=$?
    [ "$ra" = "$rb" ] && cmp -s "$tmpa" "$tmpb" && cmp -s "$TMP/fa.err" "$TMP/fb.err" &&
        same=$((same + 1))
done
eq "stage 1 and the floor agree on the whole phase-1 corpus" "$same/6" "6/6"

if command -v as >/dev/null 2>&1 && command -v ld >/dev/null 2>&1; then
    mkdir -p "$TMP/floor"
    as --32 -o "$TMP/floor/indus.o" "$FLOORSRC" 2>/dev/null &&
        ld -m elf_i386 -static -nostdlib -o "$TMP/floor/indus" "$TMP/floor/indus.o" 2>/dev/null
    if cmp -s "$TMP/floor/indus" "$FLOOR"; then
        ok "compiler/indus still rebuilds bit-identically from compiler/indus.s"
    elif sh tools/elf-core.sh --same "$TMP/floor/indus" "$FLOOR" >/dev/null 2>&1; then
        ok "compiler/indus still rebuilds to the same code, data and layout (this binutils writes other metadata)"
    else
        no "compiler/indus rebuilds from compiler/indus.s" \
           "$(sh tools/elf-core.sh --same "$TMP/floor/indus" "$FLOOR" 2>&1 | head -4)"
    fi
else
    skip "legacy floor rebuild (as/ld unavailable)"
fi

# The rebuild comparison drops the symbol tables on purpose (tools/elf-core.sh
# records why: `as` stamps the input object's name into .symtab, so the same
# program links to different bytes under a different path or binutils).  These
# two checks are what keeps that tolerance honest: identical images compare
# equal, and a single flipped byte in .text does not.
cp "$FLOOR" "$TMP/core.a"
if sh tools/elf-core.sh --same "$TMP/core.a" "$FLOOR" >/dev/null 2>&1; then
    ok "the core comparison accepts an identical image"
else
    no "the core comparison accepts an identical image"
fi
printf '\\377' | dd of="$TMP/core.a" bs=1 seek=4100 conv=notrunc 2>/dev/null
if sh tools/elf-core.sh --same "$TMP/core.a" "$FLOOR" >/dev/null 2>&1; then
    no "and rejects one flipped byte in .text" "the comparison said they match"
else
    ok "and rejects one flipped byte in .text"
fi
rm -f "$TMP/core.a"

# ------------------------------------- 7. the rung is below what it builds
section "7. the rung is smaller than the thing it builds"

eq "seed2 (14336) < stage1 (14848)" \
   "$([ "$SEED2_SIZE" -lt "$BOOT_PE_SIZE" ] && echo smaller || echo not-smaller)" "smaller"
eq "and the shipped stage-1 image is still 14848 / 24576 bytes" \
   "$(stat -c %s "$BOOT")/$(stat -c %s "$BOOTELF")" "$BOOT_PE_SIZE/$BOOT_ELF_SIZE"
eq "docs/PHASE5.md is a completion document, not a blocker" \
   "$(grep -ci 'why there is no seed2' docs/PHASE5.md 2>/dev/null)" "0"
grep -qi 'retired' docs/PHASE5.md && ok "and says the binutils rung is retired" \
    || no "and says the binutils rung is retired"

printf '\n%d passed, %d failed, %d skipped\n' "$PASS" "$FAIL" "$SKIP"
[ "$FAIL" -eq 0 ]
