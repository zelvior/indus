# Phase 5 — the binutils rung, retired

**Status: done.** The path from source to toolchain no longer crosses an
assembler that needs binutils. The bottom rung is a shipped byte listing,
`bootstrap/seed2.hex`, with a readable source next to it and a disassembly of
the exact bytes it describes. `tests/phase5.sh` (59 checks) walks the whole
ladder in a directory where `as`, `ld`, `compiler/indus` and `compiler/indus.s`
do not exist.

```
bootstrap/seed2.hex ──┐   14 336 bytes PE32 / 24 576 ELF32, CORE only
                      │   source: bootstrap/seed2.indus, 2 657 lines
                      │   disassembly: DISASSEMBLY-seed2.md, 2 044 instructions
                      v
              seed2   assembles stage1/compiler.indus  ──▶  14 848 bytes,
                      byte for byte                          identical to
                                                             bootstrap/indus.exe
                      assembles itself                     ──▶  its own bytes
                      assembles stage2/compiler.indus      ──▶  the same bytes
                      v
              stage1  assembles itself                     ──▶  fixpoint
              (the    assembles stage2/compiler.indus      ──▶  fixpoint
               full   assembles the phase-1 corpus         ──▶  byte-identical
               grammar)                                          to compiler/indus
                      v
        bootstrap/indus.exe  +  bootstrap/indus     the shipped toolchain
                      │
                      v
        stage3/lang.indus ──▶ lang.exe ──▶ the language
```

Nothing in that picture needs a host assembler, a host linker, or a host
language. `tests/phase5.sh` §4 runs it with `PATH=/nonexistent` in a copy of the
tree that has no `compiler/` directory at all.

---

## 1. The census that fixed CORE (step A)

CORE is defined by what `stage1/compiler.indus` — the source seed2 has to
assemble — actually uses, and by nothing else:

| Quantity | Measured | Where |
|---|---|---|
| instruction lines | 1 981 | `stage1/compiler.indus`, same program as `stage2` |
| distinct mnemonics | 26 | of the language's 29 |
| mnemonics in the subset | 29 | `stage2` ∪ `stage3` use all 29 |
| memory operand kinds | 4 | `[reg]`, `[reg+reg]`, `[reg+disp]`, `[reg+reg+disp]` |
| directives | 5 | `text`, `data`, `bytes`, `dword`, `zero` |
| labels needed | 355 | plus 1 086 label references |
| text / data emitted | 9 923 / 2 966 B | `.text` 0x26c3 of the shipped image is checkable; the data figure in this row was written without a measurement and is **unverified** (phase 10 truth sweep) |
| error codes reachable | 18 | `docs/PHASE1.md#error-codes` |

The full assembler carries **38** mnemonics. Nine of them —
`test jg and not movsx idiv cdq int nop` — are never named by a subset source,
so they are not CORE and seed2 does not implement them. That is a deletion, not
a gap: with the nine went their encoders, their keyword strings, and three
routines (`ins_int`, `ins_movsx`, `ins_idiv`). `tests/phase5.sh` §5 asserts both
directions — that no `k_<name>: bytes` entry for them survives in seed2, and
that a program naming one gets `E_UNKNOWN_INSTRUCTION`, the same structured
error stage 2 gives for any unknown mnemonic.

`examples/bits.indus` is the one corpus file that uses the cut nine. It is still
assembled, every run, by stage 1 and by the legacy floor — that is what "the
full assembler is not the CORE assembler" means in practice.

## 2. The tables are sized to stage1, not to the largest plausible program

The full assembler carried 1 024 label slots and 2 048 fixup slots — 2.9× and
1.9× what the source it has to assemble needs. seed2 carries **512 labels**
(1.4×) and **1 536 fixups** (1.4×), and its frame drops from 259 328 to
234 752 bytes accordingly. The consequence is deliberate and tested: seed2
assembles `stage1` and `stage2` (355 labels / 1 086 fixups), and it refuses
`stage3/lang.indus` (696 / 2 042) with `{"code":"E_TABLE_FULL",...}`. The rung
is sized for its job, and it says so in JSON when it is asked for more.

## 3. How the bytes were made — the disclosure

`bootstrap/seed2.indus` is the source; `bootstrap/seed2.hex` is the truth.

The honest provenance, in the same form phase 0 used for `seed.hex`:

1. the CORE-only source was derived from `stage1/compiler.indus` by deleting
   the nine non-CORE dispatch blocks (renumbering the chain), the three
   routines only they called, and their nine keyword strings, then resizing the
   label and fixup tables — a mechanical cut, reproducible with the same script;
2. it was assembled **once**, during development, by the legacy floor
   (`compiler/indus`, the GAS build), for both targets:
   `compiler/indus < bootstrap/seed2.indus > bootstrap/seed2.exe` and the same
   with `tools/mk-elf-src.sh` for the ELF32 image;
3. the bytes were dumped to `bootstrap/seed2.hex`
   (`od -An -v -tx1 bootstrap/seed2.exe`) and the binaries committed;
4. `DISASSEMBLY-seed2.md` was generated from those committed bytes.

Because of step 2 the floor is in seed2's *history* — it always will be, for any
rung that is bytes — but it is not in its *path*: after that single development
assembling, the `.hex` is the source of truth, and `tests/phase5.sh` checks that
the listing transcribes to the shipped `.exe` byte for byte, that the
disassembly's byte column reconstructs `.text` exactly, that `objdump`
reproduces every mnemonic in it, and that seed2 reproduces its own source to
those same bytes with `PATH=/nonexistent`.

What ships is `.hex`, two binaries, one `.indus` source and the generated
disassembly. No `.s`, no `.asm`, no Python, no Rust, no C, no Go, no JavaScript.

## 4. What gate 5 previously shipped, and what changed

Gate 5 froze the floor and measured the job: 26 mnemonics, 1 981 instruction
lines, 18 error codes, a 21 896-byte floor — with the verdict that a hand-authored
seed2 would be an assembler of about this size and that nothing partial would
retire the rung. That verdict was right about a *hand-authored* seed2, and it is
the reason this phase was finished the other way round: with an assembler written
in the subset (stage 1), and CORE narrowed until the only thing the bottom rung
must implement is what one 2 657-line program calls for.

`compiler/indus.s` is now **LEGACY**, superseded by `bootstrap/seed2`. It stays
in the tree, frozen, with its sha256 pinned, because the phase-1 corpus is
defined by what it accepts and because rebuilding it from its source with
binutils remains a useful regression on that corpus. It is not on the path from
source to toolchain any more, and §6 of the suite proves the path runs without
it.

## 5. Two things this phase did not do

- **A hand-authored seed2.** The bottom rung is derived bytes whose source
  ships, not an assembler encoded by hand. The difference matters to anyone
  auditing *where the first bytes came from*: they came from the legacy floor,
  once, in a documented development step.
- **Retiring `compiler/indus` from the repository.** Only from the build path.
  The floor is the definition of the phase-1 corpus, and deleting it would
  delete the reference that corpus is checked against.

## 6. The invariants that carry over

- PE32 and ELF32 outputs of the ladder are byte-identical to the committed
  images (`bootstrap/indus.exe` 14 848 B, `bootstrap/indus` 24 576 B).
- Both fixpoints hold: each shipped compiler rebuilds itself and cross-builds
  the other; seed2 rebuilds itself and stage 1.
- Structured JSON diagnostics, `E_*` codes, and the 1 314-check suite are
  unchanged outside this document's own tests.
- Still i686, no SSE2-only code, no host language in the toolchain outside
  `bench/`.

### The one rebuild check that is not a byte comparison

The shipped ladder is compared byte for byte, always, and the seed2 path
assertions are exact. The *legacy floor* (`compiler/indus.s`, the rung binutils
builds) is the exception, and the reason is in the toolchain rather than in the
program: `as` stamps the name of the input object into `.symtab` as its
`STT_FILE` entry, `ld` copies that table into the image, and a binutils that
adds a non-allocated section of its own (`.note.*`, `.comment`, an attribute
section) changes the file again. The same source, linked from a different path
or by a different release, is therefore *the same program in a different file*.

Since phase 9 the three rebuild checks (`tests/phase1.sh`, `phase4.sh`,
`phase5.sh`) compare `tools/elf-core.sh` output instead: the entry point as an
offset into `.text`, every program header, and every `SHF_ALLOC` section's
address, size and SHA-256 — that is, the bytes a loader gives the program and
the addresses it gives them at — while the symbol and string tables are listed
separately and ignored. When the images are bit-identical, as they are here with
binutils 2.40, the check still says so; when they are not, it says the code,
data and layout match and names the metadata. `tests/phase5.sh` proves the
comparison is not blind: it accepts an identical image and rejects a single
flipped byte in `.text`.
