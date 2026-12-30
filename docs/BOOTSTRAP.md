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

What this does *not* yet remove is the bottom rung: `compiler/indus` is still an
i386 ELF assembled by binutils, because something has to assemble the first
`.indus` file. That was Phase 5, and Phase 5 did not remove it -- see below.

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
remaining dependency exactly -- one binutils step, needed only to rebuild
`compiler/indus` from `compiler/indus.s` -- and §4 lists the three routes to remove
it.

## Phase 5 — the floor, attempted and still standing (blocked)

Gate 5 of phase 7 asked for `seed2`: a hand-authored bootstrap assembler in
machine-code bytes (`seed2.hex` as the source of truth, a PE32 and an ELF32
image, a full disassembly) that assembles `stage2/compiler.indus` into the
shipped pair and retires the one binutils step.

**It was not written, and no placeholder is shipped.** The job is not a small
one: `seed2` must accept the whole 29-mnemonic subset with its four memory
operand kinds, five data directives, two container formats and 18 structured
diagnostics, and must be byte-identical to the images `SHA256SUMS` pins. The
floor's own size is the honest estimate — 410 routines, 2 631 lines of i386
assembly, 21 896 bytes of code — and a hand-encoded replacement is the same
order: 15–20 KB of bytes, every displacement and offset computed by hand.

A partial `seed2` would retire nothing, and a `seed2.hex` produced by stage 1
would not be a bootstrap at all. `docs/PHASE5.md` states this with the
measurements and lists the four steps route 2 needs, of which the hand-authored
core is the blocker. What gate 5 did ship:

* `compiler/indus.s` is **frozen** (banner in the file, sha256 pinned);
* `tests/phase5.sh` — 28 checks pinning the floor's hash, size and error-code
  count, re-proving that everything above the floor needs no assembler, and
  pinning the census behind the blocker so it cannot stop being true quietly;
* no file named `seed2` exists, and the suite fails if one appears undescribed.

The ladder today: hand bytes (`seed.exe`) → binutils → **everything above is
Indus**.

## Constraints that never relax

* Name **Indus**, extension `.indus` (never `.ind`), English keywords only.
* One canonical grammar: no synonyms, no optional syntax, no aliases.
* AI-agent-first: every error machine-readable, every construct unambiguous.
* Compile-time verification only, zero runtime cost.
* No Python, Rust, C, Go, JS in the toolchain — not at any stage, not temporarily.
* Peak memory reported from tests at every phase; 1 GB is the hard ceiling, not the
  target.
* No speed claims until a native backend is benchmarked on the target hardware.
