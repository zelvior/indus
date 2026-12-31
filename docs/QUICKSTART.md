<img src="assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

# Quick start

Indus 1.0.0-rc1 builds 32-bit native executables from `.lang` source with its
own toolchain: no binutils, no C compiler, no Python, no installer, no network.
The bundle is a few hundred kilobytes and the whole pipeline is two commands.

## Get the bundle

```sh
sh tools/make-release.sh          # in the repository
# -> dist/indus-1.0.0-rc1/       bin/ src/ examples/ docs/ build.sh verify.sh
```

Everything below runs from inside that directory.

## Check that it works, with nothing else on the PATH

```sh
sh verify.sh
```

`verify.sh` sets `PATH` to the bundle's own `bin/` and does the whole pipeline:
it builds the language compiler, compiles a program, assembles it, and runs the
ELF32 result. If any step needed a host tool, it would fail here.

## Build the compiler (once)

```sh
sh build.sh          # -> build/lang.exe   pe32, for Windows and XP
sh build.sh elf      # -> build/lang       elf32, for Linux
```

`bin/indus.exe` (or `bin/indus` on Linux) is the assembler: it reads the
compiler's source (`src/lang.indus`) and writes the compiler's image. Nothing on
the host is involved in building the compiler.

## Compile and run a program

```sh
cat > hello.lang <<'EOF'
print "hello";
EOF

build/lang.exe < hello.lang > hello.indus      # language -> assembly
bin/indus.exe  < hello.indus > hello.exe       # assembly -> pe32
```

`hello.exe` is a native PE32 image: it runs on Windows and, as far as this
release can claim, on Windows XP SP3 (see `docs/RELEASE-1.0.md` — the XP run is
still pending). On Linux the same source becomes a native ELF32 binary with no
loader at all:

```sh
{ printf 'target linux;\n'; cat hello.lang; } > hello.el.lang
build/lang    < hello.el.lang > hello.el.indus
bin/indus     < hello.el.indus > hello
chmod +x hello
./hello
```

Both containers produce the same bytes on stdout and the same exit status for
every program in `examples/`; that is what `tests/phase7.sh` compares.

## The examples

```sh
ls examples/          # hello primes fib sort strings squares sum collatz
for f in examples/*.lang; do
    build/lang.exe < "$f" > /tmp/x.indus && bin/indus.exe < /tmp/x.indus > /tmp/x.exe
    echo "--- $f"
done
```

`examples/sort.lang` is the one to read first: it is a bubble sort over a
static array, with functions, loops and an array passed to a function.

## What a program looks like

```indus
fn fib(n) {
  if n < 2 {
    return n;
  }
  return fib(n - 1) + fib(n - 2);
}

let n = 4;
let squares[n];          # runtime sized: the block comes from the pool
let i = 0;
while i < n {
  squares[i] = i * i;
  i = i + 1;
}

let tag = "indus " + "1.0.0-rc1";
print fib(10);
print len(squares);
print squares[3];
print tag;
```

`docs/LANGUAGE.md` is the reference: statements, kinds, arrays, strings, every
diagnostic, and what is deliberately missing in this release candidate.

## Where things are

| path | what |
|---|---|
| `bin/indus.exe` | the assembler, PE32 (Windows, XP) |
| `bin/indus` | the assembler, ELF32 (Linux) |
| `bin/seed2.exe`, `bin/seed2` | the 2 KiB seed assembler, for rebuilding the toolchain from nothing |
| `src/lang.indus` | the language compiler's source, in Indus |
| `src/seed2.indus` | the seed's source |
| `docs/LANGUAGE.md` | the language reference |
| `docs/RELEASE-1.0.md` | what this release does and does not claim |
| `docs/ISA.md` | the 29-mnemonic instruction set |
| `docs/BENCHMARKS.md` | measured speed against gcc, Python and Node |

## Exit codes

`0` success, `1..255` what `exit n;` asked for, `2` the compiler refused the
source (one line of JSON on stderr), `3` array index out of bounds, `4` the
runtime pool is exhausted, `5` the string pool is exhausted.
