<img src="../assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

# Phase 0 — the Indus seed

Phase 0 answers one question: **can this project produce a genuine i386 PE32
executable, from hand-authored bytes, that the XP-class target can load and run?**

The answer delivered here is: **the PE32 image is real and it executes real i386
machine code on a real x86 CPU — but it was not executed on Windows XP in this
phase, because no Windows XP machine, VM, Wine or PC emulator was available.**
The exact environment is stated in §5 and repeated in `README.md`. It is not
softened anywhere.

---

## 1. What the seed is

`seed.exe` — 1 536 bytes, a complete i386 PE32 console executable:

* DOS `MZ` header, `e_lfanew = 0x40`, `PE\0\0` at 0x40
* COFF `Machine = 0x014C` (i386), `Characteristics = 0x0103`
* PE32 optional header, `ImageBase = 0x00400000`, entry `0x1000`, `Subsystem = 3`
  (console), subsystem/OS version **5.1** → Windows XP class
* two sections: `.text` (code + strings) and `.idata` (import table)
* three imports, all native `kernel32.dll` functions present on XP SP3:
  `GetStdHandle`, `WriteFile`, `ExitProcess`
* no CRT, no `msvcrt`, no VC++ runtime, no .NET, no manifest, no resources

Behaviour, in 96 bytes of code:

1. obtain `stdout` via `GetStdHandle(STD_OUTPUT_HANDLE)`
2. print `indus seed v0.1 [i386 PE32]` + CRLF
3. compute FNV-1a (32-bit) over the 29 banner bytes **as loaded in memory**
4. compare against the constant embedded in the image
5. match → print `selftest: pass (checksum matched)`, exit code **0**
6. mismatch → print `selftest: FAIL (checksum mismatch)`, exit code **1**

Step 3–6 matter: the program verifies its own code/data reached memory intact.
It is a self-test, not a hard-coded "print pass".

Source of truth is `seed.hex` (96 lines × 16 bytes). `seed.exe` is those bytes
transcribed in order by a `printf` loop in `tests/phase0.sh`, which then compares
the result with `cmp` — so the binary cannot silently drift from its listing.

See `DISASSEMBLY.md` for the complete annotated listing and file map.

## 2. What this proves

| Claim | Evidence |
|---|---|
| The bytes form a structurally valid PE32 image | `objdump -b pei-i386 -p/-h/-D` parses every header, section and import; 108 assertions in `tests/phase0.sh` |
| The image's code is really i386 and really executes | it runs: banner and pass line are printed, exit code 0, from the mapped image at `0x00400000` |
| Imports are resolved by name, the way Windows does it | the harness walks the import table, matches `GetStdHandle`/`WriteFile`/`ExitProcess` against `KERNEL32.dll` and patches the IAT |
| The self-test is genuine | patching one banner byte flips the result to FAIL/exit 1; patching the expected constant does the same |
| It needs no runtime | the image imports nothing but three 1993-era Win32 calls; there is no CRT to link |
| It fits an XP-era machine trivially | 1 536-byte binary; the whole run completes with the address space capped at **192 KiB** |

## 3. What the seed can do

* Load and run on a 32-bit Windows NT line system (XP SP3 included) as a console
  program — subject to §5: that specific claim was *not* executed on Windows here.
* Print through `WriteFile`, exit with a chosen status code, and verify its own
  image bytes.
* Serve as the byte-exact starting point for Phase 1: an assembler that emits
  exactly this kind of PE32 file.

## 4. What the seed cannot do yet — no hedging

* It cannot be rebased: no `.reloc` section, `RELOCS_STRIPPED` is set, so the image
  must get `0x00400000`. If that address were occupied the load would fail.
* It uses exactly three imported functions. There is no generic import machinery,
  only a hand-built `.idata` for these three names.
* No CRT: no `main`, no arguments, no environment, no heap, no `malloc`, no
  formatted I/O, no floating point, no exception handling (SEH), no TLS.
* No file I/O despite `WriteFile` being imported; only the console handle.
* No `Indus` language yet — **not one line of `.indus` source compiles in Phase 0**.
  There is no lexer, no parser, no verifier, no code generator, no compiler.
* Not a toolchain: `seed.exe` is a single hand-assembled program plus a test bench.
* `CheckSum` is 0 (ignored by the console loader).
* It is a *seed*: its only job is to prove the container + execution path is real
  before any compiler exists.

## 5. Test environment — the exact, honest statement

**Host:** Linux x86-64 container, kernel runs 32-bit x86 code natively (verified
separately with a hand-built 32-bit ELF that exited 42).

**Available:** binutils 2.40 (`as`, `ld`, `objdump`, `readelf`), `sh`/`dash`,
coreutils (`od`, `dd`, `cmp`, `sha256sum`, `stat`).

**Not available:** `wine`, `wine64`, `wibo`, `qemu-system-i386`, `qemu-i386`,
`dosbox`, `box86`, a 32-bit Linux loader, `file(1)`, `xxd`, `/usr/bin/time`.

**Therefore:** `seed.exe` cannot be run by the host kernel directly (a PE file is
not an ELF file) and there is no Wine or emulator to run it. What `tests/phase0.sh`
does instead:

1. `tests/pe_loader` — a 9 992-byte **ELF32 i386** program, written in i386
   assembly (`tests/pe_loader.s`), built with `as --32` + `ld -m elf_i386 -static
   -nostdlib`, using raw Linux syscalls — reads `seed.exe`, validates the headers,
   `mmap`s `SizeOfImage` bytes at `ImageBase` with `MAP_FIXED`, copies headers and
   sections to their RVAs, resolves the three imports through thunks with
   **stdcall semantics**, and jumps to `AddressOfEntryPoint`.
2. The seed's own i386 instructions — every byte in `.text` — then execute on the
   host CPU in 32-bit mode. The bytes executed are exactly `seed.exe`'s.
3. `GetStdHandle` maps its argument to the host descriptor (`STD_INPUT` −10 → 0,
   `STD_OUTPUT` −11 → 1, `STD_ERROR` −12 → 2), `WriteFile`/`ReadFile` perform the
   syscall on the handle they are given, and `ExitProcess` exits the process. The
   mapping matters for compilers: diagnostics written to `STD_ERROR` must stay
   separable from an image written to `STD_OUTPUT`, which is how the Phase 1/3
   suites compare stdout and stderr independently.

**What this is:** native execution of the real PE32 image, with the Windows loader's
job (map sections, patch the IAT) performed by a hand-written loader, and three
Win32 calls simulated by thunks.

**What this is not:** it is not Windows, not Windows XP, not Wine, not a PC
emulator, and it does not prove loader behaviour specific to Windows (rebasing
rules, loader lock, DLL search order, 2 GB address-space layout).

**The residual risk this leaves** is small and specific: if the image satisfies the
PE32 format rules as `objdump` reads them, and all the code does is `GetStdHandle`,
`WriteFile`, `ExitProcess` and arithmetic, the remaining Windows-specific risk is
essentially "does XP accept a `RELOCS_STRIPPED` image at `0x00400000` with
`Subsystem 5.1`" — which is what every minimal PE tutorial relies on.

**To close that gap**, run on any real XP SP3 machine (or an XP VM capped at 1 GB):

```bat
C:\> seed.exe
indus seed v0.1 [i386 PE32]
selftest: pass (checksum matched)

C:\> echo %ERRORLEVEL%
0
```

If that output matches, Phase 0 is confirmed on the real target. Until then, the
only claim made here is the one in the paragraphs above.

## 6. Reproduction

```sh
# 1. rebuild the binary from its hex listing and verify integrity
sh tests/phase0.sh

# 2. inspect by hand
od -An -tx1 -N64 seed.exe                       # MZ header
objdump -p seed.exe                             # headers + imports
objdump -h seed.exe                             # sections
objdump -D -b pei-i386 -m i386 -M intel \
        --start-address=0x401000 --stop-address=0x4010a0 seed.exe
sha256sum -c SHA256SUMS

# 3. run it (Linux x86 host, via the verification harness)
tests/pe_loader seed.exe ; echo "exit=$?"
```

`tests/phase0.sh` performs 108 checks: hex→binary round-trip, every header field,
every section field, every import field, `objdump` disassembly text against the
hand-written listing, FNV-1a re-derivation from the file bytes, harness rebuild
determinism, execution, three negative controls (tampered banner, corrupted
constant, garbage input), size, memory floor, absence of any host-language source
in the tree, and `SHA256SUMS` verification.

## 7. Measured numbers

| Metric | Value |
|---|---|
| `seed.exe` size | **1 536 bytes** (1.5 KiB) |
| code size | 96 bytes (`.text` `0x1000`–`0x107F`), plus 96 bytes of string data |
| `.text` / `.idata` raw | 512 B / 512 B, `SizeOfImage` 12 KiB |
| address-space floor for a successful run | **192 KiB** (kernel-enforced `ulimit -v`; 128 KiB fails inside the harness's own startup) |
| verification harness | 9 992 bytes, static, zero shared-library dependencies |
| test suite | 108 passed, 0 failed |
| XP budget | 1 GiB — this phase uses ~0.02 % of it |

## 8. Next: Phase 1

Phase 1 writes the first real Indus tool — an assembler/code generator subset — in
Indus, bootstrapped from these same bytes. See `docs/BOOTSTRAP.md`.

Before Phase 1 starts, the XP gate in `docs/XP-CHECKLIST.md` should be closed: the
same binary, the same expected output, on an XP SP3 machine or VM capped at 1 GB.
