# Indus

An AI-first general-purpose programming language, compiled directly to native binaries.

**Status: Phase 0 complete — the machine-code seed runs.** There is no compiler yet, and
no Indus language implementation in this repository. That is deliberate.

## Locked rules

- Name: **Indus**. Source files: **`.indus`** only (`.ind` is never valid).
- Keywords and syntax: English only.
- Primary user is an AI coding agent, not a human.
- **No host/building language in the delivered toolchain.** No Python, Rust, C, Go, JS,
  no transpilers, no Cargo dependencies, no language runtime. `.indus` must become native
  x86-64 through Indus-native code only.
- Final performance target: Rust-comparable native binaries. Verification cost is
  compile-time only; nothing is claimed before it is benchmarked.

## What is actually here

| Path | What it is | State |
|---|---|---|
| [`seed.bin`](seed.bin) | 471-byte hand-authored x86-64 ELF executable | **runs** |
| [`seed.hex`](seed.hex) | the same bytes as authored hex (source of truth) | audited |
| [`SHA256SUMS`](SHA256SUMS) | SHA-256 of `seed.bin`, `seed.hex`, the stage-1 fixture | verified |
| [`DISASSEMBLY.md`](DISASSEMBLY.md) | field-by-field ELF map + full instruction listing + objdump cross-check | — |
| [`docs/SEED.md`](docs/SEED.md) | the seed's contract: syscalls, memory, exit codes, stage-1 ABI, limits | — |
| [`docs/BOOTSTRAP.md`](docs/BOOTSTRAP.md) | Phase 0 → 3 path, with acceptance criteria per phase | — |
| [`tests/phase0.sh`](tests/phase0.sh) | acceptance harness: checksums, hex/bin identity, execution, real loader test | 11/11 pass |
| [`tests/stage1-fixture.hex`](tests/stage1-fixture.hex) | 86-byte hand-authored stage-1 blob used to prove the loader works | runs |

## Try it

```sh
./seed.bin ; echo "exit=$?"
# indus seed v0.1
# no stage1.bin: seed ok, loader idle
# exit=0
```

The seed is also a real loader. `tests/phase0.sh` materialises the 86-byte stage-1 fixture
next to a copy of the seed and proves the seed maps it, upgrades it to `R|X`, and jumps
into it — the fixture then checks the ABI registers it was handed:

```
indus seed v0.1
stage1 loaded: jumping
stage1: hello from machine code
exit=42          # 42 = "the byte count in rsi was correct"; 41 would mean the ABI was wrong
```

Run the acceptance checks yourself:

```sh
sh tests/phase0.sh
```

## How the seed was made (no compiler involved)

Every byte in `seed.bin` was authored by hand in `seed.hex` from the x86-64 ISA and the
ELF64 format: 64-byte ELF header, 56-byte `PT_LOAD` program header, 265 bytes of code, 86
bytes of data. `seed.hex` → `seed.bin` is a byte transcription (one `printf` per byte);
`tests/phase0.sh` re-derives it on every run and fails if the committed binary differs by a
single byte. `objdump` is used only to *check* the hand listing, never to produce the
artifact.

## What the seed cannot do — no exaggerations

- It does not read, check, or compile `.indus` source. There is no Indus implementation in
  the chain yet.
- It has no assembler, no relocations, no symbols, no linking, no arguments, no
  environment.
- It loads exactly one hard-coded path (`stage1.bin`) from the current directory and trusts
  it completely; there is no integrity check on the loaded bytes, so loading a file that is
  not machine code kills the process with a signal (observed: `SIGSEGV`, shell exit 139) —
  the harness asserts exactly that rather than pretending it is handled.
- It is x86-64 Linux only, `ET_EXEC` at a fixed `0x400000`, and not PIE.
- No performance claim of any kind is made at Phase 0.

## Next: Phase 1

A stage-1 assembler/codegen subset written in Indus, entered through the ABI in
[`docs/SEED.md`](docs/SEED.md) §2. The seed stays frozen at 471 bytes; every new
capability must be implemented above it, in Indus. See
[`docs/BOOTSTRAP.md`](docs/BOOTSTRAP.md).

## License

Not yet chosen. Until one is added, the contents are provided for review only.
