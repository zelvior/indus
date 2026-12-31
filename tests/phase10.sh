#!/bin/sh
# Indus Phase 10 acceptance suite: the release's hardening gate.
#
# What is under test
#   stage3/lang.indus     the language compiler, as shipped
#   bootstrap/indus.exe   the assembler that turns its output into a PE32
#
# What it proves
#   A compiler that is fed malformed input must fail the same way every time:
#   exit 2, one line of structured JSON on stderr, and nothing on stdout. It
#   must never crash, never hang, and never leave a half-written program behind.
#
#   The corpus is a *written* one -- forty sources, each a specific way to be
#   wrong (a truncated function, an unbalanced brace, a missing `]`, a string
#   that never closes, a number no machine word holds, deep nesting, an
#   operator with one operand, a declaration with no name) -- not a random walk.
#   A written corpus is reproducible, reviewable, and each case has a reason to
#   be in it; a random one would only say "some bytes" and would let a passing
#   run depend on a seed nobody can compare against.
#
#   The other half: a source that *does* compile must assemble, and the image
#   it makes must be well formed (PE32, the entry point the loader expects).
#
# What it does not prove
#   That the compiler is free of bugs. Forty cases are a floor, not a proof;
#   what they buy is that every error path in docs/PHASE6.md is walked on every
#   run instead of on the day it was written.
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

section "1. the compiler still builds"

"$LD" "$ASM" < stage3/lang.indus > "$LANGEXE" 2> "$TMP/lang.err"
eq "stage3/lang.indus assembles" "$?" "0"
eq "no diagnostics" "$(wc -c < "$TMP/lang.err" | tr -d ' ')" "0"

section "2. forty ways to be wrong are refused the same way"

# one line per case: a name, then the source on the following lines
case_file() {  # case_file <n> <name>   -- reads the source from stdin
    cat > "$TMP/c$1.lang"
    printf '%s\n' "$2" > "$TMP/c$1.name"
}

case_file 1 "a truncated function" <<'EOF'
fn f(n) {
EOF
case_file 2 "an unbalanced brace" <<'EOF'
fn f(n) {
  return n;
EOF
case_file 3 "a stray brace" <<'EOF'
print 1;
}
EOF
case_file 4 "a missing close parenthesis" <<'EOF'
print (1 + 2;
EOF
case_file 5 "a missing close bracket" <<'EOF'
let a[3;
a[0] = 1;
EOF
case_file 6 "a string that never closes" <<'EOF'
print "hello;
EOF
case_file 7 "an unknown statement" <<'EOF'
frobnicate 1;
EOF
case_file 8 "an operator with one operand" <<'EOF'
print 1 +;
EOF
case_file 9 "a declaration with no name" <<'EOF'
let = 1;
EOF
case_file 10 "a name that was never declared" <<'EOF'
print nope;
EOF
case_file 11 "an assignment to a name never declared" <<'EOF'
nope = 1;
EOF
case_file 12 "a call to a name never declared" <<'EOF'
print nope(1);
EOF
case_file 13 "a return outside a function" <<'EOF'
return 1;
EOF
case_file 14 "a break outside a loop" <<'EOF'
break;
EOF
case_file 15 "a continue outside a loop" <<'EOF'
continue;
EOF
case_file 16 "if with no condition" <<'EOF'
if {
  print 1;
}
EOF
case_file 17 "while with no body" <<'EOF'
while 1
EOF
case_file 18 "for without in" <<'EOF'
for i 0 to 3 {
  print i;
}
EOF
case_file 19 "an array indexed by a string" <<'EOF'
let s = "x";
let a[3];
print a[s];
EOF
case_file 20 "a string added to a number" <<'EOF'
print "a" + 1;
EOF
case_file 21 "an integer compared with a string" <<'EOF'
print 1 < "a";
EOF
case_file 22 "a string used as an index" <<'EOF'
let s = "abc";
print s["x"];
EOF
case_file 23 "an array assigned to a scalar" <<'EOF'
let a[3];
let x = 0;
x = a;
EOF
case_file 24 "an array returned" <<'EOF'
fn f(n) {
  let a[n];
  return a;
}
EOF
case_file 25 "an array given to a scalar parameter" <<'EOF'
fn f(n) {
  return n;
}
let a[3];
print f(a);
EOF
case_file 26 "a name declared twice in one scope" <<'EOF'
let x = 1;
let x = 2;
print x;
EOF
case_file 27 "a function that is not closed before the program ends" <<'EOF'
fn f(n) {
  print n;
}
fn g(n) {
EOF
case_file 28 "a number too large for a word" <<'EOF'
print 99999999999999999999;
EOF
case_file 29 "a negative array size" <<'EOF'
let a[-3];
EOF
case_file 30 "an element written to a string" <<'EOF'
let s = "abc";
s[0] = 1;
EOF
case_file 31 "len of an integer" <<'EOF'
let x = 1;
print len(x);
EOF
case_file 32 "a call with too many arguments" <<'EOF'
fn f(n) {
  return n;
}
print f(1, 2);
EOF
case_file 33 "a call with too few arguments" <<'EOF'
fn f(n) {
  return n;
}
print f();
EOF
case_file 34 "a nested block closed twice" <<'EOF'
if 1 {
  print 1;
}}
EOF
case_file 35 "a keyword used as a name (accepted today: see section 3)" <<'EOF'
let fn = 1;
EOF
case_file 36 "an escape that is not one" <<'EOF'
print "a\q";
EOF
case_file 37 "an assignment with no right side" <<'EOF'
let x = 1;
x = ;
EOF
case_file 38 "an array size that is a string" <<'EOF'
let a["x"];
EOF
case_file 39 "two operators in a row" <<'EOF'
print 1 * * 2;
EOF
case_file 40 "an empty program (legal, accepted: see section 3)" <<'EOF'
   
  # nothing but a comment
   
EOF

n=1
bad_code=0
bad_json=0
bad_stdout=0
crashed=0
compiled=0
while [ "$n" -le 40 ]; do
    name=$(cat "$TMP/c$n.name")
    "$LD" "$LANGEXE" < "$TMP/c$n.lang" > "$TMP/c$n.out" 2> "$TMP/c$n.err"
    rc=$?
    case "$rc" in
        0)  compiled=$((compiled + 1)) ;;
        2)  if [ -s "$TMP/c$n.out" ]; then
                bad_stdout=$((bad_stdout + 1))
                printf '        case %d (%s) wrote %d bytes to stdout before failing\n' \
                    "$n" "$name" "$(wc -c < "$TMP/c$n.out" | tr -d ' ')"
            fi
            if [ "$(wc -l < "$TMP/c$n.err" | tr -d ' ')" != "1" ] ||
               ! grep -q '"code":"E_[A-Z_]*"' "$TMP/c$n.err" ||
               ! grep -q '"line":[0-9]' "$TMP/c$n.err" ||
               ! grep -q '"expected":' "$TMP/c$n.err" ||
               ! grep -q '"actual":' "$TMP/c$n.err" ||
               ! grep -q '"fix":"docs/' "$TMP/c$n.err"; then
                bad_json=$((bad_json + 1))
                printf '        case %d (%s): %s\n' "$n" "$name" "$(cat "$TMP/c$n.err")"
            fi ;;
        *)  crashed=$((crashed + 1))
            printf '        case %d (%s) exited %d\n' "$n" "$name" "$rc" ;;
    esac
    n=$((n + 1))
done

eq "no case crashed the compiler" "$crashed" "0"
eq "every refusal is one line of JSON with code, line, expected, actual and fix" "$bad_json" "0"
eq "no refusal wrote anything to stdout" "$bad_stdout" "0"
eq "thirty-nine of forty are refused (the one accepted case is the empty program)" "$compiled" "1"

section "3. the closed gap, pinned so it cannot come back"

# `let fn = 1;` was accepted until phase 11 gate 2, which taught every door a new
# name comes through to refuse a reserved word (E_RESERVED).  An empty program
# is legal and compiles to one that exits 0; that is by design, and it is pinned
# here so the corpus count above stays meaningful.
"$LD" "$LANGEXE" < "$TMP/c35.lang" > /dev/null 2> "$TMP/c35.err"
eq "a keyword as a variable name is now E_RESERVED" \
   "$(grep -c E_RESERVED "$TMP/c35.err" | tr -d ' ')" "1"

section "4. the refusal is stable"

"$LD" "$LANGEXE" < "$TMP/c20.lang" > /dev/null 2> "$TMP/again.err"
eq "the same source is refused the same way twice" \
   "$(cmp -s "$TMP/c20.err" "$TMP/again.err" && echo same)" "same"

section "5. the assembler's data ceiling is a refusal, not a corruption"

# The written-data offset is capped at MAXDATA (49 152), and `zero` reservations
# are recorded without being written, so the boundary falls exactly where a
# written word would cross it.  Phase 10 pinned 32 768 because the stage-1
# assembler's dword emitter still carried the pre-gate-A constant (32 764);
# phase 11 gate 1 found that path and fixed it.  Measured now: a dword at
# 49 144 assembles, at 49 148 it is refused; bytes fill to 49 150.
mkasm() {  # mkasm <zero-bytes> <file> <what>
    { printf 'unit prog\nentry start\ntext\nstart:\n  push 0\n  call import2\n'
      printf 'data\npad: zero %d\nz: %s\nend\nend\n' "$1" "$3"
    } > "$2"
}
mkasm 49144 "$TMP/fits.indus" 'dword 0'
"$LD" "$ASM" < "$TMP/fits.indus" > "$TMP/fits.exe" 2> "$TMP/fits.err"
eq "a written word at 49 144 assembles" "$?" "0"
mkasm 49148 "$TMP/over.indus" 'dword 0'
"$LD" "$ASM" < "$TMP/over.indus" > /dev/null 2> "$TMP/over.err"
eq "a written word at 49 148 is refused" "$?" "2"
eq "and it is E_DATA_FULL" \
   "$(grep -c 'E_DATA_FULL' "$TMP/over.err" | tr -d ' ')" "1"
mkasm 49150 "$TMP/bytesfit.indus" 'bytes "ab"'
"$LD" "$ASM" < "$TMP/bytesfit.indus" > /dev/null 2> "$TMP/bytesfit.err"
eq "and a two-byte string ending at 49 152 assembles" "$?" "0"

section "6. a source that compiles assembles into a well formed image"

cat > "$TMP/good.lang" <<'EOF'
let n = 4;
let a[n];
a[0] = 7;
print a[0];
print len(a);
print len("abcd");
EOF
"$LD" "$LANGEXE" < "$TMP/good.lang" > "$TMP/good.indus" 2> "$TMP/good.err"
eq "the good fixture compiles" "$?" "0"
"$LD" "$ASM" < "$TMP/good.indus" > "$TMP/good.exe" 2> "$TMP/good.aerr"
eq "and assembles" "$?" "0"
eq "into an image that starts with MZ" \
   "$(head -c 2 "$TMP/good.exe" | od -An -c | tr -d ' ')" "MZ"
"$LD" "$TMP/good.exe" < /dev/null > "$TMP/good.out" 2>&1
eq "and runs" "$?" "0"
eq "with the expected output" \
   "$(tr -d '\r' < "$TMP/good.out" | tr '\n' '|' | sed 's/|$//')" "7|4|4"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
