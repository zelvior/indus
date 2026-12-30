#!/bin/sh
# mk-elf-src.sh -- stage2/compiler.indus with the elf32 target line.
#
# The compiler's source is one file. The PE32 image is built from it as it
# stands (no target line means pe32, the default); the ELF32 image is built from
# it with `target elf32` inserted directly after the `unit` line, which is the
# only place the directive is allowed. The two sources differ by exactly one
# line -- tests/phase7.sh checks that -- and each compiler builds both.
#
#   ./tools/mk-elf-src.sh > /tmp/compiler.elf32.indus
#
set -e
cd "$(dirname "$0")/.."
sed '/^unit /a target elf32' stage2/compiler.indus
