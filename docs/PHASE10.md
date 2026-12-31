<img src="../assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

# Phase 10 — the first production release

Phase 10 is the release phase: close the language, harden the compiler, package
the toolchain and freeze the documentation. This file is the release record and
is written gate by gate; every number in it was measured in the session that
produced it.

## Gate 0 — the baseline, locked

| | |
|---|---|
| starting commit | `9035238` (phase 9, PR #10) |
| `SHA256SUMS` | 77 files, all OK |
| suites | phase0 115, phase1 289, phase2 179, phase3 173, phase4 67, phase5 61, phase6 322, phase7 60, phase8 222, phase9 44, elf_rules 84 — **1 616 checks, 0 failed** |
| compiler | `lang.exe` 53 760 B, `.text` 20 424 / 32 768, `.data` 31 975 / 49 152 — free 12 344 / 17 177 |
| bootstrap | `bootstrap/indus.exe` 14 848 B, `bootstrap/indus` 24 576 B, `bootstrap/seed2.exe` 14 336 B, `bootstrap/seed2` 24 576 B |

The baseline benchmark session is the phase-9 gate-0 one (interleaved, medians
of five, `gcc -O2`/`-O0` controls measured in the same session), recorded in
`BENCHMARKS.md`; gate 9 re-runs it and states the machine.

## Gate 1 — runtime sized arrays at the top level

Phase 9 gate 2 was attempted and stopped at a measured blocker: the global
`abase` path treated the array's visible slot as the block pointer, `arrlen`
only knew a local dynamic array, and a store at the top level went through the
same wrong base.  `let n=4; let a[n]; a[0]=7;` printed `7` and `len(a)` printed
`1` — the store had written the length slot itself.

All three fixes in `docs/PHASE9.md` §3.2 landed, together with the two pieces
that only make sense with them:

| | |
|---|---|
| per-global dynamic marker | `gdyn` (60 words) records which globals are runtime sized; `arrlen` answers −2 for one, `len(a)` reads the visible slot |
| base for a dynamic global | `abase` walks `comp_of` to the hidden companion and emits `mov esi, [<companion>]`, the same shape a local already used |
| store through the base | the same `esi`, so `mov [esi+eax*4], ecx` — `ab_glob_store` never touches the visible slot |
| zeroed blocks | `p_zero`, emitted only for a program that allocates |
| the pool's discipline | the cursor is saved at every block entry and put back at the block's end, checkpoints indexed by block depth |

Measured, on the compiler this gate builds (`lang.exe` 55 808 B):

| program | before | after |
|---|---|---|
| `let n=4; let a[n]; a[0]=7; print a[0]; print len(a);` | `7`, `1` | `7`, `4` |
| `let n=0; let a[n]; a[0]=7; print a[0];` | printed `7` | exit 3, out of bounds |
| `print a[2]` on `let n=2; let a[n];` | — | exit 3 |
| `fn f(n){let a[n]; a[0]=1; return a;}` | — | `E_ARRAY_VALUE` at compile time |
| 100 000 allocations in a loop, 3 elements each (1.2 MB through a 16 KiB pool) | exit 4, out of pool | `100000`, exit 0 |
| nested loops, an array in each, three deep | — | `0 10 20 1 11 21 2 12 22` |
| recursion, 2 000 frames, a runtime array per frame | — | `2000`, exit 0 |

`E_DYNAMIC_GLOBAL` is gone from the compiler; `docs/PHASE6.md` records the row
as retired and `docs/PHASE9.md` §3.3 as landed.  The promotion pass refuses a
loop whose body declares an array or indexes a runtime sized global: the
allocation emits calls that no call site spills around, and the zero pass owns
`edi`, so a promoted variable in a register could not survive either.

Cost, measured on the compiler image: `.text` 21 238 / 32 768, `.data`
33 407 / 49 152, instruction count 4 280 (was 4 119), image 55 808 B (was
53 760 B).  Eleven suites: 1 629 checks, 0 failed.

## Gate 2 — the three codegen items, each measured, one landed

`docs/PHASE9.md` §4 set out three items and one experiment.  The experiment was
run first because the other three are additions and it is a subtraction; all
four results are below, and only measured winners would have stayed.

**1. The left-call temp slot: measured, rejected.**  `fib(n-1) + fib(n-2)` saves
the result of the left call on the machine stack (`push eax` … `mov ecx, eax` /
`pop eax`).  The proposed alternative was a compiler temp slot in `.data`
(`mov [ebx+ctmp], eax` … `mov eax, [ebx+ctmp]`).  It was built and run:

```
MISMATCH fib: c -O2 said 9227465, indus said 18
```

The slot is global to the generated program, and the right-hand call is a
*nested* `fib` that uses the same slot, so the left result is destroyed before
it is read.  A temp slot can only work if it is a stack slot, and a stack slot
is what `push`/`pop` already is — the winner is the code that was already
there.  Reverted; `stage3/lang.indus` is unchanged by this item and the numbers
in `BENCHMARKS.md` still describe the shipped emitter.

**2. Value numbering per basic block: measured, not landed.**  The census on the
current emitter, all four benchmarks (instruction counts of the emitted
assembly, runtime included):

| program | instructions | array bounds checks |
|---|---:|---:|
| `fib` | 118 | 0 |
| `loop` | 104 | 0 |
| `array` | 243 | 8 |
| `callloop` | 112 | 0 |

`fib`'s whole body is the case: three `mov eax, [ebp+8]` per call (the frame slot
of `n`), of which the one after `call p_fib` cannot be dropped without knowing
that a callee cannot write the caller's parameter — which is true, and is the
analysis the item needs — and the one at `L3:` is reached both by fallthrough
and by a jump, so it needs a fallthrough-aware block model rather than the flat
one.  Nothing landed: a half-model here changes numbers that no fixture guards,
and the release does not ship an unmeasured claim.  The gap stays where
`BENCHMARKS.md` §"Where the remaining gap is" already puts it.

**3. Bounds-check elision from range analysis: measured, not landed.**  The
`array` benchmark is the target: `while i < n - 1 { if a[i] > a[i+1] … }` with
`let a[1024]`.  Inside `sort(n)`, `n` is a parameter, and the compiler does not
inline, so `i < n - 1` bounds `i` only in terms of `n` — nothing relates `n` to
1024.  Every one of the eight checks in `array` is of that shape; the analysis
would have to prove a property that is simply not in the program.  A constant
index (`a[0]`) would be provable, and there are none in the benchmark set.
Not landed, with the reason measured rather than assumed.

**4. Direct `&&`/`||` jumps in conditions: measured, zero target.**  `grep -c
'&&\|||'` over `bench/indus/*.lang` and `examples/lang/*.lang` returns 0 — no
benched or shipped program uses a logical operator, and `if`/`while` on a plain
comparison already jumps directly (that was gate 4 of phase 6).  The item buys
nothing for any program the project measures, so it is not landed in the release.

The benchmark session for this gate (interleaved, medians of five, same machine
as `BENCHMARKS.md` states) is recorded there under "Phase 10"; `fib` 71.83 ms,
`loop` 21.25, `array` 17.88, `callloop` 8.54 on PE32, all within noise of the
phase-9 session, which is the expected result for a gate that changed no
emitter path.

## Gate 6 — hardening: forty written wrong programs, and the four bugs they found

`tests/phase10.sh` is the new suite, and it is a corpus rather than a fuzzer: forty
sources, each a specific way to be wrong. A generated corpus was tried first and
rejected — the generator produced the same degenerate file eighty times, and even
when it had worked it would only have said "some bytes". A written corpus is
reproducible, reviewable, and every case has a reason to be in it.

The gate asserts, for all forty: exit 2, exactly one line of JSON on stderr with
`code`, `line`, `expected`, `actual` and `fix`, and *nothing* on stdout; no case
crashes the compiler or leaves a half-written program behind; the same source is
refused identically twice. Then it compiles, assembles and runs one good program
through the same pipeline.

Four of the forty found real bugs, and all four are fixed:

| case | before | after |
|---|---|---|
| `print 99999999999999999999;` | wrapped silently to a negative number | `E_RANGE` |
| `let a[-3];` | compiled, then trapped at run time as an oversized pool block | `E_RANGE` at compile time |
| `print "a\q";` — an escape the assembler does not decode | copied through, then assembled into something else | `E_SYNTAX` naming the six escapes |
| `print 1;` followed by a stray `}` | the `}` silently ended the program | `E_SYNTAX` |

`E_RANGE` is new in this gate and is the code phase 10 gate 3 needs anyway; its
message is `a value in 0 .. 2147483648`, and the one constant above 2147483647
that is accepted is 2147483648, because `-2147483648` is how `INT_MIN` is
spelled and `tests/phase6.sh` has required that since phase 6.

Two of the forty are accepted today and are pinned as accepted, so the gap
cannot quietly disappear or quietly grow: an empty program (legal by design,
compiles to a program that exits 0), and `let fn = 1;` — a keyword accepted as a
variable name, because `readname` does not know the keyword list. The second is
named in `docs/RELEASE-1.0.md` as a 1.0.0-rc1 gap.

Suites after this gate: twelve, 1 642 checks, 0 failed.  The compiler image is
unchanged at 55 808 B (`.text` 21 238 / 32 768).

## Gate 3, 4, 5 and 7 — not done, and named

This is the part of the record that a release page usually leaves out. Four of
phase 10's gates are **not implemented**, so this run produced a release
candidate and not 1.0.0:

| gate | what it needed | state |
|---|---|---|
| 3 | `byte`/`word`/`uint`/`sint`, the kind lattice, unsigned division and comparisons, `E_TYPE` on mixed signedness | not implemented. `E_RANGE` landed early, in gate 6, because the hardening corpus needed it |
| 4 | strings as parameters and return values with descriptor lifetimes, `print s + t`, a string-pool checkpoint | not implemented; the gaps are in `docs/PHASE6.md` §6 and `docs/LANGUAGE.md` §6 |
| 5 | the x87 CORE-v2 float procedure, or a documented blocker | not implemented; the design and its ~700-byte cost are `docs/PHASE9.md` §6 |
| 7 | a real Windows XP SP3 run | not attempted; no VM was available in this environment and Wine is not evidence. `docs/XP-RESULTS.md` stays "pending" |

What that costs the release is written where a user will meet it:
`docs/RELEASE-1.0.md` lists each one with its measurement, `VERSION` says
`1.0.0-rc1`, and no claim anywhere in the tree says the tag is 1.0.0.

## Gate 8 — the bundle

`tools/make-release.sh` builds `dist/indus-1.0.0-rc1/` (423 KiB): both
assemblers (PE32 and ELF32), the seed, the compiler's source, `build.sh`,
`verify.sh`, the examples, the language reference, the quick start, the release
notes, the ISA and the benchmarks, and a `SHA256SUMS` over the bundle itself.

`verify.sh` is the standalone check, and it is strict about "standalone": it
copies the handful of coreutils it needs into a directory, sets
`PATH` to that directory plus the bundle's own `bin/`, and then builds the
compiler from source, compiles a program, assembles it for both containers, and
runs the ELF32 image. Output on this machine, measured:

```
PATH=/…/dist/indus-1.0.0-rc1/bin:/…/dist/indus-1.0.0-rc1/build/path
assembled build/lang.exe (pe32) and build/lang (elf32)
pe32:  build/probe.exe (run it on windows, or under the project's pe_loader)
elf32:
42
4
```

Writing that check found one more real limit, which is now documented and
pinned rather than hidden: the shipped assembler refuses a written word past
32 768 bytes of data, and since the array pool and the string pool are 16 KiB
each, **one program cannot use both**. `tests/phase10.sh` §5 holds the measured
boundary (32 760 assembles, 33 000 is `E_DATA_FULL`) and `RELEASE-1.0.md` names
the consequence.

## Gate 9 — the documentation and the truth sweep

`docs/LANGUAGE.md` is now the canonical reference: every statement, every kind,
the array and pool rules, every diagnostic, the exit codes, the capacity limits
and the list of what the candidate does not have. It was written against the
compiler rather than from memory, and four claims in the first draft were wrong
and were corrected after being run: `for … to` is *inclusive*, `&&`/`||` yield
0/1, `print s + t;` is refused (a concatenation has to be bound to a name), and
`let t = s;` for strings works. `docs/QUICKSTART.md` and
`docs/RELEASE-1.0.md` are new.

The truth sweep for this run: `SHA256SUMS` regenerated for every changed file,
twelve suites green (1 645 checks), the purity grep for the words that must not
appear in a shipped tree clean, and `docs/PHASE5.md` §6's unmeasured census line
marked unverified rather than repeated.

`v1.0.0` is **not** tagged: four definition-of-done items are missing. The tag
this run could defend is `1.0.0-rc1`, and `VERSION` says so.
