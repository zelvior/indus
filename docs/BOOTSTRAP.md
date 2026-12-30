<img src="../assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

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

## Phase 1 — stage-1 assembler (done)

Goal: `.indus` source → PE32 binary, bootstrapped from the seed with no host
language anywhere.

Delivered as `compiler/indus.s` (i386 assembly, 13 776-byte static binary, no libc),
details and language reference in `docs/PHASE1.md`:

1. **Lexer** — line-oriented scanner over `unit`/`entry`/`text`/`data`/`end`,
   labels, 31 instruction forms, `bytes`/`dword` data.
2. **Encoder** — direct per-mnemonic handlers emitting i386 bytes, reg/imm forms
   chosen automatically (`6A` vs `68`), x86 register encoding order, byte-register
   forms (`88`/`8A`/`80 /7`) and register-indirect memory (`8B`/`89` mod=00).
3. **Two-pass label resolution** — fixup table entries carry `(offset, kind, name,
   source line)`, so a reference that never resolves is reported at the line that
   made it, not at end of file.
4. **PE32 writer** — reuses `seed.exe`'s validated 512-byte header and a generated
   `0xA0`-byte `.idata` (four `KERNEL32` imports) from `compiler/pe_template.inc`
   (drift-checked in the test suite), and computes per program:
   `AddressOfEntryPoint`, `.text` VirtualSize/SizeOfRawData, `SizeOfCode`,
   `SizeOfInitializedData`, `.idata` pointer/size, `SizeOfImage`, import and IAT
   directory entries. Small programs are still 1536 bytes; larger ones grow by
   512-byte `.text` pages, and `.idata` starts on the next page.
5. **Structured errors** — twelve codes, JSON on stderr, exit 2, no partial output.

Verification: `sh tests/phase1.sh` → 154 checks, including compiling
`examples/hello.indus`, running the result, and putting that emitted executable
through the very same 15 loader-conformance rules Phase 0 applies to the seed.

Honest limits of this rung: the compiler binary is a Linux ELF32 (its *output* is
PE32), `.text` is capped at 16384 bytes, four imports are fixed in the template, and
binutils is still needed to build stage 1. All of those are Phase 2/3 items, listed
in `docs/PHASE1.md` §6. The import gap that would have blocked Phase 2 is closed:
the emitted `.idata` carries `ReadFile`, so an Indus program can read its own source
from stdin, and `.text` now spans as many 512-byte pages as the program needs.

## Phase 2 — lexer, parser, incremental verifier

Indus gains its own front end: lexer, parser for the line-oriented canonical
grammar (statements closed with `end`, indentation cosmetic), and the incremental
verifier. Verification is **compile-time only and zero-cost**: no runtime checks
are emitted for anything already proven. Every diagnostic is the structured JSON
envelope (`line`, `code`, `expected`, `actual`, `fix`) — never a vague message.

Gate: the verifier must reject a corpus of deliberate errors with the exact line
and code, and accept a corpus of valid programs, on a 1 GB machine.

## Phase 3 — self-hosting fixpoint (done)

Indus compiles itself. The fixpoint test is byte equality, and it passes:

```
stage1  = ./compiler/indus < stage2/compiler.indus        # 14 848-byte PE32
stage2  = tests/pe_loader stage1 < stage2/compiler.indus  # the same 14 848 bytes
stage3  = tests/pe_loader stage2 < stage2/compiler.indus  # still the same bytes
sha256(stage1) == sha256(stage2) == sha256(stage3)
     d7087d98d4e3a3af71d0f6f58117ea4550b07abfe6bdb53ae8cedc76bf623fea
```

Stage 2 also reproduces stage 1's output *and* its diagnostics byte for byte on the
examples, on 80 instruction/operand forms and on 14 error classes, so the two are
interchangeable compilers rather than merely similar ones. `sh tests/phase3.sh`
asserts all of it, including an end-to-end self-hosted build (`stage 3` → `hello.exe`
→ runs). Details, and the bugs byte-identity exposed, are in `docs/PHASE3.md`.

That leaves the bottom rung: something has to assemble the first `.indus` file.
Phase 5 removed it from the path -- the bottom is now shipped bytes -- and keeps
the GAS floor only as the definition of the phase-1 corpus. See below.

## Phase 4 — the compiler you deploy (done)

The ladder's output is committed as an artifact and tested as one:
`bootstrap/indus.exe`, 14 848 bytes of i386 PE32, whose only imports are four
`KERNEL32` calls. Since Phase 7 the same source also ships as `bootstrap/indus`,
24 576 bytes of static i386 ELF32 with no `PT_INTERP` and no libc -- one compiler,
two containers, and each image builds the other byte for byte (`docs/PHASE7.md`
§2.4). Stage 1 produces it byte for byte from `stage2/compiler.indus`,
it regenerates itself from that source, and it builds `hello.exe` with `as` and `ld`
removed from `PATH`. Deploying Indus is copying one file:

```
indus.exe < hello.indus > hello.exe
```

`sh tests/phase4.sh` (67 checks) asserts all of it. `docs/PHASE4.md` §3 states the
remaining dependency exactly — one binutils step, needed only to rebuild the
legacy `compiler/indus` from `compiler/indus.s` — and Phase 5 has since taken that
step out of the path entirely (below).

## Phase 5 — the binutils rung, retired (done)

The rung below `stage1` is bytes now, not build steps. `bootstrap/seed2.hex`
(14 336 bytes PE32 / 24 576 ELF32) is the source of truth; `bootstrap/seed2.indus`
is the CORE-only source it reproduces, and `DISASSEMBLY-seed2.md` is those bytes
disassembled. The ladder is

```
seed2  ->  stage1/compiler.indus  ->  stage2/compiler.indus  ->  bootstrap/indus.exe
```

with every arrow byte-identical and every arrow re-runnable with no `as`, no `ld`,
no `compiler/indus` and no host language anywhere in reach (`tests/phase5.sh`,
59 checks, runs it under `PATH=/nonexistent`).

What CORE means here: the 29 mnemonics (of which `stage1` names 26), the four
memory operand kinds, five directives, 512 labels, 1 536 fixups, both containers,
and the structured errors a malformed `.indus` can reach. Nine mnemonics the full
assembler carries — `test jg and not movsx idiv cdq int nop` — are cut, together
with their encoders and keyword strings; a program that names one gets
`E_UNKNOWN_INSTRUCTION`.

Where the first bytes came from is stated, not implied: the CORE source was cut
mechanically from `stage1`, assembled **once** in development by the legacy floor,
and dumped to `.hex`. That single step is in seed2's history; it is not in its
path. `docs/PHASE5.md` §3 has the full disclosure.

`compiler/indus.s` is now **LEGACY** (superseded by `bootstrap/seed2`), still
frozen and hash-pinned, still rebuildable with binutils, still the oracle the
phase-1 corpus is checked against — and off the path from source to toolchain.

