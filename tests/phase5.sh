#!/bin/sh
# Indus Phase 5 acceptance suite: the bootstrap floor, and what it would take.
#
# What is under test
#   The bottom rung of the ladder -- compiler/indus, assembled from
#   compiler/indus.s by binutils -- and the honest statement of what retiring
#   it requires.
#
# What it proves
#   1. The rung is frozen: compiler/indus.s has a pinned hash and a frozen
#      banner, so it cannot drift silently while a replacement is written.
#   2. Everything above the rung needs nothing: bootstrap/indus.exe rebuilds
#      itself with as/ld removed from PATH, and the toolchain still produces
#      byte-identical images (the phase-4 property, re-asserted here).
#   3. The rung below is still rebuildable: compiler/indus comes back bit for
#      bit from compiler/indus.s with as/ld present -- which is exactly the
#      dependency phase 7 gate 5 did not remove.
#   4. The size of the remaining job is measured, not asserted in prose: how
#      many instruction lines the compiler source contains, how many distinct
#      mnemonics that source uses, how many error codes the floor implements,
#      and how big the images are.  Those are the numbers a hand-authored
#      seed2 has to cover, and pinning them means the blocker in
#      docs/PHASE5.md cannot quietly stop being true.
#
# This suite does NOT ship a seed2.  Nothing here pretends one exists; see
# docs/PHASE5.md for why, stated with these numbers.
#
# Toolchain purity: sh, the Indus toolchain and (for the floor only) binutils.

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

BOOT=bootstrap/indus.exe
BOOTELF=bootstrap/indus
FLOOR=compiler/indus
FLOORSRC=compiler/indus.s
LD=tests/pe_loader

# The pinned facts.  If any of these changes, the change is the point of a
# commit and this line has to move with it -- which is what "frozen" means
# here.  (No hash of compiler/indus: SHA256SUMS already pins that.)
FLOOR_SRC_SHA=145dff70243c651ac6db98b0722a6990fbf9a43319e390115030a21346ebf743
FLOOR_SRC_LINES=2631
FLOOR_ERRCODES=18
COMPILER_INSN_LINES=1981
COMPILER_MNEMONICS=26
SUBSET="add call cmp dec div imul inc ja jae jb jbe je jge jl jle jmp jne lea mov movzx neg or pop push ret shl shr sub xor"
BOOT_PE_SIZE=14848
BOOT_ELF_SIZE=24576

[ -f "$BOOT" ] || { echo "missing $BOOT" >&2; exit 1; }

# ------------------------------------------------ 1. the floor is frozen
section "1. the bootstrap floor is frozen, and says so"

eq "compiler/indus.s has not moved" \
   "$(sha256sum "$FLOORSRC" | cut -d' ' -f1)" "$FLOOR_SRC_SHA"
grep -q '^ \* FROZEN\.' "$FLOORSRC" && ok "it carries the frozen banner" \
    || no "it carries the frozen banner"
eq "and the banner names the gate that froze it" \
   "$(grep -c 'docs/PHASE5.md' "$FLOORSRC")" "1"
eq "compiler/indus.s line count" \
   "$(wc -l < "$FLOORSRC" | tr -d ' ')" "$FLOOR_SRC_LINES"
eq "the floor implements 18 structured error codes" \
   "$(grep -o 'E_[A-Z_]*' "$FLOORSRC" | sort -u | wc -l | tr -d ' ')" "$FLOOR_ERRCODES"
eq "the floor is the ELF32 image SHA256SUMS pins" \
   "$(sha256sum -c SHA256SUMS 2>/dev/null | grep -c "^$FLOOR: OK")" "1"

# ------------------------------------- 2. everything above it needs nothing
section "2. above the floor, nothing needs an assembler"

eq "bootstrap/indus.exe is 14848 bytes of PE32" \
   "$(stat -c %s "$BOOT")" "$BOOT_PE_SIZE"
eq "bootstrap/indus is 24576 bytes of ELF32" \
   "$(stat -c %s "$BOOTELF")" "$BOOT_ELF_SIZE"
eq "the pe32 image rebuilds itself with no as/ld on PATH" \
   "$(env PATH=/nonexistent "$LD" "$BOOT" < stage2/compiler.indus 2>/dev/null | sha256sum | cut -d' ' -f1)" \
   "$(sha256sum "$BOOT" | cut -d' ' -f1)"
# the elf32 image is an ELF binary, so the kernel runs it directly -- no
# loader and no assembler in the way
eq "and the elf32 image cross-builds the pe32 one identically" \
   "$(env PATH=/nonexistent "$BOOTELF" < stage2/compiler.indus 2>/dev/null | sha256sum | cut -d' ' -f1)" \
   "$(sha256sum "$BOOT" | cut -d' ' -f1)"

# the deployed compiler still compiles without any host tool in reach
printf 'unit h\nentry start\ntext\nstart:\n  push 7\n  call import2\nend\nend\n' > "$TMP/h.indus"
env PATH=/nonexistent "$LD" "$BOOT" < "$TMP/h.indus" > "$TMP/h.exe" 2>/dev/null
eq "with no PATH at all, it still emits an executable" \
   "$(od -An -tx1 -j 0 -N 2 "$TMP/h.exe" | tr -d ' \n')" "4d5a"

# ------------------------------------------- 3. the floor is still rebuildable
section "3. the floor itself is still built by binutils -- the rung gate 5 did not remove"

if command -v as >/dev/null 2>&1 && command -v ld >/dev/null 2>&1; then
    # built from the repository root, because the source .include-s the PE
    # header template by a repository-relative path, and with the object named
    # indus.o, because ld records the object's name in .strtab.
    mkdir -p "$TMP/floor"
    as --32 -o "$TMP/floor/indus.o" "$FLOORSRC" 2>/dev/null &&
        ld -m elf_i386 -static -nostdlib -o "$TMP/floor/indus" "$TMP/floor/indus.o" 2>/dev/null
    if cmp -s "$TMP/floor/indus" "$FLOOR"; then
        ok "compiler/indus rebuilds bit-identically from compiler/indus.s"
    else
        no "compiler/indus rebuilds from compiler/indus.s" "the binary differs"
    fi
    # and with binutils gone the rebuild is what fails, not something else
    env PATH=/nonexistent as --32 -o "$TMP/floor/x.o" "$FLOORSRC" 2>/dev/null
    if [ -f "$TMP/floor/x.o" ]; then
        no "with no binutils the floor cannot be rebuilt" "as still ran"
    else
        ok "with no binutils the floor cannot be rebuilt (this is the rung)"
    fi
else
    printf '  SKIP  rebuild checks (as/ld unavailable)\n'
fi

# ------------------------------- 4. the size of the remaining job, measured
section "4. what a hand-authored seed2 would have to cover"

insn_lines() {   # instruction lines in an .indus source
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
eq "stage2/compiler.indus contains 1981 instruction lines" \
   "$(insn_lines stage2/compiler.indus | wc -l | tr -d ' ')" "$COMPILER_INSN_LINES"
eq "which use 26 distinct mnemonics" \
   "$(insn_lines stage2/compiler.indus | sort -u | wc -l | tr -d ' ')" "$COMPILER_MNEMONICS"
eq "the mnemonics are the subset's, no more and no less" \
   "$(insn_lines stage2/compiler.indus | sort -u | tr '\n' ' ')" \
   "add call cmp dec div imul inc ja jae jb jbe je jl jle jmp jne lea mov movzx or pop push ret shl sub xor "
eq "stage3/lang.indus is assembled by the same subset (instruction lines)" \
   "$(insn_lines stage3/lang.indus | wc -l | tr -d ' ')" "2965"
# the two Indus programs together use the whole subset: 29 mnemonics, and
# neither file needs one outside this list
printf '%s\n' $SUBSET | sort > "$TMP/subset.txt"
insn_lines stage2/compiler.indus | sort -u > "$TMP/st2.mn"
insn_lines stage3/lang.indus    | sort -u > "$TMP/st3.mn"
eq "the subset is 29 mnemonics, fixed by this suite" \
   "$(wc -l < "$TMP/subset.txt" | tr -d ' ')" "29"
eq "stage2 uses nothing outside the subset" \
   "$(comm -23 "$TMP/st2.mn" "$TMP/subset.txt" | tr '\n' ' ')" ""
eq "stage3 uses nothing outside the subset" \
   "$(comm -23 "$TMP/st3.mn" "$TMP/subset.txt" | tr '\n' ' ')" ""
eq "and between them the two programs use all 29" \
   "$(cat "$TMP/st2.mn" "$TMP/st3.mn" | sort -u | comm -12 - "$TMP/subset.txt" | wc -l | tr -d ' ')" "29"

# the floor's own size is the smallest honest estimate of a replacement's
eq "the floor's source is 2631 lines of i386 assembly" \
   "$(wc -l < "$FLOORSRC" | tr -d ' ')" "$FLOOR_SRC_LINES"
eq "and its image is 21896 bytes" "$(stat -c %s "$FLOOR")" "21896"

# ------------------------------------------------ 5. no seed2 is claimed
section "5. nothing here pretends seed2 exists"

for f in seed2.hex seed2.exe bootstrap/seed2 seed2.s; do
    if [ -e "$f" ]; then
        no "no $f is shipped" "a file appeared; docs/PHASE5.md says none exists"
    else
        ok "no $f is shipped"
    fi
done
grep -q 'no placeholder, partial hex file or stub' docs/PHASE5.md && \
    ok "docs/PHASE5.md states the blocker rather than a result" \
    || no "docs/PHASE5.md states the blocker rather than a result"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
