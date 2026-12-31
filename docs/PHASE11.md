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

## Gate 1 — the dual-pool ceiling: root cause, fix, and the measurements

### What actually enforced 32 768

`docs/RELEASE-1.0.md` recorded the symptom (a written word past 32 768 bytes of
data is `E_DATA_FULL`) without a cause. The cause is one instruction, in two
files: the assembler keeps two emitters for the data segment, `db` for a byte
and `dd` for a word, and in `stage1/compiler.indus` and `stage2/compiler.indus`
they disagreed:

```
db:  cmp ecx, 49152      <- the real ceiling, written during gate A
dd:  cmp ecx, 32764      <- the pre-gate-A ceiling, never raised
```

The shipped `bootstrap/indus.exe` **is the stage-1 image** — `seed2.exe <
stage1/compiler.indus` reproduces it byte for byte, which is what
`tests/phase8.sh` has been pinning all along — so every user program in the tree
was assembled by the rung whose *word* emitter still held the old constant.
`zero` reservations do not go through `db`/`dd` at all: they advance the length
counter and are materialised when the image is written. That is why the
compiler's own image assembles while its `.data` is 33 407 bytes: its written
words all sit below 32 764, and the 16 KiB reservations come after them.

Which rungs carried the limit, before this gate:

| rung | `db` | `dd` | mattered because |
|---|---:|---:|---|
| `bootstrap/seed2.indus` | 32 768 | 32 764 | only ever assembles stage 1, whose data segment is a few hundred bytes — untouched |
| `stage1/compiler.indus` | 49 152 | **32 764** | the shipped assembler, so every user program |
| `stage2/compiler.indus` | 49 152 | **32 764** | the fixpoint rung; a stage-2 build would keep the bug alive |
| `compiler/indus.s` (legacy) | `MAXDATA` | `MAXDATA - 4` | already correct, and off the path |

### The fix

Both `dd` emitters now compare against 49 148 (the last offset at which a
four-byte write still fits 49 152), so the written-data ceiling is `MAXDATA`
everywhere. No mnemonic, directive or operand form changed; the patch is two
immediates. The shipped images were rebuilt through the ladder — `seed2 <
stage1/compiler.indus` for `bootstrap/indus.exe` and the same source with the
one `target elf32` line for `bootstrap/indus` — and the ladder re-proved
byte-identically: `seed2 → stage1` reproduces the shipped image, stage 1 builds
stage 2, stage 2 rebuilds itself (same sha256 from both steps), all inside
`tests/phase11.sh` §3.

### Measured after the fix

| fixture | result |
|---|---|
| `let n=4; let a[n]; … let s = "indus " + "pools";` — one program, both pools | assembles, runs, `.data` VirtualSize **33 079**, output `42`, `4`, `indus pools`, `11` on PE32 and on ELF32, byte for byte |
| written word at 49 144 | assembles (image 50 688 B) |
| written word at 49 148 | `E_DATA_FULL` |
| `bytes "ab"` at 49 150 (ends exactly at 49 152) | assembles |
| `bytes "ab"` at 49 152 | `E_DATA_FULL` |

`tests/phase10.sh` §5 — which pinned the old 32 760/33 000 boundary — now pins
the measured 49 144/49 148 and 49 150/49 152 boundaries and cites this section as
the reason they moved. `tests/phase11.sh` is the new suite: both-pools program on
both containers, the emitted pools, the ceiling in both rungs, the boundaries,
and the ladder.

Suites: twelve plus the new one, 1 661 checks, 0 failed.
