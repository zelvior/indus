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

section "4. gate 2: a reserved word is never a name"

refuse() {  # refuse <label> <code> <source>
    printf '%b' "$3" > "$TMP/r.lang"
    if "$LD" "$LANGEXE" < "$TMP/r.lang" > "$TMP/r.out" 2> "$TMP/r.err"; then
        no "$1" "it compiled"
    else
        if [ -s "$TMP/r.out" ]; then
            no "$1" "wrote to stdout before refusing"
        elif grep -q "\"code\":\"$2\"" "$TMP/r.err"; then
            ok "$1"
        else
            no "$1" "expected $2, got $(cat "$TMP/r.err")"
        fi
    fi
}
refuse "let fn = 1; is E_RESERVED"            E_RESERVED 'let fn = 1;\n'
refuse "let print = 2; is E_RESERVED"         E_RESERVED 'let print = 2;\n'
refuse "let len = 3; is E_RESERVED"           E_RESERVED 'let len = 3;\n'
refuse "let while = 1; is E_RESERVED"         E_RESERVED 'let while = 1;\n'
refuse "fn if(n) {} is E_RESERVED"            E_RESERVED 'fn if(n) {\n  return n;\n}\nprint 1;\n'
refuse "a parameter named let is E_RESERVED"  E_RESERVED 'fn f(let) {\n  return 1;\n}\nprint f(1);\n'
refuse "an array named fn is E_RESERVED"      E_RESERVED 'let fn[3];\n'
refuse "let to = 1; is E_RESERVED"            E_RESERVED 'let to = 1;\n'

# `target`, `linux` and `windows` are directives, not names: they are only read
# as such at the start of a program, so a variable may be called `target` (and
# one of the shipped examples is), which is pinned by that example's own suite.

# the diagnostic names the word, so a generator can repair the source
printf 'let fn = 1;\n' > "$TMP/kw.lang"
"$LD" "$LANGEXE" < "$TMP/kw.lang" > /dev/null 2> "$TMP/kw.err"
eq "and it names the word that was refused" \
   "$(sed -n 's/.*"actual":"\([^"]*\)".*/\1/p' "$TMP/kw.err")" "fn"

section "5. gate 2: an array declared above its function"

# The recorded gap was a misdiagnosis: the fixture that "failed" was a bare
# `f(b);`, and a call is an expression -- a statement has to start with a
# keyword, so `f(b);` was never a statement.  Both declaration orders work, and
# what a callee writes is visible to the caller, because an array parameter is
# the caller's array and not a copy.
cat > "$TMP/above.lang" <<'EOF'
let b[3];
b[0] = 5;
fn g(x[]) {
  x[1] = 9;
  return x[0] + 1;
}
let r = g(b);
print r;
print b[1];
EOF
run_pe above "$TMP/above.lang"
eq "array declared above the function" "$?" "0"
eq "reads and writes through it" "$(out_cat "$TMP/above.out")" "6|9"
cat > "$TMP/below.lang" <<'EOF'
fn g(x[]) {
  x[1] = 9;
  return x[0] + 1;
}
let b[3];
b[0] = 5;
let r = g(b);
print r;
print b[1];
EOF
run_pe below "$TMP/below.lang"
eq "array declared below the function" "$?" "0"
eq "the same answers, both orders" "$(out_cat "$TMP/below.out")" "6|9"
run_elf aboveelf "$TMP/above.lang"
eq "and the same on ELF32" "$(out_cat "$TMP/aboveelf.elf.out")" "6|9"

section "6. gate 2: a let inside a top-level block is a global, by decision"

# A top-level block exists for the pool checkpoint, not for names: it has no
# frame to put a local in.  That is pinned here and stated in LANGUAGE.md rather
# than left as an accident.
cat > "$TMP/blk.lang" <<'EOF'
{
  let x = 7;
}
print x;
EOF
run_pe blk "$TMP/blk.lang"
eq "a let inside a top-level block outlives the block" "$?" "0"
eq "and keeps its value" "$(out_cat "$TMP/blk.out")" "7"
refuse "the same name in a second block is E_DUPLICATE_NAME" E_DUPLICATE_NAME \
'{\n  let x = 7;\n}\n{\n  let x = 8;\n}\nprint x;\n'
refuse "and it cannot shadow an outer name" E_DUPLICATE_NAME \
'let x = 1;\n{\n  let x = 2;\n}\nprint x;\n'

section "7. gate 2: how a string prints"

# print of an integer writes the number and a CRLF; print of a string writes
# exactly its bytes and nothing else.  The canonical line of text is
# `print s; print "\r\n";` and this is pinned so it cannot drift.
cat > "$TMP/pr.lang" <<'EOF'
let s = "ab";
print s;
print 1;
print "cd";
print 2;
print "\r\n";
EOF
run_pe pr "$TMP/pr.lang"
eq "a string prints its bytes, an integer prints its digits and a CRLF" \
   "$(od -An -c "$TMP/pr.out" | tr -d ' \n')" "ab1\\r\\ncd2\\r\\n\\r\\n"

section "8. gate 3: kinds -- byte, word, uint, sint"

# A kind comes from the initialiser's conversion and nowhere else: there are no
# type annotations.  A byte or word is masked on every store, so the slot always
# holds a value of that kind; uint is the same 32 bits as int and changes only
# the instructions the operators pick.

cat > "$TMP/kinds.lang" <<'EOF'
let b = byte(200);
b = 300;
print b;
let w = word(65530);
w = w + 10;
print w;
print byte(-1);
print word(-1);
let u = uint(-8);
print u / 16;
print u % 4;
let n = -8;
print n / 16;
print byte(200) + 100;
let s = sint(u);
print s;
EOF
run_pe kinds "$TMP/kinds.lang"
eq "the kinds program compiles" "$?" "0"
eq "byte and word wrap on store, uint divides unsigned, sint reinterprets" \
   "$(out_cat "$TMP/kinds.out")" "44|4|255|65535|268435455|0|0|300|-8"
run_elf kindself "$TMP/kinds.lang"
eq "and the same program on ELF32" "$?" "0"
cmp -s "$TMP/kinds.out" "$TMP/kindself.elf.out" \
   && ok "byte for byte the same output on both containers" \
   || no "byte for byte the same output on both containers"

cat > "$TMP/cmpu.lang" <<'EOF'
let u = uint(-1);
let s = sint(-1);
if u > 5 { print 1; } else { print 2; }
if s > 5 { print 3; } else { print 4; }
if u < 5 { print 5; } else { print 6; }
if s < 5 { print 7; } else { print 8; }
if u != u { print 9; } else { print 10; }
EOF
run_pe cmpu "$TMP/cmpu.lang"
eq "comparisons follow the operands' signedness" "$?" "0"
eq "unsigned branches for uint, signed branches for sint" \
   "$(out_cat "$TMP/cmpu.out")" "1|4|6|7|10"

refuse "byte(300) is E_RANGE"                 E_RANGE 'let b = byte(300);\n'
refuse "word(70000) is E_RANGE"                E_RANGE 'let w = word(70000);\n'
refuse "uint / int is E_TYPE"                  E_TYPE  'let u = uint(8);\nlet i = 2;\nprint u / i;\n'
refuse "uint % sint is E_TYPE"                 E_TYPE  'let u = uint(8);\nlet s = sint(2);\nprint u % s;\n'
refuse "uint > int is E_TYPE"                  E_TYPE  'let u = uint(8);\nlet i = 2;\nif u > i { print 1; }\n'

# A literal is exact, so it takes the other side's signedness: `u < 5` and
# `u + 1 > 5` are not errors, and a compound expression follows its leading
# operand.
cat > "$TMP/mixlang.lang" <<'EOF'
let u = uint(-1);
if u < 5 { print 1; } else { print 2; }
if u + 1 > 5 { print 3; } else { print 4; }
EOF
run_pe mixlit "$TMP/mixlang.lang"
eq "a literal adapts to the other operand's signedness" "$?" "0"
eq "and the arithmetic is modulo 2^32: uint(-1) + 1 is 0, so 0 > 5 is false" \
   "$(out_cat "$TMP/mixlit.out")" "2|4"

# The kind belongs to the variable, not to the value: `let x = 300;` is an int.
cat > "$TMP/kindvar.lang" <<'EOF'
let x = 300;
print x;
let b = byte(x);
print b;
print b + 300;
EOF
run_pe kindvar "$TMP/kindvar.lang"
eq "a kind travels with the conversion, not the value" "$?" "0"
eq "300 stays 300, byte(300) is 44, and a byte promotes into the addition" \
   "$(out_cat "$TMP/kindvar.out")" "300|44|344"

section "9. gate 4: strings, characterized before anything moves"

# What a string is, measured and not assumed: four bytes of descriptor in the
# data segment pointing into the 16 KiB string pool, one hidden dword holding
# the byte length, arithmetic free of any NUL, and a runtime bounds check on
# every subscript.

cat > "$TMP/strc.lang" <<'EOF'
let s = "a\0bc";
print len(s);
print s[0];
print s[3];
let t = "a\0bc";
if s == t { print 1; } else { print 2; }
if s < "b" { print 3; } else { print 4; }
print s;
EOF
run_pe strc "$TMP/strc.lang"
eq "the string characterization program compiles" "$?" "0"
eq "a NUL is an ordinary byte: len counts it, indexing finds it, print writes it" \
   "$(out_cat "$TMP/strc.out")" "4|97|99|1|3|abc"
eq "and print wrote every byte, including the zero" \
   "$(od -An -tx1 -v "$TMP/strc.out" | tr -d ' \n' | grep -c '61006263')" "1"
run_elf strcel "$TMP/strc.lang"
eq "the same on ELF32" "$?" "0"
cmp -s "$TMP/strc.out" "$TMP/strcel.elf.out" \
   && ok "byte for byte the same output on both containers" \
   || no "byte for byte the same output on both containers"

cat > "$TMP/oob.lang" <<'EOF'
let s = "ab";
print s[5];
EOF
run_pe oob "$TMP/oob.lang"
eq "an out-of-range subscript is a runtime trap" "$?" "3"
eq "with the bounds message" "$(out_cat "$TMP/oob.out")" "indus: array index out of bounds"
run_elf oobel "$TMP/oob.lang"
eq "the same trap on ELF32" "$?" "3"

refuse "s[i] = c is E_TYPE, closed by design" E_TYPE 'let a = "ab";\na[0] = "z";\n'

cat > "$TMP/cat2.lang" <<'EOF'
let a = "ab";
let b = "cd";
let c = a + b;
print c;
print len(c);
EOF
run_pe cat2 "$TMP/cat2.lang"
eq "two string variables concatenate" "$?" "0"
eq "into a string with the summed length" "$(out_cat "$TMP/cat2.out")" "abcd4"

section "10. gate 4: the pool cursor, checkpointed and restored"

# A block saves both pool cursors at entry and puts them back at exit, so a loop
# body that allocates and drops strings costs nothing -- 100 000 iterations of
# a 16-byte concatenation through a 16 KiB pool.
cat > "$TMP/keep100k.lang" <<'EOF'
let a = "abcdefgh";
let n = 0;
while n < 100000 {
  let t = a + a;
  n = n + 1;
}
print n;
EOF
run_pe keep100k "$TMP/keep100k.lang"
eq "100 000 concatenations inside a loop no longer exhaust the pool" "$?" "0"
eq "and the loop finished" "$(out_cat "$TMP/keep100k.out")" "100000"
run_elf keep100kel "$TMP/keep100k.lang"
eq "the same loop on ELF32" "$?" "0"
eq "prints the same count" "$(out_cat "$TMP/keep100kel.elf.out")" "100000"

# A string that escapes the block pins the block's allocation: the cursor is not
# rolled back over bytes the program can still reach.
cat > "$TMP/esc.lang" <<'EOF'
let a = "xy";
let s = "";
{ s = a + a; }
let t = a + a + a;
print s;
print "|";
print t;
EOF
run_pe esc "$TMP/esc.lang"
eq "a string assigned to an outer name survives the block" "$?" "0"
eq "and a later concatenation does not overwrite it" \
   "$(out_cat "$TMP/esc.out")" "xyxy|xyxyxy"

# Keeping every string still runs out: the pool is 16 KiB and the answer is the
# documented exit 4.
cat > "$TMP/keeploop.lang" <<'EOF'
let s = "abcdefgh";
let keep = "";
let n = 0;
while n < 100000 {
  keep = keep + s;
  n = n + 1;
}
print len(keep);
EOF
run_pe keeploop "$TMP/keeploop.lang"
eq "a loop that keeps every string is exit 4" "$?" "4"
eq "with the pool message" "$(out_cat "$TMP/keeploop.out")" "indus: out of pool"
run_elf keeploopel "$TMP/keeploop.lang"
eq "the same exhaustion on ELF32" "$?" "4"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
