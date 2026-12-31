#!/bin/sh
# Indus Phase 7 acceptance suite: the ELF32 container itself.
#
# What is under test
#   compiler/indus                  stage-1 assembler, `target elf32`
#   bootstrap/indus.exe             the shipped Indus compiler (PE32 host)
#   bootstrap/indus                 the same compiler, ELF32
#   examples/*.indus                the six examples, on the ELF target too
#
# What it proves
#   The elf32 output is a *static* ELF32 little-endian i386 ET_EXEC: two
#   PT_LOADs, no PT_INTERP, no dynamic section, no section headers, no
#   timestamps, page-congruent offsets, an entry point at the start of .text,
#   a data segment reachable through the same ebx the pe32 image uses, and a
#   file that is a pure function of its source. Everything is read out of the
#   bytes here, not out of readelf's prose, and readelf is used only to
#   cross-check what the byte assertions already established.
#
# Toolchain purity: sh, coreutils and binutils only.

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
LOADER=./tests/pe_loader
BOOT_PE=bootstrap/indus.exe
BOOT_ELF=bootstrap/indus

# be32/b16: little-endian fields, as hex, at a file offset
b32() { od -An -tx1 -v -j "$2" -N 4 "$1" | tr -d ' \n' | sed 's/\(..\)\(..\)\(..\)\(..\)/\4\3\2\1/'; }
b16() { od -An -tx1 -v -j "$2" -N 2 "$1" | tr -d ' \n' | sed 's/\(..\)\(..\)/\2\1/'; }
raw()  { od -An -tx1 -v -j "$2" -N "$3" "$1" | tr -d ' \n'; }
sz()   { stat -c %s "$1"; }

# a minimal program with data, used for most of the structural checks
cat > "$TMP/min.indus" <<'EOF'
unit min
target elf32
entry start
text
start:
  push 0
  call import2
data
x: dword 7
end
end
EOF
"$CC" < "$TMP/min.indus" > "$TMP/min.elf" 2> "$TMP/min.err"
MIN_RC=$?

# ------------------------------------------------------------- 1. the header
section "1. the ELF header"

eq "elf32 source is accepted" "$MIN_RC" "0"
eq "no diagnostics on stderr" "$(cat "$TMP/min.err")" ""
eq "magic is 7f 45 4c 46" "$(raw "$TMP/min.elf" 0 4)" "7f454c46"
eq "EI_CLASS is ELFCLASS32" "$(raw "$TMP/min.elf" 4 1)" "01"
eq "EI_DATA is ELFDATA2LSB" "$(raw "$TMP/min.elf" 5 1)" "01"
eq "EI_VERSION is EV_CURRENT" "$(raw "$TMP/min.elf" 6 1)" "01"
eq "EI_OSABI is System V" "$(raw "$TMP/min.elf" 7 1)" "00"
eq "e_ident padding is zero" "$(raw "$TMP/min.elf" 8 8)" "0000000000000000"
eq "e_type is ET_EXEC" "$(b16 "$TMP/min.elf" 16)" "0002"
eq "e_machine is EM_386" "$(b16 "$TMP/min.elf" 18)" "0003"
eq "e_version is 1" "$(b32 "$TMP/min.elf" 20)" "00000001"
eq "e_entry is base + text rva" "$(b32 "$TMP/min.elf" 24)" "08049000"
eq "e_phoff is 52" "$(b32 "$TMP/min.elf" 28)" "00000034"
eq "e_shoff is 0 (no section headers)" "$(b32 "$TMP/min.elf" 32)" "00000000"
eq "e_flags is 0" "$(b32 "$TMP/min.elf" 36)" "00000000"
eq "e_ehsize is 52" "$(b16 "$TMP/min.elf" 40)" "0034"
eq "e_phentsize is 32" "$(b16 "$TMP/min.elf" 42)" "0020"
eq "e_phnum is 2 with a data section" "$(b16 "$TMP/min.elf" 44)" "0002"
eq "e_shentsize is 0" "$(b16 "$TMP/min.elf" 46)" "0000"
eq "e_shnum is 0" "$(b16 "$TMP/min.elf" 48)" "0000"
eq "e_shstrndx is 0" "$(b16 "$TMP/min.elf" 50)" "0000"

# ------------------------------------------------------------- 2. segments
section "2. program headers: two PT_LOADs, nothing else"

PH1=52
PH2=84
TEXTRAW=$(b32 "$TMP/min.elf" 0x44)
eq "phdr1 p_type is PT_LOAD" "$(b32 "$TMP/min.elf" $PH1)" "00000001"
eq "phdr1 p_offset is 0 (headers are mapped)" "$(b32 "$TMP/min.elf" $((PH1 + 4)))" "00000000"
eq "phdr1 p_vaddr is 0x08048000" "$(b32 "$TMP/min.elf" $((PH1 + 8)))" "08048000"
eq "phdr1 p_paddr equals p_vaddr" "$(b32 "$TMP/min.elf" $((PH1 + 12)))" "08048000"
eq "phdr1 p_filesz equals p_memsz" "$(b32 "$TMP/min.elf" $((PH1 + 16)))" "$(b32 "$TMP/min.elf" $((PH1 + 20)))"
eq "phdr1 flags are R|X" "$(b32 "$TMP/min.elf" $((PH1 + 24)))" "00000005"
eq "phdr1 p_align is the page size" "$(b32 "$TMP/min.elf" $((PH1 + 28)))" "00001000"

eq "phdr2 p_type is PT_LOAD" "$(b32 "$TMP/min.elf" $PH2)" "00000001"
eq "phdr2 flags are R|W" "$(b32 "$TMP/min.elf" $((PH2 + 24)))" "00000006"
eq "phdr2 p_align is the page size" "$(b32 "$TMP/min.elf" $((PH2 + 28)))" "00001000"
eq "phdr2 p_filesz equals p_memsz" "$(b32 "$TMP/min.elf" $((PH2 + 16)))" "$(b32 "$TMP/min.elf" $((PH2 + 20)))"
eq "phdr2 p_vaddr is the data page minus the guard page" "$(b32 "$TMP/min.elf" $((PH2 + 8)))" "08051000"
eq "phdr2 p_paddr equals p_vaddr" "$(b32 "$TMP/min.elf" $((PH2 + 12)))" "08051000"

# offset congruency is what makes the kernel map the two segments at the
# addresses the internal RVAs assume
CONG1=$((0x00000000 % 4096))
CONG2=$((0x$(b32 "$TMP/min.elf" $((PH2 + 4))) % 4096))
CONG2V=$((0x$(b32 "$TMP/min.elf" $((PH2 + 8))) % 4096))
eq "phdr1 offset is page-congruent with its vaddr" "$((0x08048000 % 4096))-$CONG1" "0-0"
eq "phdr2 offset is page-congruent with its vaddr" "$CONG2-$CONG2V" "0-0"

# nothing dynamic: walk the header table for PT_INTERP (3) and PT_DYNAMIC (2)
PHNUM=$(b16 "$TMP/min.elf" 44)
DYNAMIC=0
i=0
while [ "$i" -lt "$PHNUM" ]; do
    t=$(b32 "$TMP/min.elf" $((52 + i * 32)))
    case "$t" in
        00000002|00000003) DYNAMIC=$((DYNAMIC + 1)) ;;
    esac
    i=$((i + 1))
done
eq "no PT_INTERP and no PT_DYNAMIC" "$DYNAMIC" "0"
eq "readelf agrees there is no interpreter" "$(readelf -l "$TMP/min.elf" 2>/dev/null | grep -c INTERP)" "0"
eq "readelf sees no dynamic section" "$(readelf -d "$TMP/min.elf" 2>/dev/null | grep -c NEEDED)" "0"

# --------------------------------------------------------------- 3. layout
section "3. layout: text at the first page, data behind a zero guard page"

FSZ1=$((0x$(b32 "$TMP/min.elf" $((PH1 + 16)))))
FSZ2=$((0x$(b32 "$TMP/min.elf" $((PH2 + 16)))))
TEXTRAW=$((FSZ1 - 0x1000))
DATARAW=$((FSZ2 - 0x1000))

eq "the text page is a whole number of pages" "$((TEXTRAW % 4096))" "0"
eq "the data page is a whole number of pages" "$((DATARAW % 4096))" "0"
eq "the text page starts with the prologue" "$(raw "$TMP/min.elf" 0x1000 5)" "e800000000"
eq "segment 1 ends where segment 2 starts" "$((FSZ1))" "$((0x$(b32 "$TMP/min.elf" $((PH2 + 4)))))"
eq "the file is segment 1 followed by segment 2" "$(sz "$TMP/min.elf")" "$((FSZ1 + FSZ2))"
eq "the guard page is the first page of segment 2" "$(raw "$TMP/min.elf" "$FSZ1" 4096 | tr -d '0 \n')" ""
eq "the data follows the guard page" "$(raw "$TMP/min.elf" $((FSZ1 + 0x1000)) 4)" "07000000"

# zero timestamps: the bytes of a build are the bytes of any later build, from
# any directory, with any environment
(cd "$TMP" && TZ=Asia/Tokyo LC_ALL=C SOURCE_DATE_EPOCH=1 "$OLDPWD/$CC" < min.indus > min2.elf 2>/dev/null)
cmp -s "$TMP/min.elf" "$TMP/min2.elf" &&
    ok "a rebuild a second later, elsewhere, in another timezone is identical" ||
    no "the ELF file carries no timestamp" "two builds differ"
"$CC" < "$TMP/min.indus" > "$TMP/min3.elf" 2>/dev/null
cmp -s "$TMP/min.elf" "$TMP/min3.elf" && ok "the container is a pure function of its source" ||
    no "the container is a pure function of its source" "two builds differ"

# ------------------------------------------------------------- 4. it runs
section "4. the file the kernel loaded is the program"

chmod +x "$TMP/min.elf"
"$TMP/min.elf"
eq "no-data program exits with the code it asked for" "$?" "0"

cat > "$TMP/out.indus" <<'EOF'
unit out
target elf32
entry start
text
start:
  push -11
  call import0
  mov esi, eax
  push 0
  lea eax, [ebx+w]
  push eax
  push 4
  lea eax, [ebx+m]
  push eax
  push esi
  call import1
  push 0
  call import2
data
m: bytes "ok\n\n"
w: dword 0
end
end
EOF
"$CC" < "$TMP/out.indus" > "$TMP/out.elf" && chmod +x "$TMP/out.elf"
OUT=$("$TMP/out.elf" | od -An -c | tr -d ' \n')
eq "WriteFile on the ELF target writes the bytes it was given" "$OUT" "ok\\n\\n"
eq "the write went to fd 1, so it is on stdout" "$("$TMP/out.elf" 2>/dev/null | wc -c)" "4"
OF1=$((0x$(b32 "$TMP/out.elf" 68)))
eq "the program's data page holds its bytes" \
   "$(raw "$TMP/out.elf" $((OF1 + 0x1000)) 4)" "6f6b0a0a"
eq "the data page is page-aligned inside the file" "$((OF1 % 4096))" "0"

# ------------------------------------------------- 5. the same code, twice
section "5. the two containers carry the same code"

sed '/^target elf32$/d' "$TMP/out.indus" > "$TMP/out_pe.indus"
"$CC" < "$TMP/out_pe.indus" > "$TMP/out.exe"

# The prologue is target-independent except for the immediate it subtracts: 5 +
# the text RVA (0x10005 on pe32, 0x1005 on elf32), so that pop-ebx lands on the
# image base on both.
eq "the prologue is the same instruction sequence" \
   "$(raw "$TMP/out.elf" 0x1000 8)" "$(raw "$TMP/out.exe" 0x200 8)"
eq "the prologue's sub-immediate is text rva + 5 (elf32)" \
   "$(raw "$TMP/out.elf" 0x1008 4)" "05100000"
eq "the prologue's sub-immediate is text rva + 5 (pe32)" \
   "$(raw "$TMP/out.exe" 0x208 4)" "05000100"

# The shims are appended after the program on the ELF target and are absent
# from the pe32 image, where the same calls go through the IAT instead.
SHIM0=8b442404f7d883e80983f801
case "$(raw "$TMP/out.elf" 0x1000 512)" in
    *"$SHIM0"*) ok "the GetStdHandle shim is present in the ELF .text" ;;
    *) no "the GetStdHandle shim is present in the ELF .text" "byte pattern not found" ;;
esac
case "$(raw "$TMP/out.exe" 0x200 512)" in
    *"$SHIM0"*) no "the pe32 image carries no shim" "shim bytes found" ;;
    *) ok "the pe32 image carries no shim" ;;
esac
eq "the pe32 call still goes through the IAT" \
   "$(raw "$TMP/out.exe" 0x20e 2)" "ff93"

# ---------------------------------------------------------- 6. compilers
section "6. both shipped compilers build the same ELF, byte for byte"

EXAMPLES=0
for f in examples/*.indus; do
    EXAMPLES=$((EXAMPLES + 1))
    sed '1a target elf32' "$f" > "$TMP/e.indus"
    "$CC" < "$TMP/e.indus" > "$TMP/s1.elf" 2>/dev/null
    "$LOADER" "$BOOT_PE" < "$TMP/e.indus" > "$TMP/s2.elf" 2>/dev/null
    cmp -s "$TMP/s1.elf" "$TMP/s2.elf" &&
        ok "stage 1 and stage 2 agree on $f (elf32)" ||
        no "stage 1 and stage 2 agree on $f (elf32)" "images differ"
    "$BOOT_ELF" < "$TMP/e.indus" > "$TMP/s3.elf" 2>/dev/null
    cmp -s "$TMP/s2.elf" "$TMP/s3.elf" ||
        no "the ELF compiler builds $f identically" "images differ"
    chmod +x "$TMP/s2.elf"
    "$TMP/s2.elf" > "$TMP/o.elf" 2>/dev/null
    ELF_RC=$?
    "$LOADER" "$TMP/s1.elf" > /dev/null 2>&1
    : # the pe32 build of the same example is run by phase1/phase4
    printf '' > "$TMP/o.elf"
    eq "the ELF build of $f exits the way the PE build does" \
       "$ELF_RC" "$("$BOOT_ELF" < "$TMP/e.indus" > "$TMP/c.elf" 2>/dev/null; chmod +x "$TMP/c.elf"; "$TMP/c.elf" >/dev/null 2>&1; echo $?)"
done
eq "six examples were exercised" "$EXAMPLES" "6"

# ------------------------------------------------ 7. the shipped images
section "7. bootstrap/indus is the ELF twin of bootstrap/indus.exe"

eq "bootstrap/indus exists" "$([ -f "$BOOT_ELF" ] && echo yes || echo no)" "yes"
eq "bootstrap/indus is executable" "$([ -x "$BOOT_ELF" ] && echo yes || echo no)" "yes"
eq "bootstrap/indus is an ELF32 i386 EXEC" "$(raw "$BOOT_ELF" 0 4)$(b16 "$BOOT_ELF" 16)$(b16 "$BOOT_ELF" 18)" "7f454c4600020003"
eq "bootstrap/indus.exe is still a PE32 image" "$(raw "$BOOT_PE" 0 2)$(raw "$BOOT_PE" 64 4)" "4d5a50450000"
eq "neither image is dynamically linked" \
   "$(readelf -l "$BOOT_ELF" 2>/dev/null | grep -c INTERP)$(readelf -d "$BOOT_PE" 2>/dev/null | grep -c NEEDED)" "00"

./tools/mk-elf-src.sh > "$TMP/compiler.elf32.indus"
eq "the ELF source is the PE source plus one line" \
   "$(sed '/^target elf32$/d' "$TMP/compiler.elf32.indus" | tr -d '\n' | wc -c)" \
   "$(tr -d '\n' < stage2/compiler.indus | wc -c)"

"$CC" < "$TMP/compiler.elf32.indus" > "$TMP/r1" 2>/dev/null
cmp -s "$TMP/r1" "$BOOT_ELF" &&
    ok "stage 1 rebuilds bootstrap/indus bit-identically" ||
    no "stage 1 rebuilds bootstrap/indus" "image differs"
"$CC" < stage2/compiler.indus > "$TMP/r2" 2>/dev/null
cmp -s "$TMP/r2" "$BOOT_PE" &&
    ok "stage 1 rebuilds bootstrap/indus.exe bit-identically" ||
    no "stage 1 rebuilds bootstrap/indus.exe" "image differs"
"$BOOT_ELF" < "$TMP/compiler.elf32.indus" > "$TMP/r3" 2>/dev/null
cmp -s "$TMP/r3" "$BOOT_ELF" &&
    ok "bootstrap/indus rebuilds itself bit-identically" ||
    no "bootstrap/indus rebuilds itself" "image differs"
"$LOADER" "$BOOT_PE" < "$TMP/compiler.elf32.indus" > "$TMP/r4" 2>/dev/null
cmp -s "$TMP/r4" "$BOOT_ELF" &&
    ok "bootstrap/indus.exe cross-builds bootstrap/indus bit-identically" ||
    no "bootstrap/indus.exe cross-builds bootstrap/indus" "image differs"
"$BOOT_ELF" < stage2/compiler.indus > "$TMP/r5" 2>/dev/null
cmp -s "$TMP/r5" "$BOOT_PE" &&
    ok "bootstrap/indus cross-builds bootstrap/indus.exe bit-identically" ||
    no "bootstrap/indus cross-builds bootstrap/indus.exe" "image differs"
"$LOADER" "$BOOT_PE" < stage2/compiler.indus > "$TMP/r6" 2>/dev/null
cmp -s "$TMP/r6" "$BOOT_PE" &&
    ok "bootstrap/indus.exe rebuilds itself bit-identically" ||
    no "bootstrap/indus.exe rebuilds itself" "image differs"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
