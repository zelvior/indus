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
