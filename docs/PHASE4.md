<img src="../assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

# Phase 4 — the compiler you deploy

**Status: done** (route 3; route 2 followed in phase 5 — see `docs/PHASE5.md`).
The toolchain is one file. `bootstrap/indus.exe` is a 14 848-byte
i386 PE32 executable — the exact image the bootstrap ladder produces from
`stage2/compiler.indus` — and it rebuilds itself from its own source:

```
$ ./compiler/indus < stage2/compiler.indus > /tmp/cc1.exe     # the ladder's output
$ cmp /tmp/cc1.exe bootstrap/indus.exe && echo "shipped = built"
shipped = built

$ tests/pe_loader bootstrap/indus.exe < stage2/compiler.indus > /tmp/self.exe
$ cmp /tmp/self.exe bootstrap/indus.exe && echo "regenerates itself"
regenerates itself
```

| Item | Value |
|---|---|
| `bootstrap/indus.exe` | 14 848 B, i386 PE32, hash pinned in `SHA256SUMS` |
| sections | `.text` RX at `0x10000`, `.idata` RW at `0x2000`, `.data` RW at `0x3000` |
| imports | `GetStdHandle`, `WriteFile`, `ExitProcess`, `ReadFile` — one DLL, `KERNEL32.dll` |
| needs | nothing else: no CRT, no runtime, no DLL beyond `kernel32`, no installer |
| suite | `sh tests/phase4.sh` → **67 passed, 0 failed** |

---

## 1. What "the toolchain" means now

Copy one file to the target machine and compile:

```
indus.exe < hello.indus > hello.exe
```

There is no second file to install, no environment variable, no runtime to place on
`PATH`, no host language anywhere in that command. The compiler writes a complete
PE32 executable, which then runs on the same machine, because it is a PE32
executable made of the four `kernel32` calls above.

The rest of this repository exists to make that one sentence checkable, and to keep
the *source* of that binary in the repository rather than only its bytes.

## 2. What Phase 4 proves

| Claim | Evidence |
|---|---|
| the shipped binary is the ladder's output, not a hand-tweaked artifact | stage 1's build of `stage2/compiler.indus` is byte-identical to `bootstrap/indus.exe`; the file is in `SHA256SUMS` |
| the shipped binary is its own compiler | run on its own source it emits itself, byte for byte |
| it needs no assembler and no linker | the suite rebuilds `hello.exe` with a `PATH` stripped of `as` and `ld`, and compares it to the full-toolchain result |
| it depends on nothing but `KERNEL32.dll` | import table parsed: exactly four entries, one DLL, no CRT imports |
| it emits valid containers | the same 15 loader rules Phase 0 applies to `seed.exe` pass on its own image and on everything it emits |
| it compiles real programs | `hello` prints, `sum` exits 55, `upper` uppercases stdin, `decimal` formats 1234, `bits` builds 144 with shifts and masks, `array` sums an indexed array to 212 — all six images byte-identical to stage 1's |
| the rung below it is still reproducible | `compiler/indus` rebuilds bit-identically from `compiler/indus.s` with `as`/`ld` |

## 3. What is still not self-contained — precisely

The deployable compiler is self-hosted. The *rebuild-from-nothing* path is not yet,
and the remaining dependency is exactly one step:

```
seed.hex ──(od + awk)──▶ seed.exe ──(binutils as/ld)──▶ compiler/indus (ELF)
                                        ▲
                                        └── the last non-Indus step
compiler/indus ──▶ bootstrap/indus.exe (PE32) ──▶ itself ──▶ itself ──▶ …
```

Everything from `bootstrap/indus.exe` rightwards is Indus: stage 2 is written in
Indus, is compiled by Indus, and reproduces itself. Everything leftwards of it is
the bootstrap floor: `compiler/indus.s` is i386 assembly for Linux, assembled by
`as` and linked by `ld`, because *something* has to assemble the first `.indus`
file. (The seed itself is already binutils-free: `seed.hex` → `seed.exe` is
`od` + `awk`, see `tools/`.)

This is the standard shape of a bootstrap — GCC, Go and Rust all have the same floor
— and it is worth stating plainly rather than implying more: **on the target, no
binutils is needed; to rebuild the target's compiler from source without trusting a
binary, binutils is needed for one step.**

Which raises the trust question that a committed binary always raises. There are two
independent ways to check `bootstrap/indus.exe`, and the suite does both:

* **from the source**, using the floor: stage 1 assembles `stage2/compiler.indus`,
  and the result must match the committed bytes;
* **from itself**, needing nothing: the committed binary compiles its own source and
  must reproduce its own bytes.

A divergence in either direction is a failure, so the binary cannot drift from the
source it claims to come from without the suite noticing.

## 4. Three ways to remove the last rung

Recorded here so Phase 5 can pick one deliberately rather than rediscovering the
options:

1. **Hand-author a PE32 stage 0 that assembles `compiler/indus.s`.** The `seed.exe`
   route, extended: grow the hand-written seed until it can assemble the GAS/Intel
   subset stage 1 uses (`.set`, `.space`, `OFFSET`, the directive set, `rep stosb`
   and friends). Truest to the project's spirit — no host tool at all — and the
   largest job: stage 1's source is 43 721 bytes of assembly across ~1 900 lines,
   and the assembler that consumes it has to handle more syntax than the Indus
   subset stage 2 accepts.
2. **Move the floor down to a tiny assembler for the Indus subset.** Rewrite stage 1
   *in the Indus subset itself* (as stage 2 already is), and hand-author only a
   minimal PE32 assembler for that subset. This is the classic two-stage
   self-referential bootstrap: the hand-written part becomes small and auditable,
   and the "real" compiler is Indus source. Recommended: it is the only route where
   the hand-written core stops growing.
3. **Keep the floor and pin it.** Ship the binary (this phase), rely on the
   reproducible build plus `SHA256SUMS` plus the fixpoint. Honest, already done, but
   it leaves binutils in the from-scratch path and a binary in the trust base.

Phase 4 takes route 3 as far as it goes — the binary is reproducible from both
directions and tested that way — and leaves the choice between routes 1 and 2 open.

**Update, phase 5.** Route 2 was taken and is done: stage 1 exists in the subset
(`stage1/compiler.indus`), and under it a **CORE-only** `seed2` shipped as bytes
(`bootstrap/seed2.hex`, 14 336 bytes PE32 / 24 576 ELF32, with its source in
`bootstrap/seed2.indus` and its disassembly in `DISASSEMBLY-seed2.md`) assembles
it byte-identically. CORE is the 29 mnemonics, four memory operand kinds, five
directives, 512 labels and 1 536 fixups that stage 1's own source calls for —
nine mnemonics the full assembler carries are cut from seed2, not from stage 1.
The floor `compiler/indus.s` is **LEGACY**: superseded, still frozen and
hash-pinned at 2 638 lines, still rebuildable with binutils, and off the path from
source to toolchain. `docs/PHASE5.md` has the ladder and the disclosure of where
the first bytes came from; `tests/phase5.sh` (59 checks) walks it with no binutils
and no `compiler/` directory present at all.

## 5. How it is verified

```
sh tests/phase4.sh        # 66 checks: shipped binary, self-regeneration, examples
sha256sum -c SHA256SUMS   # includes bootstrap/indus.exe
```

The suite's four sections:

1. **the shipped compiler is what the ladder produces** — size, header fields
   (`.text` at `0x10000`, entry `0x10000`, `SizeOfImage 0x13000`, no DOS stub),
   byte-identity with stage 1's build, `SHA256SUMS` coverage, exactly four kernel32
   imports and one DLL, and all 15 loader rules.
2. **the shipped compiler regenerates itself** — run on its own source it emits
   itself; and the same rebuild is repeated with `as` and `ld` removed from `PATH`,
   producing an identical `hello.exe`.
3. **it compiles real programs** — all six examples come out byte-identical to
   stage 1's output, and they run: banner, exit 55, uppercased stdin, `1234`, `144`
   built out of shifts and masks, and `212` summed through `[eax+ecx]`.
4. **the rung below is reproducible** — `compiler/indus` rebuilds bit-identically
   from `compiler/indus.s` when binutils is present (skipped, and said so, when it
   is not — which is exactly the case the shipped binary exists for). The comparison
   only holds if the object file keeps the documented name `indus.o`: `ld` records
   the input file's name in `.symtab`, so `-o /tmp/i.o` legitimately produces a
   four-byte-shorter ELF with the same code.

## 6. What Phase 4 does not claim

* **Not run on Windows.** Every execution here is `tests/pe_loader` on Linux; the
  XP SP3 confirmation in `docs/XP-CHECKLIST.md` still has not been performed.
* **The compiler is still a subset compiler.** It assembles instructions and data;
  there are no types, functions or expressions yet — that is Phase 6.
* **No performance claims.** Byte-identity with stage 1 is the goal here; speed is
  measured only on the target, and only later.
* **The floor is off the path.** One binutils step remains only to rebuild the
  legacy `compiler/indus` from `compiler/indus.s`; the ladder from source to
  toolchain now starts at shipped bytes (`docs/PHASE5.md`).

## 7. Next

* **Phase 5 (done)** — route 2, as listed in §4: stage 1 in the subset with a
  CORE-only `seed2` underneath it, shipped as bytes. `docs/PHASE5.md`.
* **Phase 6** — the Indus language proper (types, functions, expressions) on the
  backend Phases 1–3 proved, then peephole work on the encoder.
