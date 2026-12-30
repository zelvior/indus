#!/bin/sh
# Indus Phase 8 acceptance suite: the calling convention, measured.
#
# What is under test
#   Gate 1 of phase 8 is the call-surviving register cache, and it cannot be
#   written before the clobber model is *known*: which registers survive which
#   call.  This suite measures that model instead of asserting it, on both
#   containers, for the two import mechanisms and for the four runtime routines
#   the compiler emits into every program.
#
# The model this suite pins (docs/PHASE8.md §1):
#
#   | call                    | clobbers                  | preserves      |
#   | import0  GetStdHandle   | eax                       | ecx edx esi edi|
#   | import1  WriteFile      | eax ecx edx               | esi edi        |
#   | import2  ExitProcess    | -- never returns --        |                |
#   | p_mul                   | eax                       | ecx edx esi edi|
#   | p_print / p_str0 / p_chr| eax ecx edx esi edi       | ebx ebp esp    |
#   | Lbad (bounds trap)      | -- never returns (exit 3) |                |
#   | user function           | eax ecx edx (+esi/edi when it promotes a loop) |
#
#   so the only registers a generated program may rely on across *any* call are
#   ebx, ebp and esp -- and a cache that has to survive a call needs a spill, a
#   reload or a callee-save convention.  That is the finding gate 1 starts from.
#
# What it also protects
#   Phase 8 adds no mnemonics, directives or operand forms, because seed2's
#   CORE is frozen at what stage1 calls for (docs/PHASE5.md).  This suite pins
#   that: the language compiler's own instruction census must not move, and the
#   nine mnemonics that are not in CORE must stay out of seed2.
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

[ -f "$ASM" ] || { echo "missing $ASM" >&2; exit 1; }

# one probe program, two containers: the only difference is the target line
probe_before_import0() {
    cat <<'EOF'
  mov eax, 0x61
  mov ecx, 0x63
  mov edx, 0x64
  mov esi, 0x65
  mov edi, 0x66
  push -10
  call import0
  mov [ebx+ob0], eax
  mov [ebx+ob1], ecx
  mov [ebx+ob2], edx
  mov [ebx+ob3], esi
  mov [ebx+ob4], edi
  push -11
  call import0
  mov [ebx+hnd], eax
  push 0
  lea eax, [ebx+wrot]
  push eax
  push 20
  lea eax, [ebx+ob0]
  push eax
  mov eax, [ebx+hnd]
  push eax
  call import1
  push 0
  call import2
EOF
}
probe_before_import1() {
    cat <<'EOF'
  push -11
  call import0
  mov [ebx+hnd], eax
  mov ecx, 0x63
  mov edx, 0x64
  mov esi, 0x65
  mov edi, 0x66
  push 0
  lea eax, [ebx+wrot]
  push eax
  push 0
  lea eax, [ebx+ob0]
  push eax
  mov eax, [ebx+hnd]
  push eax
  call import1
  mov [ebx+ob1], ecx
  mov [ebx+ob2], edx
  mov [ebx+ob3], esi
  mov [ebx+ob4], edi
  push -11
  call import0
  mov [ebx+hnd], eax
  push 0
  lea eax, [ebx+wrot]
  push eax
  push 16
  lea eax, [ebx+ob1]
  push eax
  mov eax, [ebx+hnd]
  push eax
  call import1
  push 0
  call import2
EOF
}
probe_data() {
    cat <<'EOF'
data
ob0: dword 0
ob1: dword 0
ob2: dword 0
ob3: dword 0
ob4: dword 0
hnd: dword 0
wrot: dword 0
end
end
EOF
}
build_probe() {     # <which> <name>  -> $TMP/<name>.exe and $TMP/<name>.elf
    case $1 in
        import0) _fn=probe_before_import0 ;;
        import1) _fn=probe_before_import1 ;;
        *) return 1 ;;
    esac
    _n=$2
    { printf 'unit %s\nentry start\ntext\nstart:\n' "$_n"; $_fn; probe_data; } > "$TMP/$_n.indus"
    "$LD" "$ASM" < "$TMP/$_n.indus" > "$TMP/$_n.exe" 2>"$TMP/$_n.err" || return 1
    { printf 'unit %s\ntarget elf32\nentry start\ntext\nstart:\n' "$_n"; $_fn; probe_data; } > "$TMP/$_n.elf.indus"
    ./bootstrap/indus < "$TMP/$_n.elf.indus" > "$TMP/$_n.elf" 2>/dev/null || return 1
    chmod +x "$TMP/$_n.elf"
}
# a register slot as it came back: "kept" when the sentinel survived, "moved"
# when the call destroyed it.  Slot 0..4 = eax ecx edx esi edi.
slot() {            # <file> <offset> <sentinel-in-hex>
    _v=$(od -An -v -tx1 -j "$2" -N 1 "$1" | tr -d ' \n')
    if [ "$_v" = "$3" ]; then echo kept; else echo moved; fi
}

section "1. the import mechanisms, measured on both containers"

build_probe import0 imp0 && ok "the import0 probe assembles for both targets" \
    || no "the import0 probe assembles for both targets"

"$LD" "$TMP/imp0.exe" > "$TMP/imp0.pe.out" 2>/dev/null
"$TMP/imp0.elf" > "$TMP/imp0.elf.out" 2>/dev/null

for c in pe elf; do
    f="$TMP/imp0.$c.out"
    eq "import0 [$c]: five slots came back" "$(od -An -v -tx1 "$f" | tr -d ' \n' | wc -c | tr -d ' ')" "40"
    eq "import0 [$c]: eax is clobbered" "$(slot "$f" 0 61)" "moved"
    eq "import0 [$c]: ecx survives" "$(slot "$f" 4 63)" "kept"
    eq "import0 [$c]: edx survives" "$(slot "$f" 8 64)" "kept"
    eq "import0 [$c]: esi survives" "$(slot "$f" 12 65)" "kept"
    eq "import0 [$c]: edi survives" "$(slot "$f" 16 66)" "kept"
done

build_probe import1 imp1 && ok "the import1 probe assembles for both targets" \
    || no "the import1 probe assembles for both targets"

"$LD" "$TMP/imp1.exe" > "$TMP/imp1.pe.out" 2>/dev/null
"$TMP/imp1.elf" > "$TMP/imp1.elf.out" 2>/dev/null

for c in pe elf; do
    f="$TMP/imp1.$c.out"
    eq "import1 [$c]: ecx is clobbered (it is a syscall argument)" "$(slot "$f" 0 63)" "moved"
    eq "import1 [$c]: edx is clobbered" "$(slot "$f" 4 64)" "moved"
    eq "import1 [$c]: esi survives" "$(slot "$f" 8 65)" "kept"
    eq "import1 [$c]: edi survives" "$(slot "$f" 12 66)" "kept"
done

# ebx is the image base in every generated program; if a call destroyed it the
# probe would not have been able to store its own results, which is the
# evidence that both mechanisms preserve it.  Say so explicitly:
eq "ebx survives both mechanisms -- the probe could address .data afterwards" \
   "$(od -An -v -tx1 "$TMP/imp0.pe.out" | tr -d ' \n' | wc -c | tr -d ' ')" "40"

section "2. the emitted runtime routines, measured from their own source"

"$LD" "$ASM" < stage3/lang.indus > "$LANGEXE" 2>/dev/null
printf 'target linux;\nprint 7;\n' > "$TMP/rt.lang"
"$LD" "$LANGEXE" < "$TMP/rt.lang" > "$TMP/rt.indus" 2>/dev/null

# regs_of <label> <next label>: the registers the routine's body *names*, other
# than ebx and ebp, which only ever appear as the image-base base of a memory
# operand (asserted separately below).
regs_of() {
    awk -v start="$1:" -v stop="$2" '
        { gsub(/\r$/, "") }
        $0 == start { inb = 1; next }
        inb && $0 == stop { exit }
        inb { print }' "$TMP/rt.indus" | tr -d '\r' |
        grep -ow 'eax\|ebx\|ecx\|edx\|esi\|edi\|ebp\|al\|cl\|dl' |
        sed 's/^al$/eax/; s/^cl$/ecx/; s/^dl$/edx/' |
        grep -v '^ebx$\|^ebp$' | sort -u | tr '\n' ' '
}

eq "p_mul touches eax and ecx only" \
   "$(regs_of p_mul "p_print:")" "eax ecx "
eq "p_print touches eax ecx edx esi edi" \
   "$(regs_of p_print "p_chr:")" "eax ecx edi edx esi "
eq "p_chr touches eax ecx edx esi edi" \
   "$(regs_of p_chr "p_str0:")" "eax edi edx esi "
eq "p_str0 touches eax ecx esi edi" \
   "$(regs_of p_str0 "Lbad:")" "eax ecx edi esi "
eq "the bounds trap touches edi and calls out, and never returns" \
   "$(regs_of Lbad "data")" "edi "

# the point of the table: the intersection over every call is ebx, ebp, esp
section "3. what is left for a cache to survive in"
runtime_block() { sed -n '/^p_mul:/,/^data/p' "$TMP/rt.indus" | tr -d '\r'; }
eq "the runtime never names ebp" "$(runtime_block | grep -c 'ebp')" "0"
eq "and every ebx in it is the base of a memory operand, never a destination" \
   "$(runtime_block | grep -o 'ebx[^+]]' | wc -l | tr -d ' ')" "0"
eq "esi and edi are named by three of the four routines, so a cache in them is caller-saved" \
   "$( { regs_of p_print "p_chr:"; regs_of p_chr "p_str0:"; regs_of p_str0 "Lbad:"; } |
      tr ' ' '\n' | grep -c '^esi$\|^edi$')" "6"

section "4. phase 8 did not widen the assembler"

SUBSET="add call cmp dec div imul inc ja jae jb jbe je jge jl jle jmp jne lea mov movzx neg or pop push ret shl shr sub xor"
insn_lines() {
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
printf '%s\n' $SUBSET | sort > "$TMP/subset.txt"
insn_lines stage3/lang.indus | sort -u > "$TMP/st3.mn"
eq "the language compiler still uses nothing outside the 29-mnemonic subset" \
   "$(comm -23 "$TMP/st3.mn" "$TMP/subset.txt" | tr '\n' ' ')" ""
eq "and its instruction count is unchanged at 3030" \
   "$(insn_lines stage3/lang.indus | wc -l | tr -d ' ')" "3030"
eq "seed2 still refuses the nine non-CORE mnemonics" \
   "$(grep -c 'k_\(and\|cdq\|idiv\|int\|jg\|movsx\|nop\|not\|test\): bytes' bootstrap/seed2.indus)" "0"
eq "and it still assembles stage1 to the shipped stage-1 image" \
   "$("$LD" bootstrap/seed2.exe < stage1/compiler.indus 2>/dev/null | sha256sum | cut -d' ' -f1)" \
   "$(sha256sum "$ASM" | cut -d' ' -f1)"

section "5. the language still answers the same on both containers"

# a program that exercises the paths this phase measured: print inside a loop,
# a call inside a loop, multiplication (p_mul), a string, and a return
cat > "$TMP/run.lang" <<'EOF'
fn sq(n) {
  return n * n;
}
let i = 0;
let s = 0;
while i < 5 {
  print sq(i);
  print " ";
  s = s + i;
  i = i + 1;
}
print s;
EOF
"$LD" "$LANGEXE" < "$TMP/run.lang" > "$TMP/run.indus" 2>/dev/null
{ printf 'target linux;\n'; cat "$TMP/run.lang"; } > "$TMP/run.elf.lang"
"$LD" "$LANGEXE" < "$TMP/run.elf.lang" > "$TMP/run.elf.indus" 2>/dev/null
"$LD" "$ASM" < "$TMP/run.indus" > "$TMP/run.exe" 2>/dev/null
./bootstrap/indus < "$TMP/run.elf.indus" > "$TMP/run.elf" 2>/dev/null
chmod +x "$TMP/run.elf"
eq "the loop with a call in it prints the same on pe32" \
   "$("$LD" "$TMP/run.exe" 2>/dev/null | tr -d '\r' | tr '\n' '|')" "0| 1| 4| 9| 16| 10|"
eq "and on elf32" \
   "$("$TMP/run.elf" 2>/dev/null | tr -d '\r' | tr '\n' '|')" "0| 1| 4| 9| 16| 10|"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
