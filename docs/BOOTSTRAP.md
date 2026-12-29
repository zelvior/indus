# Indus bootstrap path (locked)

**Locked rule:** the delivered Indus toolchain may not use any host/building programming
language. No Python, Rust, C, C++, Go, JS, TypeScript, no transpiler, no Cargo/CRAN/npm
dependency, no language runtime. `.indus` source must become native x86-64 binaries
through Indus-native code only.

This document records the path and, for each phase, what "done" means and what would be
dishonest to claim. Only Phase 0 is built today.

```
   bytes            Indus source              Indus source             Indus source
     │                    │                        │                       │
  seed.bin  ──jump──▶ stage-1  ──emits──▶  stage-2  ────▶  stage-3  ────▶  self-hosted
  471 bytes          assembler/             lexer+parser+            compiler compiles
  (Phase 0)          codegen subset         verifier in Indus        its own source
```

## Phase 0 — machine-code seed (DONE)

Delivered: [`seed.bin`](../seed.bin), [`seed.hex`](../seed.hex),
[`DISASSEMBLY.md`](../DISASSEMBLY.md), [`SHA256SUMS`](../SHA256SUMS),
`tests/phase0.sh` (11/11 passing), contract in [`docs/SEED.md`](SEED.md).

Proven: a 471-byte hand-authored ELF executes, prints, exits with documented codes,
maps/reads/`mprotect`s a file and transfers control into it with a documented ABI.
Proven end-to-end by a hand-authored 86-byte stage-1 fixture that checks the byte count
it was handed and exits 42 only if the ABI was correct.

Not proven / not present: any Indus language support whatsoever.

## Phase 1 — stage-1 assembler/codegen subset, written in Indus (NEXT)

This is the hard step, and it is hard for a reason worth stating plainly: to run Indus
code you need a compiler, but the compiler has to be written in Indus, and nothing can
execute Indus yet. The way out is that stage 1 is a *machine-code program* that accepts
Indus source and emits machine code.

Minimum viable stage 1 (frozen target, deliberately small):

1. A byte-level reader over the source file (open/read/mmap only).
2. A recogniser for one narrow Indus subset: integer literals, `let`, `return`, `+`/`-`,
   `print`, `exit`. No records, no `Result`, no modules.
3. A **dumb, auditable emitter**: a fixed template per construct, no optimization, no
   register allocator — each value lives in a fixed stack slot, `rax` is the only
   scratch register.
4. `mprotect` the emitted buffer, jump into it, observe the exit code.

Done when: `stage1` compiles a 10-line Indus file whose output is byte-identical to the
hand-written equivalent, and the emitted code is disassembled and diffed in CI.

Risks to be honest about: stage 1 written directly in machine code will be large
(estimated 3–8 KiB) by Phase-0 standards, and hand-assembling it byte by byte is the
single biggest error surface in the project. Mitigations: a checked-in listing per
function, a disassembly diff in the harness, and behaviour tests before size concerns.

## Phase 2 — lexer, parser, incremental verifier in Indus

Stage 2 is written in the Stage-1 Indus subset, so the subset must first grow to include
what a compiler needs: `list`, `map`, `string`, records, `Result`, modules. That is a
bootstrap chicken-and-egg that is resolved by growing stage 1 in the same commit as the
language features stage 2 requires.

Verification model carried forward from the language design (unchanged by the toolchain
change): fail-fast at the first failure, structured JSON containing `code`, `line`,
`expected`, `actual`, `fix`; per-unit incremental re-verification keyed by canonical text
plus dependency fingerprints. Those JSON documents must be produced by Indus code, not by
a shell wrapper that reformats text.

Done when: the verifier rejects the invalid example corpus at the documented line, and
re-verification of a one-line edit touches only that unit and its dependents.

## Phase 3 — self-hosting

Done when the chain is closed and reproducible:

```
seed.bin → stage1(stage2.indus) → stage2 → compiles stage2.indus → stage2'
                                       and  stage2' output == stage2 output (fixpoint)
```

Acceptance: `sha256(stage2') == sha256(stage2)` for the compiler binary, plus identical
output for the whole test corpus, plus zero host-language invocations anywhere in the build
log. The build log itself is an artifact that gets committed.

## Performance (Phase 4, not started)

Target: Rust-comparable runtime speed for compiled binaries. All verification happens at
compile time; proven checks are zero-cost at runtime by construction. No speed claim will
be made before a native backend is benchmarked against equivalent Rust programs on the
same machine, with the harness and raw numbers committed.

## What we will never do

- No "temporary" Python/Rust compiler in the chain, even if it would be faster to build.
- No transpiling Indus to another language and calling the result native.
- No linking generated code against a host runtime or libc.
- No claim of self-hosting, Rust parity, or completeness that the committed artifacts do
  not demonstrate.
