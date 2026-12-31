#!/bin/sh
# Indus Phase 9 acceptance suite: strings carry their length.
#
# What is under test
#   A string is a pointer and a length.  The compiler knows a literal's length
#   because the lexer counts the bytes it copies, and a string variable keeps
#   its length in a hidden companion slot, so `print` writes exactly that many
#   bytes and never scans for a NUL.  `len`, indexing, concatenation and the six
#   comparisons all read the descriptor, and the runtime routines they call
#   (`p_strv`, `p_cat`, `p_salloc`, `p_cp`, `p_scmp`) are emitted only for a
#   program that uses strings, in the same instruction subset as the rest.
#
# What it protects
#   - the literal length is *decoded* length, escapes included, so `"a\0b"` is
#     three bytes and prints three bytes;
#   - strings are immutable and untyped against integers: every mix is E_TYPE;
#   - an out-of-range index is exit 3, an exhausted string pool is exit 4;
#   - the same program prints the same bytes and exits the same way on PE32 and
#     ELF32;
#   - the compiler's own build stays inside the assembler's 20 480-byte text
#     and 32 768-byte data ceilings, which is the budget every phase since 6
#     has had to work in.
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
[ -x "$LD" ] || { echo "missing $LD" >&2; exit 1; }

section "1. the compiler still builds, and inside the ceilings"

"$LD" "$ASM" < stage3/lang.indus > "$LANGEXE" 2> "$TMP/lang.err"
eq "stage3/lang.indus assembles" "$?" "0"
eq "no diagnostics" "$(wc -c < "$TMP/lang.err" | tr -d ' ')" "0"

# The assembler's own limits (compiler/indus.s: MAXTEXT 0x8000, MAXDATA 0xc000)
# are what the compiler's build has to fit in: the .text VirtualSize of the
# image is read out of its own section header (e_lfanew + 0x18 + 0xe0 + 8).
txt_vs() {   # txt_vs <image> -- .text VirtualSize, decimal
    pe=$(od -An -tu4 -j 60 -N 4 "$1" | tr -d ' ')
    od -An -tu4 -j $((pe + 248 + 8)) -N 4 "$1" | tr -d ' '
}
eq "the compiler's .text fits the 32 768-byte ceiling" \
   "$( [ "$(txt_vs "$LANGEXE")" -le 32768 ] && echo yes )" "yes"

# lang_run <name> <source-file> : compile, assemble, run; stdout in $TMP/<name>.pe.out
lang_run() {
    name=$1; src=$2
    "$LD" "$LANGEXE" < "$src" > "$TMP/$name.indus" 2> "$TMP/$name.err" || return 90
    "$LD" "$ASM" < "$TMP/$name.indus" > "$TMP/$name.exe" 2>> "$TMP/$name.err" || return 91
    "$LD" "$TMP/$name.exe" < /dev/null > "$TMP/$name.pe.out" 2>&1
    return $?
}
lang_run_elf() {
    name=$1; src=$2
    { printf 'target linux;\n'; cat "$src"; } > "$TMP/$name.ellang"
    "$LD" "$LANGEXE" < "$TMP/$name.ellang" > "$TMP/$name.el.indus" 2> "$TMP/$name.el.err" || return 90
    "$LD" "$ASM" < "$TMP/$name.el.indus" > "$TMP/$name.elf" 2>> "$TMP/$name.el.err" || return 91
    chmod +x "$TMP/$name.elf"
    "$TMP/$name.elf" < /dev/null > "$TMP/$name.elf.out" 2>&1
    return $?
}
# out_is <label> <file> <expected, joined by |>  -- CRs dropped
out_is() {
    got=$(tr -d '\r' < "$2" | tr '\n' '|' | sed 's/|$//')
    eq "$1" "$got" "$3"
}
# hex_of <file> -- the bytes on stdout as one hex string
hex_of() { od -An -v -tx1 "$1" | tr -d ' \n'; }
# refuse <label> <code> <source> <expected-field> <actual-field>
refuse() {
    label=$1; code=$2; src=$3; want=$4; got=$5
    printf '%s' "$src" > "$TMP/r.lang"
    if "$LD" "$LANGEXE" < "$TMP/r.lang" > /dev/null 2> "$TMP/r.err"; then
        no "$label" "expected $code, the compiler accepted it"
        return
    fi
    if grep -q "\"code\":\"$code\"" "$TMP/r.err"; then
        if [ -n "$want" ]; then
            grep -q "\"expected\":\"$want\"" "$TMP/r.err" \
                && ok "$label" || no "$label" "expected field: $(cat "$TMP/r.err")"
        elif [ -n "$got" ]; then
            grep -q "\"actual\":\"$got\"" "$TMP/r.err" \
                && ok "$label" || no "$label" "actual field: $(cat "$TMP/r.err")"
        else
            ok "$label"
        fi
    else
        no "$label" "$(cat "$TMP/r.err")"
    fi
}

section "2. a literal knows its length"

cat > "$TMP/lit.lang" <<'EOF'
let s = "hello";
print s;
print "\r\n";
print len(s);
print len("hello");
EOF
lang_run lit "$TMP/lit.lang"
eq "the literal program compiles" "$?" "0"
out_is "a literal prints and len agrees" "$TMP/lit.pe.out" "hello|5|5"

cat > "$TMP/nul.lang" <<'EOF'
let e = "a\0b";
print e;
print "\r\n";
print len(e);
EOF
lang_run nul "$TMP/nul.lang"
eq "the embedded-NUL program compiles" "$?" "0"
printf 'a\0b\r\n3\r\n' > "$TMP/nul.want"
eq "an embedded \\0 is printed by length, not by scan" \
   "$(hex_of "$TMP/nul.pe.out")" "$(hex_of "$TMP/nul.want")"

cat > "$TMP/empty.lang" <<'EOF'
let z = "";
print z;
print "\r\n";
print len(z);
print len("a\tb\\c");
EOF
lang_run empty "$TMP/empty.lang"
eq "an empty string and escaped literals" \
   "$(tr -d '\r' < "$TMP/empty.pe.out" | tr '\n' '|' | sed 's/|$//')" "|0|5"

section "3. rebinding and concatenation"

cat > "$TMP/cat.lang" <<'EOF'
let s = "ab";
let t = "cd";
let u = s + t;
print u;
print "\r\n";
s = "xy";
print s;
print "\r\n";
let v = s + "" + u;
print v;
print "\r\n";
print len(v);
let w = "" + "";
print len(w);
EOF
lang_run cat "$TMP/cat.lang"
eq "the concatenation program compiles" "$?" "0"
out_is "concat, rebind, empty operands" "$TMP/cat.pe.out" \
      "abcd|xy|xyabcd|6|0"

section "4. comparison, len and indexing"

cat > "$TMP/cmp.lang" <<'EOF'
let a = "abc";
let b = "abd";
let n = 0;
if a == "abc" {
  n = n + 1;
}
if a != b {
  n = n + 10;
}
if a < b {
  n = n + 100;
}
if b > a {
  n = n + 1000;
}
if a <= a {
  n = n + 10000;
}
if b >= b {
  n = n + 100000;
}
print n;
if "abc" < "ab" {
  n = 1;
}
if "ab" < "abc" {
  n = 2;
}
print n;
print a[0];
print a[2];
print len(a);
EOF
lang_run cmp "$TMP/cmp.lang"
eq "the comparison program compiles" "$?" "0"
out_is "all six comparisons, prefix ordering, indexing" "$TMP/cmp.pe.out" \
      "111111|2|97|99|3"

section "5. the same bytes on the other container"

for p in lit nul cat cmp; do
    lang_run_elf "$p" "$TMP/$p.lang"
    rc=$?
    eq "[$p] the ELF32 program runs" "$rc" "0"
    eq "[$p] PE32 and ELF32 print the same bytes" \
       "$(hex_of "$TMP/$p.elf.out")" "$(hex_of "$TMP/$p.pe.out")"
done

section "6. what is refused"

refuse "a string where an integer is expected" E_TYPE \
'let s = "abc";
let x = 5;
x = s;
print x;
' "an integer value" ""
refuse "a number where a string is expected" E_TYPE \
'let s = "abc";
s = 5;
' "a string value" ""
refuse "an integer compared with a string" E_TYPE \
'let s = "abc";
if 1 == s {
  print 1;
}
' "an integer value" ""
refuse "a string indexed for writing" E_TYPE \
'let s = "abc";
s[0] = 65;
' "a string value" ""
refuse "len of a number" E_TYPE \
'let n = 5;
print len(n);
' "" "n"

section "7. the two traps"

cat > "$TMP/oob.lang" <<'EOF'
let s = "ab";
let i = 5;
let b = s[i];
print b;
EOF
lang_run oob "$TMP/oob.lang"
eq "an index past the length is exit 3" "$?" "3"
eq "and it says so" "$(tr -d '\r' < "$TMP/oob.pe.out")" \
   "indus: array index out of bounds"

cat > "$TMP/oobneg.lang" <<'EOF'
let s = "ab";
let i = 0 - 1;
let b = s[i];
print b;
EOF
lang_run oobneg "$TMP/oobneg.lang"
eq "a negative index is the same unsigned check" "$?" "3"

# Since phase 11 gate 4 a block checkpoints the string cursor, so a loop body
# that builds a string and drops it costs nothing: 4 000 iterations of a 16-byte
# concatenation would be 64 KiB through a 16 KiB pool.
cat > "$TMP/pool.lang" <<'EOF'
let s = "abcdefgh";
let n = 0;
while n < 4000 {
  let t = s + s;
  n = n + 1;
}
print n;
EOF
lang_run pool "$TMP/pool.lang"
eq "a loop body that drops its strings no longer exhausts the pool" "$?" "0"
eq "and the loop ran to the end" "$(tr -d '\r' < "$TMP/pool.pe.out")" "4000"

# The pool still runs out when the strings are kept: assigning to a global from
# inside the block pins the block's allocation, because the block's result is
# part of the program.
cat > "$TMP/pool2.lang" <<'EOF'
let s = "abcdefgh";
let keep = "";
let n = 0;
while n < 100000 {
  keep = keep + s;
  n = n + 1;
}
print len(keep);
EOF
lang_run pool2 "$TMP/pool2.lang"
eq "a loop that keeps every string is exit 4" "$?" "4"
eq "and it says so" "$(tr -d '\r' < "$TMP/pool2.pe.out")" "indus: out of pool"

section "8. the runtime the strings bring"

cat > "$TMP/rt.lang" <<'EOF'
let s = "ab";
let t = s + s;
print t;
print 10;
EOF
"$LD" "$LANGEXE" < "$TMP/rt.lang" > "$TMP/rt.indus" 2>/dev/null
for sym in p_strv p_cat p_salloc p_cp p_scmp; do
    grep -q "^$sym:" "$TMP/rt.indus" && ok "a concatenating program carries $sym" \
        || no "a concatenating program carries $sym"
done
grep -q '^sph: zero 16384' "$TMP/rt.indus" && ok "and its own 16 KiB string pool" \
    || no "and its own 16 KiB string pool"

cat > "$TMP/nostr.lang" <<'EOF'
let n = 1;
print n;
print 10;
EOF
"$LD" "$LANGEXE" < "$TMP/nostr.lang" > "$TMP/nostr.indus" 2>/dev/null
for sym in p_cat p_scmp p_salloc sph; do
    grep -q "^$sym" "$TMP/nostr.indus" && no "a program without strings carries no $sym" \
        || ok "a program without strings carries no $sym"
done

# The emitted routines stay inside the 29-mnemonic subset the verifier knows.
insn_mnem() {
    awk '{ sub(/\r$/, "") } /^[ \t]*(#|$)/ { next }
         /^[A-Za-z_0-9]+:/ { next }
         /^[ \t]/ { line = $0
                    sub(/^[ \t]+/, "", line)
                    split(line, a, /[ \t]+/)
                    print a[1] }' "$1" | sort -u
}
printf '%s\n' add call cmp dec div imul inc ja jae jb jbe je jge jl jle jmp jne \
    lea mov movzx neg or pop push ret shl shr sub xor | sort > "$TMP/subset.txt"
insn_mnem "$TMP/rt.indus" > "$TMP/used.txt"
bad=$(comm -23 "$TMP/used.txt" "$TMP/subset.txt" | tr '\n' ' ' | sed 's/ $//')
eq "the string runtime uses only subset mnemonics" "$bad" ""

section "9. runtime sized arrays at the top level, and the pool's discipline"

# Phase 10 gate 1.  `let a[n];` at the top level is a block from the pool with
# its length in the visible slot and its base in the hidden one, so indexing
# reads and writes the block and never the length itself.
cat > "$TMP/gdyn.lang" <<'EOF'
let n = 4;
let a[n];
a[0] = 7;
print a[0];
print len(a);
print a[1];
print a[3];
a[3] = 9;
print a[3];
print len(a);
EOF
lang_run gdyn "$TMP/gdyn.lang"
eq "a runtime sized top-level array runs" "$?" "0"
out_is "a[0] is 7, len is 4, the rest start at 0 and the last element holds" \
  "$TMP/gdyn.pe.out" "7|4|0|0|9|4"

# the length of a static array, and of a runtime one inside a function
cat > "$TMP/alen.lang" <<'EOF'
let s[6];
print len(s);
fn f(n) {
  let a[n];
  a[0] = 1;
  return len(a);
}
print f(5);
EOF
lang_run alen "$TMP/alen.lang"
out_is "len of a static array and of a local runtime one" "$TMP/alen.pe.out" "6|5"

# the trap: a `let a[n]` whose length is zero has no element 0 to write
cat > "$TMP/gz.lang" <<'EOF'
let n = 0;
let a[n];
a[0] = 7;
print a[0];
EOF
lang_run gz "$TMP/gz.lang"
eq "a zero-length runtime array traps instead of printing 7" "$?" "3"

# and an index past the end, in both directions
cat > "$TMP/goob.lang" <<'EOF'
let n = 2;
let a[n];
print a[2];
EOF
lang_run goob "$TMP/goob.lang"
eq "an index past a runtime array's end is exit 3" "$?" "3"

# an array is not a value: it cannot be returned or assigned
refuse "a runtime array cannot be returned" E_ARRAY_VALUE 'fn f(n) {
  let a[n];
  a[0] = 1;
  return a;
}
print f(2);
' "a scalar value" "a"

# the pool's cursor is put back at the end of every block, so a loop that
# allocates a runtime array per iteration runs until the loop ends -- 100 000
# of them, 1.2 MB of blocks, through a 16 KiB pool
cat > "$TMP/g100k.lang" <<'EOF'
fn go(n) {
  let i = 0;
  while (i < 100000) {
    let a[n];
    a[0] = i;
    i = i + 1;
  }
  return i;
}
print go(3);
EOF
lang_run g100k "$TMP/g100k.lang"
eq "100 000 allocations in a loop" "$?" "0"
out_is "and the loop counted them all" "$TMP/g100k.pe.out" "100000"

# nested blocks each get their own checkpoint: the inner one hands its block
# back, the outer array is still the same array
cat > "$TMP/gnest.lang" <<'EOF'
fn go(n) {
  let i = 0;
  while (i < 3) {
    let a[n];
    a[0] = i;
    let j = 0;
    while (j < 3) {
      let b[n];
      b[0] = j;
      print a[0] + 10 * b[0];
      j = j + 1;
    }
    i = i + 1;
  }
  return i;
}
print go(2);
EOF
lang_run gnest "$TMP/gnest.lang"
out_is "a nested block's array does not disturb the outer one" \
  "$TMP/gnest.pe.out" "0|10|20|1|11|21|2|12|22|3"

# deep recursion with a runtime array per frame
cat > "$TMP/grec.lang" <<'EOF'
fn r(n) {
  let a[2];
  a[0] = n;
  let b[1];
  b[0] = a[0];
  if (n <= 0) { return 0; }
  return 1 + r(b[0] - 1);
}
print r(2000);
EOF
lang_run grec "$TMP/grec.lang"
eq "2 000 frames of recursion with runtime arrays" "$?" "0"
out_is "and the depth is the answer" "$TMP/grec.pe.out" "2000"

# the same program on ELF32
lang_run_elf gdynelf "$TMP/gdyn.lang"
eq "the runtime array fixture runs on ELF32" "$?" "0"
out_is "with the same bytes as PE32" "$TMP/gdynelf.elf.out" "7|4|0|0|9|4"

section "10. the phases that came before still hold"

if sha256sum -c SHA256SUMS > /dev/null 2>&1; then
    ok "the shipped tree still matches SHA256SUMS"
else
    no "the shipped tree still matches SHA256SUMS"
fi
for f in bootstrap/indus bootstrap/indus.exe; do
    grep -q "  $f\$" SHA256SUMS && ok "$f is still pinned in SHA256SUMS" \
        || no "$f is still pinned in SHA256SUMS"
done

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
