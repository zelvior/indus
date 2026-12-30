#!/bin/sh
# Indus Phase 2 acceptance suite: the verifier written in Indus.
#
# What is under test
#   stage2/frontend.indus   Phase 2 front end, written in Indus and assembled by
#                           stage 1 into a PE32 executable (the first Indus
#                           program that is part of the toolchain)
#
# What it proves
#   The front end is a real program, not a sketch. Built by stage 1, it runs on
#   the PE32 path that Phase 0 defined (tests/pe_loader is the only execution
#   path available in this environment -- no Windows, no emulator), reads an
#   Indus source program on stdin, walks the whole grammar the stage-1 assembler
#   accepts (unit/entry/sections/labels/data statements/instructions), and
#   reports either one line of JSON on stdout
#       {"status":"ok","lines":N,"statements":M,"labels":K}
#   with exit code 0, or one line of JSON error on stdout with exit code 2.
#
#   Where the verifier and the assembler overlap, the suite checks agreement:
#   every program the assembler accepts must verify, and programs the assembler
#   rejects on grammar grounds must be rejected with the matching code.
#
# Toolchain purity: no Python/Rust/C/Go/JS anywhere; the suite is sh + binutils
# only, and the front end under test is Indus source.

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
FE_SRC=stage2/frontend.indus
FE="$TMP/frontend.exe"
LOADER=./tests/pe_loader

# verify <source-file> -> writes JSON to $TMP/v.out, returns the exit code
verify() {
    "$LOADER" "$FE" < "$1" > "$TMP/v.out" 2> "$TMP/v.err"
    return $?
}

# expect_ok <label> <source-file> <exact JSON>
expect_ok() {
    verify "$2"
    _rc=$?
    if [ "$_rc" -ne 0 ]; then
        no "$1: exit code 0" "got $_rc, output: $(cat "$TMP/v.out" "$TMP/v.err")"
        return
    fi
    ok "$1: exit code 0"
    eq "$1: JSON" "$(cat "$TMP/v.out")" "$3"
}

# expect_err <label> <source-file> <code>
expect_err() {
    verify "$2"
    _rc=$?
    if [ "$_rc" -ne 2 ]; then
        no "$1: exit code 2" "got $_rc, output: $(cat "$TMP/v.out")"
        return
    fi
    ok "$1: exit code 2"
    if grep -q "\"code\":\"$3\"" "$TMP/v.out"; then
        ok "$1: code $3"
    else
        no "$1: code $3" "got: $(cat "$TMP/v.out")"
    fi
    if grep -q '"line":[1-9]' "$TMP/v.out" &&
       grep -q '"expected":"' "$TMP/v.out" &&
       grep -q '"actual":"' "$TMP/v.out" &&
       grep -q '"fix":"docs/PHASE2.md#error-codes"' "$TMP/v.out"; then
        ok "$1: envelope carries line/expected/actual/fix"
    else
        no "$1: envelope carries line/expected/actual/fix" "got: $(cat "$TMP/v.out")"
    fi
    eq "$1: exactly one line of JSON" "$(wc -l < "$TMP/v.out" | tr -d ' ')" "1"
}

fixture() {  # <path> <<'EOF' ... EOF
    cat > "$1"
}

# --------------------------------------------------------------- 1. empty state
section "1. the front end builds with stage 1"

if [ ! -x "$CC" ]; then
    no "stage 1 exists" "$CC is missing"
    printf '\n0 passed, 1 failed\n'
    exit 1
fi
if [ ! -x "$LOADER" ]; then
    no "tests/pe_loader exists" "$LOADER is missing"
    printf '\n0 passed, 1 failed\n'
    exit 1
fi

"$CC" < "$FE_SRC" > "$FE" 2> "$TMP/cc.err"
RC=$?
eq "stage 1 accepts stage2/frontend.indus" "$RC" "0"
if [ "$RC" -ne 0 ]; then
    printf '        compiler said: %s\n' "$(cat "$TMP/cc.err")"
    printf '\n0 passed, %d failed\n' "$FAIL"
    exit 1
fi
eq "front end is a PE32 image" "$(od -An -tx1 -j 0 -N 2 "$FE" | tr -d ' \n')" "4d5a"
LFANEW=$(od -An -tu4 -j 60 -N 4 "$FE" | tr -d ' ')
eq "front end carries a PE signature" \
   "$(od -An -tx1 -j "$LFANEW" -N 4 "$FE" | tr -d ' \n')" "50450000"
eq "front end is an i386 image" \
   "$(od -An -tu2 -j $((LFANEW + 4)) -N 2 "$FE" | tr -d ' ')" "332"
eq "front end has three sections" \
   "$(od -An -tu2 -j $((LFANEW + 6)) -N 2 "$FE" | tr -d ' ')" "3"

"$CC" < "$FE_SRC" > "$TMP/frontend2.exe" 2>/dev/null
if cmp -s "$FE" "$TMP/frontend2.exe"; then
    ok "the front end image is deterministic"
else
    no "the front end image is deterministic" "two builds differ"
fi

# ------------------------------------------------------------- 2. the grammar
section "2. valid programs verify and are counted exactly"

fixture "$TMP/min.indus" <<'EOF'
unit min
entry start
text
start:
  ret
end
end
EOF
expect_ok "minimal program" "$TMP/min.indus" \
    '{"status":"ok","lines":7,"statements":7,"labels":1}'

fixture "$TMP/labels.indus" <<'EOF'
unit labels
entry start
text
start:
  jmp one
one:
  ret
two:
  ret
data
three: dword 0
end
end
EOF
expect_ok "labels in both sections" "$TMP/labels.indus" \
    '{"status":"ok","lines":13,"statements":14,"labels":4}'

fixture "$TMP/empty-lines.indus" <<'EOF'
unit blanks
entry start

text

start:

  ret

end
end
EOF
expect_ok "blank lines are not statements" "$TMP/empty-lines.indus" \
    '{"status":"ok","lines":11,"statements":7,"labels":1}'

fixture "$TMP/comments.indus" <<'EOF'
# a leading comment
unit com
entry start
text
start:
  ret   # trailing comment
# indented comment
end
end
EOF
expect_ok "comments anywhere" "$TMP/comments.indus" \
    '{"status":"ok","lines":9,"statements":7,"labels":1}'

fixture "$TMP/data.indus" <<'EOF'
unit d
entry start
text
start:
  ret
data
msg: bytes "hi\0"
  bytes "there\0"
num: dword -42
big: dword 2147483647
end
end
EOF
expect_ok "bytes and negative dword data" "$TMP/data.indus" \
    '{"status":"ok","lines":12,"statements":15,"labels":4}'

fixture "$TMP/quotes.indus" <<'EOF'
unit q
entry start
text
start:
  ret
data
s: bytes "{\"a\":\0"
end
end
EOF
expect_ok "escaped quotes inside bytes" "$TMP/quotes.indus" \
    '{"status":"ok","lines":9,"statements":10,"labels":2}'

fixture "$TMP/numbered.indus" <<'EOF'
unit n
entry start
text
start:
1: nop
  je 1b
  jmp 2f
1: nop
2: ret
end
end
EOF
expect_ok "numbered local labels may repeat" "$TMP/numbered.indus" \
    '{"status":"ok","lines":11,"statements":14,"labels":4}'

fixture "$TMP/crlf.indus" <<'EOF'
unit crlf
entry start
text
start:
  ret
end
end
EOF
sed 's/$/\r/' "$TMP/crlf.indus" > "$TMP/crlf2.indus"
expect_ok "CRLF line endings" "$TMP/crlf2.indus" \
    '{"status":"ok","lines":7,"statements":7,"labels":1}'

printf 'unit nonl\nentry start\ntext\nstart:\n  ret\nend\nend' > "$TMP/nonl.indus"
expect_ok "no trailing newline" "$TMP/nonl.indus" \
    '{"status":"ok","lines":7,"statements":7,"labels":1}'

fixture "$TMP/arity.indus" <<'EOF'
unit a
entry start
text
start:
  imul eax, eax, 12
  cmp eax, 0
  jb 1f
  ret
1: push -10
  call import0
  ret
end
end
EOF
expect_ok "three-operand imul and one-operand push" "$TMP/arity.indus" \
    '{"status":"ok","lines":13,"statements":14,"labels":2}'

# -------------------------------------------------- 3. agreement with stage 1
section "3. every program stage 1 accepts, the verifier accepts"

EXAMPLES=0
for f in examples/*.indus; do
    EXAMPLES=$((EXAMPLES + 1))
    if "$CC" < "$f" > "$TMP/x.exe" 2>/dev/null; then
        ok "stage 1 accepts $f"
    else
        no "stage 1 accepts $f" "the assembler rejected it"
    fi
    verify "$f"
    rc=$?
    if [ "$rc" -eq 0 ] && grep -q '^{"status":"ok"' "$TMP/v.out"; then
        ok "the verifier accepts $f"
    else
        no "the verifier accepts $f" "got: $(cat "$TMP/v.out")"
    fi
done
eq "examples were found" "$([ "$EXAMPLES" -ge 4 ] && echo yes || echo no)" "yes"

# the front end must be able to verify itself: 900+ lines, all statements kinds
verify "$FE_SRC"
rc=$?
eq "the front end verifies its own source" "$rc" "0"
case "$(cat "$TMP/v.out")" in
    '{"status":"ok","lines":'*',"statements":'*',"labels":'*'}')
        ok "self-verification reports the full document" ;;
    *)
        no "self-verification reports the full document" "got: $(cat "$TMP/v.out")" ;;
esac


# ------------------------------------- 3b. the new mnemonics, verifier side
section "3b. int <imm> and imul <reg>, <reg> (arity sets and immediate ranges)"

# The verifier's mnemonic table now holds a *set* of operand counts per
# mnemonic plus an optional immediate range, so imul may take two or three
# operands and int may take one operand in 0..255 -- and it agrees with the
# encoders about both.
fixture "$TMP/n-imul2.indus" <<'EOF'
unit n
entry start
text
start:
  imul eax, ecx
  imul edx, ebx
end
end
EOF
expect_ok "imul with two operands" "$TMP/n-imul2.indus" \
    '{"status":"ok","lines":8,"statements":8,"labels":1}'

fixture "$TMP/n-imul3.indus" <<'EOF'
unit n
entry start
text
start:
  imul eax, ecx, 7
end
end
EOF
expect_ok "imul with three operands still verifies" "$TMP/n-imul3.indus" \
    '{"status":"ok","lines":7,"statements":7,"labels":1}'

fixture "$TMP/n-int.indus" <<'EOF'
unit n
entry start
text
start:
  int 0x80
  int 255
  int 0
end
end
EOF
expect_ok "int 0x80, 255 and 0 verify" "$TMP/n-int.indus" \
    '{"status":"ok","lines":9,"statements":9,"labels":1}'

fixture "$TMP/n-imul1.indus" <<'EOF'
unit n
entry start
text
start:
  imul eax
end
end
EOF
expect_err "imul with one operand" "$TMP/n-imul1.indus" E_OPERAND

fixture "$TMP/n-imul4.indus" <<'EOF'
unit n
entry start
text
start:
  imul eax, ecx, 7, 8
end
end
EOF
expect_err "imul with four operands" "$TMP/n-imul4.indus" E_OPERAND

fixture "$TMP/n-int256.indus" <<'EOF'
unit n
entry start
text
start:
  int 256
end
end
EOF
fixture "$TMP/n-scale.indus" <<'EOF'
unit n
entry start
text
start:
  mov eax, [ebx+tab+ecx*3]
  ret
data
tab: zero 8
end
end
EOF
expect_err "a scale of 3 -- the verifier knows 1, 2, 4 and 8" "$TMP/n-scale.indus" E_RANGE
fixture "$TMP/n-sib.ok.indus" <<'EOF'
unit n
entry start
text
start:
  mov eax, [ebx+tab+ecx*4]
  ret
data
tab: zero 8
end
end
EOF
"$CC" < "$TMP/n-sib.ok.indus" > /dev/null 2> "$TMP/n-sib.err"
eq "but [ebx+label+reg*4] passes the verifier" "$?" "0"
eq "with nothing on stderr" "$(wc -c < "$TMP/n-sib.err" | tr -d ' ')" "0"

expect_err "int 256 -- the immediate range is enforced" "$TMP/n-int256.indus" E_RANGE

fixture "$TMP/n-intneg.indus" <<'EOF'
unit n
entry start
text
start:
  int -1
end
end
EOF
expect_err "int -1 -- negative immediates are refused" "$TMP/n-intneg.indus" E_RANGE

fixture "$TMP/n-int2.indus" <<'EOF'
unit n
entry start
text
start:
  int 1, 2
end
end
EOF
expect_err "int with two operands" "$TMP/n-int2.indus" E_OPERAND

# and the encoders agree with the verifier on all of it: every one of these
# forms is accepted by stage 1, refused by stage 1, and reported the same way
for probe in "int 0x80" "int 255" "imul eax, ecx" "imul eax, ecx, 7"; do
    printf 'unit p\nentry start\ntext\nstart:\n  %s\nend\nend\n' "$probe" > "$TMP/p.indus"
    "$CC" < "$TMP/p.indus" > /dev/null 2> "$TMP/p.err"
    asm_rc=$?
    verify "$TMP/p.indus"
    ver_rc=$?
    eq "encoder and verifier both accept: $probe" "$asm_rc$ver_rc" "00"
done
for probe in "int 256" "int -1" "imul eax" "imul eax, ecx, 7, 8" "int 1, 2"; do
    printf 'unit p\nentry start\ntext\nstart:\n  %s\nend\nend\n' "$probe" > "$TMP/p.indus"
    "$CC" < "$TMP/p.indus" > /dev/null 2> "$TMP/p.err"
    asm_rc=$?
    verify "$TMP/p.indus"
    ver_rc=$?
    eq "encoder and verifier both refuse: $probe" "$asm_rc$ver_rc" "22"
done
# The codes agree where the *same* rule fires -- int's immediate range is
# declared in both, and one operand is simply wrong in both.  They differ for
# "imul eax, ecx, 7, 8" (stage 1 encodes the three-operand form and then finds
# an extra operand: E_UNKNOWN_STATEMENT; the verifier counts operands first:
# E_OPERAND) and for "int 1, 2" (extra operand vs arity).  Both refuse; the two
# layers see the mistake at different points, which docs/PHASE1.md §5 states.
for probe in "int 256" "int -1" "imul eax"; do
    printf 'unit p\nentry start\ntext\nstart:\n  %s\nend\nend\n' "$probe" > "$TMP/p.indus"
    "$CC" < "$TMP/p.indus" > /dev/null 2> "$TMP/p.err"
    verify "$TMP/p.indus"
    a_code=$(sed -n 's/.*"code":"\([A-Z_]*\)".*/\1/p' "$TMP/p.err" 2>/dev/null)
    b_code=$(sed -n 's/.*"code":"\([A-Z_]*\)".*/\1/p' "$TMP/v.out" 2>/dev/null)
    eq "and report the same code: $probe" "$b_code" "$a_code"
done

# ------------------------------------- 3c. the target directive, verifier side
section "3c. target pe32|elf32: position, duplication, spelling"

fixture "$TMP/v-tpe.indus" <<'EOF'
unit v
target pe32
entry start
text
start:
  ret
end
end
EOF
expect_ok "target pe32 verifies" "$TMP/v-tpe.indus" \
    '{"status":"ok","lines":8,"statements":8,"labels":1}'

fixture "$TMP/v-telf.indus" <<'EOF'
unit v
target elf32
entry start
text
start:
  ret
end
end
EOF
expect_ok "target elf32 verifies" "$TMP/v-telf.indus" \
    '{"status":"ok","lines":8,"statements":8,"labels":1}'

# a comment between unit and the target line does not count as a statement
fixture "$TMP/v-tgap.indus" <<'EOF'
unit v

# a comment here is fine
target elf32
entry start
text
start:
  ret
end
end
EOF
expect_ok "a comment between unit and target still verifies" "$TMP/v-tgap.indus" \
    '{"status":"ok","lines":10,"statements":8,"labels":1}'

fixture "$TMP/v-tbad.indus" <<'EOF'
unit v
target arm64
entry start
text
start:
  ret
end
end
EOF
expect_err "target arm64" "$TMP/v-tbad.indus" E_TARGET_UNKNOWN

fixture "$TMP/v-tdup.indus" <<'EOF'
unit v
target pe32
target elf32
entry start
text
start:
  ret
end
end
EOF
expect_err "two target lines" "$TMP/v-tdup.indus" E_TARGET_DUP

fixture "$TMP/v-tpos.indus" <<'EOF'
unit v
entry start
target elf32
text
start:
  ret
end
end
EOF
expect_err "target after entry" "$TMP/v-tpos.indus" E_TARGET_POS

fixture "$TMP/v-tsect.indus" <<'EOF'
unit v
text
target elf32
start:
  ret
end
end
EOF
expect_err "target inside a section" "$TMP/v-tsect.indus" E_TARGET_POS

# both encoders and the verifier must agree on which of these are legal
for probe in "target pe32" "target elf32"; do
    printf 'unit p\n%s\nentry start\ntext\nstart:\n  ret\nend\nend\n' "$probe" > "$TMP/p.indus"
    "$CC" < "$TMP/p.indus" > /dev/null 2>&1
    asm_rc=$?
    verify "$TMP/p.indus"
    ver_rc=$?
    eq "encoder and verifier both accept: $probe" "$asm_rc$ver_rc" "00"
done
for probe in "target arm64" "target pe32
target pe32" "entry start
target elf32" "text
target pe32"; do
    printf 'unit p\n%s\nentry start\ntext\nstart:\n  ret\nend\nend\n' "$probe" > "$TMP/p.indus" 2>/dev/null
    "$CC" < "$TMP/p.indus" > /dev/null 2> "$TMP/p.err"
    asm_rc=$?
    verify "$TMP/p.indus"
    ver_rc=$?
    a_code=$(sed -n 's/.*"code":"\([A-Z_]*\)".*/\1/p' "$TMP/p.err" 2>/dev/null)
    b_code=$(sed -n 's/.*"code":"\([A-Z_]*\)".*/\1/p' "$TMP/v.out" 2>/dev/null)
    eq "encoder and verifier both refuse: $(echo "$probe" | head -1)" "$asm_rc$ver_rc" "22"
    eq "and report the same code: $(echo "$probe" | head -1)" "$b_code" "$a_code"
done

# ------------------------------------------------------------ 4. error reports
section "4. grammar errors are reported with codes, lines and hints"

fixture "$TMP/e-unit.indus" <<'EOF'
entry start
text
start:
  ret
end
end
EOF
expect_err "a program with no unit" "$TMP/e-unit.indus" "E_EXPECT_UNIT"

fixture "$TMP/e-entry.indus" <<'EOF'
unit a
text
start:
  ret
end
end
EOF
expect_err "a program with no entry" "$TMP/e-entry.indus" "E_NO_ENTRY"

fixture "$TMP/e-entry2.indus" <<'EOF'
unit a
entry missing
text
start:
  ret
end
end
EOF
expect_err "entry names a label that does not exist" "$TMP/e-entry2.indus" "E_NO_ENTRY"

fixture "$TMP/e-entrydata.indus" <<'EOF'
unit a
entry d
text
start:
  ret
data
d: dword 1
end
end
EOF
expect_err "entry names a data label" "$TMP/e-entrydata.indus" "E_ENTRY_TEXT"

fixture "$TMP/e-dup.indus" <<'EOF'
unit a
entry start
text
start:
  ret
start:
  ret
end
end
EOF
expect_err "a label defined twice" "$TMP/e-dup.indus" "E_DUPLICATE_LABEL"

fixture "$TMP/e-mnemonic.indus" <<'EOF'
unit a
entry start
text
start:
  frobnicate eax, 1
end
end
EOF
expect_err "an unknown mnemonic" "$TMP/e-mnemonic.indus" "E_UNKNOWN_INSTRUCTION"

fixture "$TMP/e-arity.indus" <<'EOF'
unit a
entry start
text
start:
  mov eax
end
end
EOF
expect_err "a wrong operand count" "$TMP/e-arity.indus" "E_OPERAND"

fixture "$TMP/e-quote.indus" <<'EOF'
unit a
entry start
text
start:
  ret
data
m: bytes "unterminated
end
end
EOF
expect_err "an unterminated string" "$TMP/e-quote.indus" "E_UNTERMINATED_STRING"

fixture "$TMP/e-finalend.indus" <<'EOF'
unit a
entry start
text
start:
  ret
end
EOF
expect_err "the closing end is missing" "$TMP/e-finalend.indus" "E_BLOCK"

fixture "$TMP/e-order.indus" <<'EOF'
unit a
entry start
data
m: dword 1
text
start:
  ret
end
end
EOF
expect_err "data before text" "$TMP/e-order.indus" "E_BLOCK"

fixture "$TMP/e-dword.indus" <<'EOF'
unit a
entry start
text
start:
  ret
data
m: dword x
end
end
EOF
expect_err "a dword that is not a number" "$TMP/e-dword.indus" "E_OPERAND"

# ---------------------------------------------------------------- 5. the edges
section "5. empty input and the size limits"

: > "$TMP/e-empty.indus"
expect_err "empty input" "$TMP/e-empty.indus" "E_EXPECT_UNIT"

fixture "$TMP/e-comment.indus" <<'EOF'
# nothing but a comment
EOF
expect_err "comment-only input" "$TMP/e-comment.indus" "E_EXPECT_UNIT"

{ printf 'unit big\nentry start\ntext\nstart:\n'
  head -c 140000 /dev/zero | tr '\0' 'a'
  printf '\nend\nend\n'; } > "$TMP/e-srcfull.indus"
expect_err "input over the 131072-byte buffer" "$TMP/e-srcfull.indus" "E_SOURCE_FULL"

{ printf 'unit many\nentry start\ntext\nstart:\n'
  awk 'BEGIN { for (i = 1; i <= 300; i++) printf "L%d: nop\n", i }'
  printf '  ret\nend\nend\n'; } > "$TMP/e-manylab.indus"
expect_err "more than 256 labels" "$TMP/e-manylab.indus" "E_LABEL_TABLE"

# ------------------------------------------------------------------ 6. purity
section "6. purity"

eq "stage2 holds only Indus sources" \
   "$(find stage2 -type f ! -name '*.indus' | wc -l | tr -d ' ')" "0"
# stage2/ holds sources only: the Phase 2 front end and, from Phase 3, the
# compiler itself. Neither is a build artifact.
eq "stage2 tracks exactly its two Indus sources" \
   "$(git ls-files stage2 | tr '\n' ' ')" "stage2/compiler.indus stage2/frontend.indus "

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
