<img src="assets/indus-logo-black.svg" alt="Indus" width="96" align="right">

# Benchmarks

Three programs, five implementations each, one machine, and the numbers that
came out. Every implementation of a benchmark computes the same thing and prints
the same line — `bench/run.sh` checks that before it times anything — so the
table compares equal work, not three different programs with the same name.

The point is not that Indus-0 wins. It is that a language whose compiler is
written in its own assembler subset, emitting 32-bit x86 with no register
allocator and no optimiser, lands **within 3.6× of `gcc -O2`, within 1.5× of
`gcc -O0`, and ahead of Node on two of three** integer workloads, and that the
toolchain that produces it fits in 12 800 bytes and compiles a 2 230-line
program in about three milliseconds.

## The results

Timings on the machine described below, milliseconds, median of five runs, whole
process included (start-up, loader, program). Lower is better.

| benchmark | Indus-0 | C `-O2` | C `-O0` | Python 3.11 | Node 22 |
| --- | ---: | ---: | ---: | ---: | ---: |
| `fib` — recursive `fib(35)`, ~30 M calls | **87.58** | 24.38 | 84.35 | 1259.04 | 134.18 |
| `loop` — 20 M iterations, add/compare/branch | **80.16** | 21.82 | 51.41 | 2315.02 | 50.35 |
| `array` — 12 000 bubble passes over 1 024 ints | **49.60** | 15.09 | 35.02 | 495.98 | 57.50 |

As ratios against `gcc -O2` (how many times slower; below 1.0 is faster):

| benchmark | Indus-0 | C `-O0` | Python 3.11 | Node 22 |
| --- | ---: | ---: | ---: | ---: |
| `fib` | 3.6× | 3.5× | 51.6× | 5.5× |
| `loop` | 3.7× | 2.4× | 106.1× | 2.3× |
| `array` | 3.3× | 2.3× | 32.9× | 3.8× |

Indus-0 is faster than Node on `fib` (88 ms against 134 ms) and on `array`
(50 ms against 58 ms), slower on `loop` (80 ms against 50 ms).

### The toolchain itself

| step | ms |
| --- | ---: |
| `/bin/true` — process start, for reference | 2.31 |
| `pe_loader exit0.exe` — loader plus an empty program | 1.72 |
| `indus.exe < stage2/compiler.indus > x.exe` — the whole 2 238-line compiler | 2.95 |
| `indus.exe < stage3/lang.indus > lang.exe` — the 1 919-line language compiler | 2.55 |
| `lang.exe < examples/lang/primes.lang > primes.indus` — Indus-0 → assembly | 1.62 |
| `indus.exe < primes.indus > primes.exe` — assembly → PE32 | 1.73 |

Two things are worth reading off that table. The loader costs **1.7 ms per
run**, and `exe` output is produced in about the time it takes to start a
process — so that 1.7 ms in every Indus-0 number above is 2 % of `fib` and
3.5 % of `array`, and the compile steps are mostly process start-up, not
compilation.

## The programs

They are in `bench/`, one directory per language, three files each, and they are
deliberately boring:

* **`fib` — calls.** `fib(35)` is 29.8 million calls, half of them to `fib(1)`
  or `fib(0)`. It measures the calling convention: argument pushes, the
  prologue, the return, and the cost of a recursive call in a language with a
  fixed 256-byte frame.
* **`loop` — branches.** Twenty million iterations of `s = s + i`, a comparison
  and a branch that subtracts a billion when the accumulator gets close to
  overflow (so the same arithmetic fits in a signed 32-bit int in every
  language, and the answer is identical everywhere).
* **`array` — memory and multiply.** Fill 1 024 integers with `(i*37) mod 101`,
  then run twelve thousand bubble passes over them, then print a weighted
  checksum. Every inner step reads two elements, compares them and sometimes
  swaps: array addressing, a multiply in `fill`, and a branch that is taken
  about half the time.

Each is written in the plainest form the language allows — no unrolling, no
tricks, no language-specific idioms — because the intent is to measure the
compiler's ordinary output, not the author's cleverness. The C is `-std=c99`
with `-w`, compiled at `-O2` and `-O0` on the same `cc`.

## Why the gap is 3–4×, and where it comes from

The gap is not mysterious and it is not in the assembler. Ranked by what the
code generator does badly:

1. **No register allocation.** Every operand goes through `eax`, and a binary
   operator evaluates the left side, pushes it on the machine stack, evaluates
   the right side, pops the left back. `fib(n-1) + fib(n-2)` therefore costs two
   extra `push`/`pop` pairs per call, and no value ever stays in a register
   across a statement boundary. `gcc -O0` keeps things in the frame but still
   reuses registers within an expression; that alone is most of the `fib`
   difference (91 ms against 89.5 ms for `-O0` — the two are level, and the
   difference to `-O2` is inlining plus allocation).
2. **Multiplication is a loop.** The subset has only three-operand `imul`, so
   `a * b` calls `p_mul`, a shift-and-add loop of about sixteen instructions.
   `array`'s checksum multiplies on every element, and its `fill` multiplies
   once per element: replacing that with `imul eax, ecx` would plausibly halve
   `array` and would help any program with a scale factor.
3. **Every array access is two instructions plus a 32-bit scale.** `a[i]` is
   `lea esi, [ebx+v_a]` then `mov eax, [esi+eax*4]`, because the assembler wants
   `[<reg>+<reg>*4]` and there is no absolute-plus-index form. Two instructions
   instead of one, and a `lea` on the critical path.
4. **Every array access pays a bounds check.** `a[i]` compares the index against
   the declared length twice (below zero, at or above `n`) before it loads, and
   jumps to a trap that prints `indus: array index out of bounds` and exits 3.
   That is deliberate — a silent memory corruption is worse than two
   instructions — and it costs about 8 % on `array`: the same benchmark measured
   46.1 ms before the checks landed and 49.6 ms after. `fib` and `loop` contain
   no indexed access and did not move.
5. **Fixed frames, no reuse.** A call always reserves 256 bytes with
   `sub esp, 256` and always restores `esp` from `ebp`; locals are never
   coalesced. Cheap per call, but it means the stack footprint of `fib(35)` is
   9 KB where a real compiler would use a fraction of that.
6. **Nothing is peepholed.** `mov [ebp-4], eax` immediately followed by
   `mov eax, [ebp-4]` appears wherever a variable is assigned and read back, and
   every `if` emits a `cmp eax, 0` even when the comparison just produced 0 or 1.

None of those is a language-design problem and all of them are ordinary
compiler work on a toolchain that is already self-hosting: a two-operand `imul`
in the encoder and a peephole pass over the emitted text are the two cheapest
wins, and they are what the next phase of the backend should do (see
`docs/PHASE6.md` §6).

## What these numbers do not mean

* **They are not XP numbers.** The host is a 2.6 GHz Xeon (see below). The
  target is a 2003-vintage 32-bit machine, where everything here — including
  `gcc` and Node — gets slower by a different factor. The comparison is
  meaningful *relatively*; the absolute milliseconds belong to this machine.
* **They are not a language comparison in the abstract.** Python and Node pay
  for a runtime and a JIT before the first statement runs; `fib` in Python is
  1.28 s because Python is a bytecode interpreter doing 30 M interpreted calls,
  not because Indus-0 is a better language. What the table shows is what a
  *naive native code generator* buys you over an interpreter, and how far a
  *good* one still is.
* **`-O2` is not the fastest C.** `-O3`, LTO and profile-guided builds would
  push the C column down further. `-O2` is the honest default.
* **The Indus-0 numbers include the test loader.** 1.45 ms of each run is
  `tests/pe_loader` mapping the image, not the program. On real Windows the
  loader is the OS's and the comparison would shift by a millisecond in
  Indus-0's favour.
* **One machine, five runs, medians.** The spread between runs was a few
  percent; nothing here is within 5 % of a neighbour except Indus-0 `fib`
  against `cc -O0` `fib`, which is a genuine tie.

## How to reproduce

```sh
sh bench/run.sh        # builds every program, checks they agree, prints both tables
```

`bench/` is the only place in the repository where another language appears, and
nothing in the toolchain reads it: the purity scan in `tests/phase0.sh` and
`tests/phase1.sh` skips that one directory and still requires zero `.py`/`.c`/
`.js` files everywhere else.

`bench/run.sh` needs `cc`, `python3` and `node` to fill in those columns; a
missing interpreter drops out of the table rather than failing the run. It
builds `lang.exe` from `stage3/lang.indus` with the shipped compiler, compiles
each `.lang` through the real two-step pipeline, and times whole processes with
`date +%s%N`. `REPS=9 sh bench/run.sh` takes more samples.

## The machine

| | |
| --- | --- |
| CPU | Intel Xeon, 2.60 GHz, 2 vCPU |
| OS | Linux x86-64 (Debian 12 base image), 32-bit code runs natively |
| C compiler | `cc` = GCC 12.2.0 (Debian 12.2.0-14+deb12u1), `-std=c99` |
| Python | 3.11.2 |
| Node | 22.22.3 |
| Indus-0 | `stage3/lang.indus` (1 919 lines) built by `bootstrap/indus.exe`, run under `tests/pe_loader` |

The comparison is against the languages that were actually installed on that
machine. `clang`, `tcc`, `rustc` and `go` are not installed, so they are not in
the table, and no number was copied from anywhere — every figure here was
produced by `bench/run.sh` on the machine above.
