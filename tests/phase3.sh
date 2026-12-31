#!/bin/sh
# Indus Phase 3 acceptance suite: the compiler written in Indus.
#
# What is under test
#   stage2/compiler.indus   the whole toolchain written in Indus (~1900 lines),
#                           assembled by stage 1 into a PE32 image (cc1), which
#                           compiles Indus source exactly like stage 1 does
#
# What it proves
#   1. stage 1 assembles stage 2's source into a valid PE32 image that passes the
#      same loader-conformance gate Phase 0 applies to seed.exe.
#   2. Stage 2 reproduces stage 1 byte for byte -- stdout *and* stderr -- on the
#      four examples and on every instruction/operand form of the language.
#   3. Diagnostics agree: same exit code, same one-line JSON, same fields.
#   4. The fixpoint holds: stage 1's image of stage2/compiler.indus is
#      bit-identical to stage 2's own image of it, so the ladder has converged --
#      a stage-3 compiler built by stage 2 is the *same binary* as stage 2.
#   5. End to end: the compiler assembled by the compiler produces hello.exe,
#      which runs under tests/pe_loader and prints the banner.
#
# Toolchain purity: no Python/Rust/C/Go/JS anywhere; the suite is sh + binutils,
# and the only thing executed besides stage 1 is a PE32 image under the loader.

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
LOADER=./tests/pe_loader
SRC=stage2/compiler.indus
CC1="$TMP/cc1.exe"          # stage 2, assembled by stage 1
CC2="$TMP/cc2.exe"          # stage 3, assembled by stage 2
CC3="$TMP/cc3.exe"          # stage 4, assembled by stage 3

# ------------------------------------------------------------ 1. stage 2 builds
section "1. stage 1 assembles the Indus compiler"

"$CC" < "$SRC" > "$CC1" 2> "$TMP/cc1.err"
eq "stage 1 assembles stage2/compiler.indus (exit 0)" "$?" "0"
eq "no diagnostics on stderr" "$(wc -c < "$TMP/cc1.err" | tr -d ' ')" "0"
eq "stage 2 image is 14848 bytes" "$(stat -c %s "$CC1")" "14848"

SEED="$CC1"
eq "machine is i386 (0x014C)"       "$(le16 68)"  "014c"
eq "PE32 magic (not PE32+)"         "$(le16 88)"  "010b"
eq "ImageBase 0x00400000"           "$(le32 116)" "00400000"
eq "NumberOfSections = 3"           "$(le16 70)"  "0003"
eq ".text VirtualAddress = 0x10000" "$(le32 324)" "00010000"
eq "SizeOfImage = 0x13000"          "$(le32 144)" "00013000"
eq "entry point = 0x10000 (the prologue)" "$(le32 104)" "00010000"
eq "import directory RVA = 0x2000"  "$(le32 192)" "00002000"
eq "IAT RVA = 0x203C"               "$(le32 280)" "0000203c"

if objdump -p "$CC1" > /dev/null 2>&1; then
    ok "objdump parses stage 2 as PE32"
else
    no "objdump parses stage 2 as PE32"
fi

run_all_rules

# an empty input is a diagnostic, not a crash: E_NO_ENTRY on stderr, exit 2
"$LOADER" "$CC1" < /dev/null > /dev/null 2> "$TMP/empty.err"
eq "stage 2 rejects the empty program (exit 2)" "$?" "2"
if grep -q '"code":"E_NO_ENTRY"' "$TMP/empty.err"; then
    ok "the empty program is E_NO_ENTRY"
else
    no "the empty program is E_NO_ENTRY" "got: $(cat "$TMP/empty.err")"
fi

# ------------------------------------------- 2. stage 2 reproduces stage 1 bytes
section "2. stage 2 reproduces stage 1 byte for byte"

# same <source> <label>: run both compilers, compare image + diagnostics
same() {
    "$CC" < "$1" > "$TMP/a.exe" 2> "$TMP/a.err"; _ra=$?
    "$LOADER" "$CC1" < "$1" > "$TMP/b.exe" 2> "$TMP/b.err"; _rb=$?
    if [ "$_ra" = "$_rb" ] && cmp -s "$TMP/a.exe" "$TMP/b.exe" &&
       cmp -s "$TMP/a.err" "$TMP/b.err"; then
        ok "$2"
    else
        no "$2" "exit $_ra/$_rb, image $(stat -c %s "$TMP/a.exe")/$(stat -c %s "$TMP/b.exe")"
    fi
}

for f in examples/hello.indus examples/sum.indus examples/upper.indus examples/decimal.indus examples/bits.indus examples/array.indus; do
    same "$f" "$f: identical image and diagnostics"
done

# one program per instruction form: the whole canonical subset
probe() {
    printf 'unit u\nentry start\ntext\nstart:\n  %s\n  nop\nqq: nop\n  push 0\n  call import2\nend\ndata\nx: dword 7\nend\n' "$1" > "$TMP/p.indus"
    same "$TMP/p.indus" "instruction form: $1"
}

for form in \
    "nop" "ret" \
    "push 0" "push eax" "pop eax" \
    "mov eax,ebx" "mov eax,5" "mov al,[ebx+x]" "mov [ebx+x],dl" "mov [ebx+x],al" \
    "mov eax,[ebx+x]" "movzx eax,[ebx+x]" "lea edx,[ebx+x]" \
    "xor eax,eax" "add eax,ebx" "add eax,1" "sub eax,32" "cmp eax,ebx" "cmp al,97" \
    "inc edi" "dec edi" "imul eax,ebx,4" "imul eax,ebx" "div ecx" "test eax,eax" \
    "jmp qq" "jne qq" "je qq" "jb qq" "jbe qq" "ja qq" "jae qq" \
    "mov eax,[ecx]" "mov eax,[ecx+4]" "mov eax,[ecx-8]" "mov [ecx+4],eax" \
    "mov [ecx+eax],edx" "mov al,[esi-1]" "mov [esi+2],dl" "movzx eax,[esi+2]" \
    "mov eax,[esp+4]" "mov [ebp-4],ecx" "add eax,[ecx]" "add eax,[ecx+eax]" \
    "sub eax,[ecx+8]" "and eax,[ebx+x]" "or eax,[ecx]" "xor eax,[ebp-4]" \
    "cmp eax,[ebx+x]" "cmp al,[esi]" "cmp al,[ebx+x]" \
    "mov eax,[ecx+eax*4]" "mov eax,[ebp+esi*8]" "mov [ecx+eax*2],edx" \
    "mov [ecx+eax*4],255" "mov [ebx+x],-3" "movsx eax,[esi]" "movsx ecx,[ebx+x]" \
    "idiv ecx" "shl eax,cl" "shr edx,cl" "mov [ecx],-1" \
    "jl qq" "jge qq" "jle qq" "jg qq" \
    "and eax,ebx" "and eax,255" "or eax,ebx" "or eax,-1" "xor eax,4095" \
    "not eax" "neg edi" "shl eax,3" "shr ebx,2" \
    "call qq" "call import0" "call import1" "call import2" "call import3"
do
    probe "$form"
done

# register operands, data directives, local labels, imports
printf 'unit u\nentry start\ntext\nstart:\n1: dec edi\n  jne 1b\n  call sub\n  push 0\n  call import2\nsub:\n  ret\nend\ndata\ns: bytes "hi\\0"\nb: byte 65\nw: dword 1234\nend\n' > "$TMP/forms.indus"
same "$TMP/forms.indus" "local labels, call, bytes/byte/dword"

# the same, for the elf32 target: every example, both encoders, both containers
# equal byte for byte. This is the Phase 7 promise -- stage 1 and stage 2 are two
# implementations of one container, not one implementation plus a special case.
elf_same() {  # <source> <label>
    "$CC" < "$1" > "$TMP/a.bin" 2> "$TMP/a.err"; _ra=$?
    "$LOADER" "$CC1" < "$1" > "$TMP/b.bin" 2> "$TMP/b.err"; _rb=$?
    if [ "$_ra" = "$_rb" ] && cmp -s "$TMP/a.bin" "$TMP/b.bin" &&
       cmp -s "$TMP/a.err" "$TMP/b.err"; then
        ok "$2"
    else
        no "$2" "exit $_ra/$_rb, image $(stat -c %s "$TMP/a.bin")/$(stat -c %s "$TMP/b.bin")"
    fi
}

for f in examples/*.indus; do
    sed '1a target elf32' "$f" > "$TMP/e.indus"
    elf_same "$TMP/e.indus" "elf32 $f: identical image and diagnostics"
done

# and the target directive's whole refusal surface, in both encoders
for probe in \
    "target arm64:2" \
    "target:2"
do
    code=${probe%:*}; line=${probe#*:}
    printf 'unit u\n%s\nentry start\ntext\nstart:\n  ret\nend\nend\n' "$code" > "$TMP/t.indus"
    "$CC" < "$TMP/t.indus" > "$TMP/a.bin" 2> "$TMP/a.err"; _ra=$?
    "$LOADER" "$CC1" < "$TMP/t.indus" > "$TMP/b.bin" 2> "$TMP/b.err"; _rb=$?
    if [ "$_ra" = "$_rb" ] && cmp -s "$TMP/a.err" "$TMP/b.err" && [ "$_ra" = 2 ]; then
        ok "target refusal is identical: $code"
    else
        no "target refusal is identical: $code" "got: $(cat "$TMP/a.err") / $(cat "$TMP/b.err")"
    fi
done

# ------------------------------------------------- 3. diagnostics agree exactly
section "3. diagnostics agree exactly"

err_case() {  # <label> <source-text> <expected-code>
    printf '%s' "$2" > "$TMP/e.indus"
    "$CC" < "$TMP/e.indus" > "$TMP/a.out" 2> "$TMP/a.err"; _ra=$?
    "$LOADER" "$CC1" < "$TMP/e.indus" > "$TMP/b.out" 2> "$TMP/b.err"; _rb=$?
    if [ "$_ra" = 2 ] && [ "$_rb" = 2 ] && [ ! -s "$TMP/a.out" ] && [ ! -s "$TMP/b.out" ] &&
       cmp -s "$TMP/a.err" "$TMP/b.err" && grep -q "\"code\":\"$3\"" "$TMP/a.err"; then
        ok "$1: exit 2, $3, identical JSON on stderr"
    else
        no "$1" "exit $_ra/$_rb, stage1 [$(cat "$TMP/a.err")] stage2 [$(cat "$TMP/b.err")]"
    fi
}

HDR='unit u\nentry start\ntext\nstart:\n'
END='end\nend\n'
err_case "duplicate label"    "$(printf "$HDR"; printf 'start:\n  nop\n'; printf "$END")" E_DUP_LABEL
err_case "undefined label"    "$(printf "$HDR"; printf '  call nope\n'; printf "$END")" E_UNDEFINED_LABEL
err_case "unknown instruction" "$(printf "$HDR"; printf '  zzz\n'; printf "$END")" E_UNKNOWN_INSTRUCTION
err_case "unknown instruction in .text" "$(printf 'unit u\nentry start\ntext\nstart:\n  nop\n  frobnicate 1\nend\nend\n')" E_UNKNOWN_INSTRUCTION
err_case "unknown statement in .data" "$(printf 'unit u\nentry start\ntext\nstart:\n  nop\nend\ndata\n  frobnicate 1\nend\n')" E_UNKNOWN_STATEMENT
err_case "bad operand"        "$(printf "$HDR"; printf '  push zzz\n'; printf "$END")" E_OPERAND
err_case "jump without label" "$(printf "$HDR"; printf '  ja\n'; printf "$END")" E_OPERAND
err_case "unterminated string" "$(printf 'unit u\nentry start\ntext\nstart:\n  nop\nend\ndata\ns: bytes "abc\nend\n')" E_UNTERMINATED_STRING
err_case "no entry"           "$(printf 'unit u\nentry nowhere\ntext\nstart:\n  nop\nend\nend\n')" E_NO_ENTRY
err_case "entry in data"      "$(printf 'unit u\nentry d\ntext\nstart:\n  nop\nend\ndata\nd: dword 1\nend\n')" E_ENTRY_DATA
err_case "rel32 into data"    "$(printf "$HDR"; printf '  jmp x\n'; printf "$END"; printf 'data\nx: dword 1\nend\n')" E_LABEL_SECTION
err_case "label name too long" "$(printf "$HDR"; printf '  abcdefghijklmnopq: nop\n'; printf "$END")" E_NAME_LONG
err_case "bare esp as a base"     "$(printf "$HDR"; printf '  mov eax, [esp]\n'; printf "$END")" E_OPERAND
err_case "esp as an index"         "$(printf "$HDR"; printf '  mov eax, [eax+esp]\n'; printf "$END")" E_OPERAND
err_case "scale factor that does not exist" "$(printf "$HDR"; printf '  mov eax, [ecx+eax*3]\n'; printf "$END")" E_OPERAND
err_case "label displacement off ebx" "$(printf "$HDR"; printf '  mov eax, [ecx+foo]\n'; printf "$END")" E_OPERAND
err_case "unknown first term"      "$(printf "$HDR"; printf '  mov eax, [foo]\n'; printf "$END")" E_OPERAND
err_case "label plus index off ebx" "$(printf "$HDR"; printf '  mov eax, [ecx+tab+eax*4]\n'; printf "$END"; printf 'data\ntab: zero 8\nend\n')" E_OPERAND
err_case "scale in the label form" "$(printf "$HDR"; printf '  mov eax, [ebx+tab+eax*5]\n'; printf "$END"; printf 'data\ntab: zero 8\nend\n')" E_OPERAND

# cap boundaries: the same table sizes must trip in both stages
awk 'BEGIN{ printf "unit u\nentry start\ntext\nstart:\n"; for(i=0;i<1600;i++) printf "L%d: nop\n", i; printf "end\nend\n" }' > "$TMP/many.indus"
err_case "more than 1536 labels" "$(cat "$TMP/many.indus")" E_TABLE_FULL

awk 'BEGIN{ printf "unit u\nentry start\ntext\nstart:\n"; for(i=0;i<6600;i++) printf "  push 0x12345678\n"; printf "end\nend\n" }' > "$TMP/big.indus"
err_case "text section overflow" "$(cat "$TMP/big.indus")" E_TEXT_FULL

# ------------------------------------------------------------- 4. the fixpoint
section "4. the fixpoint: stage 3 == stage 2"

"$LOADER" "$CC1" < "$SRC" > "$CC2" 2> "$TMP/cc2.err"
eq "stage 2 assembles its own source (exit 0)" "$?" "0"
eq "no diagnostics" "$(wc -c < "$TMP/cc2.err" | tr -d ' ')" "0"
if cmp -s "$CC1" "$CC2"; then
    ok "fixpoint: stage1(source) == stage2(source) -- the ladder has converged"
else
    no "fixpoint: stage1(source) == stage2(source)" "$(stat -c %s "$CC1") vs $(stat -c %s "$CC2") bytes, $(cmp -l "$CC1" "$CC2" 2>/dev/null | wc -l | tr -d ' ') differences"
fi

"$LOADER" "$CC2" < "$SRC" > "$CC3" 2> /dev/null
if cmp -s "$CC2" "$CC3"; then
    ok "the fixpoint is stable: stage 4 == stage 3"
else
    no "the fixpoint is stable" "stage 4 differs from stage 3"
fi

# every compiler in the chain produces the same image for a real program
for f in examples/hello.indus examples/decimal.indus; do
    "$LOADER" "$CC2" < "$f" > "$TMP/c2.exe" 2> /dev/null
    "$LOADER" "$CC3" < "$f" > "$TMP/c3.exe" 2> /dev/null
    "$CC" < "$f" > "$TMP/c1.exe" 2> /dev/null
    if cmp -s "$TMP/c1.exe" "$TMP/c2.exe" && cmp -s "$TMP/c2.exe" "$TMP/c3.exe"; then
        ok "$f: stages 1, 3 and 4 agree byte for byte"
    else
        no "$f: stages 1, 3 and 4 agree" "images differ"
    fi
done

# -------------------------------------------------- 5. end to end, self-hosted
section "5. end to end: the compiler built by the compiler"

"$LOADER" "$CC2" < examples/hello.indus > "$TMP/hello2.exe" 2> /dev/null
eq "stage 3 emits hello.exe" "$(stat -c %s "$TMP/hello2.exe")" "2048"
if cmp -s "$TMP/hello2.exe" "$TMP/a.exe"; then
    ok "stage 3's hello.exe is bit-identical to stage 1's"
fi
OUT=$("$LOADER" "$TMP/hello2.exe" 2> /dev/null); RC=$?
eq "hello.exe built by stage 3 runs under the loader" "$RC" "0"
eq "and prints the banner" "$(printf '%s' "$OUT" | tr -d '\r')" "hello from indus on pe32"

SEED="$TMP/hello2.exe"
run_all_rules

# ---------------------------------------------------------------- 6. integrity
section "6. purity and integrity"

eq "stage 2 is Indus source only" \
   "$(ls stage2/ | grep -cv '\.indus$')" "0"

if grep -q 'stage2/compiler.indus' SHA256SUMS; then
    ok "stage2/compiler.indus is covered by SHA256SUMS"
else
    no "stage2/compiler.indus is covered by SHA256SUMS"
fi

if command -v wine >/dev/null 2>&1 || command -v qemu-i386 >/dev/null 2>&1; then
    no "no emulator is used" "wine/qemu present but must not be required"
else
    ok "no emulator: tests/pe_loader is the only execution path"
fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
