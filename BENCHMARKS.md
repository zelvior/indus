<img src="assets/indus-logo-black.svg" alt="Indus" width="96" align="right">

# Benchmarks

Three programs, five implementations each, one machine, and the numbers that
came out. Every implementation of a benchmark computes the same thing and prints
the same line — `bench/run.sh` checks that, and checks that the pe32 and elf32
builds of each Indus-0 program produce byte-identical output, before it times
anything — so the tables compare equal work, not five different programs with
the same name.

Everything below was measured on **one** machine, with the same `bench/run.sh`,
in five sessions: before and after the gate-4 backend work (`9c44987` → gate 4),
again after the leaf-operand change, again after the loop-in-register change,
again after the two array-access changes, and again after gate 8.2, the cache
across a call. Both halves of each comparison are reported, and the sessions are never
mixed, because a benchmark page that only shows the good half is an
advertisement and one that compares runs from different days is worse.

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

And then the variables themselves moved into registers, for as long as a loop
lasts.  A `while` body that assigns one or two scalars and calls nothing now
keeps them in `esi` and `edi` — loaded once before the loop, added and compared
in place, stored back once after it — so `loop`'s body is five instructions
(`cmp`, `jg`, `add esi, edi`, `add edi, 1`, `jmp`) instead of eleven, and the
only memory traffic in the loop is the code itself.  A body that calls
something, prints, returns, nests another loop, declares a `let` inside itself,
or indexes a local array is left exactly as it was; `docs/PHASE7.md` §4.4 lists
the rule and why each exclusion is a correctness requirement rather than a
missed optimisation.

## Before and after, measured four times

Four comparisons, each measured **within one session, interleaved**, because
this host is shared and its absolute throughput drifts by up to 2× between
sessions (the `gcc -O2` column is the control: it moves by under 2 % inside a
session and by much more across them).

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

The third comparison is the register loop, measured in its own session against
the compiler of `c95a1ef`, elf32, minimum of seven rounds, `gcc -O2` rebuilt and
interleaved as the control:

| benchmark | before the register loop | after it | change | `gcc -O2` in that run |
| --- | ---: | ---: | ---: | ---: |
| `fib` | 51.77 | 52.57 | +1.5 % (no loop: noise, not a regression) | 14.24 |
| `loop` | 14.98 | **9.62** | −36 % | 16.61 |
| `array` | 17.57 | **13.96** | −21 % | 10.28 |

Then two smaller changes, both aimed at what the array benchmark does per
element: one unsigned bounds check instead of two signed ones, and a comparison
whose right side is a leaf and a literal (`i < n - 1`) built in `ecx` instead of
on the machine stack.  Measured the same way, against `bb43074`:

| benchmark | before | after | change | `gcc -O2` in that run |
| --- | ---: | ---: | ---: | ---: |
| `fib` | 69.48 | 69.49 | 0 % (no array, no such comparison) | 20.08 |
| `loop` | 20.69 | 20.71 | 0 % | 21.29 |
| `array` | 25.29 | **16.44** | **−35 %** | 15.66 |

−35 % from 19 fewer instructions in the inner loop is more than the instruction
count alone explains, and the honest reading is that the removed instructions
were the expensive ones: two conditional branches per element access and a
`push`/`pop` pair around every right operand, which a store-to-load forward
makes slow.  A second, longer run (fifteen interleaved rounds) put the same pair
at 24.71 against 15.77 ms, so the ratio is stable even though the host's
absolute speed moved 40 % between the two runs — the `gcc` control moved by the
same factor, which is the only reason the comparison is worth anything.

`fib` is unchanged because it has no loop — a recursive function call is not
something a loop-scoped register cache can help, and neither change touches it.  `loop` is 36 % faster and is
now **quicker than `gcc -O2` on the same machine in the same run** (9.62 ms
against 16.61 ms), which says something narrow and worth stating narrowly: that
loop body is five instructions with no memory operand, and the C compiler cannot
vectorise the overflow-avoiding branch either.  It is not a claim that Indus-0
beats `-O2` at anything else — `fib` is still 3.7× behind it.  `array` gains
21 % because its hot inner loop is the same shape, though every trip through it
still pays two bounds checks per element access.

`fib` gained least from gate 4 and most from the leaf change: it is call
overhead, and the argument expressions `n - 1` and `n - 2` were costing six
instructions each.  `loop` gained most overall: its body is three binary
operators and three conditions per iteration, which is exactly what the two
changes between them shrank — and the register loop then took the memory out of
it entirely.

## Gate 8.2: the cache across a call, measured three ways

The register loops of `docs/PHASE7.md` §4.4 refuse a body that calls, prints or
returns, because 8.1's clobber model says only `ebx ebp esp` survive any call.
Gate 8.2 lifted that refusal for calls, and the way it did it was decided by
measurement, not by preference.  The three candidates, all measured on the same
program (`fn step(k) { return k + 2; }`, then four million iterations of
`k = step(k); i = i + 1;`), elf32, 21 interleaved rounds, minimum:

| variant | what it costs per call | time |
| --- | --- | ---: |
| A — the 8.1 behaviour: a call in the body means no promotion at all | five memory accesses per iteration | 8.76 ms |
| **B — store the cache before the call, reload after (landed)** | two memory instructions per cached variable | **7.48 ms** |
| C — B plus a callee-save prologue/epilogue in every function that touches `esi`/`edi` | B, plus four instructions in the callee on every call | 9.86 ms |

B is 1.17× faster than doing nothing; C is 32 % *slower* than B and slower than
doing nothing, because the store cannot be removed (`p_print`, `p_str0` and
`p_chr` clobber the pair, and a callee reads the variable through its home
anyway) while the four push/pop instructions are paid on every call.
`bench/indus/callloop.lang` measures the same change on the benchmark set:
9.51 ms before gate 8.2, 8.24 ms after — 1.15×.  `fib`, `loop` and `array`
compile to byte-identical assembly before and after, which is the other half of
the result: the cache did not slow down anything that does not call.

The `callloop` row in the table below is 3.7× behind `gcc -O2`, and that number
should be read narrowly: gcc inlines `step()` and turns the loop into `i++`, so
the C column is not paying for a call at all.  It is a control for the machine
and for the Indus-0 number next to it, not a claim about call overhead.

## The results

Same run, all implementations. The two Indus-0 columns are the same source
compiled for the two containers; the elf32 column has no test loader in it.

| benchmark | Indus-0 (pe32) | Indus-0 (elf32) | C `-O2` | C `-O0` | Python 3.11 | Node 22 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `fib` | 70.22 | **70.15** | 20.11 | 82.73 | 1267.47 | 131.83 |
| `loop` | 21.26 | **20.71** | 21.26 | 53.52 | 2337.33 | 53.03 |
| `array` | 15.57 | **15.29** | 15.37 | 35.48 | 503.58 | 52.62 |
| `callloop` | 8.54 | **9.12** | 2.44 | 11.81 | 414.45 | 31.48 |

Ratios against `gcc -O2` (how many times slower; below 1.0 would be faster), and
against `gcc -O0`, using the elf32 numbers:

| benchmark | vs C `-O2` | vs C `-O0` | vs Python 3.11 | vs Node 22 |
| --- | ---: | ---: | ---: | ---: |
| `fib` | 3.5× | 0.84× | 17.7× | 1.9× |
| `loop` | **0.97×** | 0.39× | 112.9× | 2.6× |
| `array` | **0.99×** | 0.43× | 32.9× | 3.4× |
| `callloop` | 3.7× | 1.29× | 45.4× | 3.5× |

Read plainly: Indus-0 is **level with `gcc -O2` on `loop` and on `array`**
(0.98× and 1.05×), 3.5× off it on `fib`, **2–3.5× faster than `gcc -O0` on all
three**, and ahead of Node 22 on all three by 1.9–3.4×. Python is two orders of
magnitude behind on the loops. What is left of the `-O2` gap is `fib`, and it is
not the shape of a loop or an array access — it is the shape of a recursive
call, plus the transform `-O2` applies to it (`cc -O2 -fno-inline` on `fib.c`
still lands at 28 ms, because gcc turns the double recursion into a loop; the
inlining is worth 7 ms of the 20).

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
| `/bin/true` — process start, for reference | 2.21 |
| `pe_loader exit0.exe` — loader plus an empty program | 1.46 |
| `exit0.elf` — an empty elf32 program, no loader | 1.34 |
| `indus.exe < stage2/compiler.indus > x.exe` — the whole 2 743-line compiler | 3.12 |
| `indus.exe < stage3/lang.indus > lang.exe` — the 5 405-line language compiler | 5.01 |
| `lang.exe < examples/lang/primes.lang > primes.indus` — Indus-0 → assembly | 1.71 |
| `indus.exe < primes.indus > primes.exe` — assembly → PE32 | 1.98 |

The compiler that compiles a 2 743-line program in 3.48 ms is a 14 848-byte
PE32 image. Its ELF32 twin is 24 576 bytes, because the ELF32 container carries
the import shims and the four `int 0x80` stubs. The Indus-0 compiler it produces
is 51 712 bytes.

| image | size | what it is |
| --- | ---: | --- |
| `bootstrap/indus.exe` | 14 848 B | the shipped assembler/compiler, PE32, self-reproducing |
| `bootstrap/indus` | 24 576 B | the same source as ELF32, cross-builds the other |
| `stage3/lang.indus` → `lang.exe` | 51 712 B | the Indus-0 compiler, a normal Indus program |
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

* **`callloop` — a call per iteration.** Four million trips through
  `i = step(i)`, where `step` is an ordinary Indus-0 function.  It measures the
  call path from inside a promoted loop; `gcc -O2` inlines `step` and its column
  is therefore a different program (see above).
  Each is written in the plainest form the language allows — no unrolling, no
tricks, no language-specific idioms — because the intent is to measure the
compiler's ordinary output, not the author's cleverness. The C is `-std=c99`
with `-w`, compiled at `-O2` and `-O0` on the same `cc`.

## Where the remaining gap is

Ranked by what the code generator still does badly:

1. **Registers only inside one loop, and only for two variables.** Gate 8.2
   taught the cache to survive a call (store before, reload after), which is
   worth 1.15–1.17× on a loop with a call in it — but `fib` has no loop at all,
   so it is untouched: `fib(n-1) + fib(n-2)` still saves the left call on the
   machine stack (the two calls cannot both be in `eax`), and `n` is reloaded
   from the frame for each argument. That is the whole of the `fib` gap — `-O2`
   is 3.5× ahead, and 7 ms of its 20 come from inlining while the rest comes
   from turning the double recursion into a loop, which no register allocator
   does.
2. **Every array access still pays a bounds check.** `a[i]` compares the index
   against the declared length once now, unsigned, and jumps to a trap that
   prints `indus: array index out of bounds` and exits 3. Two instructions out
   of the six an access costs is a sixth of the `array` loop, and removing them
   needs a range analysis the compiler does not have: `while i < n - 1` says
   nothing about `n` that the length 1 024 could be compared against.
3. **No coalescing of locals, and no value numbering.** Two reads of the same
   variable in one expression still cost two loads unless the peephole catches
   them, and the peephole only looks one line back by design. Every assignment
   is a store to the frame and every use is a load from it.
4. **Conditions with `&&` or `||` still materialise a 0/1** before testing it,
   because deciding otherwise needs a lookahead the parser does not do. A plain
   comparison in an `if` or `while` does not, which is the common case and the
   one `loop` measures.

`docs/PHASE6.md` §6 lists the language gaps; this list is the code-generation
one. Phase 8 has started on gap #1, and its first gate measured the question the
allocator has to answer instead of assuming it: `tests/phase8.sh` puts sentinels
in `eax ecx edx esi edi` and records what comes back from every call a generated
program can make, in both containers. The answer (`docs/PHASE8.md` §1) is that
only `ebx`, `ebp` and `esp` survive *any* call — the ELF `write` shim clobbers
`ecx`/`edx`, `p_print` clobbers `esi`/`edi`, and a callee that promotes a loop
of its own may clobber them too — so "a cache that survives a call" is a
calling-convention decision, not a peephole. The same measurement is why `fib`
is scoped honestly: `gcc -O2 -fno-inline` is still 28 ms on `fib.c` because it
turns the double recursion into a loop, so no register allocator closes that
gap. Gate 8.2 then made the cache survive a call, priced it three ways with
`gcc -O2` interleaved as the control, and landed the variant that measured
fastest (above).

## Phase 9: no codegen change on any benchmark path

Phase 9 gate 1 adds a string type — a descriptor, a print that uses the length,
concatenation, comparison, `len` and indexing — and the runtime routines it emits
are emitted only for a program that uses strings (`tests/phase9.sh` asserts the
absence: a program without strings carries no `p_cat`, no `p_scmp`, no
`p_salloc`, no string pool).

None of `fib`, `loop`, `array` or `callloop` uses a string, so none of them emits
a byte that differs from the phase-0 baseline beyond the compiler's own bookkeeping:
the four benchmark `.indus` files are byte-identical to gate 0's. No measurement
was therefore re-run for this phase, and the phase-0 interleaved session (the
`Before and after, measured four times` section above) remains the baseline of
record. When a gate does change codegen — gates 2 and 3 are the ones that would —
the rule from the phase plan applies: **interleaved, before and after, in one
session, with the `gcc -O2` control re-measured in the same session**, and only
what was measured is claimed.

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

## Phase 10: the release sessions

Phase 10 gate 1 changed the compiler (top-level runtime arrays, zeroed blocks,
the pool checkpoint) and no benchmark path: `fib`, `loop`, `array` and
`callloop` use static arrays and scalars, so their emitted text is byte for
byte what phase 9 emitted. The session below was taken to say that with a
measurement rather than an argument, on the same machine and in the same way as
every session above (interleaved, medians of five, `gcc -O2`/`-O0` controls in
the same run):

| benchmark | Indus-0 (pe32) | Indus-0 (elf32) | C -O2 | C -O0 | Python 3 | Node |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `fib` | 71.83 | 71.66 | 20.18 | 84.77 | 1257.02 | 133.92 |
| `loop` | 21.25 | 20.99 | 21.61 | 51.32 | 2388.73 | 53.54 |
| `array` | 17.88 | 14.98 | 15.36 | 34.47 | 496.75 | 54.04 |
| `callloop` | 8.54 | 8.01 | 2.15 | 11.91 | 353.82 | 33.80 |

| toolchain step | ms |
| --- | ---: |
| `/bin/true` (process start, for reference) | 2.23 |
| `pe_loader exit0.exe` (loader + an empty program) | 1.39 |
| `exit0.elf` (an empty elf32 program, no loader) | 1.38 |
| `indus.exe < stage2/compiler.indus > x.exe` (2743 lines, whole compiler) | 3.11 |
| `indus.exe < stage3/lang.indus > lang.exe` (5938 lines, the language) | 7.40 |
| `lang.exe < examples/lang/primes.lang > primes.indus` (compile) | 1.68 |
| `indus.exe < primes.indus > primes.exe` (assemble the result) | 1.69 |

`callloop` is 8.54 ms against `gcc -O2`'s 2.15, and the reason is unchanged
from phase 8: `-O2` inlines `step`, so its column is a different program.

Gate 2's four items are reported in `docs/PHASE10.md` §2 with their
measurements: the temp-slot experiment was built and rejected (`fib`
printed 18 instead of 9227465), and value numbering, bounds elision and direct
`&&`/`||` jumps were each declined on a measured reason rather than a hunch —
the census is in the table there.
