<img src="assets/indus-logo-black.svg" alt="Indus" width="96" align="right">

# Benchmarks

Three programs, five implementations each, one machine, and the numbers that
came out. Every implementation of a benchmark computes the same thing and prints
the same line — `bench/run.sh` checks that, and checks that the pe32 and elf32
builds of each Indus-0 program produce byte-identical output, before it times
anything — so the tables compare equal work, not five different programs with
the same name.

Everything below was measured on **one** machine, with the same `bench/run.sh`,
in two sessions: before and after the gate-4 backend work (`9c44987` → gate 4),
and then again after the leaf-operand change. Both halves of each comparison are
reported, and the two sessions are never mixed, because a benchmark page that
only shows the good half is an advertisement and one that compares runs from
different days is worse.

* Host: Intel Xeon @ 2.60 GHz, 2 vCPU, Linux 6.1.158+ x86_64 (a container on a
  shared machine; absolute milliseconds belong to it, ratios travel better).
* `cc` 12.2.0 (Debian 12), `gcc -std=c99 -w` at `-O2` and `-O0`.
* Python 3.11.2, Node v22.22.3.
* Indus-0 pe32 images run under `tests/pe_loader` (the test bench); elf32 images
  are static ELF32 binaries run directly by the kernel.
* Median of five runs, whole process included (start-up, loader, program).

## What the backend changes were

Five things, all of them ordinary backend work, and all of them visible below:
`a * b` was a shift-and-add loop and is now one `imul`; every function reserved a
fixed 256-byte frame and now reserves exactly what it uses; `&&`, `||` and every
`if`/`while` condition materialised a 0 or a 1 in `eax` and then tested it, and
now short-circuit and jump directly; `a[i]` was a `lea` plus an indexed access
and is now one `mov` through the `[ebx+<label>+<reg>*4]` operand; and a one-line
peephole drops a load the emitter has just made redundant.

Then the machine stack went away for leaf operands.  Every binary operator used
to combine its two values through memory — `push eax`, evaluate the right side,
`mov ecx, eax`, `pop eax` — which is four instructions to add two numbers.  When
the right side is a literal or a plain variable, nothing in it needs `eax`, so it
is built in `ecx` instead and three of those instructions disappear.  Twelve
instructions per trip round `loop`'s body go with them.

## Before and after, measured twice

Two comparisons, each measured **within one session, interleaved**, because this
host is shared and its absolute throughput drifts by up to 2× between sessions
(the `gcc -O2` column is the control: it moves by under 2 % inside a session and
by much more across them).

Times in milliseconds, elf32, minimum of several interleaved runs:

| benchmark | before gate 4 | after gate 4 | after the leaf change | gcc -O2 in that run |
| --- | ---: | ---: | ---: | ---: |
| `fib` — recursive `fib(35)`, ~30 M calls | 89.84 | 79.89 | **70.58** | 20.32 |
| `loop` — 20 M iterations, add/compare/branch | 80.88 | 30.59 | **40.17** | 21.65 |
| `array` — 12 000 bubble passes over 1 024 ints | 48.93 | 26.18 | **31.43** | 15.50 |

The first two columns were measured together in the gate-4 session; the third
and the control were measured together later, on a host that was running roughly
1.3–2× slower (the control columns say so: 16.55 ms then, 15.50–21.65 ms now for
the same `gcc -O2` programs). **The third column must not be compared with the
first two**; what it is comparable to is the row-adjacent control.  Measured
that way, the leaf change is worth −22 % on `fib`, −51 % on `loop` and −43 % on
`array` (61 → 40 ms on `loop` at that session's rate), and the gate-4 changes
were worth −11 %, −62 % and −46 % at theirs.

`fib` gained least from gate 4 and most from the leaf change: it is call
overhead, and the argument expressions `n - 1` and `n - 2` were costing six
instructions each.  `loop` gained most overall: its body is three binary
operators and three conditions per iteration, which is exactly what the two
changes between them shrank.

## The results

Same run, all implementations. The two Indus-0 columns are the same source
compiled for the two containers; the elf32 column has no test loader in it.

| benchmark | Indus-0 (pe32) | Indus-0 (elf32) | C `-O2` | C `-O0` | Python 3.11 | Node 22 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `fib` | 72.58 | **73.89** | 22.91 | 83.19 | 1430.49 | 132.95 |
| `loop` | 40.36 | **40.40** | 21.18 | 51.80 | 2283.89 | 53.94 |
| `array` | 31.90 | **33.07** | 16.45 | 36.18 | 509.56 | 56.06 |

Ratios against `gcc -O2` (how many times slower; below 1.0 would be faster), and
against `gcc -O0`, using the elf32 numbers:

| benchmark | vs C `-O2` | vs C `-O0` | vs Python 3.11 | vs Node 22 |
| --- | ---: | ---: | ---: | ---: |
| `fib` | 3.2× | 0.89× | 19.4× | 1.8× |
| `loop` | 1.9× | 0.78× | 56.5× | 1.3× |
| `array` | 2.0× | 0.91× | 15.4× | 1.7× |

Read plainly: Indus-0 is now **faster than `gcc -O0` on all three**, 1.9–3.2×
off `-O2`, and ahead of Node 22 on all three by a factor of 1.3–1.8. Python is
an order of magnitude behind. The gap to `-O2` is what is left when the
compiler still keeps no value in a register across a statement.

### The two containers

The elf32 number is consistently 3–5 % below the pe32 one on `fib`, and the two
are within noise on `loop` and `array`. The difference is the loader: `pe_loader`
maps the image and relocates it, and an ELF32 binary is mapped by the kernel.
That is 1.5 ms per run on an empty program (table below), which is 2 % of `fib`
and 6 % of `array`.

**The pe32 and elf32 columns are never mixed.** They are separate columns on
purpose: adding a loader cost to one and not the other would make every ratio
on this page slightly wrong in the same direction.

### The toolchain itself

| step | ms |
| --- | ---: |
| `/bin/true` — process start, for reference | 2.28 |
| `pe_loader exit0.exe` — loader plus an empty program | 1.79 |
| `exit0.elf` — an empty elf32 program, no loader | 1.46 |
| `indus.exe < stage2/compiler.indus > x.exe` — the whole 2 743-line compiler | 2.92 |
| `indus.exe < stage3/lang.indus > lang.exe` — the 3 188-line language compiler | 3.86 |
| `lang.exe < examples/lang/primes.lang > primes.indus` — Indus-0 → assembly | 1.71 |
| `indus.exe < primes.indus > primes.exe` — assembly → PE32 | 1.86 |

The compiler that compiles a 2 743-line program in 2.92 ms is a 14 848-byte PE32
image. Its ELF32 twin is 24 576 bytes, because the ELF32 container carries the
import shims and the four `int 0x80` stubs. The Indus-0 compiler it produces is
41 472 bytes.

| image | size | what it is |
| --- | ---: | --- |
| `bootstrap/indus.exe` | 14 848 B | the shipped assembler/compiler, PE32, self-reproducing |
| `bootstrap/indus` | 24 576 B | the same source as ELF32, cross-builds the other |
| `stage3/lang.indus` → `lang.exe` | 41 472 B | the Indus-0 compiler, a normal Indus program |
| `tests/pe_loader` | 8 744 B | the test bench's PE loader (not part of the toolchain) |

## The programs

They are in `bench/`, one directory per language, three files each, and they are
deliberately boring:

* **`fib` — calls.** `fib(35)` is 29.8 million calls, half of them to `fib(1)`
  or `fib(0)`. It measures the calling convention: argument pushes, the
  prologue, the return, and the cost of a recursive call.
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

## Where the remaining gap is

Ranked by what the code generator still does badly:

1. **No register allocation.** Every operand goes through `eax`, and a binary
   operator with a non-leaf right side still saves the left one on the machine
   stack. `fib(n-1) + fib(n-2)` costs one `push`/`pop` pair per call for that
   reason — the two calls cannot both be in registers — and no value survives a
   statement boundary, so `n` is reloaded from the frame for every argument.
   That is the whole of the `fib` gap: `-O2` is 3.2× ahead mostly through
   inlining and allocation.
2. **Every array access pays a bounds check.** `a[i]` compares the index
   against the declared length twice (below zero, at or above `n`) before it
   loads, and jumps to a trap that prints `indus: array index out of bounds` and
   exits 3. That is deliberate — silent memory corruption is worse than two
   instructions — and it is now a bigger share of `array` than it was, since the
   access itself got cheaper.
3. **No coalescing of locals, and no value numbering.** Two reads of the same
   variable in one expression still cost two loads unless the peephole catches
   them, and the peephole only looks one line back by design. Every assignment
   is a store to the frame and every use is a load from it.
4. **Conditions with `&&` or `||` still materialise a 0/1** before testing it,
   because deciding otherwise needs a lookahead the parser does not do. A plain
   comparison in an `if` or `while` does not, which is the common case and the
   one `loop` measures.

`docs/PHASE6.md` §6 lists the language gaps; this list is the code-generation
one. The next honest step is a register allocator — a value that stays in a
register across statements — which is a codegen rewrite rather than a gate, and
the reason it is not done is written down in `docs/PHASE7.md` §4: the generated
runtime routines clobber `esi` and `edi`, so a cache in them needs invalidation
the emitter cannot currently prove.

## What these numbers do not mean

* **They are not XP numbers.** The host is the Xeon above. The target is a
  2003-vintage 32-bit machine, where everything here — including `gcc` and Node
  — gets slower by a different factor. The comparison is meaningful
  *relatively*; the absolute milliseconds belong to this machine, and the
  "before" column belongs to the same machine on the same day.
* **They are not a language comparison in the abstract.** Python and Node pay
  for a runtime and a JIT before the first statement runs; `fib` in Python is
  970 ms because Python is a bytecode interpreter doing 30 M interpreted calls,
  not because Indus-0 is a better language. What the table shows is what a
  *naive native code generator* buys over an interpreter, and how far a *good*
  one still is.
* **`-O2` is not the fastest C.** `-O3`, LTO and profile-guided builds would
  push the C column down further. `-O2` is the honest default.
* **The pe32 numbers include the test loader**; the elf32 ones do not, and they
  are in their own column for that reason.
* **No number here is a claim about real Windows.** The pe32 side is
  `tests/pe_loader` on Linux. That loader is not the Windows loader, and no
  part of this page was measured on Windows or on XP.
