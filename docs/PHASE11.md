<img src="../assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

# Phase 11 — the road to 1.0.0

Phase 10 shipped a release candidate and named four blockers. Phase 11 closes
them, in order, and this file is the record: what was measured, what was
changed, and what is still missing. Every number below was produced in the
session that wrote the line; nothing is projected.

## Gate 0 — the baseline, locked

| | |
|---|---|
| starting commit | `ff45fb8` (phase 10, PR #11) |
| `VERSION` | `1.0.0-rc1` |
| `SHA256SUMS` | 77 files, all OK |
| suites | phase0 115, phase1 289, phase2 179, phase3 173, phase4 67, phase5 61, phase6 322, phase7 60, phase8 222, phase9 57, phase10 16, elf_rules 84 — **1 645 checks, 0 failed** |
| compiler | `lang.exe` 55 808 B, `.text` 21 238 / 32 768, `.data` 33 407 / 49 152 |

Benchmark session, same machine as `BENCHMARKS.md` states (Intel Xeon @ 2.60 GHz,
2 vCPU, Linux 6.1.158+ x86_64 container), interleaved, medians of five:

| benchmark | Indus-0 (pe32) | Indus-0 (elf32) | C -O2 | C -O0 | Python 3 | Node |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `fib` | 74.11 | 74.29 | 24.69 | 84.34 | 1276.95 | 130.91 |
| `loop` | 24.48 | 21.80 | 21.73 | 53.56 | 2448.05 | 54.72 |
| `array` | 15.43 | 16.66 | 15.52 | 35.80 | 560.49 | 52.51 |
| `callloop` | 9.51 | 8.34 | 2.29 | 12.43 | 360.56 | 31.68 |

This is the comparison point for every later gate: a gate that does not touch an
emitter path has to reproduce these within the machine's noise, and a gate that
does has to show the delta in a fresh interleaved session.
