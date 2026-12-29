# The Indus seed — Phase 0 contract

The seed is the first artifact in the Indus bootstrap chain and the only artifact in
the repository that is not written in Indus. It exists for exactly one reason: to get a
machine to execute hand-authored bytes **without any host language in the loop**, so
that everything after it can be written in Indus.

- File: [`seed.bin`](../seed.bin) (471 bytes), authored in [`seed.hex`](../seed.hex)
- Listing: [`DISASSEMBLY.md`](../DISASSEMBLY.md)
- Checksums: [`SHA256SUMS`](../SHA256SUMS)
- Status: **working, tested** (`sh tests/phase0.sh` → 11/11 checks pass on this machine)

## 1. What it does

1. Writes `indus seed v0.1\n` to stdout (`write(2)`).
2. `mmap`s 1 MiB of anonymous memory, read+write.
3. Opens `stage1.bin` from the current working directory (`open(2)`).
   - If it cannot be opened, or reads zero bytes, the seed writes
     `no stage1.bin: seed ok, loader idle\n` and exits **0**.
4. Reads the file into the mapping (`read(2)`), closes it, upgrades the mapping to
   read+execute with `mprotect(2)`.
5. Writes `stage1 loaded: jumping\n`, then `call`s the image with the ABI below.

Nothing else. There is no parser, no output formatting, no file system beyond one path,
no argument handling, no error text other than the fixed strings.

## 2. Stage-1 ABI (frozen as of Phase 0)

When the seed transfers control, the machine state is:

| Register | Meaning |
|---|---|
| `rdi` | base address of the loaded image (page-aligned, readable+executable) |
| `rsi` | number of bytes actually read from `stage1.bin` |
| `rdx` | ABI version, currently `1` |
| `rax`, `rcx`, `r8`–`r11` | unspecified |
| `r12`–`r15`, `rbx`, `rbp` | unspecified — the seed does not promise preservation |
| `rsp` | valid 16-byte-aligned stack, one return address pushed by the seed's `call` |

The image is **flat code**, not an ELF: no headers, no relocations, no symbols. The first
byte is the first instruction. It must be position-independent or assume its load address
from `rdi`.

Stage 1 owns the process from that point. If it returns, the seed exits **2** (a
diagnostic: a real stage 1 should exit itself or never return).

## 3. Exit codes

| Code | Meaning |
|---|---|
| `0` | seed ran; no usable `stage1.bin`; idle path taken (Phase 0 self-test pass) |
| `2` | stage 1 was entered and returned to the seed |
| `3` | loader failure: `mmap` or `mprotect` was refused |
| anything else | the loaded stage 1 exited with that code itself |
| `128+N` | the CPU faulted inside the loaded image (e.g. `139` = `SIGSEGV` when the bytes were not code) |

The seed itself never returns a value it did not set explicitly: `0`, `2`, `3` are its
only own outcomes, and the first two are distinguishable from any stage-1 exit code.

## 4. Security-relevant properties

- The seed's own ELF segment is mapped `R|X` (`p_flags = 5`); it never writes to its own
  image and contains no writable data.
- The stage-1 mapping is created `RW` and only then upgraded to `R|X`. There is never a
  page that is simultaneously writable and executable, so the loader is compatible with
  W^X / `noexec` hardening.
- The seed makes no `execve`, no `fork`, no network syscalls, and no syscalls beyond the
  seven listed above. Any audit can be done by reading 265 bytes of code.
- It performs no verification of the loaded bytes: Phase 0 trusts `stage1.bin`
  completely. Integrity checking arrives with stage 2, when there is Indus code able to
  do it. Concretely: loading a text file as stage 1 kills the process with `SIGSEGV`
  (shell exit `139`), which `tests/phase0.sh` asserts rather than hides.

## 5. What the seed provably cannot do (honest limits)

- **No Indus support at all.** It does not lex, parse, check, or compile Indus source. It
  cannot run a single `.indus` program yet.
- **No assembler.** It does not translate mnemonics to bytes. Stage 1 has to provide that.
- **No relocation, symbols, segments, or linking.** One flat blob at one place.
- **No arguments, environment, or exit-code plumbing.** It reads exactly one hard-coded
  path, `stage1.bin`, from the current directory.
- **No diagnostics on failure.** The three messages are fixed strings; there is no way to
  report *why* `open` failed.
- **No self-hosting.** Obvious, but worth stating: this is the floor of the chain, not a
  compiler.
- **x86-64 Linux only.** Other targets need their own seed (a port is a byte-level
  rewrite, not a rebuild).
- **It is not PIE.** `ET_EXEC` at a fixed `0x400000`; ASLR does not apply to the image.

## 6. Loading the *next* stage: how Phase 1 attaches

The seed's job ends at `call *%r13`. Phase 1 therefore starts with three concrete
obligations, all expressible in the ABI above:

1. **Stage-1 entry**: take `rdi`/`rsi`/`rdx`, set up whatever storage it needs inside the
   1 MiB mapping (or ask for more with `mmap` itself — it may make syscalls directly),
   and never depend on the seed after entry.
2. **An input path**: read Indus source from a file it opens itself. The seed does not
   hand over file descriptors, so stage 1 does its own `open`/`read`.
3. **Emit native code and execute it**: stage 1 is not allowed to be "an assembler written
   in a host language". It must be machine code that accepts bytes and produces machine
   code, then `mprotect`s its own output and jumps into it.

The seed stays frozen at 471 bytes. It is not extended to make stage 1 easier: every
capability must be implemented in Indus, in the chain above it. If a future phase needs a
new syscall, the seed already permits it — stage 1 can make syscalls itself.

## 7. Reproducing and auditing

```sh
sh tests/phase0.sh        # checksum + hex/bin identity + execution + loader test
readelf -h -l seed.bin    # the header is real, inspect it
objdump -D -b binary -m i386:x86-64 -M att --adjust-vma=0x400000 seed.bin
./seed.bin; echo $?       # 0, prints two lines
```

`seed.hex` → `seed.bin` is a byte transcription (one `printf` per byte, no assembler).
`tests/phase0.sh` re-derives the binary from the hex on every run and fails if the
committed binary differs by even one byte.
