#!/bin/sh
# mk-elf-src.sh -- an Indus source with the elf32 target line inserted.
#
# The compiler's source is one file. The PE32 image is built from it as it
# stands (no target line means pe32, the default); the ELF32 image is built from
# it with `target elf32` inserted directly after the `unit` line, which is the
# only place the directive is allowed. The two sources differ by exactly one
# line -- tests/phase7.sh checks that -- and each compiler builds both.
#
#   ./tools/mk-elf-src.sh > /tmp/compiler.elf32.indus
#   ./tools/mk-elf-src.sh stage1/compiler.indus > /tmp/stage1.elf32.indus
#   ./tools/mk-elf-src.sh bootstrap/seed2.indus > /tmp/seed2.elf32.indus
#
set -e
cd "$(dirname "$0")/.."
f=${1:-stage2/compiler.indus}
sed '/^unit /a target elf32' "$f"
