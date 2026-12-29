# Indus

A general-purpose programming language for AI agents, built to compile straight to
native Windows executables — and to give i386 machines from the Windows XP era a
reason to keep running.

**Status: Phase 0 complete.** There is no compiler yet. What exists is a 1 536-byte
hand-authored i386 PE32 executable that proves the target container and the
execution path are real. Every claim below is scoped to what has actually been run.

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

## Phase 0 deliverable (this commit)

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

## Layout

```
seed.hex                 authoritative byte listing of the seed (96 rows × 16 bytes)
seed.exe                 the PE32 executable, produced from seed.hex
SHA256SUMS               checksums for seed.exe, seed.hex, tests/pe_loader.s
DISASSEMBLY.md           complete file map + annotated disassembly + ABI notes
docs/SEED.md             what the seed proves, what it cannot do, exact environment
docs/BOOTSTRAP.md        Phase 0 → 1 → 2 → 3 self-hosting plan
docs/XP-CHECKLIST.md     how to confirm the seed on a real XP SP3 machine
tests/phase0.sh          108-check acceptance suite (sh + coreutils + binutils only)
tests/pe_loader.s        the verification harness source (i386 asm, not shipped)
tests/pe_loader          the harness binary (ELF32 i386, static, no libc)
```

## Reproduce

```sh
sh tests/phase0.sh                                # full acceptance run
objdump -D -b pei-i386 -m i386 -M intel \
    --start-address=0x401000 --stop-address=0x4010a0 seed.exe   # read the code
sha256sum -c SHA256SUMS
```

Requires only `sh`, coreutils and binutils. Nothing is downloaded, nothing is
compiled by a host-language compiler, and `seed.exe` is derived from `seed.hex` on
every test run.

## Roadmap

* **Phase 0 (done)** — i386 PE32 seed, proven to execute.
* **Phase 1** — stage-1 assembler/code generator written in Indus, bootstrapped from
  the seed: PE writer, instruction templates, two-pass label fixups, per-function
  `objdump` verification.
* **Phase 2** — Indus lexer, parser and incremental verifier with structured JSON
  errors; canonical grammar, one syntax per construct.
* **Phase 3** — self-hosting fixpoint: `sha256(stage2) == sha256(stage2')`, no host
  language in the loop, `.indus` apps compiling directly to PE32.

No performance comparison to any existing language will be made until a native
backend exists and is measured on the target hardware.
