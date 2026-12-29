# The Indus instruction set

This is the reference for the instruction subset the toolchain encodes: what is in
it, why it grew, how an instruction is added without breaking self-hosting, and
what is still missing. `docs/PHASE1.md` is the language reference for programmers
(statements, data, errors); this document is about the **encoder contract** that
all three implementations must share.

Three programs encode the same set, and they must agree byte for byte:

| implementation | file | form |
|---|---|---|
| stage 1 | `compiler/indus.s` | i386 assembly: `instr:` dispatch → `ins_*` handler |
| stage 2 | `stage2/compiler.indus` | Indus: numbered dispatch `d0`…`dN` → `ins_*` handler |
| verifier | `stage2/frontend.indus` | Indus: `mntab` name + arity lookup (accepts/rejects, emits nothing) |

Stage 1 and stage 2 produce the *same image*; the verifier only has to agree on
which statements are legal and how many operands they take. `docs/PHASE3.md` proves
the first pair agree; `docs/PHASE2.md` proves the verifier accepts everything stage 1
accepts.

## 1. The set today — 35 mnemonics

Operands: `<reg>` is one of `eax ecx edx ebx esp ebp esi edi`; `<reg8>` is
`al cl dl bl`; `<imm>` is decimal or `0x` hex, optionally negative; `<label>` is a
1–15 character name; `[<reg>]` is one base register; `[ebx+<label>]` is the only
displacement form (`ebx` holds `ImageBase`).

| family | mnemonics | encodings |
|---|---|---|
| stack | `push`, `pop` | `50+rd`, `58+rd`, `6A ib`, `68 id` |
| moves | `mov`, `movzx`, `lea` | `89 /r`, `B8+rd id`, `8B /r`, `8A /r`, `88 /r`, `0F B6 /r`, `8D /r disp32` |
| calls | `call`, `ret` | `E8 rel32`, `FF 93 <IAT>`, `C3` |
| control | `jmp`, `jne`, `je`, `jb`, `jbe`, `ja`, `jae` | `E9 rel32`, `0F 85/84/82/86/87/83 rel32` |
| control (signed) | `jl`, `jge`, `jle`, `jg` | `0F 8C/8D/8E/8F rel32` |
| logic | `xor`, `and`, `or`, `not`, `test` | `31 /r`, `81 /6 id`, `21 /r`, `81 /4 id`, `09 /r`, `81 /1 id`, `F7 /2`, `85 /r` |
| arithmetic | `add`, `sub`, `cmp`, `inc`, `dec`, `imul`, `div`, `neg` | `01 /r`, `81 /0 id`, `29 /r`, `81 /5 id`, `39 /r`, `81 /7 id`, `80 /7 ib`, `40+rd`, `48+rd`, `69 /r id`, `F7 /6`, `F7 /3` |
| shifts | `shl`, `shr` | `C1 /4 ib`, `C1 /5 ib` |
| nothing | `nop` | `90` |

Imports are called as `call import0` … `call import3` and expand to
`FF 93 <disp32>` through the IAT slots `0x203C`/`0x2040`/`0x2044`/`0x2048`.

## 2. Encoder invariants

These are not style choices; the fixpoint and the two-stage byte comparison depend
on them.

* **One shape per statement.** The encoding is a function of the *mnemonic and
  operand kinds*, never of the operand values. `and eax, 255` is `81 /4 id` with a
  full four-byte immediate even though `83 /4 ib` would be shorter, and
  `add eax, 1` is `81 /0 id`, not `05 id` and not `40`. A value-dependent encoder
  would still be correct, but it would make the two implementations agree only by
  coincidence — every value would need a test.
* **All branches are `rel32`.** No short (`rel8`) form, no branch relaxation.
  `jne qq` at distance 4 still emits six bytes. This keeps the fixup table one
  record shape (`docs/PHASE1.md` §4) and keeps pass 2 value-free.
* **`mod=11` for register-only forms.** `not`/`neg`/`div` emit `F7` with a
  `modrm` byte of `0xF0 | digit<<3 | rm`, so no memory operand can be spelled.
* **No operand is computed in a register across a helper call.** Handlers park
  operands in the scratch slots (`r_dst`, `r_src`, `r_imm`, `r_op`, `r_op2`,
  `mem_*`); the helpers clobber registers freely. This is the bug class that cost
  the most time in Phase 3 (`docs/PHASE3.md` §6), so it is a rule, not a habit.

## 3. What this increment added, and why

Ten mnemonics. Two needs drove them:

* **Signed control flow.** The compiler could only branch on unsigned conditions
  (`jb`/`ja`/`jle`-free). Any code that reasons about negative numbers — a
  fixpoint registry, a signed comparison, a `while i > 0` that walks through zero —
  had to be written around the gap. `jl`, `jge`, `jle`, `jg` close it with the
  `0F 8x` family already used by the unsigned branches: `8C`, `8D`, `8E`, `8F`.
* **Bit manipulation.** Shifts and bitwise operators were missing entirely, so
  masking, flag synthesis, multiplication/division by powers of two and
  field packing were impossible to express. `and`, `or` (register and immediate
  forms), `not`, `neg`, `shl`, `shr` (immediate count) close it. `xor` already
  existed for registers only; it now takes an immediate too, through the same
  `ins_alu` path, because leaving one of the four bitwise operators out would be
  an accident waiting to be rediscovered.

Evidence for each: the byte-level assertions in `tests/phase1.sh` §6c (fixed-width
immediates, `F7 /2`/`/3`, `C1 /4`/`/5`), the 13 new forms in `tests/phase3.sh`
(both stages emit identical images), and `examples/bits.indus`, a program whose
output depends on every one of them (`144`), plus a signed-branch probe whose exit
code diverges if any of the four jumps were encoded with an unsigned condition.

## 4. Adding an instruction

Four places, in this order, then the tests. Missing any one produces a compiler
that is right in one stage and wrong in the other — the fixpoint check catches it,
but only after the ladder is rebuilt.

1. **`compiler/indus.s`** — a dispatch entry before `jmp err_unknown`, the
   `ins_*` handler (operands via `rd_reg`/`rd_reg8`/`rd_num`/`rd_ident`,
   `skip_sep` between them, results in the scratch slots), and its `i_*` string in
   `.rodata`. Handlers end with `jmp stmt_done`, never `ret`.
2. **`stage2/compiler.indus`** — a numbered chain block (`d24:` … `jmp err_unknown`
   at the end), the same handler in Indus, and its `k_*` string in `data`. The
   condition for `jcc` handlers arrives in `eax`; `ins_alu`, `ins_unary` and
   `ins_shift` take their group digit in `eax` and store it in `r_op`.
3. **`stage2/frontend.indus`** — one `mn_*` entry in `mntab` (8-byte padded name,
   then `bytes "<arity>\0\0\0"`, 12 bytes per entry) **and** the entry count in
   `mnem_find` (`cmp edx, 35`). The table is scanned linearly; forgetting the count
   bound makes the last entry invisible.
4. **`docs/PHASE1.md`** — the instruction table, so the language reference stays
   the single source of truth for what a programmer may write.

Then: add the form to the `for form in` probe list in `tests/phase3.sh` (stage-1
versus stage-2 byte identity), add a runtime or byte assertion to
`tests/phase1.sh`, rebuild the ladder, regenerate `bootstrap/indus.exe`, and update
`SHA256SUMS`. The `SHA256SUMS` check in `tests/phase1.sh` §9 and `tests/phase0.sh`
fails loudly if any of that is skipped.

Rebuild the ladder:

```sh
./compiler/indus < stage2/compiler.indus > /tmp/cc1.exe            # stage 2
tests/pe_loader /tmp/cc1.exe < stage2/compiler.indus > /tmp/cc2.exe
cmp /tmp/cc1.exe /tmp/cc2.exe && echo fixpoint                     # must print
cp /tmp/cc1.exe bootstrap/indus.exe                                # ship it
sha256sum bootstrap/indus.exe >> /dev/null                         # then fix SHA256SUMS
```

## 5. What is still missing — plainly

The set is still assembler-level and small. In rough order of what the next steps
need:

| gap | needed for | note |
|---|---|---|
| `[<reg>+disp32]`, `[<reg>+<reg>*scale]` | arrays, structs, pointer arithmetic | `mem_operand` currently accepts `[<reg>]` and `[ebx+<label>]` only |
| `movsx`, and byte forms beyond `al cl dl bl` | signed bytes, real `char` handling | `movzx` exists; there is no sign-extending load |
| signed `idiv`, `imul reg,reg` | printing negative numbers, signed arithmetic | only unsigned `div` and three-operand `imul` |
| `setcc`, `cmovcc` | branchless expressions, the usual route from a `cmp` to a boolean | every comparison is a branch today |
| `mul`, `adc`/`sbb`, `xchg` | multi-precision arithmetic | not needed yet; listed so the absence is deliberate |
| `shl`/`shr` by `cl` | variable shift counts | only an immediate count |
| `leave`, `enter` | nothing — argument passing is by `push`/`ret` | the subset has no calling convention to describe |
| `rep movs`-style block moves | fast copies | `.data` initialisers are emitted byte by byte |

Two language-level gaps that are *not* instruction gaps and belong to Phase 6
(`README.md` roadmap): `#` comments are the only comment form, and trailing text
after a complete statement is **not** part of the language — stage 1 happens to
ignore it, the verifier counts it as operands, so a trailing comma is one of the
few inputs where the two disagree. Do not rely on it in programs.

## 6. Deliberate non-choices

* No short branches, no `83` sign-extended immediates, no accumulator `25`/`2D`
  shortcuts, no `xor eax, eax` → `31 C0` special case beyond what the general
  `rmrr` path emits. Real assemblers pick the shortest form; this one picks the
  fixed one, which is why `and eax, 255` is six bytes and not three. The cost is
  code size (`.text` is capped at 16 KiB, and the compiler itself needs 0x1f16 of
  it); the benefit is that stage 1 and stage 2 cannot drift.
* `esp`/`ebp` are refused as a base register (`E_OPERAND`): both need extra
  encoding bytes this rung does not emit.
* No auto-increment or implicit-operand instructions (`mul`, `stos`): every
  instruction that writes a register names it.

## 7. Evidence

| claim | how it is checked |
|---|---|
| 35 mnemonics, one encoding each | `docs/PHASE1.md` table; `tests/phase1.sh` §6c byte assertions |
| every form encodes identically in stage 1 and stage 2 | `tests/phase3.sh` §2, 50 instruction/operand forms |
| the shipped binary knows them too | `tests/phase4.sh` §3, five examples byte-identical to stage 1's |
| the verifier agrees on the set and its arity | `tests/phase2.sh` §3, every example + its own source |
| the new forms compute what they should | `examples/bits.indus` prints `144`; the signed-branch probe exits `7` |
| nothing regressed | the ladder is still a fixpoint: `cmp cc1.exe cc2.exe` prints nothing |
