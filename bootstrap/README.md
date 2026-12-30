# bootstrap/ — the compiler, as one file per target

`indus.exe` is the Indus compiler for Windows: a 14 336-byte i386 PE32 executable,
the exact image the bootstrap ladder produces from `stage2/compiler.indus`. It needs
nothing but `KERNEL32.dll` (`GetStdHandle`, `WriteFile`, `ExitProcess`, `ReadFile`)
— no CRT, no runtime library, no installer, no host language.

`indus` is the same compiler for Linux: a 24 576-byte static i386 ELF32 executable,
built from the same `stage2/compiler.indus` with `target elf32` inserted after the
`unit` line (`tools/mk-elf-src.sh` prints that source). No `PT_INTERP`, no dynamic
section, no libc: its whole runtime is four `int 0x80` shims appended to `.text`.
Both compilers build both images, byte for byte.

Why a binary is committed here: it *is* the toolchain you deploy. Copy one file to
an XP-era machine, and

```
indus.exe < hello.indus > hello.exe
```

is a complete build. Everything else in this repository exists to prove that file is
what it claims to be:

| Claim | How it is checked |
|---|---|
| it is what the ladder produces | `./compiler/indus < stage2/compiler.indus` is byte-identical to this file |
| it rebuilds itself from its own source | `tests/pe_loader indus.exe < stage2/compiler.indus` is byte-identical to this file |
| the ladder below it is reproducible | `compiler/indus` rebuilds bit-identically from `compiler/indus.s` with `as`/`ld` |
| it compiles real programs | all six examples come out byte-identical to stage 1's, and run |
| the ELF twin is the same compiler | each image rebuilds itself and cross-builds the other, byte for byte (`tests/phase7.sh` §2) |
| it needs no assembler or linker | it builds `hello.exe` with no `as`/`ld` on `PATH` |

Rebuild it with:

```
./compiler/indus < stage2/compiler.indus                    > bootstrap/indus.exe
./compiler/indus < $(./tools/mk-elf-src.sh) > bootstrap/indus
chmod +x bootstrap/indus
```

Verify everything with `sh tests/phase4.sh` (66 checks) for the PE32 image and
`sh tests/phase7.sh` (60 checks) + `sh tests/elf_rules.sh` (84 checks) for both. The remaining non-Indus dependency in a
from-scratch rebuild — `compiler/indus` is still an ELF assembled by binutils, because
something has to assemble the first `.indus` file — is scoped in `docs/PHASE4.md`.
