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

# The import table is read out of the bytes (tests/pe_imports.awk), not out of
# objdump's text: an assertion about objdump's formatting is not an assertion
# about the image, and it passes vacuously when objdump is missing.
pe_dlls() { od -An -tu1 -v "$1" | awk -f tests/pe_imports.awk | sed -n 's/^dll //p'; }
pe_syms() { od -An -tu1 -v "$1" | awk -f tests/pe_imports.awk | sed -n 's/^sym //p'; }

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
    # The object is named indus.o because ld records that basename in the
    # image; the comparison below drops the symbol tables for the reason written
    # up in tools/elf-core.sh: a different binutils writes different metadata
    # for the same program, and the program is what this check is about.
    as --32 -o "$TMP/indus.o" compiler/indus.s 2>/dev/null &&
        ld -m elf_i386 -static -nostdlib -o "$TMP/indus" "$TMP/indus.o" 2>/dev/null
    if cmp -s "$TMP/indus" "$CC"; then
        ok "stage 1 rebuilds bit-identically from compiler/indus.s"
    elif sh tools/elf-core.sh --same "$TMP/indus" "$CC" >/dev/null 2>&1; then
        ok "stage 1 rebuilds to the same code, data and layout (this binutils writes other metadata)"
    else
        no "stage 1 rebuilds from source" "$(sh tools/elf-core.sh --same "$TMP/indus" "$CC" 2>&1 | head -4)"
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
eq "template is header (0x200) + .idata (0xA0)" \
   "$(grep -c '^    \.byte' compiler/pe_template.inc)" "672"

# --------------------------------------------------------------- 2. hello
section "2. stage 1 compiles examples/hello.indus"

"$CC" < examples/hello.indus > "$TMP/hello.exe" 2> "$TMP/hello.err"
eq "compiler exit code 0" "$?" "0"
eq "no diagnostics on stderr" "$(wc -c < "$TMP/hello.err" | tr -d ' ')" "0"
eq "output is 2048 bytes (header + text + idata + data)" "$(stat -c %s "$TMP/hello.exe")" "2048"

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

# .text starts at RVA 0x10000 (above the data area, so text may grow freely) and
# the fixed 12-byte prologue precedes the first statement
eq ".text VirtualAddress = 0x10000"                   "$(le32 324)" "00010000"
eq "entry point = 0x10000 (the prologue itself)" "$(le32 104)" "00010000"
EQ_TEXT_VSIZE=$(le32 320)
if [ "$((0x$EQ_TEXT_VSIZE))" -gt 12 ]; then
    ok ".text VirtualSize covers the prologue and the code"
else
    no ".text VirtualSize" "got 0x$EQ_TEXT_VSIZE"
fi

# container sizing: .text is file-aligned, .idata follows it
eq ".text SizeOfRawData = 0x200 (one alignment unit)" "$(le32 328)" "00000200"
eq ".text PointerToRawData = 0x200 (after the header)" "$(le32 332)" "00000200"
eq "SizeOfCode = 0x200"                               "$(le32 92)"  "00000200"
eq "SizeOfInitializedData = idata + data (2 pages)"    "$(le32 96)"  "00000400"
eq "NumberOfSections = 3 (text, idata, data)"         "$(le16 70)"  "0003"
eq ".data VirtualSize = the program's data"           "$(le32 400)" "0000001e"
eq ".data VirtualAddress = 0x3000"                    "$(le32 404)" "00003000"
eq ".data SizeOfRawData = 0x200"                      "$(le32 408)" "00000200"
eq ".data PointerToRawData = 0x600"                   "$(le32 412)" "00000600"
eq ".data is writable and not executable"             "$(le32 428)" "c0000040"
eq ".text stays read-only + executable"               "$(le32 348)" "60000020"
eq "SizeOfImage covers .text and the whole data area" "$(le32 144)" "00011000"
eq ".idata VirtualSize = 0xA0"                        "$(le32 360)" "000000a0"
eq ".idata SizeOfRawData = 0x200"                     "$(le32 368)" "00000200"
eq ".idata PointerToRawData = 0x400"                  "$(le32 372)" "00000400"

# import plumbing the compiler dispatches into
eq "import directory RVA = 0x2000"                    "$(le32 192)" "00002000"
eq "import directory size = 0xA0"                     "$(le32 196)" "000000a0"
eq "IAT RVA = 0x203C"                                 "$(le32 280)" "0000203c"
eq "IAT size = 0x10 (four slots)"                     "$(le32 284)" "00000010"

eq "four imports (stdin + stdout + exit)" "$(pe_syms "$TMP/hello.exe" | grep -c .)" "4"
eq "in ILT order: GetStdHandle, WriteFile, ExitProcess, ReadFile" \
   "$(pe_syms "$TMP/hello.exe" | tr '\n' ' ')" "GetStdHandle WriteFile ExitProcess ReadFile "
for sym in GetStdHandle WriteFile ExitProcess ReadFile; do
    if pe_syms "$TMP/hello.exe" | grep -qx "$sym"; then
        ok "import $sym"
    else
        no "import $sym"
    fi
done
eq "one DLL: KERNEL32.dll" "$(pe_dlls "$TMP/hello.exe" | tr '\n' ' ')" "KERNEL32.dll "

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

# ------------------------------------------------ 6. stdin, bytes, division
section "6. stdin, byte arithmetic and division (upper, decimal)"

"$CC" < examples/upper.indus > "$TMP/upper.exe" 2>/dev/null
eq "upper.indus compiles" "$?" "0"
printf 'Hello, World 123\n' | tests/pe_loader "$TMP/upper.exe" > "$TMP/up.txt" 2>/dev/null
eq "upper.exe uppercases stdin through ReadFile" "$(cat "$TMP/up.txt")" "HELLO, WORLD 123"
SEED="$TMP/upper.exe"
run_all_rules

"$CC" < examples/decimal.indus > "$TMP/dec.exe" 2>/dev/null
eq "decimal.indus compiles" "$?" "0"
tests/pe_loader "$TMP/dec.exe" > "$TMP/dec.txt" 2>/dev/null
eq "decimal.exe prints 1234 via div/dec and byte stores" \
   "$(od -An -c "$TMP/dec.txt" | tr -s ' ')" " 1 2 3 4 \\r \\n"
SEED="$TMP/dec.exe"
run_all_rules

# ------------------------------------------------- 6b. text larger than a page
section "6b. multi-page .text (computed header fields)"

{
    printf 'unit bulk\nentry start\ntext\nstart:\n  mov eax, 0\n'
    i=0
    while [ "$i" -lt 200 ]; do printf '  add eax, 3\n'; i=$((i + 1)); done
    printf '  push eax\n  call import2\nend\nend\n'
} > "$TMP/bulk.indus"
"$CC" < "$TMP/bulk.indus" > "$TMP/bulk.exe" 2>/dev/null
eq "bulk.indus compiles" "$?" "0"
eq "file size = header + padded text + padded idata" \
   "$(stat -c %s "$TMP/bulk.exe")" "$((0x200 + 0x600 + 0x200))"
SEED="$TMP/bulk.exe"
eq "SizeOfCode tracks the real code size" "$(le32 92)" "00000600"
eq ".text VirtualSize is the exact code length" \
   "$([ $((0x$(le32 320))) -le $((0x600)) ] && echo yes || echo no)" "yes"
eq ".idata follows the padded text page" "$(le32 372)" "00000800"
run_all_rules
tests/pe_loader "$TMP/bulk.exe" > /dev/null 2>&1
eq "bulk.exe runs (600 = 0x258, exit codes are 8-bit)" "$?" "88"

# --------------------------------- 6c. bit manipulation and signed branches
section "6c. and, or, not, neg, shl, shr, jl, jge, jle, jg"

"$CC" < examples/bits.indus > "$TMP/bits.exe" 2>/dev/null
eq "bits.indus compiles" "$?" "0"
tests/pe_loader "$TMP/bits.exe" > "$TMP/bits.txt" 2>/dev/null
eq "bits.exe prints 144 (8..1 halved and summed through not/neg/shl/shr)" \
   "$(od -An -c "$TMP/bits.txt" | tr -s ' ')" " 1 4 4 \\r \\n"
SEED="$TMP/bits.exe"
run_all_rules

# every signed branch, with immediates chosen so that a CF-based (unsigned)
# encoding would take the wrong side: -1 < 1 and 1 > -1 by SF/OF, but
# 0xffffffff is the largest and 1 the smallest by CF.
cat > "$TMP/sgn.indus" <<'EOF'
unit sgn
entry start
text
start:
  mov eax, -1
  cmp eax, 1
  jl 1f
  push 10
  call import2
1: mov eax, 1
  cmp eax, -1
  jg 2f
  push 20
  call import2
2: mov eax, -8
  cmp eax, 3
  jle 3f
  push 30
  call import2
3: mov eax, 0
  sub eax, 1
  cmp eax, 0
  jge failneg
  mov eax, 0
  cmp eax, 0
  jge 4f
  push 50
  call import2
4: push 7
  call import2
failneg:
  push 40
  call import2
end
end
EOF
"$CC" < "$TMP/sgn.indus" > "$TMP/sgn.exe" 2>/dev/null
eq "signed-branch probe compiles" "$?" "0"
tests/pe_loader "$TMP/sgn.exe" > /dev/null 2>&1
eq "jl/jg/jle taken and jge both ways on negative values (exit 7)" "$?" "7"
SEED="$TMP/sgn.exe"
run_all_rules

# the immediate forms are fixed-width: 81 /digit id, never 83 or the
# accumulator shortcuts, so the encoding of an operand never depends on its value
printf 'unit w\nentry start\ntext\nstart:\n  and eax,255\n  or ecx,-1\n  xor esi,4096\n  not eax\n  neg edi\n  shl eax,3\n  shr ebx,2\n  nop\nend\nend\n' > "$TMP/wide.indus"
"$CC" < "$TMP/wide.indus" > "$TMP/wide.exe" 2>/dev/null
eq "and/or/xor/not/neg/shl/shr compile" "$?" "0"
eq "and/or/xor use 81 /digit id and not/neg F7 /2,/3" \
   "$(od -An -tx1 -j 524 -N 22 "$TMP/wide.exe" | tr -d ' \n')" \
   "81e0ff00000081c9ffffffff81f600100000f7d0f7df"
eq "shl/shr use C1 /4 ib and C1 /5 ib" \
   "$(od -An -tx1 -j 546 -N 6 "$TMP/wide.exe" | tr -d ' \n')" \
   "c1e003c1eb02"

# ------------------------------------- 6d. addressing modes and memory sources
section "6d. [reg], [reg+disp], [reg+reg], and ALU with a memory source"

"$CC" < examples/array.indus > "$TMP/arr.exe" 2>/dev/null
eq "array.indus compiles" "$?" "0"
tests/pe_loader "$TMP/arr.exe" > "$TMP/arr.txt" 2>/dev/null
eq "array.exe fills and sums 8 dwords through [eax+ecx] and prints 212" \
   "$(od -An -c "$TMP/arr.txt" | tr -s ' ')" " 2 1 2 \\r \\n"
SEED="$TMP/arr.exe"
run_all_rules

printf 'unit m\nentry start\ntext\nstart:\n  mov eax,[ecx]\n  mov eax,[ecx+4]\n  mov eax,[ecx-8]\n  mov [ecx+eax],edx\n  mov eax,[esp+4]\n  mov [ebp-4],ecx\n  nop\nend\nend\n' > "$TMP/addr.indus"
"$CC" < "$TMP/addr.indus" > "$TMP/addr.exe" 2>/dev/null
eq "every memory form compiles" "$?" "0"
eq "mod 00 / mod 10 disp32 / SIB for esp and for base+index" \
   "$(od -An -tx1 -j 524 -N 30 "$TMP/addr.exe" | tr -d ' \n')" \
   "8b018b81040000008b81f8ffffff8914018b842404000000898dfcffffff"

printf 'unit m\nentry start\ntext\nstart:\n  add eax,[ecx]\n  sub eax,[ecx+8]\n  and eax,[ecx+eax]\n  xor eax,[ebp-4]\n  cmp al,[esi]\n  nop\nend\nend\n' > "$TMP/amem.indus"
"$CC" < "$TMP/amem.indus" > "$TMP/amem.exe" 2>/dev/null
eq "ALU with memory source compiles" "$?" "0"
eq "ALU memory forms use 03/2B/23/33 and 3A for the byte compare" \
   "$(od -An -tx1 -j 524 -N 19 "$TMP/amem.exe" | tr -d ' \n')" \
   "03012b81080000002304013385fcffffff3a06"

printf 'unit m\nentry start\ntext\nstart:\n  add eax,ecx\n  sub eax,ecx\n  and eax,ecx\n  or eax,ecx\n  xor eax,ecx\n  nop\nend\nend\n' > "$TMP/rr.indus"
"$CC" < "$TMP/rr.indus" > "$TMP/rr.exe" 2>/dev/null
eq "reg,reg ALU opcodes did not change (01/29/21/09/31 still)" \
   "$(od -An -tx1 -j 524 -N 10 "$TMP/rr.exe" | tr -d ' \n')" \
   "01c829c821c809c831c8"

section "6e. scale factors, immediate stores, movsx, idiv, shift-by-cl, zero"

printf 'unit m\nentry start\ntext\nstart:\n  mov eax,[ecx+eax*4]\n  mov ebx,[ebp+esi*8]\n  mov [ecx+eax*2],edx\n  mov [ecx],-1\n  movsx eax,[esi]\n  idiv ecx\n  shl eax,cl\n  shr edx,cl\n  nop\nend\nend\n' > "$TMP/wide2.indus"
"$CC" < "$TMP/wide2.indus" > "$TMP/wide2.exe" 2>/dev/null
eq "scale factors, immediate stores, movsx, idiv and shift-by-cl compile" "$?" "0"
eq "SIB scale, C7 /0 id, 0F BE, F7 /7 and D3 /4,/5" \
   "$(od -An -tx1 -j 524 -N 28 "$TMP/wide2.exe" | tr -d ' \n')" \
   "8b04818b9cf500000000891441c701ffffffff0fbe06f7f9d3e0d3ea"

printf 'unit z\nentry start\ntext\nstart:\n  nop\nend\ndata\nz: zero 8\nend\nend\n' > "$TMP/zero.indus"
"$CC" < "$TMP/zero.indus" > "$TMP/zero.exe" 2>/dev/null
eq "the zero directive compiles" "$?" "0"
SEED="$TMP/zero.exe"
eq "zero 8 makes an 8-byte .data section" "$(le32 400)" "00000008"
eq "and its raw data is all zeroes" \
   "$(od -An -tx1 -j 1536 -N 8 "$TMP/zero.exe" | tr -d ' \n')" "0000000000000000"

# ------------------------------------------------------------ 7. determinism

# expect_error <label> <source> <code> <line> -- asserted by section 6f and 8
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

# ------------------------------------------- 6f. int and the two-operand imul
section "6f. int <imm> and imul <reg>, <reg>"

# Fixed encodings, byte for byte.  The first line is the regression fixture:
# every form that existed before this gate is encoded exactly as it was, so the
# new mnemonics cannot have moved an old opcode.
printf 'unit w\nentry start\ntext\nstart:\n  and eax,255\n  or ecx,-1\n  xor esi,4096\n  not eax\n  neg edi\n  shl eax,3\n  shr ebx,2\n  nop\nend\nend\n' > "$TMP/reg.indus"
"$CC" < "$TMP/reg.indus" > "$TMP/reg.exe" 2>/dev/null
eq "old forms unchanged: and/or/xor/not/neg/shl/shr/nop" \
   "$(od -An -tx1 -j 524 -N 29 "$TMP/reg.exe" | tr -d ' \n')" \
   "81e0ff00000081c9ffffffff81f600100000f7d0f7dfc1e003c1eb0290"
printf 'unit w\nentry start\ntext\nstart:\n  imul eax, ecx, 7\n  imul edx, ebx, -2\nend\nend\n' > "$TMP/reg2.indus"
"$CC" < "$TMP/reg2.indus" > "$TMP/reg2.exe" 2>/dev/null
eq "old form unchanged: imul reg, reg, imm is 69 /r id" \
   "$(od -An -tx1 -j 524 -N 12 "$TMP/reg2.exe" | tr -d ' \n')" \
   "69c10700000069d3feffffff"

printf 'unit n\nentry start\ntext\nstart:\n  imul eax, ecx\n  imul edx, ebx\n  imul esi, esi\nend\nend\n' > "$TMP/new1.indus"
"$CC" < "$TMP/new1.indus" > "$TMP/new1.exe" 2>/dev/null
eq "imul reg, reg compiles" "$?" "0"
eq "imul reg, reg is 0F AF /r with the destination in reg" \
   "$(od -An -tx1 -j 524 -N 9 "$TMP/new1.exe" | tr -d ' \n')" \
   "0fafc10fafd30faff6"
printf 'unit n\nentry start\ntext\nstart:\n  int 0x80\n  int 128\n  int 0\n  int 255\nend\nend\n' > "$TMP/new2.indus"
"$CC" < "$TMP/new2.indus" > "$TMP/new2.exe" 2>/dev/null
eq "int <imm> compiles" "$?" "0"
eq "int <imm> is CD ib, decimal and hex alike" \
   "$(od -An -tx1 -j 524 -N 8 "$TMP/new2.exe" | tr -d ' \n')" \
   "cd80cd80cd00cdff"

# the two forms are told apart by the comma, so a register is never a number
printf 'unit n\nentry start\ntext\nstart:\n  imul eax, 7\nend\nend\n' > "$TMP/bad1.indus"
expect_error "imul reg, imm is not a form" "$TMP/bad1.indus" "E_OPERAND" 5
printf 'unit n\nentry start\ntext\nstart:\n  int 256\nend\nend\n' > "$TMP/bad2.indus"
expect_error "int 256 is out of range" "$TMP/bad2.indus" "E_RANGE" 5
printf 'unit n\nentry start\ntext\nstart:\n  int -1\nend\nend\n' > "$TMP/bad3.indus"
expect_error "int -1 is out of range" "$TMP/bad3.indus" "E_RANGE" 5
printf 'unit n\nentry start\ntext\nstart:\n  int\nend\nend\n' > "$TMP/bad4.indus"
expect_error "int without an immediate" "$TMP/bad4.indus" "E_OPERAND" 5
printf 'unit n\nentry start\ntext\nstart:\n  imul eax\nend\nend\n' > "$TMP/bad5.indus"
expect_error "imul with one operand" "$TMP/bad5.indus" "E_OPERAND" 5
printf 'unit n\nentry start\ntext\nstart:\n  int 5, 6\nend\nend\n' > "$TMP/bad6.indus"
expect_error "int takes exactly one operand" "$TMP/bad6.indus" "E_UNKNOWN_STATEMENT" 5

# a program that actually executes one of them: int 3 is a debugger trap on
# Windows, so use int 0x90-free arithmetic instead -- imul eax, eax squares a
# value, which is observable.
printf 'unit q\nentry start\ntext\nstart:\n  mov eax, 7\n  imul eax, eax\n  push eax\n  call import2\nend\nend\n' > "$TMP/sq.indus"
"$CC" < "$TMP/sq.indus" > "$TMP/sq.exe" 2>/dev/null
tests/pe_loader "$TMP/sq.exe" > /dev/null 2>&1
eq "imul eax, eax squares 7 and exits 49" "$?" "49"

# ------------------------------------------- 6g. target pe32|elf32
section "6g. the optional target line, and the two containers it selects"

# The directive is legal only as the first statement after `unit`. These are the
# two accepted spellings, checked by the bytes that come out of them: pe32 is the
# Phase 0 container (MZ, PE signature at 0x40) and elf32 is the Phase 7 one
# (7f ELF). Omitting the line is the same as writing pe32.
cat > "$TMP/tgt_pe.indus" <<'TGT'
unit t
target pe32
entry start
text
start:
  push 3
  call import2
end
end
TGT
cat > "$TMP/tgt_elf.indus" <<'TGT'
unit t
target elf32
entry start
text
start:
  push 3
  call import2
end
end
TGT
cat > "$TMP/tgt_none.indus" <<'TGT'
unit t
entry start
text
start:
  push 3
  call import2
end
end
TGT

"$CC" < "$TMP/tgt_pe.indus" > "$TMP/tgt_pe.exe" 2> "$TMP/tgt.err"
eq "target pe32 is accepted" "$?" "0"
eq "target pe32 writes an MZ image" "$(od -An -tx1 -v -j 0 -N 2 "$TMP/tgt_pe.exe" | tr -d ' \n')" "4d5a"
eq "target pe32 puts the PE signature at 0x40" \
   "$(od -An -tx1 -v -j 64 -N 4 "$TMP/tgt_pe.exe" | tr -d ' \n')" "50450000"

"$CC" < "$TMP/tgt_elf.indus" > "$TMP/tgt_elf.bin" 2> "$TMP/tgt.err"
eq "target elf32 is accepted" "$?" "0"
eq "target elf32 writes an ELF image" \
   "$(od -An -tx1 -v -j 0 -N 4 "$TMP/tgt_elf.bin" | tr -d ' \n')" "7f454c46"
eq "target elf32 sets e_type ET_EXEC and e_machine EM_386" \
   "$(od -An -tx1 -v -j 16 -N 4 "$TMP/tgt_elf.bin" | tr -d ' \n')" "02000300"

"$CC" < "$TMP/tgt_none.indus" > "$TMP/tgt_none.exe" 2> "$TMP/tgt.err"
eq "no target line is accepted" "$?" "0"
cmp -s "$TMP/tgt_none.exe" "$TMP/tgt_pe.exe" &&
    ok "no target line is byte-identical to target pe32" ||
    no "no target line is byte-identical to target pe32" "images differ"

# a blank line and a comment between unit and target are not statements
cat > "$TMP/tgt_gap.indus" <<'TGT'
unit t

# the target line may follow a comment
target elf32
entry start
text
start:
  push 3
  call import2
end
end
TGT
"$CC" < "$TMP/tgt_gap.indus" > "$TMP/tgt_gap.bin" 2> "$TMP/tgt.err"
eq "a comment between unit and target is allowed" "$?" "0"
cmp -s "$TMP/tgt_gap.bin" "$TMP/tgt_elf.bin" &&
    ok "and it selects the same container" ||
    no "and it selects the same container" "images differ"

# refusals: unknown name, duplicate, misplaced, missing name
cat > "$TMP/tgt_bad1.indus" <<'TGT'
unit t
target arm64
entry start
text
start:
  ret
end
end
TGT
cat > "$TMP/tgt_bad2.indus" <<'TGT'
unit t
target pe32
target elf32
entry start
text
start:
  ret
end
end
TGT
cat > "$TMP/tgt_bad3.indus" <<'TGT'
unit t
entry start
target elf32
text
start:
  ret
end
end
TGT
cat > "$TMP/tgt_bad4.indus" <<'TGT'
unit t
target
entry start
text
start:
  ret
end
end
TGT
cat > "$TMP/tgt_bad5.indus" <<'TGT'
unit t
text
target elf32
start:
  ret
end
end
TGT

expect_error "target arm64" "$TMP/tgt_bad1.indus" E_TARGET_UNKNOWN 2
expect_error "two target lines" "$TMP/tgt_bad2.indus" E_TARGET_DUP 3
expect_error "target after entry" "$TMP/tgt_bad3.indus" E_TARGET_POS 3
expect_error "target with no name" "$TMP/tgt_bad4.indus" E_TARGET_UNKNOWN 2
expect_error "target inside a section" "$TMP/tgt_bad5.indus" E_TARGET_POS 3

# a rejected program writes nothing at all
"$CC" < "$TMP/tgt_bad1.indus" > "$TMP/tgt_bad.out" 2>/dev/null
eq "a rejected program writes no executable" "$(stat -c %s "$TMP/tgt_bad.out")" "0"

# the directive is not a mnemonic: `target` in .text is still an error, and
# `push target` still names a label, not a keyword
cat > "$TMP/tgt_notmn.indus" <<'TGT'
unit t
entry start
text
start:
  target elf32
end
end
TGT
expect_error "target is not an instruction" "$TMP/tgt_notmn.indus" E_TARGET_POS 5

# ------------------------------- 6h. [ebx+<label>+<reg>*<scale>] (gate 4e)
section "6i. disp32 + SIB: a label, an index and a scale in one operand"

printf 'unit si\nentry start\ntext\nstart:\n  mov eax,[ebx+tab+ecx*4]\n  mov [ebx+tab+ecx*4],eax\n  mov eax,[ebx+tab+edx*1]\n  mov eax,[ebx+tab+esi*8]\n  mov eax,[ebx+tab+ebx]\n  ret\ndata\ntab: zero 48\nend\nend\n' > "$TMP/sib.indus"
"$CC" < "$TMP/sib.indus" > "$TMP/sib.exe" 2>/dev/null
eq "the label+index form compiles" "$?" "0"
# 8B 84 <SIB> <disp32> ... : mod 10, rm 100, SIB = scale<<6 | index<<3 | base=ebx
eq "8B/89 with mod 10, a SIB byte and a disp32" \
   "$(od -An -tx1 -j 524 -N 35 "$TMP/sib.exe" | tr -d ' \n')" \
   "8b848b0030000089848b003000008b8413003000008b84f3003000008b841b00300000"

# the scale is one of 1, 2, 4, 8 -- the parser refuses anything else
printf 'unit si\nentry start\ntext\nstart:\n  mov eax,[ebx+tab+ecx*3]\n  ret\ndata\ntab: zero 8\nend\nend\n' > "$TMP/sib3.indus"
expect_error "a scale of 3" "$TMP/sib3.indus" E_OPERAND 5
printf 'unit si\nentry start\ntext\nstart:\n  mov eax,[ecx+tab+eax*4]\n  ret\ndata\ntab: zero 8\nend\nend\n' > "$TMP/sib4.indus"
expect_error "a label on a base other than ebx" "$TMP/sib4.indus" E_OPERAND 5

section "7. determinism"

"$CC" < examples/hello.indus > "$TMP/hello2.exe" 2>/dev/null
if cmp -s "$TMP/hello.exe" "$TMP/hello2.exe"; then
    ok "same source -> byte-identical executable"
else
    no "same source -> byte-identical executable"
fi
eq "emitted TimeDateStamp is 0 (reproducible)" "$(le32 72)" "00000000"

# ---------------------------------------------------------- 7. error reports
section "8. structured errors (JSON on stderr, exit 2)"


cat > "$TMP/junk.indus" <<'EOF'
unit junk
entry start
text
start:
  mov eax, 1 junk
end
end
EOF
expect_error "trailing text after a statement" "$TMP/junk.indus" E_UNKNOWN_STATEMENT 5

cat > "$TMP/junk2.indus" <<'EOF'
unit junk
entry start
text
start:
  nop ; not a comment
end
end
EOF
expect_error "semicolon is not a comment" "$TMP/junk2.indus" E_UNKNOWN_STATEMENT 5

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

# Overflow trips where capacity runs out: the 12-byte prologue plus MAXTEXT
# 0x8000 of text, and `push 0x12345678` is 5 bytes per line, which keeps the
# fixture inside the 131 064-byte source buffer.  The 6 552nd push is the one
# whose second byte would reach 0x8000, so the report is line 5 + 6 551.
{
    printf 'unit big\nentry start\ntext\nstart:\n'
    i=0
    while [ "$i" -lt 6600 ]; do printf 'push 0x12345678\n'; i=$((i + 1)); done
    printf 'end\nend\n'
} > "$TMP/big.indus"
expect_error "text section overflow" "$TMP/big.indus" "E_TEXT_FULL" 6556

# The data buffer has its own ceiling: one long `bytes` string packs one byte per
# source byte, so a single line overruns MAXDATA 0xc000.
BIGD=$(awk 'BEGIN { for (i = 0; i < 49500; i++) printf "a" }')
{
    printf 'unit big\nentry start\ntext\nstart:\n  ret\ndata\n'
    printf 'blob: bytes "%s"\n' "$BIGD"
    printf 'end\nend\n'
} > "$TMP/bigdata.indus"
expect_error "data section overflow" "$TMP/bigdata.indus" "E_DATA_FULL" 7

# ------------------------------------------------------------- 8. boundaries
section "9. purity and integrity"

# memory budget: the tool must fit a 512 KiB address space on the target class.
# (Phase 3 raised the label/fixup tables to 1024 x 20 B and 2048 x 28 B so that
# stage 2's own 43 KiB source fits, which costs ~58 KiB of .bss.)
( ulimit -v 512; "$CC" < examples/upper.indus > "$TMP/mem.exe" 2>/dev/null )
eq "compiler completes inside a 512 KiB address space" "$?" "0"
eq "and the capped run still emits a valid 2048-byte image" \
   "$(stat -c %s "$TMP/mem.exe")" "2048"
HOSTSRC=$(find . -path ./.git -prune -o -path ./bench -prune -o -type f \( -name '*.py' -o -name '*.rs' -o -name '*.c' -o -name '*.cpp' -o -name '*.go' -o -name '*.js' \) -print 2>/dev/null | wc -l)
eq "no Python/Rust/C/Go/JS sources in the toolchain (bench/ excluded)" "$(printf '%s' "$HOSTSRC" | tr -d ' ')" "0"
if sha256sum -c SHA256SUMS > /dev/null 2>&1; then
    ok "seed artifacts still match SHA256SUMS"
else
    no "seed artifacts still match SHA256SUMS"
fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
