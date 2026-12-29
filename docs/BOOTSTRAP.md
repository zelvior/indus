# Bootstrapping Indus — from 1 536 bytes to a self-hosted compiler

The chain has one rule: **no host language, ever.** Not for the compiler, not for
the verifier, not "just for the first step". The only things that may exist outside
`.indus` are hand-authored machine code (Phase 0) and `sh`/binutils used to *check*
that machine code (the test bench, which ships nothing).

## Phase 0 — i386 PE32 seed (done)

`seed.exe`: 1 536 bytes, hand-authored, PE32, i386, `kernel32` only, prints and
self-tests with FNV-1a, exits 0/1. Complete listing in `DISASSEMBLY.md`, evidence
and honest environment statement in `docs/SEED.md`.

Proves: the container is valid, the bytes execute, imports resolve by name, and the
project can produce a Windows-targeted binary without a host compiler.

## Phase 1 — stage-1 assembler in Indus

Goal: `.indus` source → PE32 binary, for a subset small enough to be hand-verified,
written *in Indus* and bootstrapped from the seed.

Why Indus cannot write itself before an assembler exists: the seed is machine code,
so Phase 1 needs a first Indus program that can be *hand-emitted* — a
template-per-construct emitter. The realistic shape:

1. **Instruction table** — a fixed array of `(mnemonic, operand pattern, bytes)` for
   the ~40 forms the subset needs (`mov`, `add`, `sub`, `cmp`, `jcc`, `call`, `ret`,
   `push`, `pop`, `lea`, `imul`, `xor`, `and`, `or`, `shl`, `shr`, `inc`, `dec`).
   Estimated 3–8 KiB of emitted i386 code, the largest error surface in Phase 1;
   every template gets a listing + `objdump` diff before it is trusted.
2. **PE writer** — emit the same header/section/import layout that `seed.exe` proves
   out, parameterised: section count, entry RVA, `SizeOfImage`, import list.
3. **Relocation of internal labels** — a two-pass fixup table, because the subset
   has no `.reloc` section (fixed-image output, like the seed).
4. **Bootstrap check** — the assembler must be able to emit `seed.exe`-equivalent
   output from an Indus source file describing the seed's own program, and the
   result must be byte-comparable to a reference.

Output constraints, mandatory from day one:
* i686 baseline: never emit SSE/SSE2-only encodings
* imports only from the XP SP3 `kernel32`/`user32`/`advapi32` surface actually used
* `Subsystem 3` for console, `5.1` subsystem version
* no CRT, no runtime, no loader beyond what Windows provides
* every emitted function verified (names, types, contracts, permissions, data shape)
  before the next is emitted; failures are structured JSON errors at that line

## Phase 2 — lexer, parser, incremental verifier

Indus gains its own front end: lexer, parser for the line-oriented canonical
grammar (statements closed with `end`, indentation cosmetic), and the incremental
verifier. Verification is **compile-time only and zero-cost**: no runtime checks
are emitted for anything already proven. Every diagnostic is the structured JSON
envelope (`line`, `code`, `expected`, `actual`, `fix`) — never a vague message.

Gate: the verifier must reject a corpus of deliberate errors with the exact line
and code, and accept a corpus of valid programs, on a 1 GB machine.

## Phase 3 — self-hosting fixpoint

Indus compiles itself. The fixpoint test is byte equality:

```
stage2  = indus_compiler_v1 compiling (compiler.indus)
stage2' = stage2 compiling (compiler.indus)
assert sha256(stage2) == sha256(stage2')
```

With no host language in the loop and no runtime library to link, a fixpoint here
means the toolchain is genuinely self-contained: a folder on a USB stick that
builds `.indus` → PE32 on an XP-class i386 machine with 1 GB of RAM.

## Constraints that never relax

* Name **Indus**, extension `.indus` (never `.ind`), English keywords only.
* One canonical grammar: no synonyms, no optional syntax, no aliases.
* AI-agent-first: every error machine-readable, every construct unambiguous.
* Compile-time verification only, zero runtime cost.
* No Python, Rust, C, Go, JS in the toolchain — not at any stage, not temporarily.
* Peak memory reported from tests at every phase; 1 GB is the hard ceiling, not the
  target.
* No speed claims until a native backend is benchmarked on the target hardware.
