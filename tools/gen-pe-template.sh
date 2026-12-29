#!/bin/sh
# Regenerate compiler/pe_template.inc from seed.exe.
#
# Stage 1 emits PE32 files by reusing the *proven* container: seed.exe's 512-byte
# header (both headers + section table) and its 512-byte .idata import blob. Only
# the entry point and .text VirtualSize are patched, so every emitted executable
# inherits a header layout that Phase 0 already validated byte for byte.
#
# Data generation only: od + awk, no compiler, no host language.
set -eu
cd "$(dirname "$0")/.." || exit 1

out=${1:-compiler/pe_template.inc}
tmp=$out.tmp

{
    printf '/* GENERATED from seed.exe by tools/gen-pe-template.sh -- do not edit.\n'
    printf '   pe_header: seed.exe bytes 0x000..0x1FF (DOS+NT headers, section table)\n'
    printf '   pe_idata:  seed.exe bytes 0x400..0x5FF (.idata: 3 imports, KERNEL32) */\n'
    printf '    .section .rodata\n'
    printf '    .globl pe_header\npe_header:\n'

    od -An -tx1 -v -j 0 -N 512 seed.exe | awk '
        { for (i = 1; i <= NF; i++) { printf "    .byte 0x%s\n", $i } }'

    printf '    .globl pe_idata\npe_idata:\n'
    od -An -tx1 -v -j 1024 -N 512 seed.exe | awk '
        { for (i = 1; i <= NF; i++) { printf "    .byte 0x%s\n", $i } }'
} > "$tmp"

mv "$tmp" "$out"
printf 'wrote %s (%s bytes)\n' "$out" "$(wc -c < "$out")"
