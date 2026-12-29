#!/bin/sh
# Indus Phase 1 acceptance suite: the stage-1 assembler.
#
# What is under test
#   compiler/indus     stage-1 assembler (i386 ELF, no libc), built from
#                      compiler/indus.s with binutils as/ld only
#   examples/*.indus   Indus assembly-subset programs
#
# What it proves
#   stage 1 reads Indus source on stdin, writes a real i386 PE32 executable on
#   stdout, that executable passes the same loader-conformance gate Phase 0
#   applies to seed.exe, and it runs (banner/exit code) through tests/pe_loader.
#
# Toolchain purity: no Python/Rust/C/Go/JS anywhere; stage 1 is assembly, and
# the only build tools are binutils and sh. The binutils rung disappears at the
# Phase 3 fixpoint -- see docs/BOOTSTRAP.md.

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

le32() { od -An -tx4 -j "$1" -N 4 "$SEED" | tr -d ' \n'; }
le16() { od -An -tx2 -j "$1" -N 2 "$SEED" | tr -d ' \n'; }
. "$(dirname "$0")/pe_rules.sh"

CC=./compiler/indus

# ------------------------------------------------------------------ 1. build
section "1. stage 1 builds reproducibly"

eq "compiler/indus exists and is executable" "$([ -x $CC ] && echo yes || echo no)" "yes"
eq "stage 1 is ELF32 i386" "$(readelf -h $CC | sed -n 's/.*Machine:[[:space:]]*//p')" "Intel 80386"
eq "stage 1 links no shared library" "$(readelf -d $CC 2>/dev/null | grep -c NEEDED)" "0"

if command -v as >/dev/null 2>&1 && command -v ld >/dev/null 2>&1; then
    as --32 -o "$TMP/indus.o" compiler/indus.s 2>/dev/null &&
        ld -m elf_i386 -static -nostdlib -o "$TMP/indus" "$TMP/indus.o" 2>/dev/null
    if cmp -s "$TMP/indus" "$CC"; then
        ok "stage 1 rebuilds bit-identically from compiler/indus.s"
    else
        no "stage 1 rebuilds from source" "binary differs"
    fi
else
    printf '  SKIP  rebuild (as/ld unavailable)\n'
fi

sh tools/gen-pe-template.sh "$TMP/tpl.inc" > /dev/null 2>&1
if cmp -s "$TMP/tpl.inc" compiler/pe_template.inc; then
    ok "pe_template.inc regenerates identically from seed.exe"
else
    no "pe_template.inc regeneration" "template drifted from seed.exe"
fi
eq "template carries both halves (1024 bytes)" \
   "$(grep -c '^    \.byte' compiler/pe_template.inc)" "1024"

# --------------------------------------------------------------- 2. hello
section "2. stage 1 compiles examples/hello.indus"

"$CC" < examples/hello.indus > "$TMP/hello.exe" 2> "$TMP/hello.err"
eq "compiler exit code 0" "$?" "0"
eq "no diagnostics on stderr" "$(wc -c < "$TMP/hello.err" | tr -d ' ')" "0"
eq "output is 1536 bytes" "$(stat -c %s "$TMP/hello.exe")" "1536"

SEED="$TMP/hello.exe"

if objdump -p "$TMP/hello.exe" > /dev/null 2>&1; then
    ok "objdump parses the output as PE32"
else
    no "objdump parses the output as PE32"
fi
eq "machine is i386 (0x014C)" "$(le16 68)" "014c"
eq "PE32 magic (not PE32+)"   "$(le16 88)" "010b"
eq "ImageBase 0x00400000"     "$(le32 116)" "00400000"
eq "subsystem 3 (console)"    "$(le16 156)" "0003"

# entry must be 0x1000 + 12: the fixed prologue precedes the first statement
eq "entry point = 0x100C (after the 12-byte prologue)" "$(le32 104)" "0000100c"
EQ_TEXT_VSIZE=$(le32 320)
if [ "$((0x$EQ_TEXT_VSIZE))" -gt 12 ]; then
    ok ".text VirtualSize covers the prologue and the code"
else
    no ".text VirtualSize" "got 0x$EQ_TEXT_VSIZE"
fi

IMPS=$(objdump -p "$TMP/hello.exe" 2>/dev/null | grep -E "^[[:space:]]+[0-9a-f]{4}[[:space:]]+[0-9]+[[:space:]]{2}[A-Za-z]" | awk '{print $NF}')
eq "three imports, as in Phase 0" "$(printf '%s\n' "$IMPS" | grep -c .)" "3"
for sym in GetStdHandle WriteFile ExitProcess; do
    if printf '%s\n' "$IMPS" | grep -qx "$sym"; then
        ok "import $sym"
    else
        no "import $sym"
    fi
done

section "3. emitted binary passes the Phase 0 loader gate"

SEED="$TMP/hello.exe"
run_all_rules

section "4. emitted binary executes"

tests/pe_loader "$TMP/hello.exe" > "$TMP/out.txt" 2> "$TMP/e.txt"
eq "hello.exe exit code 0" "$?" "0"
eq "stdout is exactly the CRLF-terminated greeting" \
   "$(cat "$TMP/out.txt")" "$(printf 'hello from indus on pe32\r\n')"
eq "stderr empty" "$(wc -c < "$TMP/e.txt" | tr -d ' ')" "0"

# ------------------------------------------------------------- 5. arithmetic
section "5. control flow and arithmetic (examples/sum.indus)"

"$CC" < examples/sum.indus > "$TMP/sum.exe" 2>/dev/null
eq "sum.indus compiles" "$?" "0"
tests/pe_loader "$TMP/sum.exe" > /dev/null 2>&1
eq "sum 1..10 exits with 55" "$?" "55"
SEED="$TMP/sum.exe"
run_all_rules

# ------------------------------------------------------------ 6. determinism
section "6. determinism"

"$CC" < examples/hello.indus > "$TMP/hello2.exe" 2>/dev/null
if cmp -s "$TMP/hello.exe" "$TMP/hello2.exe"; then
    ok "same source -> byte-identical executable"
else
    no "same source -> byte-identical executable"
fi
eq "emitted TimeDateStamp is 0 (reproducible)" "$(le32 72)" "00000000"

# ---------------------------------------------------------- 7. error reports
section "7. structured errors (JSON on stderr, exit 2)"

expect_error() {  # <label> <source-file> <code> <line>
    "$CC" < "$2" > "$TMP/e.out" 2> "$TMP/e.err"
    _rc=$?
    if [ "$_rc" -ne 2 ]; then
        no "$1: exit code 2" "got $_rc"
        return
    fi
    if grep -q "\"code\":\"$3\"" "$TMP/e.err" && grep -q "\"line\":$4" "$TMP/e.err"; then
        ok "$1: {\"code\":\"$3\",\"line\":$4,...}"
    else
        no "$1: JSON error" "got: $(cat "$TMP/e.err")"
    fi
    if grep -q '"expected":"' "$TMP/e.err" && grep -q '"actual":"' "$TMP/e.err" && grep -q '"fix":"' "$TMP/e.err"; then
        ok "$1: envelope carries expected/actual/fix"
    else
        no "$1: envelope carries expected/actual/fix" "got: $(cat "$TMP/e.err")"
    fi
    eq "$1: no partial executable written" "$(wc -c < "$TMP/e.out" | tr -d ' ')" "0"
}

cat > "$TMP/bad-instr.indus" <<'EOF'
unit bad
entry start
text
start:
  bogus eax, 1
end
end
EOF
expect_error "unknown instruction" "$TMP/bad-instr.indus" "E_UNKNOWN_INSTRUCTION" 5

cat > "$TMP/bad-label.indus" <<'EOF'
unit bad
entry start
text
start:
  jmp nowhere
end
end
EOF
expect_error "undefined label" "$TMP/bad-label.indus" "E_UNDEFINED_LABEL" 5

cat > "$TMP/no-entry.indus" <<'EOF'
unit bad
entry missing
text
start:
  ret
end
end
EOF
expect_error "missing entry label" "$TMP/no-entry.indus" "E_NO_ENTRY" 2

cat > "$TMP/bad-string.indus" <<'EOF'
unit bad
entry start
text
start:
  ret
data
m: bytes "abc
end
end
EOF
expect_error "unterminated string" "$TMP/bad-string.indus" "E_UNTERMINATED_STRING" 7

{
    printf 'unit big\nentry start\ntext\nstart:\n'
    i=0
    while [ "$i" -lt 600 ]; do printf '  nop\n'; i=$((i + 1)); done
    printf 'end\nend\n'
} > "$TMP/big.indus"
# overflow trips where capacity runs out: prologue 12 bytes, 512-byte section
expect_error "text section overflow" "$TMP/big.indus" "E_TEXT_FULL" $((5 + 512 - 12))

# ------------------------------------------------------------- 8. boundaries
section "8. purity and integrity"

HOSTSRC=$(find . -path ./.git -prune -o -type f \( -name '*.py' -o -name '*.rs' -o -name '*.c' -o -name '*.cpp' -o -name '*.go' -o -name '*.js' \) -print 2>/dev/null | wc -l)
eq "no Python/Rust/C/Go/JS sources in the tree" "$(printf '%s' "$HOSTSRC" | tr -d ' ')" "0"
if sha256sum -c SHA256SUMS > /dev/null 2>&1; then
    ok "seed artifacts still match SHA256SUMS"
else
    no "seed artifacts still match SHA256SUMS"
fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
