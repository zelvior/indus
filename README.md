# Indus

A general-purpose programming language for AI agents, built to compile straight to
native Windows executables — and to give i386 machines from the Windows XP era a
reason to keep running.

**Status: Phase 1 complete.** Indus source compiles to a working i386 PE32
executable, and that executable runs. What does *not* exist yet: the Indus
language itself — Phase 1 is an assembler-level subset (instructions and data, no
types, no functions, no verifier). Every claim below is scoped to what has actually
been run; `docs/SEED.md` §5 and `docs/XP-CHECKLIST.md` state exactly which
environment was used.

```
$ ./compiler/indus < examples/hello.indus > hello.exe
$ tests/pe_loader hello.exe
hello from indus on pe32
$ echo $?
0
```
---

## Why

Existing toolchains ask an old machine to pay for modern abstractions: a runtime, a
package manager, a 300 MB download, a CPU with SSE2. Indus asks the opposite: one
canonical grammar, compile-time-only verification, zero runtime cost, and output
that is a plain PE32 `.exe` using only Win32 calls that existed before 2003.

* **Primary target** — i386, 1 GB RAM, Windows XP SP3 class: PE32 executables,
  `kernel32`/`user32` surface from the XP era, i686 baseline, **no SSE2-only code**.
* **Toolchain shape** — a single small folder on a USB stick, no installer, no
  internet, no compiler to bootstrap from a download.
* **Language** — English keywords, `.indus` files, line-oriented statements closed
  with `end`, indentation is formatting only. Strict types at function boundaries.
  Every line and function verified incrementally at compile time; any failure is a
  structured JSON error carrying `line`, `code`, `expected`, `actual`, `fix`.
* **No host language** — no Python, Rust, C, Go or JavaScript anywhere in the final
  toolchain, no transpilation, no runtime dependency. `.indus` → native binary.

x86-64 and Linux targets are planned later and are explicitly *not* allowed to
block the i386/XP goal.

## Phase 0 deliverable — the seed

| Item | Value |
|---|---|
| `seed.exe` | 1 536-byte i386 PE32 console executable, hand-authored bytes |
| Container | `MZ` + `PE32`, `ImageBase 0x00400000`, entry `0x1000`, `Subsystem 3`, version 5.1 |
| Imports | `GetStdHandle`, `WriteFile`, `ExitProcess` from `KERNEL32.dll` — XP SP3 natives |
| Code | 96 bytes: print banner, FNV-1a self-test over its own image bytes, exit 0/1 |
| Reproducibility | `seed.hex` (96 × 16 bytes) → `seed.exe`, byte-compared by the test suite |
| Tests | `sh tests/phase0.sh` → **108 passed, 0 failed** |
| Memory | run completes with address space capped at **192 KiB** (kernel-enforced) |

```
$ sh tests/phase0.sh | tail -3
108 passed, 0 failed

$ tests/pe_loader seed.exe ; echo "exit=$?"
indus seed v0.1 [i386 PE32]
selftest: pass (checksum matched)
exit=0
```

## Phase 1 deliverable — stage-1 assembler

| Item | Value |
|---|---|
| `compiler/indus` | 13 776-byte stage-1 assembler — ELF32 i386, static, **no libc** |
| source | `compiler/indus.s`, 27 429 bytes of i386 assembly |
| input | Indus assembly subset on stdin (labels, 19 instruction forms, `bytes`/`dword`) |
| output | 1 536-byte i386 PE32 executable on stdout, byte-reproducible |
| container | `seed.exe`'s validated header + `.idata` template; only entry point and `.text` size patched |
| errors | 8 codes, single-line JSON on stderr, exit 2, no partial output |
| tests | `sh tests/phase1.sh` → **70 passed, 0 failed** |
| memory | compiler completes with address space capped at **256 KiB** |

Every executable stage 1 emits is put through the *same* 13 loader-conformance
rules Phase 0 applies to `seed.exe` (`tests/pe_rules.sh`), so a container defect
cannot hide in compiler output. Language reference, encoding table, limits and the
list of things this rung cannot do: `docs/PHASE1.md`.


## Test environment — stated exactly

The host is a **Linux x86-64** machine that runs 32-bit x86 code natively. There is
**no Wine, no QEMU, no PC emulator and no Windows XP machine** available here, so
`seed.exe` was **not** run on Windows in this phase.

Instead, `tests/pe_loader` — a 9 992-byte **ELF32 i386** program written in i386
assembly (binutils `as`/`ld`, no libc, raw syscalls) — performs the Windows loader's
work: it validates `seed.exe`'s headers, maps `SizeOfImage` at `ImageBase`, copies
sections to their RVAs, resolves the three `kernel32` imports through stdcall thunks
and jumps to `AddressOfEntryPoint`. The seed's own machine code then executes on the
host CPU, byte for byte as shipped.

That is **native execution of the real PE32 image**, not real Windows. It does not
prove Windows-specific loader behaviour. To confirm on the real target, run
`seed.exe` on XP SP3; `docs/SEED.md` §5 lists exactly what each environment does and
does not establish, and what the residual risk is. `docs/XP-CHECKLIST.md` gives the
exact XP SP3 procedure (including a negative control using the `debug.exe` that ships
with XP) and the table of what each outcome would mean.

The compiler's own outputs are executed the same way: every `.exe` stage 1 emits is
mapped and run by the same harness, and must pass the same container rules.

## Layout

```
seed.hex                 authoritative byte listing of the seed (96 rows × 16 bytes)
seed.exe                 the PE32 seed, produced from seed.hex
SHA256SUMS               checksums for seed.exe, seed.hex, tests/pe_loader.s
DISASSEMBLY.md           seed file map + annotated disassembly + ABI notes
compiler/indus.s         stage-1 assembler (i386 assembly, no libc)
compiler/indus           stage-1 binary, ELF32 i386 static
compiler/pe_template.inc generated PE header + .idata blob taken from seed.exe
examples/hello.indus     prints a line, exits 0
examples/sum.indus       loops 1..10, exits 55
tools/gen-pe-template.sh regenerates pe_template.inc from seed.exe (od + awk)
docs/SEED.md             what the seed proves, what it cannot do, exact environment
docs/PHASE1.md           stage-1 language reference, encoding table, error codes
docs/BOOTSTRAP.md        Phase 0 → 1 → 2 → 3 self-hosting plan
docs/XP-CHECKLIST.md     how to confirm on a real XP SP3 machine
tests/phase0.sh          108-check seed/container suite
tests/phase1.sh          70-check compiler suite
tests/pe_rules.sh        shared Windows-loader conformance predicates
tests/pe_loader.s        PE loader harness source (i386 asm, test bench only)
tests/pe_loader          harness binary (ELF32 i386, static, no libc)
```
## Reproduce

```sh
./compiler/indus < examples/hello.indus > hello.exe     # compile Indus -> PE32
tests/pe_loader hello.exe                               # run it
as --32 -o /tmp/indus.o compiler/indus.s && \
  ld -m elf_i386 -static -nostdlib -o compiler/indus /tmp/indus.o   # rebuild stage 1

sh tests/phase0.sh        # 108 checks: seed, container gate, mutation harness
sh tests/phase1.sh        # 70 checks: compiler, emitted binaries, error reports
sha256sum -c SHA256SUMS
```

Requires only `sh`, coreutils and binutils. Nothing is downloaded, no host-language
compiler is involved, `seed.exe` is derived from `seed.hex` on every test run, and
the compiler is assembled from `compiler/indus.s` by `as`/`ld`.

## Roadmap

* **Phase 0 (done)** — i386 PE32 seed, proven to execute.
* **Phase 1 (done)** — stage-1 assembler: Indus source → PE32 executable, with
  two-pass label resolution, structured errors, and every emitted binary gated by
  the same loader rules as the seed. Written in i386 assembly (no host language),
  built with binutils; `docs/PHASE1.md`.
* **Phase 2** — the Indus front end (lexer, parser, incremental verifier) written
  **in Indus** and assembled by stage 1: types at function boundaries, one syntax
  per construct, structured JSON errors at the failing line.
* **Phase 3** — self-hosting fixpoint: `sha256(stage2) == sha256(stage2')`, no host
  language and no binutils in the loop, `.indus` apps compiling directly to PE32,
  the compiler itself a PE32 binary that runs on XP.

No performance comparison to any existing language will be made until a native
backend exists and is measured on the target hardware.
