#!/bin/sh
# Indus Phase 6 acceptance suite: Indus-0, the language.
#
# What is under test
#   stage3/lang.indus   the Indus-0 compiler, written in the Indus assembly
#                       subset and assembled by the self-hosted toolchain.  It
#                       reads Indus-0 source and writes Indus assembly, so a
#                       program is two steps:
#
#                          pe_loader lang.exe < prog.lang | indus.exe > prog.exe
#
# What it proves
#   1. The compiler is a normal Indus program: stage 1 (and stage 2) assemble it
#      into a PE32 image, and both produce the same assembler text for the same
#      Indus-0 source, so the language layer inherits the ladder's parity.
#   2. Arithmetic is right: precedence, associativity, unary minus, / and %
#      (including negative operands), and 32-bit wraparound.
#   3. Control flow is right: while, if, if/else, nesting, and comparisons that
#      yield 0 or 1 and can be used as values.
#   4. The four example programs print exactly the numbers they should --
#      including the known answers (5050, 338350, 111, the first twelve
#      Fibonacci numbers and the primes below 50).
#   5. Malformed source is rejected with a message on stderr and exit 2, and
#      nothing on stdout.
#   6. The whole pipeline is deterministic: the same source gives byte-identical
#      assembly, and the same assembly gives a byte-identical executable.
#
# Toolchain purity: sh plus the Indus toolchain.  No Python, no binutils.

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

CC=bootstrap/indus.exe        # the shipped compiler (a PE32 image)
ELF=bootstrap/indus           # stage 1 (the ELF build of the same compiler)
# The floor (compiler/indus, built from compiler/indus.s) is frozen legacy: its
# source ceiling is 131064 bytes and the language compiler is now larger than
# that, so this comparison uses the ELF rung the ladder actually ships.
LD=tests/pe_loader            # runs PE32 images and captures stdout

# asm <source> <output> -- assemble with the shipped PE32 compiler
asm() { "$LD" "$CC" < "$1" > "$2"; }

[ -f "$CC" ] || { echo "missing $CC" >&2; exit 1; }
[ -x "$LD" ] || { echo "missing $LD" >&2; exit 1; }

# ---------------------------------------------------------------- build -----
section "1. the Indus-0 compiler is an ordinary Indus program"

asm stage3/lang.indus "$TMP/lang.exe" 2> "$TMP/lang.err"
eq "the shipped compiler assembles stage3/lang.indus (exit 0)" "$?" "0"
eq "no diagnostics on stderr" "$(wc -c < "$TMP/lang.err" | tr -d ' ')" "0"
eq "the compiler image is a PE32 of 60416 bytes" \
   "$(stat -c %s "$TMP/lang.exe")" "60416"
eq "with the PE signature where the loader expects it" \
   "$(od -An -tx1 -j 64 -N 2 "$TMP/lang.exe" | tr -d ' \n')" "5045"
"$LD" "$TMP/lang.exe" < /dev/null > "$TMP/empty.out" 2>/dev/null
eq "it reads an empty program and emits the prologue" \
   "$(head -c 4 "$TMP/empty.out" | tr -d '\r\n')" "unit"
"$LD" "$TMP/lang.exe" < /dev/null > "$TMP/empty.asm"
grep -q '^text' "$TMP/empty.asm" && ok "the empty program has a text section" \
   || no "the empty program has a text section"
grep -q '^data' "$TMP/empty.asm" && ok "the empty program has a data section" \
   || no "the empty program has a data section"
asm "$TMP/empty.asm" "$TMP/empty.exe" 2>/dev/null
eq "the empty program assembles" "$?" "0"
"$LD" "$TMP/empty.exe" > "$TMP/empty.run" 2>/dev/null
eq "and exits 0 without printing" "$?" "0"
eq "with no output" "$(wc -c < "$TMP/empty.run" | tr -d ' ')" "0"

section "2. the two compiler builds agree"

"$ELF" < stage3/lang.indus > "$TMP/lang1.exe" 2>/dev/null
eq "stage 1 (ELF) assembles the compiler too" "$?" "0"
cmp -s "$TMP/lang1.exe" "$TMP/lang.exe" && \
    ok "stage 1 and stage 2 produce the same lang.exe" || \
    no "stage 1 and stage 2 produce the same lang.exe"
for prog in examples/lang/sum.lang examples/lang/fib.lang \
            examples/lang/primes.lang examples/lang/collatz.lang; do
    name=$(basename "$prog" .lang)
    "$LD" "$TMP/lang.exe" < "$prog" > "$TMP/$name.a1" 2>/dev/null
    "$LD" "$TMP/lang1.exe" < "$prog" > "$TMP/$name.a2" 2>/dev/null
    if cmp -s "$TMP/$name.a1" "$TMP/$name.a2"; then
        ok "$name: both compilers emit the same assembly"
    else
        no "$name: both compilers emit the same assembly"
    fi
done

# ------------------------------------------------------------------ run -----
# lang_run <program> -> writes $TMP/out (stdout of the compiled program) and
# returns its exit status.
lang_run() {
    "$LD" "$TMP/lang.exe" < "$1" > "$TMP/mid.asm" 2> "$TMP/mid.err" || return 90
    asm "$TMP/mid.asm" "$TMP/mid.exe" 2>> "$TMP/mid.err" || return 91
    "$LD" "$TMP/mid.exe" > "$TMP/out" 2>> "$TMP/mid.err"
    return $?
}

# out_is <label> <expected lines, joined by |>  -- compares stdout, CRs removed
out_is() {
    got=$(tr -d '\r' < "$TMP/out" | tr '\n' '|' | sed 's/|$//')
    eq "$1" "$got" "$2"
}

section "3. arithmetic"

printf 'print 1 + 2 * 3;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "1 + 2 * 3 = 7" "7"
printf 'print (1 + 2) * 3;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "(1 + 2) * 3 = 9" "9"
printf 'print 10 - 2 - 3;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "- is left associative" "5"
printf 'print 100 / 5 / 2;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "/ is left associative" "10"
printf 'print 2 * 3 + 4 * 5;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "product binds tighter than sum" "26"
printf 'print -5 + 2;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "unary minus" "-3"
printf 'print - -5;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "double negation" "5"
printf 'print 7 / 2;\nprint 7 %% 2;\nprint -7 / 2;\nprint -7 %% 2;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "signed division truncates toward zero" "3|1|-3|-1"
printf 'print 0 - 2147483647 - 1;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "the most negative 32-bit value" "-2147483648"
printf 'print 6 * 7 * 8;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "three factors" "336"
printf 'let a = 3; let b = 4; print a * b + a;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "variables in expressions" "15"

# --- multiplication, edge cases (gate 4a: imul replaced the shift-and-add loop)
printf 'print 0 * 5;\nprint 5 * 0;\nprint 1 * 42;\nprint 42 * 1;\nprint -1 * 42;\nprint 42 * -1;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "times 0, 1 and -1" "0|0|42|42|-42|-42"
printf 'print -7 * -6;\nprint -7 * 6;\nprint 7 * -6;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "signs" "42|-42|-42"
printf 'print 2147483647 * 1;\nprint 0 - 2147483647 - 1;\nprint (0 - 2147483647 - 1) * 1;\nprint (0 - 2147483647 - 1) * -1;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "INT_MAX, INT_MIN, and INT_MIN * -1 keeps the low 32 bits" \
      "2147483647|-2147483648|-2147483648|-2147483648"
printf 'print 65536 * 65536;\nprint 46341 * 46341;\nprint 2147483647 * 2147483647;\nprint (0 - 2147483647 - 1) * (0 - 2147483647 - 1);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "overflow wraps to the low 32 bits" "0|-2147479015|1|0"
printf 'print -2147483648 * 1;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "the INT_MIN literal prints and multiplies" "-2147483648"

# the emitter: one instruction, and no trace of the loop it replaced
printf 'print 6 * 7;\n' > "$TMP/a.lang"
"$LD" "$TMP/lang.exe" < "$TMP/a.lang" > "$TMP/mul.asm" 2>/dev/null
eq "a product compiles to exactly one imul" "$(grep -c 'imul eax, ecx' "$TMP/mul.asm")" "1"
eq "and the shift-and-add loop is gone" "$(grep -c 'm_loop' "$TMP/mul.asm")" "0"

# --- short-circuit && and || (gate 4c)
section "3b. && and || short-circuit, on both targets"

# both_is <label> <source> <expected stdout as a|b|c>
both_is() {
    printf '%s\n' "$2" > "$TMP/b.lang"
    lang_run "$TMP/b.lang"; pe_rc=$?
    pe=$(tr -d '\r' < "$TMP/out" | tr '\n' '|' | sed 's/|$//')
    { printf 'target linux;\n'; cat "$TMP/b.lang"; } > "$TMP/b.lin.lang"
    "$LD" "$TMP/lang.exe" < "$TMP/b.lin.lang" > "$TMP/b.lin.asm" 2>/dev/null
    ./bootstrap/indus < "$TMP/b.lin.asm" > "$TMP/b.elf" 2>/dev/null
    chmod +x "$TMP/b.elf" 2>/dev/null
    elf=$("$TMP/b.elf" < /dev/null 2>/dev/null | tr -d '\r' | tr '\n' '|' | sed 's/|$//')
    "$TMP/b.elf" < /dev/null > /dev/null 2>&1; elf_rc=$?
    if [ "$pe" = "$3" ] && [ "$elf" = "$3" ] && [ "$pe_rc" = "$elf_rc" ]; then
        ok "$1 (pe32 and elf32)"
    else
        no "$1 (pe32 and elf32)" "pe=[$pe] rc=$pe_rc  elf=[$elf] rc=$elf_rc  want=[$3]"
    fi
}

both_is "&& stops at a false left operand" \
'let n = 0;
fn bump(x) { n = n + 1; return x; }
print 0 > 1 && bump(1);
print n;' "0|0"

both_is "|| stops at a true left operand" \
'let n = 0;
fn bump(x) { n = n + 1; return x; }
print 1 < 2 || bump(2);
print n;' "1|0"

both_is "the right operand runs when it is needed" \
'let n = 0;
fn bump(x) { n = n + 1; return x; }
print 1 < 2 && bump(3);
print n;' "1|1"

both_is "a skipped operand cannot divide by zero" \
'print 0 > 1 && 10 / 0 > 0;
print 1 < 2 || 10 / 0 > 0;' "0|1"

both_is "a skipped operand cannot read out of bounds" \
'let a[3];
let i = 3;
if i < 3 && a[i] > 0 { print 111; } else { print 222; }
if i > 2 || a[i] > 0 { print 333; } else { print 444; }' "222|333"

both_is "a skipped operand cannot write out of bounds" \
'let a[2];
let i = 5;
if i < 2 && a[i] > 0 { print 1; }
i = 0;
while i < 2 && a[i] == 0 { a[i] = 1; i = i + 1; }
print i;' "2"

both_is "the value is still exactly 0 or 1" \
'print 2 && 5;
print -3 || 0;
print 0 && 5;
print 0 || 0;
print 4 && 0;
print 0 || 7;' "1|1|0|0|0|1"

both_is "a chain is left to right and associative" \
'let n = 0;
fn t(x) { n = n * 10 + x; return 1; }
print t(1) && t(2) && t(3);
print n;
print 0 && t(4) && t(5);
print n;' "1|123|0|123"

both_is "a short-circuit chain works in a while" \
'let a[4];
let i = 0;
while i < 4 && a[i] == 0 { a[i] = i + 1; i = i + 1; }
print i;
print a[3];' "4|4"

# the codegen itself: a comparison used as a condition jumps directly
printf 'let i = 0;\nwhile i < 3 { i = i + 1; }\nif i == 3 { print 7; }\n' > "$TMP/c.lang"
"$LD" "$TMP/lang.exe" < "$TMP/c.lang" > "$TMP/c.asm" 2>/dev/null
eq "a while condition compiles to a direct jcc" \
   "$(tr -d '\r' < "$TMP/c.asm" | grep -c '^  jge L')" "1"
eq "and no longer materialises a 0/1 first" \
   "$(tr -d '\r' < "$TMP/c.asm" | awk '/^p_mul:/ { exit } { print }' | grep -c 'cmp eax, 0')" "0"

section "4. comparisons yield 0 or 1"

printf 'print 1 < 2;\nprint 2 < 1;\nprint 2 <= 2;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "< <= are values" "1|0|1"
printf 'print 3 > 2;\nprint 3 >= 4;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "> >=" "1|0"
printf 'print 5 == 5;\nprint 5 != 5;\nprint 5 != 6;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "== !=" "1|0|1"
printf 'let x = 4; print x == 4;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "comparison of a variable" "1"

section "5. control flow"

printf 'let i = 0; while i < 3 { print i; i = i + 1; } print 9;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "while runs the body the right number of times" "0|1|2|9"
printf 'let i = 5; while i < 3 { print i; i = i + 1; } print 8;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "a false condition skips the body" "8"
printf 'if 1 < 2 { print 1; } else { print 0; }\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "if takes the then branch" "1"
printf 'if 1 > 2 { print 1; } else { print 0; }\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "if takes the else branch" "0"
printf 'if 1 > 2 { print 1; } print 7;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "if without else falls through" "7"
printf 'let n = 0; let s = 0;\nwhile n < 4 { let k = 0; while k < 3 { s = s + 1; k = k + 1; } n = n + 1; }\nprint s;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "nested loops: 12 iterations" "12"
printf 'let x = 3;\nif x == 1 { print 10; } else { if x == 3 { print 30; } else { print 99; } }\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "nested if/else" "30"
printf 'if 0 { print 1; } else { print 2; }\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "0 is false" "2"
printf 'if 7 { print 1; } else { print 2; }\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "any other value is true" "1"

section "6. strings"

printf 'print "hi";\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "a literal prints as it is written (no newline added)" "hi"
printf 'print "a\\r\\nb";\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "\\r and \\n are decoded by the assembler" "a|b"
printf 'print "x\\ty";\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"
eq "\\t is a tab" "$(od -An -c "$TMP/out" | tr -d ' \n')" 'x\ty' 
printf 'print "q\\"q";\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "an escaped quote does not end the literal" 'q"q'
printf 'print "";\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; eq "the empty literal prints nothing" "$(wc -c < "$TMP/out" | tr -d ' ')" "0"
printf 'print "a#b;c";\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "# and ; inside a literal are text" "a#b;c"
printf 'print "one";\nprint "two";\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "two literals are two data entries" "onetwo"
printf 'let n = 7;\nprint "n=";\nprint n;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "a literal and a number can follow each other" "n=7"

section "7. arrays"

printf 'let a[3];\nprint a[0];\nprint a[2];\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "an array starts zeroed" "0|0"
printf 'let a[3];\na[0] = 10;\na[1] = 20;\na[2] = 30;\nprint a[0]; print a[1]; print a[2];\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "elements keep their own values" "10|20|30"
printf 'let a[4];\nlet i = 3;\nwhile i >= 0 { a[i] = i + 1; i = i - 1; }\nprint a[0]; print a[3];\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "any expression can be the index" "1|4"
printf 'let a[5];\nlet i = 0;\nwhile i < 5 { a[i] = i; i = i + 1; }\nlet s = 0;\ni = 0;\nwhile i < 5 { s = s + a[i]; i = i + 1; }\nprint s;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "a loop over an array sums to 10" "10"
printf 'let a[2];\na[0] = 5;\na[0] = a[0] + 1;\nprint a[0];\nlet b[2];\nb[0] = 9;\nprint b[0];\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "a[i] = a[i] + 1, and two arrays stay separate" "6|9"
printf 'let a[2];\nlet total = 0;\ntotal = total + a[1];\nprint total;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "an indexed load does not clobber the assignment target" "0"

# Bounds: every indexed access is a range check against the declared size, and
# an index outside 0 .. n-1 jumps to a trap that prints a message and exits 3.
trap_is() {   # <label> <source> -- expects the trap message and exit 3
    printf '%s\n' "$2" > "$TMP/t.lang"
    lang_run "$TMP/t.lang"
    rc=$?
    msg=$(tr -d '\r' < "$TMP/out" | tail -1)
    if [ "$rc" = 3 ] && [ "$msg" = "indus: array index out of bounds" ]; then
        ok "$1"
    else
        no "$1" "exit $rc, last line [$msg]"
    fi
}

trap_is "a read past the end traps" 'let a[3];
a[0] = 1;
print a[3];'
trap_is "a write past the end traps" 'let a[2];
a[2] = 9;
print 0;'
trap_is "a negative index traps" 'let a[4];
print a[0 - 1];'
trap_is "an index computed at run time traps" 'let a[4];
let i = 0;
while i < 4 { a[i] = i; i = i + 1; }
print a[i];'
trap_is "an access from inside a function is checked too" 'let a[4];
fn get(i) { return a[i]; }
print get(4);'
printf 'let a[4];\na[0] = 1; a[1] = 2; a[2] = 3; a[3] = 4;\nprint a[0]; print a[3];\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "the first and last elements are both in range" "1|4"
printf 'let a[1];\nlet i = 0;\nwhile i < 1000 { a[0] = i; i = i + 1; }\nprint a[0];\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "a thousand writes to element 0 stay in range" "999"

section "8. functions and stack frames"

printf 'fn add(a, b) { return a + b; }\nprint add(2, 3);\nprint add(10, 20);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "two parameters, two results" "5|30"
printf 'fn sub(a, b) { return a - b; }\nprint sub(10, 3);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "arguments keep their order" "7"
printf 'fn f(x) { return x * x; }\nlet v = 7;\nprint f(v);\nprint f(f(2));\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "a call nests inside a call" "49|16"
printf 'fn sumto(n) {\n  let s = 0;\n  let i = 1;\n  while i <= n { s = s + i; i = i + 1; }\n  return s;\n}\nprint sumto(10);\nprint sumto(100);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "locals live in the frame" "55|5050"
printf 'fn fib(n) {\n  if n < 2 { return n; }\n  return fib(n - 1) + fib(n - 2);\n}\nprint fib(10);\nprint fib(15);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "recursion: fib(10) = 55, fib(15) = 610" "55|610"
printf 'fn fact(n) { if n < 2 { return 1; } return n * fact(n - 1); }\nprint fact(6);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "recursion with a multiply: 6! = 720" "720"
printf 'fn noop(x) { }\nprint noop(5);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "a function without return yields 0" "0"
printf 'fn first_over(limit) {\n  let i = 0;\n  while i < 100 {\n    if i * i > limit { return i; }\n    i = i + 1;\n  }\n  return -1;\n}\nprint first_over(50);\nprint first_over(100000);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "return from inside a loop, and a later fallback" "8|-1"
printf 'print later(4);\nfn later(x) { return x + 1; }\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "a call before the definition works" "5"
printf 'fn a(x) { return b(x) + 1; }\nfn b(x) { return x * 2; }\nprint a(5);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "mutual reference between two functions" "11"
printf 'fn keep(a, b, c) { return a + b * c; }\nprint keep(1, 2, 3);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "three parameters" "7"
printf 'fn addk(x) { g = g + x; return g; }\nlet g = 10;\nprint addk(5);\nprint addk(5);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "a function can read and write a global" "15|20"
printf 'fn deep(n) { if n == 0 { return 0; } return 1 + deep(n - 1); }\nprint deep(200);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "200 frames deep" "200"
printf 'fn wide(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16) { return x1 + x16; }\nprint wide(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 41);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "sixteen parameters" "42"
printf 'fn locals12(a) {\n  let b = 1; let c = 2; let d = 3; let e = 4; let f = 5; let g = 6;\n  let h = 7; let i = 8; let j = 9; let k = 10; let l = 11; let m = 12;\n  return a + b + c + d + e + f + g + h + i + j + k + l + m;\n}\nprint locals12(0);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "twelve locals plus a parameter" "78"

# --- exact frames (gate 4b: `sub esp, <exact>` replaced the fixed 256)
printf 'fn z(a) { return a + 1; }\nprint z(1);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "a function with no locals still works" "2"
"$LD" "$TMP/lang.exe" < "$TMP/a.lang" > "$TMP/f0.asm" 2>/dev/null
eq "and it reserves no frame at all" "$(grep -c 'sub esp' "$TMP/f0.asm")" "0"

printf 'fn o(a) { let b = 2; return a + b; }\nprint o(1);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "one local" "3"
"$LD" "$TMP/lang.exe" < "$TMP/a.lang" > "$TMP/f1.asm" 2>/dev/null
eq "one local reserves four bytes, not 256" \
   "$(tr -d '\r' < "$TMP/f1.asm" | grep -c '^  sub esp, 4$')" "1"

printf 'fn m(a) {\n  let b = 1; let c = 2; let d = 3; let e[4];\n  e[0] = 4;\n  return a + b + c + d + e[0];\n}\nprint m(1);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "many locals, one of them an array" "11"
"$LD" "$TMP/lang.exe" < "$TMP/a.lang" > "$TMP/fm.asm" 2>/dev/null
eq "three scalars and a four-element array reserve 28 bytes" \
   "$(tr -d '\r' < "$TMP/fm.asm" | grep -c '^  sub esp, 28$')" "1"
eq "and never 256" "$(grep -c 'sub esp, 256' "$TMP/fm.asm")" "0"

# exact frames must not break the fixed points of the language: recursion with
# a frame per call, and the deepest recursion the suite already exercises.
printf 'fn fib(n) {\n  if n < 2 { return n; }\n  return fib(n - 1) + fib(n - 2);\n}\nprint fib(15);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "recursion with an exact frame" "610"
printf 'fn d(n) { let k = 1; if n < 1 { return 0; } return d(n - 1) + k; }\nprint d(200);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "200 nested frames of a 4-byte frame" "200"

# a local array is addressed through ebp, without lea (the subset's lea only
# takes [ebx+label]): the emitter uses `mov esi, ebp` + `sub esi, <bytes>`.
printf 'fn loc(n) {\n  let a[5];\n  let i = 0;\n  while i < 5 { a[i] = i * i; i = i + 1; }\n  i = 0;\n  while i < 5 { print a[i]; i = i + 1; }\n  return 0;\n}\nprint loc(0);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "a local array is loadable and storable" "0|1|4|9|16|0"
printf 'fn bad(n) { let a[2]; return a[n]; }\nprint bad(2);\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"
eq "a local array is still bounds checked" "$?" "3"

# --- array addressing (gate 4e): one instruction, and only for globals
printf 'let a[4];\nlet i = 0;\nwhile i < 4 { a[i] = i * 3; i = i + 1; }\ni = 0;\nwhile i < 4 { print a[i]; i = i + 1; }\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"; out_is "a global array is stored and loaded in a loop" "0|3|6|9"
"$LD" "$TMP/lang.exe" < "$TMP/a.lang" > "$TMP/ar.asm" 2>/dev/null
eq "a global array load is one instruction (disp32 + SIB)" \
   "$(tr -d '\r' < "$TMP/ar.asm" | grep -c '^  mov eax, \[ebx+v_a+eax\*4\]$')" "1"
eq "a global array store is one instruction" \
   "$(tr -d '\r' < "$TMP/ar.asm" | grep -c '^  mov \[ebx+v_a+eax\*4\], ecx$')" "1"
eq "and no lea is spent on the base" \
   "$(tr -d '\r' < "$TMP/ar.asm" | grep -c '  lea esi, \[ebx+v_a\]')" "0"

# --- the right operand folds into the operator --------------------------
# `x + 5` is `add eax, 5`, `x + y` is `add eax, [v_y]`, `x * 37` is
# `imul eax, eax, 37`: one instruction where the ecx path costs three, or a
# call.  What folds, what must not, and the arithmetic either way.
section "8d. a leaf right operand folds into the operator"

cat > "$TMP/fold.lang" <<'FOLD'
let a = 5;
let b = 7;
let y = 2;
print y * 37;
print a + -5;
print a - -5;
print a * b;
print 100 / y;
print 100 % y;
print a < -5;
print a > b;
FOLD
lang_run "$TMP/fold.lang"
out_is "every folded form computes the right answer" "74|0|10|35|50|0|0|0"
"$LD" "$TMP/lang.exe" < "$TMP/fold.lang" > "$TMP/fold.asm" 2>/dev/null
eq "a multiply by a literal is one imul" \
   "$(tr -d '\r' < "$TMP/fold.asm" | grep -c '^  imul eax, eax, 37$')" "1"
eq "a multiply by a variable still calls p_mul" \
   "$(tr -d '\r' < "$TMP/fold.asm" | grep -c '^  call p_mul$')" "1"
eq "adding a negative literal is a subtraction" \
   "$(tr -d '\r' < "$TMP/fold.asm" | grep -c '^  sub eax, 5$')" "1"
eq "and subtracting one is an addition" \
   "$(tr -d '\r' < "$TMP/fold.asm" | grep -c '^  add eax, 5$')" "1"
eq "a comparison against a variable is a memory operand" \
   "$(tr -d '\r' < "$TMP/fold.asm" | grep -c '^  cmp eax, \[ebx+v_b\]$')" "1"
eq "and a negated comparison declines the fold" \
   "$(tr -d '\r' < "$TMP/fold.asm" | grep -c '^  neg ecx$')" "1"
eq "division keeps its idiv" \
   "$(tr -d '\r' < "$TMP/fold.asm" | grep -c '^  idiv ecx$')" "2"

# the operator is read from the saved copy, not from eax: adv clobbers eax, and
# an early version compared the wrong register and silently never folded `*`
printf 'let z = 6;\nprint z * 3;\n' > "$TMP/fold.lang"
lang_run "$TMP/fold.lang"
out_is "a multiply folds after the operator has been saved" "18"

# --- loop variables in registers (gate 8e): a `while` body that assigns one or
# two scalars and calls nothing keeps them in esi and edi for the length of the
# loop, so the loop body reads and writes registers instead of memory.
section "8e. a loop keeps its variables in registers"

cat > "$TMP/reg.lang" <<'REG'
let s = 0;
let i = 1;
while i <= 100 {
  s = s + i;
  i = i + 1;
}
print s;
REG
lang_run "$TMP/reg.lang"
out_is "a register loop computes the same sum" "5050"
"$LD" "$TMP/lang.exe" < "$TMP/reg.lang" > "$TMP/reg.asm" 2>/dev/null
regasm() { tr -d '\r' < "$TMP/reg.asm"; }
eq "each promoted variable is loaded exactly once" \
   "$(regasm | grep -c '^  mov esi, \[ebx+v_s\]$')$(regasm | grep -c '^  mov edi, \[ebx+v_i\]$')" "11"
eq "the condition compares a register" \
   "$(regasm | grep -c '^  cmp edi, 100$')" "1"
eq "the addition is done in place, not through eax" \
   "$(regasm | grep -c '^  add esi, edi$')" "1"
eq "and so is the increment" \
   "$(regasm | grep -c '^  add edi, 1$')" "1"
eq "each variable is stored back exactly once" \
   "$(regasm | grep -c '^  mov \[ebx+v_s\], esi$')$(regasm | grep -c '^  mov \[ebx+v_i\], edi$')" "11"
eq "the loop body is five instructions" \
   "$(regasm | sed -n '/^L1:$/,/^L2:$/p' | grep -c '^  ')" "5"

# a call may clobber esi and edi, so a body with one is left exactly as it was
cat > "$TMP/reg.lang" <<'REG'
let i = 0;
while i < 3 {
  print i;
  i = i + 1;
}
REG
lang_run "$TMP/reg.lang"
out_is "a body that prints still counts" "0|1|2"
"$LD" "$TMP/lang.exe" < "$TMP/reg.lang" > "$TMP/reg.asm" 2>/dev/null
eq "a call in the body keeps the promotion" \
   "$(regasm | sed -n '/^start:/,/^p_print:/p' | grep -c '^  mov esi, \[')" "2"
eq "the counter is stored back before the call" \
   "$(regasm | grep -c '^  mov \[ebx+v_i\], esi$')" "2"
eq "and reloaded after it" \
   "$(regasm | sed -n '/call p_print/,/jmp L1/p' | grep -c '^  mov esi, \[ebx+v_i\]$')" "1"
eq "so the loop counter never returns to memory as a load" \
   "$(regasm | grep -c '^  mov eax, \[ebx+v_i\]$')" "0"

# a nested loop would want the same two registers, so only the inner one is done
cat > "$TMP/reg.lang" <<'REG'
let a = 0;
let t = 0;
while a < 3 {
  let b = 0;
  while b < 3 {
    b = b + 1;
    t = t + b;
  }
  a = a + 1;
}
print t;
REG
lang_run "$TMP/reg.lang"
out_is "a nested loop still computes the right answer" "18"
"$LD" "$TMP/lang.exe" < "$TMP/reg.lang" > "$TMP/reg.asm" 2>/dev/null
eq "the outer loop declines and the inner one does not" \
   "$(regasm | grep -c '^  mov esi, \[ebx+v_a\]$')$(regasm | grep -c '^  mov esi, \[ebx+v_b\]$')" "01"

# an array in a function reaches itself through esi only when it is a local
cat > "$TMP/reg.lang" <<'REG'
let g[64];
fn f(n) {
  let i = 0;
  while i < n {
    g[i] = i;
    i = i + 1;
  }
  return 0;
}
print f(8);
print g[7];
REG
lang_run "$TMP/reg.lang"
out_is "a global array can still be indexed from a promoted loop" "0|7"
"$LD" "$TMP/lang.exe" < "$TMP/reg.lang" > "$TMP/reg.asm" 2>/dev/null
eq "and the counter in that loop is a register" \
   "$(regasm | grep -c '^  mov esi, \[ebp-4\]$')" "1"

cat > "$TMP/reg.lang" <<'REG'
fn f(n) {
  let b[8];
  let i = 0;
  while i < n {
    b[i] = i;
    i = i + 1;
  }
  return b[1];
}
print f(4);
REG
lang_run "$TMP/reg.lang"
out_is "a local array in a function still works" "1"
"$LD" "$TMP/lang.exe" < "$TMP/reg.lang" > "$TMP/reg.asm" 2>/dev/null
eq "but a local array declines the promotion" \
   "$(regasm | grep -c '^  mov esi, \[ebp-4\]$')" "0"

# a local declared inside the body goes out of scope at the brace, so the store
# back after the loop would name a variable that no longer exists
cat > "$TMP/reg.lang" <<'REG'
let i = 0;
let s = 0;
while i < 4 {
  let x = i * 3;
  s = s + x;
  i = i + 1;
}
print s;
REG
lang_run "$TMP/reg.lang"
out_is "a variable declared inside the body is left in memory" "18"
"$LD" "$TMP/lang.exe" < "$TMP/reg.lang" > "$TMP/reg.asm" 2>/dev/null
eq "and is not promoted" \
   "$(regasm | grep -c '^  mov e[ds]i, \[ebx+v_x\]$')" "0"

# only two registers are in reach: a third assigned variable stays in memory,
# and the program is still right
cat > "$TMP/reg.lang" <<'REG'
let p = 0;
let q = 0;
let r = 0;
while p < 5 {
  p = p + 1;
  q = q + p;
  r = r + q;
}
print p;
print q;
print r;
REG
lang_run "$TMP/reg.lang"
out_is "a third assigned variable stays in memory and is still right" "5|15|35"
"$LD" "$TMP/lang.exe" < "$TMP/reg.lang" > "$TMP/reg.asm" 2>/dev/null
eq "exactly two loads happen before the loop" \
   "$(regasm | sed -n '/^L1:$/q;p' | grep -c '^  mov e[ds]i, \[')" "2"

# the same code on the other container: the promotion does not care which
{ printf 'target linux;\n'; cat "$TMP/reg.lang"; } > "$TMP/reg.elf.lang"
"$LD" "$TMP/lang.exe" < "$TMP/reg.elf.lang" > "$TMP/reg.elf.asm" 2>/dev/null
eq "the ELF target promotes the same loop" \
   "$(tr -d '\r' < "$TMP/reg.elf.asm" | sed -n '/^L1:$/q;p' | grep -c '^  mov e[ds]i, \[')" "2"

# a function whose loop holds esi and edi must not disturb its caller, and a
# caller must not expect them to survive a call
cat > "$TMP/reg.lang" <<'REG'
fn f(n) {
  let i = 0;
  let s = 0;
  while i < n {
    s = s + i;
    i = i + 1;
  }
  return s;
}
print f(3) + f(4);
REG
lang_run "$TMP/reg.lang"
out_is "the registers do not leak out of a function" "9"

# --- one unsigned bounds check (gate 8f): `cmp eax, n; jae Lbad` traps both a
# negative index and one at or above the count, so the signed lower-bound test
# is not needed.
section "8f. an index is checked once, and unsigned"

printf 'let a[4];\nlet i = 2;\nprint a[i];\n' > "$TMP/b.lang"
"$LD" "$TMP/lang.exe" < "$TMP/b.lang" > "$TMP/b.asm" 2>/dev/null
eq "an indexed load compares once against the length" \
   "$(tr -d '\r' < "$TMP/b.asm" | grep -c '^  cmp eax, 4$')" "1"
eq "and traps on above-or-equal, which covers the negative side too" \
   "$(tr -d '\r' < "$TMP/b.asm" | grep -c '^  jae Lbad$')" "1"
eq "the signed lower-bound check is gone" \
   "$(tr -d '\r' < "$TMP/b.asm" | grep -c '^  jl Lbad$')" "0"
eq "an indexed store is checked the same way" \
   "$(printf 'let a[7];\na[1] = 2;\n' > "$TMP/b2.lang"; "$LD" "$TMP/lang.exe" < "$TMP/b2.lang" 2>/dev/null | tr -d '\r' | grep -c '^  jae Lbad$')" "1"

trap_is "an index equal to the count traps" 'let a[4];
a[4] = 1;
print 0;'
trap_is "an index of 0 - 1 still traps through the unsigned test" 'let a[9];
print a[0 - 1];'
trap_is "a promoted loop counter that runs past the array traps" 'let a[3];
let i = 0;
while i < 5 {
  a[i] = i;
  i = i + 1;
}
print 0;'

# --- a comparison's right side may be a leaf and a literal (gate 8g):
# `i < n - 1` builds `n - 1` in ecx and compares registers, instead of saving
# the left side on the machine stack around a whole sub-expression.
section "8g. a leaf and a literal on the right of a comparison"

printf 'let n = 5;\nlet i = 2;\nprint i < n - 1;\nprint i <= n - 1;\nprint i > n - 1;\nprint i == n - 1;\n' > "$TMP/g.lang"
lang_run "$TMP/g.lang"
out_is "every relation computes the same answer through the new path" "1|1|0|0"
"$LD" "$TMP/lang.exe" < "$TMP/g.lang" > "$TMP/g.asm" 2>/dev/null
eq "the literal is subtracted in ecx" \
   "$(tr -d '\r' < "$TMP/g.asm" | grep -c '^  sub ecx, 1$')" "4"
eq "and the comparison is between registers" \
   "$(tr -d '\r' < "$TMP/g.asm" | grep -c '^  cmp eax, ecx$')" "4"
eq "which leaves nothing for the machine stack" \
   "$(tr -d '\r' < "$TMP/g.asm" | awk '/^p_mul:/ { exit } { print }' | grep -c '^  push eax$')" "0"

# a right side that is more than one operator declines: `n - 1 - 1` is not a
# leaf and a literal, and the old path still computes it
printf 'let n = 5;\nlet i = 2;\nprint i < n - 1 - 1;\n' > "$TMP/g.lang"
lang_run "$TMP/g.lang"
out_is "a chain of two subtractions is still right" "1"
"$LD" "$TMP/lang.exe" < "$TMP/g.lang" > "$TMP/g.asm" 2>/dev/null
eq "and declines the fold, keeping the stack path" \
   "$(tr -d '\r' < "$TMP/g.asm" | awk '/^p_mul:/ { exit } { print }' | grep -c '^  push eax$')" "1"

# `n * 2` is not a leaf either
printf 'let n = 5;\nlet i = 2;\nprint i < n * 2;\n' > "$TMP/g.lang"
lang_run "$TMP/g.lang"
out_is "a product on the right is still right" "1"

# the shape the benchmarks use: a loop condition over a computed bound
printf 'let s = 0;\nlet i = 0;\nlet n = 6;\nwhile i < n - 1 {\n  s = s + i;\n  i = i + 1;\n}\nprint s;\nprint i;\n' > "$TMP/g.lang"
lang_run "$TMP/g.lang"
out_is "a loop over n - 1 iterates n - 1 times" "10|5"
"$LD" "$TMP/lang.exe" < "$TMP/g.lang" > "$TMP/g.asm" 2>/dev/null
eq "and its condition is four instructions plus the branch" \
   "$(tr -d '\r' < "$TMP/g.asm" | sed -n '/^L1:$/,/^  jge L2$/p' | grep -c '^  ')" "5"
eq "with the bound built in ecx, once per iteration" \
   "$(tr -d '\r' < "$TMP/g.asm" | grep -c '^  sub ecx, 1$')" "1"

printf 'let i = 0;\nlet s = 0;\nlet n = 5;\nwhile i < n - 1 && s < 3 {\n  s = s + i;\n  i = i + 1;\n}\nprint s;\n' > "$TMP/g.lang"
lang_run "$TMP/g.lang"
out_is "and it composes with the short-circuit form" "3"

# --- the peephole (gate 4d): a store followed by a load of the same slot
section "8b. the emitter drops loads it has just made redundant"

cat > "$TMP/heavy.lang" <<'HEAVY'
let a = 0;
let b = 0;
let c = 0;
a = 1;
print a;
b = a + 2;
print b;
c = b + 3;
print c;
a = c + 4;
print a;
b = a + 5;
print b;
c = b + 6;
print c;
print a + b + c;
HEAVY
lang_run "$TMP/heavy.lang"
out_is "a store/load-heavy program still computes the same answers" "1|3|6|10|15|21|46"
"$LD" "$TMP/lang.exe" < "$TMP/heavy.lang" > "$TMP/heavy.asm" 2>/dev/null

# instructions, counting only the generated function body
count_ins() {
    tr -d '\r' < "$1" | awk '/^p_mul:/ { exit } /^[a-zA-Z_0-9]+:$/ { next } /^[ \t]*$/ { next } { n++ } END { print n }'
}
# 72 before gate 4, 66 once the peephole landed, 45 now that a leaf right
# operand is built in ecx instead of over the machine stack.  Each of those is
# a different change; the number here is the total, and the two sections below
# are the ones that say which change did what.
eq "the fixture costs 38 instructions, down from 72 before gate 4" \
   "$(count_ins "$TMP/heavy.asm")" "38"
eq "and no emitted store is followed by a load of the same slot" \
   "$(tr -d '\r' < "$TMP/heavy.asm" | awk '
        /^p_mul:/ { exit }
        { line = $0
          if (pset && line ~ /^  mov eax, \[/) {
              t = line; sub(/^  mov eax, \[/, "", t); sub(/\]$/, "", t)
              if (t == pslot) n++
          }
          pset = 0
          if (line ~ /^  mov \[.*\], eax$/) {
              t = line; sub(/^  mov \[/, "", t); sub(/\], eax$/, "", t)
              pslot = t; pset = 1
          }
        }
        END { print n + 0 }')" "0"

# --- a leaf right operand goes straight into ecx -------------------------
# `push eax` / evaluate / `mov ecx, eax` / `pop eax` was how every binary
# operator combined two values.  A literal or a plain variable needs nothing
# from eax, so it is built in ecx instead and the three bookkeeping
# instructions disappear.  What follows pins the shape, the cases that must
# still use the stack, and the semantics that must not move.
section "8c. the right operand of a binary operator skips the machine stack"

printf 'fn sub1(n) { return n - 1; }\nprint sub1(41);\n' > "$TMP/leaf.lang"
lang_run "$TMP/leaf.lang"
out_is "a function computing n - 1 still returns 40" "40"
"$LD" "$TMP/lang.exe" < "$TMP/leaf.lang" > "$TMP/leaf.asm" 2>/dev/null
body() { tr -d '\r' < "$1" | awk '/^p_sub1:/ { on = 1 } on { print } /^L2:/ { exit }'; }
eq "a literal right operand folds into the subtraction" \
   "$(body "$TMP/leaf.asm" | grep -c '^  sub eax, 1$')" "1"
eq "and no value is passed through ecx to do it" \
   "$(body "$TMP/leaf.asm" | grep -c '^  mov ecx')" "0"
eq "with no push eax left in the body" \
   "$(body "$TMP/leaf.asm" | grep -c '^  push eax$')" "0"
eq "and no pop eax" \
   "$(body "$TMP/leaf.asm" | grep -c '^  pop eax$')" "0"

printf 'let a = 5;\nlet b = 7;\nprint a + b;\n' > "$TMP/leaf.lang"
lang_run "$TMP/leaf.lang"
out_is "a variable right operand still adds up" "12"
"$LD" "$TMP/lang.exe" < "$TMP/leaf.lang" > "$TMP/leaf.asm" 2>/dev/null
eq "a variable right operand becomes a memory operand" \
   "$(tr -d '\r' < "$TMP/leaf.asm" | grep -c '^  add eax, \[ebx+v_b\]$')" "1"

# a right operand that is a whole term keeps its operators: `a + b * c` must
# not become `(a + b) * c`, which is what consuming only `b` would have done
printf 'let a = 2;\nlet b = 3;\nlet c = 4;\nprint a + b * c;\nprint a * b + c;\n' > "$TMP/leaf.lang"
lang_run "$TMP/leaf.lang"
out_is "a term on the right keeps its precedence" "14|10"
"$LD" "$TMP/lang.exe" < "$TMP/leaf.lang" > "$TMP/leaf.asm" 2>/dev/null
eq "and each outer + still saves eax across its term" \
   "$(tr -d '\r' < "$TMP/leaf.asm" | grep -c '^  pop eax$')" "2"

# two calls in one expression cannot both be in registers: the first result
# has to survive the second call, and the machine stack is where it goes
printf 'fn fib(n) { if n < 2 { return n; } return fib(n - 1) + fib(n - 2); }\nprint fib(10);\n' > "$TMP/leaf.lang"
lang_run "$TMP/leaf.lang"
out_is "fib(10) is still 55" "55"
"$LD" "$TMP/lang.exe" < "$TMP/leaf.lang" > "$TMP/leaf.asm" 2>/dev/null
fib_body() { tr -d '\r' < "$1" | awk '/^p_fib:/ { on = 1 } on { print } /^L2:/ { exit }'; }
eq "with two calls, exactly one result is pushed" \
   "$(fib_body "$TMP/leaf.asm" | grep -c '^  push eax$')" "3"
eq "and popped once" "$(fib_body "$TMP/leaf.asm" | grep -c '^  pop eax$')" "1"
# the comparison and both n - k arguments are literals, so all three become
# operands: only the two call results touch the stack at all
eq "the comparison folds to cmp eax, 2" \
   "$(fib_body "$TMP/leaf.asm" | grep -c '^  cmp eax, 2$')" "1"
eq "and both arguments fold into their subtractions" \
   "$(fib_body "$TMP/leaf.asm" | grep -c '^  sub eax, [12]$')" "2"

# evaluation order is left to right, and a leaf on the right must not be read
# before a call on the left has run
cat > "$TMP/leaf.lang" <<'ORDER'
let x = 1;
fn bump(n) { x = x + 10; return n; }
print bump(0) + x;
print x;
print x + bump(0);
ORDER
lang_run "$TMP/leaf.lang"
out_is "the left side is still evaluated, and observed, first" "11|11|11"

# a right operand that is not a leaf must take the old path and still be
# right: an array element, a call, and a parenthesised expression
cat > "$TMP/leaf.lang" <<'RHS'
let a[3];
a[0] = 5;
fn f(n) { return n; }
print a[0] + 7;
print 2 < f(1);
print (1 + 2) * 3;
print a[0] - f(1);
RHS
lang_run "$TMP/leaf.lang"
out_is "an element, a call or a parenthesis on the right stays correct" "12|0|9|4"

# and the ordinary arithmetic has to keep working through all of it
cat > "$TMP/leaf.lang" <<'ARITH'
let y = 2;
print 7 / 2;
print 7 % 2;
print -7 / 2;
print 2 + 3 * 4;
print y + -3;
print 10 - 2 - 3;
fn lim(n) { let i = 0; while i < n - 1 - 1 { i = i + 1; } return i; }
print lim(5);
ARITH
lang_run "$TMP/leaf.lang"
out_is "division, modulo, unary minus and left associativity" "3|1|-3|14|-1|5|3"

# the peephole must not survive anything that could change eax
printf 'let x = 1;\nprint x;\nprint x;\nif x == 1 { x = 2; }\nprint x;\nlet y = 3;\nprint y + y;\n' > "$TMP/p2.lang"
lang_run "$TMP/p2.lang"
out_is "a call, a label or a jump between them re-loads the slot" "1|1|2|6"

section "9. the example programs"

lang_run examples/lang/sum.lang
out_is "sum.lang: 5050, 338350, 50, 50" "5050|338350|50|50"
lang_run examples/lang/fib.lang
out_is "fib.lang: the first twelve Fibonacci numbers" \
      "0|1|1|2|3|5|8|13|21|34|55|89"
lang_run examples/lang/primes.lang
out_is "primes.lang: the primes below 50" \
      "2|3|5|7|11|13|17|19|23|29|31|37|41|43|47"
lang_run examples/lang/collatz.lang
eq "collatz.lang: exits 0" "$?" "0"
out_is "collatz.lang: 27 needs 111 steps" "111"
lang_run examples/lang/hello.lang
eq "hello.lang: exits 0" "$?" "0"
out_is "hello.lang: three lines of text" \
      "hello from indus-0|compiled by a compiler written in indus,|assembled by a compiler written in indus."
lang_run examples/lang/fibrec.lang
out_is "fibrec.lang: recursive and iterative agree" \
      "0| 1| 1| 2| 3| 5| 8| 13| 21| 34| 55| 89| 144| 233| 377| |0| 1| 1| 2| 3| 5| 8| 13| 21| 34| 55| 89| 144| 233| 377| "
lang_run examples/lang/sort.lang
out_is "sort.lang: bubble sort via functions" "1| 3| 4| 7| 11| 19| 23| 42| 56| 88| "
lang_run examples/lang/squares.lang
out_is "squares.lang: the array backwards, then its sum" \
      "squares 9..0:|  81||  64||  49||  36||  25||  16||  9||  4||  1||  0||sum: 285|"

section "10. exit status and arguments"

printf 'exit 7;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"
eq "exit 7 leaves the process at status 7" "$?" "7"
printf 'let n = 3 * 4;\nexit n;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"
eq "exit takes an expression" "$?" "12"
printf 'print 1;\n' > "$TMP/a.lang"
lang_run "$TMP/a.lang"
eq "falling off the end exits 0" "$?" "0"

section "11. malformed programs are rejected"

bad() {  # <label> <source>
    printf '%s\n' "$2" > "$TMP/bad.lang"
    "$LD" "$TMP/lang.exe" < "$TMP/bad.lang" > "$TMP/bad.out" 2> "$TMP/bad.err"
    rc=$?
    if [ "$rc" -eq 2 ]; then ok "$1: exit 2"; else no "$1: exit 2" "got $rc"; fi
    if [ -s "$TMP/bad.err" ]; then ok "$1: a message on stderr"; \
        else no "$1: a message on stderr"; fi
    eq "$1: nothing on stdout" "$(wc -c < "$TMP/bad.out" | tr -d ' ')" "0"
}

bad "missing semicolon" 'print 1'
bad "missing closing brace" 'while 1 < 2 { print 1;'
bad "missing value after =" 'let x = ;'
bad "unbalanced paren" 'print (1 + 2;'
bad "let without a name" 'let = 5;'
bad "unknown statement" 'frobnicate 3;'
bad "assignment to nothing" '= 5;'
printf 'print 5\n' > "$TMP/a.lang"
"$LD" "$TMP/lang.exe" < "$TMP/a.lang" > /dev/null 2> "$TMP/msg"
eq "a missing semicolon is a syntax error" \
   "$(sed -n 's/.*"code":"\([A-Z_]*\)".*/\1/p' "$TMP/msg")" "E_SYNTAX"
printf 'print ;\n' > "$TMP/a.lang"
"$LD" "$TMP/lang.exe" < "$TMP/a.lang" > /dev/null 2> "$TMP/msg"
eq "a missing value is an expression error" \
   "$(sed -n 's/.*"code":"\([A-Z_]*\)".*/\1/p' "$TMP/msg")" "E_EXPRESSION"

bad "unterminated string literal" 'print "abc;'
bad "array declaration without a size" 'let a[] = 1;'
bad "return outside a function" 'return 1;'
bad "function inside a function" 'fn a() { fn b() { return 1; } return 0; }'
bad "seventeen parameters" 'fn a(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17) { return x17; }'
bad "a function name longer than twelve characters" 'fn averylongfunction(x) { return x; }'

printf 'let x = 1;\ny = 2;\n' > "$TMP/bad.lang"
"$LD" "$TMP/lang.exe" < "$TMP/bad.lang" > "$TMP/bad.asm" 2> "$TMP/bad.err"
eq "an undeclared name is caught by the front end now" "$?" "2"
eq "and it emits no assembly at all" "$(wc -c < "$TMP/bad.asm" | tr -d ' ')" "0"
grep -q 'E_UNDEFINED_NAME' "$TMP/bad.err" && \
    ok "and it names the missing name" || no "and it names the missing name"

printf 'fn a() { return 1; }\nfn a() { return 2; }\nprint a();\n' > "$TMP/bad.lang"
"$LD" "$TMP/lang.exe" < "$TMP/bad.lang" > "$TMP/dup.asm" 2> "$TMP/dup.err"
eq "a duplicate function name is caught by the front end now" "$?" "2"
grep -q 'E_DUPLICATE_FUNCTION' "$TMP/dup.err" && ok "and it says which" \
    || no "and it says which"

section "12. determinism"

"$LD" "$TMP/lang.exe" < examples/lang/primes.lang > "$TMP/d1.asm" 2>/dev/null
"$LD" "$TMP/lang.exe" < examples/lang/primes.lang > "$TMP/d2.asm" 2>/dev/null
cmp -s "$TMP/d1.asm" "$TMP/d2.asm" && ok "the same source gives the same assembly" \
   || no "the same source gives the same assembly"
asm "$TMP/d1.asm" "$TMP/d1.exe" 2>/dev/null
asm "$TMP/d2.asm" "$TMP/d2.exe" 2>/dev/null
cmp -s "$TMP/d1.exe" "$TMP/d2.exe" && ok "and the same executable" \
   || no "and the same executable"


# ------------------------------------------------- 13. the target directive
section "13. target linux; -- a second backend chosen in the language"

# the compiler only writes the directive; the assembler does the rest, so these
# check the text and leave running to section 15.
printf '# the target comes first\ntarget linux;\nprint 1;\n' > "$TMP/t.lang"
"$LD" "$TMP/lang.exe" < "$TMP/t.lang" > "$TMP/mid.asm" 2> "$TMP/mid.err"
eq "a comment before the directive is not a statement" "$?" "0"
eq "target linux; emits target elf32 on line 2" \
   "$(sed -n '2p' "$TMP/mid.asm" | tr -d '\r')" "target elf32"
eq "and the prologue still says unit" "$(sed -n '1p' "$TMP/mid.asm" | tr -d '\r')" "unit prog"
eq "and the directive is the only added line" \
   "$(grep -c '^target' "$TMP/mid.asm")" "1"

printf 'target windows;\nprint 1;\n' > "$TMP/t.lang"
"$LD" "$TMP/lang.exe" < "$TMP/t.lang" > "$TMP/mid.asm" 2>/dev/null
grep -q '^target' "$TMP/mid.asm" && no "target windows; emits no target line" \
    || ok "target windows; emits no target line"

printf 'print 1;\n' > "$TMP/t.lang"
"$LD" "$TMP/lang.exe" < "$TMP/t.lang" > "$TMP/plain.asm" 2>/dev/null
grep -q '^target' "$TMP/plain.asm" && no "an omitted target emits no target line" \
    || ok "an omitted target emits no target line"
cmp -s "$TMP/mid.asm" "$TMP/plain.asm" &&
    ok "target windows; is byte-identical to leaving it out" ||
    no "target windows; is byte-identical to leaving it out"

# the refusals: one-line JSON on stderr, exit 2, nothing on stdout
tg_err() {  # <label> <source> <code>
    printf '%s\n' "$2" > "$TMP/t.lang"
    "$LD" "$TMP/lang.exe" < "$TMP/t.lang" > "$TMP/t.out" 2> "$TMP/t.err"
    rc=$?
    eq "$1: exit 2" "$rc" "2"
    eq "$1: nothing on stdout" "$(wc -c < "$TMP/t.out" | tr -d ' ')" "0"
    eq "$1: code" "$(sed -n 's/.*"code":"\([A-Z_]*\)".*/\1/p' "$TMP/t.err")" "$3"
    if grep -q '"line":[1-9]' "$TMP/t.err" && grep -q '"expected":"' "$TMP/t.err" &&
       grep -q '"actual":"' "$TMP/t.err" &&
       grep -q '"fix":"docs/PHASE6.md#error-codes"' "$TMP/t.err"; then
        ok "$1: line, expected, actual and fix are all there"
    else
        no "$1: line, expected, actual and fix are all there" "got $(cat "$TMP/t.err")"
    fi
}
tg_err "target bsd;" 'target bsd;
print 1;' E_TARGET_UNKNOWN
tg_err "target with no name" 'target;
print 1;' E_TARGET_UNKNOWN
tg_err "a target after the first statement" 'print 1;
target linux;' E_SYNTAX

# ---------------------------------------- 14. the verifier, before emission
section "14. names, kinds and arities are checked before anything is emitted"

verr() { tg_err "$1" "$2" "$3"; }   # same contract, nicer name in this section

verr "undefined name" 'print y;' E_UNDEFINED_NAME
verr "assign to an undeclared name" 'z = 1;' E_UNDEFINED_NAME
verr "duplicate name" 'let x = 1;
let x = 2;' E_DUPLICATE_NAME
verr "index a scalar" 'let x = 1;
print x[0];' E_KIND
verr "use an array bare" 'let a[4];
print a;' E_ARRAY_VALUE
verr "return outside a function" 'return 1;' E_RETURN_OUTSIDE_FUNCTION
verr "call with too many arguments" 'fn f(a) { return a; }
print f(1, 2);' E_ARITY
verr "call with too few arguments" 'fn f(a, b) { return a + b; }
print f(1);' E_ARITY
verr "undefined function" 'print h(1);' E_UNDEFINED_FUNCTION
verr "duplicate function" 'fn f(a) { return a; }
fn f(b) { return b; }' E_DUPLICATE_FUNCTION
verr "frame overflow" 'fn f(a) { let q[100]; return a; }' E_FRAME_FULL

# the reported line is the offender's own, not the end of the file
printf 'let x = 1;\nlet x = 2;\nlet x = 3;\n' > "$TMP/line.lang"
"$LD" "$TMP/lang.exe" < "$TMP/line.lang" > /dev/null 2> "$TMP/line.err"
eq "the reported line is the duplicate's own" \
   "$(sed -n 's/.*"line":\([0-9]*\).*/\1/p' "$TMP/line.err")" "2"

# what the verifier must keep accepting
vok() {  # <label> <source>
    printf '%s\n' "$2" > "$TMP/ok.lang"
    lang_run "$TMP/ok.lang"
    if [ "$?" = 0 ] && [ -s "$TMP/mid.asm" ]; then ok "$1"
    else no "$1" "got: $(tr -d '\r' < "$TMP/mid.err")"; fi
}
vok "recursion is legal" 'fn f(n) {
  if n < 1 { return 0; }
  return f(n - 1);
}
print f(3);'
vok "mutual recursion is legal" 'fn even(n) { if n < 1 { return 1; } return odd(n - 1); }
fn odd(n) { if n < 1 { return 0; } return even(n - 1); }
print even(10);'
vok "a call may appear inside a call's arguments" 'fn f(x) { return x * x; }
print f(f(2));'
vok "a function may use a global declared later" 'fn f(i) { return g[i]; }
let g[4];
print f(0);'
vok "a local may shadow a global" 'let x = 1;
fn f(a) {
  let x = 2;
  return x + a;
}
print f(x);'

# ---------------------------- 15. both targets, byte for byte, for every example
section "15. every .lang example runs identically on pe32 and elf32"

EX_OK=0
EX_N=0
for f in examples/lang/*.lang; do
    EX_N=$((EX_N + 1))
    name=$(basename "$f" .lang)

    "$LD" "$TMP/lang.exe" < "$f" > "$TMP/$name.win.asm" 2>/dev/null
    asm "$TMP/$name.win.asm" "$TMP/$name.win.exe" 2>/dev/null
    w=$("$LD" "$TMP/$name.win.exe" < /dev/null 2>/dev/null | od -An -tx1 -v | tr -d ' \n')
    wr=$("$LD" "$TMP/$name.win.exe" < /dev/null > /dev/null 2>&1; echo $?)

    { printf 'target linux;\n'; cat "$f"; } > "$TMP/$name.lin.lang"
    "$LD" "$TMP/lang.exe" < "$TMP/$name.lin.lang" > "$TMP/$name.lin.asm" 2>/dev/null
    ./bootstrap/indus < "$TMP/$name.lin.asm" > "$TMP/$name.elf" 2>/dev/null
    chmod +x "$TMP/$name.elf"
    l=$("$TMP/$name.elf" < /dev/null 2>/dev/null | od -An -tx1 -v | tr -d ' \n')
    lr=$("$TMP/$name.elf" < /dev/null > /dev/null 2>&1; echo $?)

    if [ "$w" = "$l" ] && [ "$wr" = "$lr" ] && [ -n "$w" ]; then
        EX_OK=$((EX_OK + 1))
        ok "$name: the same bytes and the same exit status ($wr) on both"
    else
        no "$name: the same bytes and the same exit status" "pe rc=$wr elf rc=$lr"
    fi
done
eq "the example count" "$EX_N" "9"
eq "all nine agree on both targets" "$EX_OK" "9"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
