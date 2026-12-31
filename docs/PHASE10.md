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
