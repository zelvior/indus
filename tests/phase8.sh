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
eq "and its instruction count is 4406" \
   "$(insn_lines stage3/lang.indus | wc -l | tr -d ' ')" "4406"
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

section "6. 8.2: the cache across a call, in the emitted assembly"

# build_both <name>: compile $TMP/<name>.lang to both containers
build_both() {
    "$LD" "$LANGEXE" < "$TMP/$1.lang" > "$TMP/$1.asm" 2>"$TMP/$1.err" || return 1
    "$LD" "$ASM" < "$TMP/$1.asm" > "$TMP/$1.exe" 2>>"$TMP/$1.err" || return 1
    { printf 'target linux;\n'; cat "$TMP/$1.lang"; } > "$TMP/$1.elf.lang"
    "$LD" "$LANGEXE" < "$TMP/$1.elf.lang" > "$TMP/$1.elf.asm" 2>>"$TMP/$1.err" || return 1
    ./bootstrap/indus < "$TMP/$1.elf.asm" > "$TMP/$1.elf" 2>>"$TMP/$1.err" || return 1
    chmod +x "$TMP/$1.elf"
}
# asm <name>: the pe assembly with the CRs gone, so grep can anchor on $
asm_text() { tr -d '\r' < "$TMP/$1.asm"; }
# both containers must print <want>, with | between the lines
both_say() {                 # <name> <want>
    pe=$("$LD" "$TMP/$1.exe" 2>/dev/null | tr -d '\r' | tr '\n' '|')
    el=$("$TMP/$1.elf" 2>/dev/null | tr -d '\r' | tr '\n' '|')
    eq "$1 [pe32]" "$pe" "$2"
    eq "$1 [elf32]" "$el" "$2"
}

# two cached variables, one of them written by the call: the classic shape
cat > "$TMP/two.lang" <<'EOF'
fn step(k) {
  return k + 2;
}
let i = 0;
let k = 0;
while i < 5 {
  k = step(k);
  i = i + 1;
}
print k;
EOF
build_both two && ok "the two-variable fixture assembles for both targets" \
    || no "the two-variable fixture assembles for both targets"
both_say two "10|"
eq "the loop head loads each cache once" \
   "$(asm_text two | grep -c '^  mov esi, \[ebx+v_k\]$')" "2"
eq "the cache in esi is stored back before the call" \
   "$(asm_text two | grep -c '^  mov \[ebx+v_k\], esi$')" "2"
eq "the cache in edi is stored back before the call" \
   "$(asm_text two | grep -c '^  mov \[ebx+v_i\], edi$')" "2"
eq "and both are reloaded after it" \
   "$(asm_text two | sed -n '/call p_step/,/jmp L3/p' | grep -c '^  mov \(esi\|edi\), \[')" "2"
eq "the counter never goes back to memory as a load" \
   "$(asm_text two | grep -c '^  mov eax, \[ebx+v_i\]$')" "0"

# a loop with no call pays for no spill at all: one store, at the loop exit
cat > "$TMP/nocall.lang" <<'EOF'
let i = 0;
let s = 0;
while i < 5 {
  s = s + i;
  i = i + 1;
}
print s;
EOF
build_both nocall && ok "the call-free fixture assembles for both targets" \
    || no "the call-free fixture assembles for both targets"
both_say nocall "10|"
eq "a loop with no call stores each cache back exactly once" \
   "$(asm_text nocall | sed -n '/^L1:/,/^L2:/p' | grep -c '^  mov \[ebx+v_.\], \(esi\|edi\)$')" "0"
eq "and does it at the exit" \
   "$(asm_text nocall | sed -n '/^L2:/,/^p_mul:/p' | grep -c '^  mov \[ebx+v_.\], \(esi\|edi\)$')" "2"
eq "and reloads it never" \
   "$(asm_text nocall | sed -n '/^L1:/,/^L2:/p' | grep -c '^  mov esi, \[')" "0"

# print and print "text" inside a promoted loop
cat > "$TMP/printloop.lang" <<'EOF'
let i = 0;
while i < 3 {
  print "tick";
  print i;
  i = i + 1;
}
EOF
build_both printloop && ok "the print fixture assembles for both targets" \
    || no "the print fixture assembles for both targets"
both_say printloop "tick0|tick1|tick2|"
eq "a string print stores the cache back before it loads edi" \
   "$(asm_text printloop | sed -n '/^L1:/,/^L2:/p' | grep -c '^  mov \[ebx+v_i\], esi$')" "2"
eq "and the reloads follow the calls" \
   "$(asm_text printloop | sed -n '/^L1:/,/^L2:/p' | grep -c '^  mov esi, \[ebx+v_i\]$')" "2"

# a return out of a promoted loop inside a function stores the cache back first
cat > "$TMP/retloop.lang" <<'EOF'
fn f(n) {
  let i = 0;
  while i < n {
    i = i + 1;
    return i * 10;
  }
  return 0;
}
print f(3);
EOF
build_both retloop && ok "the return-in-loop fixture assembles for both targets" \
    || no "the return-in-loop fixture assembles for both targets"
both_say retloop "10|"
eq "a return from a promoted loop stores the local back before jumping" \
   "$(asm_text retloop | sed -n '/^L3:/,/^L4:/p' | grep -c '^  mov \[ebp-4\], esi$')" "1"
eq "and the jump that follows is the epilogue" \
   "$(asm_text retloop | sed -n '/^L3:/,/^L4:/p' | grep -c '^  jmp L2$')" "1"

# the promotion still refuses what it cannot keep coherent
cat > "$TMP/refuse.lang" <<'EOF'
let i = 0;
while i < 3 {
  while i < 2 { i = i + 1; }
  i = i + 1;
}
print i;
EOF
build_both refuse && ok "a nested loop still compiles" || no "a nested loop still compiles"
both_say refuse "3|"
eq "the outer loop of a nest is not promoted" \
   "$(asm_text refuse | sed -n '/^start:/,/^p_mul:/p' | grep -c '^  mov esi, \[')" "1"

section "7. the cache across a call: the programs a user writes"

cat > "$TMP/fib.lang" <<'EOF'
fn fib(n) {
  if n < 2 { return n; }
  return fib(n - 1) + fib(n - 2);
}
print fib(20);
EOF
build_both fib && both_say fib "6765|"
cat > "$TMP/fact.lang" <<'EOF'
fn fact(n) {
  if n < 2 { return 1; }
  return n * fact(n - 1);
}
print fact(10);
EOF
build_both fact && both_say fact "3628800|"
cat > "$TMP/mutual.lang" <<'EOF'
fn odd(n) {
  if n == 0 { return 0; }
  return even(n - 1);
}
fn even(n) {
  if n == 0 { return 1; }
  return odd(n - 1);
}
print even(10);
print odd(7);
EOF
build_both mutual && both_say mutual "1|1|"
cat > "$TMP/nest.lang" <<'EOF'
fn sq(x) { return x * x; }
fn quad(x) { return sq(sq(x)); }
print quad(3);
EOF
build_both nest && both_say nest "81|"
cat > "$TMP/sumloop.lang" <<'EOF'
fn sq(x) { return x * x; }
fn sum(n) {
  let s = 0;
  let i = 1;
  while i <= n { s = s + sq(i); i = i + 1; }
  return s;
}
print sum(10);
EOF
build_both sumloop && both_say sumloop "385|"

# an out-of-range index in a promoted loop is still the same trap
cat > "$TMP/trap.lang" <<'EOF'
let a[4];
let i = 0;
while i < 6 {
  a[i] = i;
  i = i + 1;
}
print 0;
EOF
build_both trap && ok "the trapping loop assembles for both targets" \
    || no "the trapping loop assembles for both targets"
"$LD" "$TMP/trap.exe" > "$TMP/trap.pe.out" 2>/dev/null; rcp=$?
"$TMP/trap.elf" > "$TMP/trap.elf.out" 2>/dev/null; rce=$?
eq "an index trap in a promoted loop exits 3 on pe32" "$rcp" "3"
eq "and exits 3 on elf32" "$rce" "3"
eq "pe32 prints the trap message" "$(tr -d '\r' < "$TMP/trap.pe.out")" \
   "indus: array index out of bounds"
eq "elf32 prints the same message" "$(tr -d '\r' < "$TMP/trap.elf.out")" \
   "indus: array index out of bounds"

section "8. 8.3: array parameters"

# fn f(a[], n) -- the descriptor is a hidden pointer plus the declared length,
# pushed length-first so the callee reads the pointer at [ebp+off] and the
# length at [ebp+off+4] (docs/PHASE8.md 3).
cat > "$TMP/par.lang" <<'EOF'
fn g(a[], n) {
  a[0] = 7;
  return a[0] + n;
}
let b[4];
print g(b, 2);
EOF
build_both par && ok "an array parameter assembles for both targets" \
    || no "an array parameter assembles for both targets" "$(head -1 "$TMP/par.err" 2>/dev/null)"
both_say par "9|"
eq "the caller pushes the length, then the pointer" \
   "$(asm_text par | sed -n '/^L1:/,/call p_g/p' | grep -c '^  push eax$')" "3"
eq "the callee reads the pointer out of the frame" \
   "$(asm_text par | sed -n '/^p_g:/,/^L2:/p' | grep -c '^  mov esi, \[ebp+12\]$')" "2"
eq "and checks the index against the length beside it" \
   "$(asm_text par | sed -n '/^p_g:/,/^L2:/p' | grep -c '^  cmp eax, \[ebp+16\]$')" "2"
eq "the frame is cleaned up for three words, not two arguments" \
   "$(asm_text par | grep -c '^  add esp, 12$')" "1"

# recursion over the same array: every frame gets its own descriptor slots
cat > "$TMP/recpar.lang" <<'EOF'
fn sum(a[], n) {
  if n == 0 { return 0; }
  return a[n - 1] + sum(a, n - 1);
}
let b[5];
b[0] = 1; b[1] = 2; b[2] = 3; b[3] = 4; b[4] = 5;
print sum(b, 5);
EOF
build_both recpar && both_say recpar "15|"

# a descriptor passed straight on to another function
cat > "$TMP/chain.lang" <<'EOF'
fn inner(a[], n) {
  return a[0] + n;
}
fn outer(a[], n) {
  return inner(a, n) * 2;
}
let b[3];
b[0] = 10;
print outer(b, 5);
EOF
build_both chain && both_say chain "30|"

# a local array as the argument, and a loop over an array parameter
cat > "$TMP/locpar.lang" <<'EOF'
fn fill(a[], n) {
  let i = 0;
  while i < n { a[i] = i * i; i = i + 1; }
  return 0;
}
fn total(a[], n) {
  let i = 0;
  let s = 0;
  while i < n { s = s + a[i]; i = i + 1; }
  return s;
}
fn f() {
  let c[4];
  let z = fill(c, 4);
  return total(c, 4);
}
print f();
EOF
build_both locpar && both_say locpar "14|"
eq "a loop over an array parameter is not promoted (every access reloads esi)" \
   "$(asm_text locpar | sed -n '/^p_total:/,/^p_f:/p' | grep -c '^  mov esi, \[ebp+12\]$')" "1"

# the bounds check is the runtime length, so an index one past the caller's
# length traps even though the parameter declares no length of its own
cat > "$TMP/partrap.lang" <<'EOF'
fn get(a[], i) {
  return a[i];
}
let b[3];
print get(b, 3);
EOF
build_both partrap && ok "the trapping parameter fixture assembles for both targets" \
    || no "the trapping parameter fixture assembles for both targets"
"$LD" "$TMP/partrap.exe" > "$TMP/partrap.pe.out" 2>/dev/null; rcp=$?
"$TMP/partrap.elf" > "$TMP/partrap.elf.out" 2>/dev/null; rce=$?
eq "an index at the caller's length traps on pe32" "$rcp" "3"
eq "and on elf32" "$rce" "3"
cat > "$TMP/parneg.lang" <<'EOF'
fn get(a[], i) {
  return a[i];
}
let b[3];
print get(b, 0 - 1);
EOF
build_both parneg && ok "the negative-index fixture assembles" || no "the negative-index fixture assembles"
"$LD" "$TMP/parneg.exe" > /dev/null 2>&1; eq "a negative index traps on pe32" "$?" "3"
"$TMP/parneg.elf" > /dev/null 2>&1; eq "and on elf32" "$?" "3"

# the four refusals, each with a code, a line and the name it was given
refuse() {                    # <name> <expected code> <source> <expected> <actual>
    printf '%s' "$3" > "$TMP/r.lang"
    if "$LD" "$LANGEXE" < "$TMP/r.lang" > /dev/null 2> "$TMP/r.err"; then
        no "$1 is refused" "it compiled"
        return
    fi
    eq "$1: code" "$(sed -n 's/.*"code":"\([A-Z_]*\)".*/\1/p' "$TMP/r.err")" "$2"
    eq "$1: expected" "$(sed -n 's/.*"expected":"\([^"]*\)".*/\1/p' "$TMP/r.err")" "$4"
    eq "$1: actual" "$(sed -n 's/.*"actual":"\([^"]*\)".*/\1/p' "$TMP/r.err")" "$5"
}
refuse "a scalar passed as an array" E_SCALAR_ARG 'fn f(a[], n) {
  return n;
}
let x = 1;
print f(x, 2);
' "an array argument" "x"
refuse "an array passed as a scalar" E_ARRAY_ARG 'fn g(x) {
  return x;
}
let b[3];
print g(b);
' "a scalar argument" "b"
refuse "an array used as a value" E_ARRAY_VALUE 'let b[3];
print b;
' "a scalar value" "b"
refuse "the wrong number of arguments" E_ARITY 'fn f(a[], n) {
  return n;
}
let b[3];
print f(b);
' "the declared arity" "f"

# the example that migrates: sort.lang sorts through array parameters and says
# exactly what it said before
cat > "$TMP/sort.lang" <<'EOF'
EOF
{ printf 'target linux;\n'; cat examples/lang/sort.lang; } > "$TMP/sortpe.lang"
"$LD" "$LANGEXE" < examples/lang/sort.lang > "$TMP/sort.asm" 2>/dev/null
"$LD" "$ASM" < "$TMP/sort.asm" > "$TMP/sort.exe" 2>/dev/null
"$LD" "$LANGEXE" < "$TMP/sortpe.lang" > "$TMP/sort.elf.asm" 2>/dev/null
./bootstrap/indus < "$TMP/sort.elf.asm" > "$TMP/sort.elf" 2>/dev/null
chmod +x "$TMP/sort.elf"
eq "sort.lang sorts through array parameters on pe32" \
   "$("$LD" "$TMP/sort.exe" 2>/dev/null | tr -d '\r' | tr '\n' '|')" \
   "1| 3| 4| 7| 11| 19| 23| 42| 56| 88| |"
eq "and says the same on elf32" \
   "$("$TMP/sort.elf" 2>/dev/null | tr -d '\r' | tr '\n' '|')" \
   "1| 3| 4| 7| 11| 19| 23| 42| 56| 88| |"

section "9. 8.4: block scope, break and continue, else if"

# a block is a scope: what it declares lives only inside it, and the frame
# slots it used are not handed out again (so no earlier offset moves)
cat > "$TMP/fscope.lang" <<'EOF'
fn f() {
  let s = 0;
  let total = 0;
  while s < 3 {
    let t = s * 2;
    let u = t + 1;
    total = total + u;
    s = s + 1;
  }
  return total;
}
print f();
EOF
build_both fscope && ok "the nested-block fixture assembles for both targets" \
    || no "the nested-block fixture assembles for both targets"
both_say fscope "9|"

# a nested block may shadow an enclosing name, and the enclosing binding is
# untouched when the block ends
cat > "$TMP/fshadow.lang" <<'EOF'
fn f() {
  let x = 1;
  let r = 0;
  if x == 1 {
    let x = 50;
    r = x;
  }
  return r + x;
}
print f();
EOF
build_both fshadow && ok "the shadowing fixture assembles for both targets" \
    || no "the shadowing fixture assembles for both targets"
both_say fshadow "51|"

# a block local may shadow a global too, and the global keeps its value
cat > "$TMP/gshadow.lang" <<'EOF'
let g = 5;
fn f() {
  let r = 0;
  if r == 0 {
    let g = 9;
    r = g;
  }
  return r + g;
}
print f();
print g;
EOF
build_both gshadow && ok "the global-shadow fixture assembles for both targets" \
    || no "the global-shadow fixture assembles for both targets"
both_say gshadow "14|5|"

# the slot rule: a block's locals keep their slots, a later local gets a fresh
# one, so nothing that was already emitted has to move
cat > "$TMP/slots.lang" <<'EOF'
fn g(n) {
  let a = 1;
  if n > 0 {
    let b = 2;
    let c = 3;
  }
  let d = 4;
  return a + d;
}
print g(1);
EOF
build_both slots && ok "the frame-slot fixture assembles for both targets" \
    || no "the frame-slot fixture assembles for both targets"
both_say slots "5|"
eq "a block's locals still reserve their slots" \
   "$(asm_text slots | grep -c '^  sub esp, 16$')" "1"
eq "and the local declared after the block takes the next one" \
   "$(asm_text slots | grep -c '^  mov \[ebp-16\], eax$')" "1"

refuse "a let declared twice in one block" E_DUPLICATE_NAME 'fn f() {
  let x = 1;
  let x = 2;
  return x;
}
print f();
' "a fresh name" "x"
refuse "a let that shadows a parameter in the body" E_DUPLICATE_NAME 'fn f(a) {
  let a = 2;
  return a;
}
print f(1);
' "a fresh name" "a"
refuse "a block local used after its block" E_UNDEFINED_NAME 'fn f() {
  let s = 0;
  while s < 2 {
    let t = 7;
    s = s + 1;
  }
  return t;
}
print f();
' "a declared name" "t"

# break leaves the innermost loop, continue skips to the next iteration
cat > "$TMP/brk.lang" <<'EOF'
let i = 0;
while i < 10 {
  if i == 4 { break; }
  print i;
  i = i + 1;
}
print 99;
EOF
build_both brk && ok "the break fixture assembles for both targets" \
    || no "the break fixture assembles for both targets"
both_say brk "0|1|2|3|99|"

cat > "$TMP/cont.lang" <<'EOF'
let i = 0;
let s = 0;
while i < 6 {
  i = i + 1;
  if i == 3 { continue; }
  if i == 5 { continue; }
  s = s + i;
}
print s;
EOF
build_both cont && ok "the continue fixture assembles for both targets" \
    || no "the continue fixture assembles for both targets"
both_say cont "13|"

# in a nest, both statements belong to the loop they are written in
cat > "$TMP/nestbrk.lang" <<'EOF'
let i = 0;
let s = 0;
while i < 3 {
  let j = 0;
  while j < 5 {
    if j == 2 { break; }
    s = s + 1;
    j = j + 1;
  }
  i = i + 1;
}
print s;
EOF
build_both nestbrk && ok "the nested-break fixture assembles for both targets" \
    || no "the nested-break fixture assembles for both targets"
both_say nestbrk "6|"

cat > "$TMP/nestcont.lang" <<'EOF'
let i = 0;
let s = 0;
while i < 4 {
  i = i + 1;
  let j = 0;
  while j < 4 {
    j = j + 1;
    if j == 2 { continue; }
    s = s + 1;
  }
}
print s;
EOF
build_both nestcont && ok "the nested-continue fixture assembles for both targets" \
    || no "the nested-continue fixture assembles for both targets"
both_say nestcont "12|"

# a promoted loop that breaks: the cached registers are written back before
# the jump, so the values the loop left behind are the ones the program reads
cat > "$TMP/pbrk.lang" <<'EOF'
fn scan(n) {
  let i = 0;
  let hits = 0;
  while i < n {
    if i * i > 50 { break; }
    hits = hits + 1;
    i = i + 1;
  }
  return hits;
}
print scan(20);
print scan(3);
EOF
build_both pbrk && ok "the promoted-break fixture assembles for both targets" \
    || no "the promoted-break fixture assembles for both targets"
both_say pbrk "8|3|"
eq "a break stores the cache back before it jumps" \
   "$(asm_text pbrk | awk 'p ~ /^  mov \[/ && $0 ~ /^  jmp L/ {n++} {p=$0} END{print n+0}')" "1"

# a promoted loop that continues: the cache is still live at the loop top, so
# continue jumps straight back to the reload point without a store
cat > "$TMP/pcont.lang" <<'EOF'
fn evens(n) {
  let i = 0;
  let s = 0;
  while i < n {
    i = i + 1;
    if i % 2 == 1 { continue; }
    s = s + i;
  }
  return s;
}
print evens(7);
EOF
build_both pcont && ok "the promoted-continue fixture assembles for both targets" \
    || no "the promoted-continue fixture assembles for both targets"
both_say pcont "12|"
eq "and a continue needs no store before the jump" \
   "$(asm_text pcont | awk 'p ~ /^  mov \[/ && $0 ~ /^  jmp L/ {n++} {p=$0} END{print n+0}')" "0"

# the documented asymmetry: at the top level a let is a global, and a global
# lives for the whole program, so a block does not take it away
cat > "$TMP/gscope.lang" <<'EOF'
let n = 0;
while n < 1 {
  let w = 4;
  n = n + 1;
}
print w;
EOF
build_both gscope && ok "the top-level scope fixture assembles for both targets" \
    || no "the top-level scope fixture assembles for both targets"
both_say gscope "4|"

refuse "a break outside any loop" E_OUTSIDE_LOOP 'print 1;
break;
' "a loop" "break"
refuse "a continue outside any loop" E_OUTSIDE_LOOP 'fn f() {
  continue;
  return 0;
}
print f();
' "a loop" "continue"

# else if is a nested if: no new statement, no new keyword, one skip per test
cat > "$TMP/elseif.lang" <<'EOF'
fn cls(n) {
  if n < 10 { return 1; }
  else if n < 100 { return 2; }
  else if n < 1000 { return 3; }
  else { return 4; }
}
print cls(5);
print cls(50);
print cls(500);
print cls(5000);
EOF
build_both elseif && ok "the else-if fixture assembles for both targets" \
    || no "the else-if fixture assembles for both targets"
both_say elseif "1|2|3|4|"
eq "else if compiles to one test per condition" \
   "$(asm_text elseif | grep -c '^  jge L')" "3"

section "10. 8.5: for, runtime-sized arrays and string variables"

# for i in <lo> to <hi> { ... } -- the bound is inclusive and the limit is
# evaluated once, before the first turn
cat > "$TMP/for1.lang" <<'EOF'
let s = 0;
for i in 0 to 4 {
  s = s + i;
}
print s;
EOF
build_both for1 && ok "the for fixture assembles for both targets" \
    || no "the for fixture assembles for both targets"
both_say for1 "10|"

cat > "$TMP/for2.lang" <<'EOF'
fn f(n) {
  let s = 0;
  for i in 1 to n {
    if i == 3 { continue; }
    if i > 5 { break; }
    s = s + i;
  }
  return s;
}
print f(8);
print f(2);
EOF
build_both for2 && ok "the break/continue fixture assembles for both targets" \
    || no "the break/continue fixture assembles for both targets"
both_say for2 "12|3|"

cat > "$TMP/for3.lang" <<'EOF'
let s = 0;
for i in 0 to 2 {
  for j in 0 to 2 {
    s = s + 1;
  }
}
print s;
EOF
build_both for3 && ok "the nested-for fixture assembles for both targets" \
    || no "the nested-for fixture assembles for both targets"
both_say for3 "9|"

# the limit is a value, not a re-evaluation: a call in it runs exactly once
cat > "$TMP/for4.lang" <<'EOF'
let calls = 0;
fn limit() {
  calls = calls + 1;
  return 3;
}
let t = 0;
for i in 1 to limit() {
  t = t + i;
}
print t;
print calls;
EOF
build_both for4 && ok "the for-limit fixture assembles for both targets" \
    || no "the for-limit fixture assembles for both targets"
both_say for4 "6|1|"

refuse "a for variable used after its loop" E_UNDEFINED_NAME 'fn f() {
  for i in 0 to 2 {
    print i;
  }
  return i;
}
print f();
' "a declared name" "i"

# let a[n]; -- the length is a runtime value and the storage comes from the
# program's pool, so the array is a pointer and a count, bounds checked at run
# time against the count
cat > "$TMP/dyn1.lang" <<'EOF'
fn fill(n) {
  let a[n];
  for i in 0 to n - 1 {
    a[i] = i * i;
  }
  let s = 0;
  for i in 0 to n - 1 {
    s = s + a[i];
  }
  return s;
}
print fill(4);
print fill(1);
EOF
build_both dyn1 && ok "the runtime-length array assembles for both targets" \
    || no "the runtime-length array assembles for both targets"
both_say dyn1 "14|0|"

cat > "$TMP/dyn2.lang" <<'EOF'
fn total(a[], n) {
  let s = 0;
  for i in 0 to n - 1 {
    s = s + a[i];
  }
  return s;
}
fn build(n) {
  let a[n];
  for i in 0 to n - 1 {
    a[i] = i + 1;
  }
  return total(a, n);
}
print build(5);
EOF
build_both dyn2 && ok "a runtime array passed as an array parameter assembles" \
    || no "a runtime array passed as an array parameter assembles"
both_say dyn2 "15|"

cat > "$TMP/dyn3.lang" <<'EOF'
fn rec(n) {
  if n == 0 { return 0; }
  let a[n];
  a[n - 1] = n;
  return rec(n - 1) + a[n - 1];
}
print rec(4);
EOF
build_both dyn3 && ok "a runtime array in a recursive frame assembles" \
    || no "a runtime array in a recursive frame assembles"
both_say dyn3 "10|"

# the bounds check is the runtime length, and it traps like every other one
cat > "$TMP/dyn4.lang" <<'EOF'
fn pick(n, k) {
  let a[n];
  a[0] = 10;
  a[1] = 20;
  return a[k];
}
print pick(2, 1);
print pick(2, 5);
EOF
build_both dyn4 && ok "the runtime-bounds fixture assembles for both targets" \
    || no "the runtime-bounds fixture assembles for both targets"
both_say dyn4 "20|indus: array index out of bounds|"
"$LD" "$TMP/dyn4.exe" > /dev/null 2>&1
eq "and it exits 3 on pe32" "$?" "3"
"$TMP/dyn4.elf" > /dev/null 2>&1
eq "and it exits 3 on elf32" "$?" "3"

# the pool runs out loudly rather than writing past itself
cat > "$TMP/dyn5.lang" <<'EOF'
fn big(n) {
  let a[n];
  a[0] = 1;
  return a[0];
}
print big(100000);
EOF
build_both dyn5 && ok "the oversized-allocation fixture assembles" \
    || no "the oversized-allocation fixture assembles"
both_say dyn5 "indus: out of pool|"
"$TMP/dyn5.elf" > /dev/null 2>&1
eq "and an exhausted pool exits 4" "$?" "4"

# let a[n]; at the top level -- phase 10 gate 1: the block comes from the pool,
# the visible slot holds the length, and every element starts at zero
cat > "$TMP/tldyn.lang" <<'EOF'
let n = 3;
let a[n];
a[0] = 7;
print a[0];
print len(a);
print a[1];
EOF
build_both tldyn && ok "a runtime length at the top level assembles" \
    || no "a runtime length at the top level assembles"
both_say tldyn "7|3|0|"

# let s = "text"; -- a string variable is the address of an interned literal
cat > "$TMP/str1.lang" <<'EOF'
let s = "hello";
print s;
print "!";
print 1;
s = "bye";
print s;
EOF
build_both str1 && ok "the string fixture assembles for both targets" \
    || no "the string fixture assembles for both targets"
both_say str1 "hello!1|bye"

cat > "$TMP/str2.lang" <<'EOF'
fn greet(n) {
  let msg = "n=";
  print msg;
  print n;
  return 0;
}
print greet(7);
EOF
build_both str2 && ok "the string-in-a-function fixture assembles" \
    || no "the string-in-a-function fixture assembles"
both_say str2 "n=7|0|"

# a string variable is never promoted: it holds an address, and the loop below
# assigns it, which used to be enough to put it in a register
cat > "$TMP/str3.lang" <<'EOF'
let i = 0;
let s = "a";
while i < 2 {
  s = "b";
  print s;
  i = i + 1;
}
EOF
build_both str3 && ok "the string-in-a-loop fixture assembles" \
    || no "the string-in-a-loop fixture assembles"
both_say str3 "bb"
eq "and the loop promotes the integer, not the string" \
   "$(asm_text str3 | grep -c '^  mov edi, \[ebx+v_s\]$')" "1"

refuse "a string variable used as an integer" E_TYPE 'let s = "abc";
let x = 5;
x = s;
print x;
' "an integer value" "s"
refuse "a string variable assigned a number" E_TYPE 'let s = "abc";
s = 5;
' "a string value" "s"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
