#!/bin/sh
# elf-core.sh -- print what an ELF32 image *does*, and nothing else.
#
# Why this exists
#   Three suites rebuild compiler/indus with `as` and `ld` and check that the
#   result is the binary the repository ships.  Comparing the whole file is
#   exact only on the toolchain that produced the shipped copy: the link writes
#   the *input object's* name into .symtab's STT_FILE entry, so the same source
#   assembled from a different path, or by a binutils whose `as`/`ld` emit a
#   different set of non-allocated sections (.comment, .note.*, a .riscv-style
#   attribute note), produces a different file that is still the same program.
#
#   So the rebuild checks compare this dump instead of the raw bytes:
#
#     entry            the entry point, relative to the .text address, which is
#                      the only thing the loader gives to the program
#     ph               every program header (type, offset, vaddr, sizes, flags)
#     sec              every SHF_ALLOC section: name, address, size, and the
#                      SHA-256 of its bytes (NOBITS sections carry no bytes)
#
#   and then, when the two files do differ byte for byte, one more line per
#   non-allocated section so a test can prove that the difference is metadata:
#
#     meta             name, offset, size, flags, type
#
#   A difference in .text, .rodata, .bss, the entry or the segments fails.  A
#   difference in a symbol table, a string table or a comment does not, and the
#   metadata lines are there so that a run can say so out loud instead of
#   quietly tolerating it.
#
# Usage: sh tools/elf-core.sh <file.elf>
#        sh tools/elf-core.sh --same <a> <b>
#
#   --same exits 0 when the two dumps agree on everything above the `meta`
#   lines, and 1 (printing the lines that differ) when they do not.
#
# Exit:  0 on a dump, 2 when the file is not an ELF32 image this script reads.
#
# Toolchain purity: sh, od, awk, sha256sum, dd.

set -u

if [ "${1:-}" = "--same" ]; then
    a=${2:?usage: elf-core.sh --same <a> <b>}
    b=${3:?usage: elf-core.sh --same <a> <b>}
    tmpa=${TMPDIR:-/tmp}/elfcore.a.$$
    tmpb=${TMPDIR:-/tmp}/elfcore.b.$$
    sh "$0" "$a" 2>/dev/null | grep -v '^meta ' > "$tmpa"
    sh "$0" "$b" 2>/dev/null | grep -v '^meta ' > "$tmpb"
    if [ ! -s "$tmpa" ] || [ ! -s "$tmpb" ]; then rm -f "$tmpa" "$tmpb"; exit 2; fi
    if cmp -s "$tmpa" "$tmpb"; then
        rm -f "$tmpa" "$tmpb"
        exit 0
    fi
    diff "$tmpa" "$tmpb" | sed -n 's/^[<>] //p' | head -6
    rm -f "$tmpa" "$tmpb"
    exit 1
fi

f=${1:?usage: elf-core.sh <file.elf>}
[ -f "$f" ] || { echo "elf-core: no such file: $f" >&2; exit 2; }

od -An -v -tu1 "$f" | awk -v file="$f" '
function u8(o)   { return b[o] }
function u16(o)  { return b[o] + b[o + 1] * 256 }
function u32(o)  { return b[o] + b[o + 1] * 256 + b[o + 2] * 65536 + b[o + 3] * 16777216 }
function hex(v,  i, s) {
    s = ""
    for (i = 0; i < 8; i++) {
        s = substr("0123456789abcdef", (v % 16) + 1, 1) s
        v = int(v / 16)
    }
    return s
}
function cstr(o,   s, c) {
    s = ""
    while (1) {
        c = b[o]
        if (c == 0 || c == "") return s
        s = s sprintf("%c", c)
        o++
    }
}
{ for (i = 1; i <= NF; i++) b[n++] = $i + 0 }

END {
    if (n < 52) { print "elf-core: truncated" > "/dev/stderr"; exit 2 }
    if (u8(0) != 127 || u8(1) != 69 || u8(2) != 76 || u8(3) != 70) {
        print "elf-core: not an ELF file" > "/dev/stderr"; exit 2
    }
    if (u8(4) != 1) { print "elf-core: not ELF32" > "/dev/stderr"; exit 2 }

    entry = u32(24); phoff = u32(28); shoff = u32(32)
    phentsize = u16(42); phnum = u16(44)
    shentsize = u16(46); shnum = u16(48); shstrndx = u16(50)

    # the section header string table, read out of the byte array
    soff = shoff + shstrndx * shentsize
    stoff = u32(soff + 16); stsize = u32(soff + 20)

    # the .text address, so the entry point can be stated as an offset into it
    textaddr = 0
    for (i = 0; i < shnum; i++) {
        o = shoff + i * shentsize
        if (cstr(stoff + u32(o)) == ".text") textaddr = u32(o + 12)
    }
    printf "entry %s\n", hex(entry - textaddr)

    for (i = 0; i < phnum; i++) {
        o = phoff + i * phentsize
        printf "ph %s %s %s %s %s %s\n", hex(u32(o)), hex(u32(o + 4)), hex(u32(o + 8)), \
            hex(u32(o + 16)), hex(u32(o + 20)), hex(u32(o + 24))
    }

    for (i = 0; i < shnum; i++) {
        o = shoff + i * shentsize
        nm = cstr(stoff + u32(o))
        ty = u32(o + 4)
        fl = u32(o + 8)
        ad = u32(o + 12)
        of = u32(o + 16)
        sz = u32(o + 20)
        if (int(fl / 2) % 2 == 1) {          # SHF_ALLOC
            if (ty == 8) {                       # SHT_NOBITS: no bytes on disk
                printf "sec %s %s %s NOBITS\n", nm, hex(ad), hex(sz)
            } else {
                cmd = "dd if=\"" file "\" bs=1 skip=" of " count=" sz " 2>/dev/null | sha256sum"
                cmd | getline h
                close(cmd)
                split(h, hv, " ")
                printf "sec %s %s %s %s\n", nm, hex(ad), hex(sz), hv[1]
            }
        } else {
            printf "meta %s %s %s %s %s\n", nm, hex(of), hex(sz), hex(fl), hex(ty)
        }
    }
    exit 0
}'
