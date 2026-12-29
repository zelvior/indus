# bootstrap/ — the compiler as a single PE32 binary

`indus.exe` is the Indus compiler: an 11 776-byte i386 PE32 executable, the exact
image the bootstrap ladder produces from `stage2/compiler.indus`. It needs nothing
but `KERNEL32.dll` (`GetStdHandle`, `WriteFile`, `ExitProcess`, `ReadFile`) — no CRT,
no runtime library, no installer, no host language.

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
| it compiles real programs | all five examples come out byte-identical to stage 1's, and run |
| it needs no assembler or linker | it builds `hello.exe` with no `as`/`ld` on `PATH` |

Rebuild it with:

```
./compiler/indus < stage2/compiler.indus > bootstrap/indus.exe
```

Verify everything with `sh tests/phase4.sh` (65 checks). The remaining non-Indus dependency in a
from-scratch rebuild — `compiler/indus` is still an ELF assembled by binutils, because
something has to assemble the first `.indus` file — is scoped in `docs/PHASE4.md`.
