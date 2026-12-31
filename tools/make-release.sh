#!/bin/sh
# tools/make-release.sh -- build the release bundle from this tree.
#
# The bundle is everything a person needs to write an Indus program and turn it
# into a native executable, and nothing else: the two assemblers, the language
# compiler's source, one script that builds it, the examples, and the
# documentation.  No binutils, no C compiler, no Python, no installer; the
# bundle's own `verify.sh` checks that by running the toolchain with a PATH that
# contains nothing but the bundle.
#
#   sh tools/make-release.sh            # writes dist/indus-<version>/
#
# Toolchain purity: sh, coreutils, the Indus toolchain.

set -u
cd "$(dirname "$0")/.." || exit 1

VERSION=$(cat VERSION)
NAME=indus-$VERSION
DIST=dist/$NAME

[ -f bootstrap/indus ] || { echo "missing bootstrap/indus" >&2; exit 1; }
[ -f bootstrap/indus.exe ] || { echo "missing bootstrap/indus.exe" >&2; exit 1; }

rm -rf "$DIST"
mkdir -p "$DIST/bin" "$DIST/src" "$DIST/examples" "$DIST/docs" || exit 1

cp bootstrap/indus.exe		"$DIST/bin/indus.exe"
cp bootstrap/indus		"$DIST/bin/indus"
cp bootstrap/seed2.exe		"$DIST/bin/seed2.exe"
cp bootstrap/seed2		"$DIST/bin/seed2"
cp bootstrap/seed2.hex		"$DIST/bin/seed2.hex" 2>/dev/null || true
cp bootstrap/seed2.indus	"$DIST/src/seed2.indus" 2>/dev/null || true
cp stage3/lang.indus		"$DIST/src/lang.indus"
cp VERSION			"$DIST/VERSION"

for f in "$DIST"/bin/*; do chmod 755 "$f"; done

cp examples/lang/*.lang		"$DIST/examples/"
cp docs/LANGUAGE.md		"$DIST/docs/"
cp docs/QUICKSTART.md		"$DIST/docs/"
cp docs/RELEASE-1.0.md		"$DIST/docs/"
cp docs/ISA.md			"$DIST/docs/"
cp BENCHMARKS.md		"$DIST/docs/BENCHMARKS.md"

# build.sh: the one step between the bundle and a working compiler.  The
# assembler reads the compiler's source and writes an image; nothing on the host
# is used to build the compiler.  The ELF32 compiler is the same source with the
# one `target elf32` line the assembler allows directly after `unit`.
cat > "$DIST/build.sh" <<'EOS'
#!/bin/sh
# build.sh -- build the language compiler from src/lang.indus.
#
#   sh build.sh          -> build/lang.exe   (pe32: windows, xp)
#   sh build.sh elf      -> build/lang       (elf32: linux)
#
# src/lang.indus is the compiler, written in the assembly subset; bin/indus.exe
# (or bin/indus) assembles it.  No C compiler, no binutils, no make.
set -u
cd "$(dirname "$0")" || exit 1
mkdir -p build || exit 1
if [ "${1:-}" = "elf" ]; then
    ASM=bin/indus
    [ -x "$ASM" ] || ASM=bin/indus.exe
    sed '/^unit /a target elf32' src/lang.indus > build/lang.elf.indus || exit 1
    "$ASM" < build/lang.elf.indus > build/lang || exit 1
    chmod 755 build/lang
    echo "build/lang"
else
    ASM=bin/indus.exe
    [ -x "$ASM" ] || ASM=bin/indus
    "$ASM" < src/lang.indus > build/lang.exe || exit 1
    echo "build/lang.exe"
fi
EOS
chmod 755 "$DIST/build.sh"

# verify.sh: the bundle checks itself, with a PATH that holds no host toolchain.
# The only programs on that PATH are the ones the script itself needs to run --
# coreutils, each copied by name -- plus the bundle's own bin.  A binutils, a C
# compiler, a Python or a Node that found its way in would be an addition to the
# PATH, and there is none.
cat > "$DIST/verify.sh" <<'EOS'
#!/bin/sh
# verify.sh -- prove the bundle works without a host toolchain.
#
#   sh verify.sh
#
# It builds the language compiler (both containers), compiles a program,
# assembles it, and runs the ELF32 result.  The PATH is a directory of named
# coreutils plus the bundle's own bin/; there is no binutils, no C compiler, no
# Python and no Node on it.
set -u
cd "$(dirname "$0")" || exit 1
HERE=$(pwd)
mkdir -p build || exit 1
PATHDIR="$HERE/build/path"
mkdir -p "$PATHDIR" || exit 1
for t in mkdir cat chmod ls cp rm sed tr od; do
    p=$(command -v "$t" 2>/dev/null) || continue
    cp "$p" "$PATHDIR/$t" 2>/dev/null || ln -sf "$p" "$PATHDIR/$t" 2>/dev/null
done
PATH="$HERE/bin:$PATHDIR"
export PATH
printf 'PATH=%s\n' "$PATH"

ASM=bin/indus
[ -x "$ASM" ] || ASM=bin/indus.exe
[ -x "$ASM" ] || { echo "no assembler in bin/" >&2; exit 1; }

# the compiler, both containers, from the one source
"$ASM" < src/lang.indus > build/lang.exe || { echo "cannot assemble the pe32 compiler" >&2; exit 1; }
sed '/^unit /a target elf32' src/lang.indus > build/lang.elf.indus || exit 1
"$ASM" < build/lang.elf.indus > build/lang || { echo "cannot assemble the elf32 compiler" >&2; exit 1; }
chmod 755 build/lang
echo "assembled build/lang.exe (pe32) and build/lang (elf32)"

# the compiler that runs here
CC=build/lang
./"$CC" < /dev/null > /dev/null 2>&1 || CC=build/lang.exe

cat > build/probe.lang <<'EOF'
let n = 4;
let a[n];
a[0] = 7;
a[1] = 35;
print a[0] + a[1];
print len(a);
EOF

"$CC" < build/probe.lang > build/probe.indus || { echo "compile failed" >&2; exit 1; }
"$ASM" < build/probe.indus > build/probe.exe || { echo "pe32 assemble failed" >&2; exit 1; }
echo "pe32:  build/probe.exe (run it on windows, or under the project's pe_loader)"

# a second program for the string side: the two pools are 16 KiB each and the
# assembler's written-data ceiling is 32 768 bytes, so one program may use one
# of them (docs/RELEASE-1.0.md names the limit)
cat > build/probe2.lang <<'EOF'
let tag = "indus " + "1.0.0-rc1";
print tag;
print len(tag);
EOF
"$CC" < build/probe2.lang > build/probe2.indus || { echo "string compile failed" >&2; exit 1; }
"$ASM" < build/probe2.indus > build/probe2.exe || { echo "string assemble failed" >&2; exit 1; }

{ printf 'target linux;\n'; cat build/probe.lang; } > build/probe.el.lang
"$CC" < build/probe.el.lang > build/probe.el.indus || { echo "elf compile failed" >&2; exit 1; }
"$ASM" < build/probe.el.indus > build/probe.elf || { echo "elf assemble failed" >&2; exit 1; }
chmod 755 build/probe.elf
echo "elf32:"
./build/probe.elf
EOS
chmod 755 "$DIST/verify.sh"

cp docs/QUICKSTART.md "$DIST/README.md"

# the bundle's own manifest, computed last so it covers every file in it
( cd "$DIST" && find . -type f ! -name SHA256SUMS | sed 's|^\./||' | sort | xargs sha256sum > SHA256SUMS )

printf '%s\n' "$DIST"
du -sk "$DIST" | awk '{print $1 " KiB"}'
