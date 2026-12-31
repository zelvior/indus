<img src="../assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

# The Indus instruction set

This is the reference for the instruction subset the toolchain encodes: what is in
it, why it grew, how an instruction is added without breaking self-hosting, and
what is still missing. `docs/PHASE1.md` is the language reference for programmers
(statements, memory operands, errors); this document is about the **encoder
contract** that all three implementations must share.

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

## 1. The set today — 38 mnemonics

Operands: `<reg>` is one of `eax ecx edx ebx esp ebp esi edi`; `<reg8>` is
`al cl dl bl`; `<imm>` is decimal or `0x` hex, optionally negative; `<label>` is a
1–15 character name; `<mem>` is one of the four memory shapes in §1.1.

| family | mnemonics | encodings |
|---|---|---|
| stack | `push`, `pop` | `50+rd`, `58+rd`, `6A ib`, `68 id` |
| moves | `mov`, `movzx`, `movsx`, `lea` | `89 /r`, `B8+rd id`, `8B /r`, `8A /r`, `88 /r`, `C7 /0 id`, `0F B6 /r`, `0F BE /r`, `8D /r disp32` |
| calls | `call`, `ret` | `E8 rel32`, `FF 93 <IAT>`, `C3` |
| control | `jmp`, `jne`, `je`, `jb`, `jbe`, `ja`, `jae` | `E9 rel32`, `0F 85/84/82/86/87/83 rel32` |
| control (signed) | `jl`, `jge`, `jle`, `jg` | `0F 8C/8D/8E/8F rel32` |
| logic | `xor`, `and`, `or`, `not`, `test` | `31 /r`, `81 /6 id`, `21 /r`, `81 /4 id`, `09 /r`, `81 /1 id`, `F7 /2`, `85 /r` |
| arithmetic | `add`, `sub`, `cmp`, `inc`, `dec`, `imul`, `div`, `idiv`, `neg` | `01 /r`, `81 /0 id`, `29 /r`, `81 /5 id`, `39 /r`, `81 /7 id`, `80 /7 ib`, `40+rd`, `48+rd`, `69 /r id`, `0F AF /r`, `F7 /6`, `F7 /7`, `F7 /3` |
| shifts | `shl`, `shr` | `C1 /4 ib`, `C1 /5 ib`, `D3 /4`, `D3 /5` |
| system | `int` | `CD ib` (0..255) |
| nothing | `nop` | `90` |

`mov`, `movzx` and the six ALU mnemonics (`add sub and or xor cmp`) also accept a
memory operand as the *source*, and `mov` accepts one as the *destination*:

| form | opcodes |
|---|---|
| `mov <reg>, [<mem>]` / `mov [<mem>], <reg>` | `8B /r` / `89 /r` |
| `mov <reg8>, [<mem>]` / `mov [<mem>], <reg8>` | `8A /r` / `88 /r` |
| `movzx <reg>, [<mem>]` | `0F B6 /r` |
| `movsx <reg>, [<mem>]` | `0F BE /r` |
| `mov [<mem>], <imm32>` | `C7 /0 id` |
| `add`/`or`/`and`/`sub`/`xor`/`cmp` `<reg>, [<mem>]` | `03`/`0B`/`23`/`2B`/`33`/`3B /r` |
| `cmp <reg8>, [<mem>]` | `3A /r` |

Imports are called as `call import0` … `call import3` and expand to
`FF 93 <disp32>` through the IAT slots `0x203C`/`0x2040`/`0x2044`/`0x2048`.

### 1.1 Memory operands — four shapes

`mem_operand` parses the bracketed operand into four scratch slots
(`mem_disp` = *kind*, `r_src` = base, `mem_value` = displacement,
`mem_index` = index) and `modrm00` turns that into bytes:

| kind | shape | modrm | extra bytes |
|---|---|---|---|
| 0 | `[<reg>]` | mod 00, rm = base | none; `esp`/`ebp` refused (`E_OPERAND`) |
| 1 | `[ebx+<label>]` | mod 10, `0x80 \| reg<<3 \| 3` | `disp32` fixup resolved from the label table |
| 2 | `[<reg>+<imm>]` / `[<reg>-<imm>]` | mod 10, `0x80 \| reg<<3 \| base` | `disp32` literal; base `esp` adds SIB `0x24` |
| 3 | `[<reg>+<reg>(*s)]`, `s` in 1/2/4/8 | mod 00, rm 100 | SIB `scale<<6 \| index<<3 \| base`; index `esp` refused; base `ebp` switches to mod 10 plus a zero `disp32` |
| 4 | `[ebx+<label>+<reg>(*s)]`, `s` in 1/2/4/8 | mod 10, `0x80 \| reg<<3 \| 4` | SIB `scale<<6 \| index<<3 \| 3`, then a `disp32` fixup resolved from the label table |

A label displacement is only encodable against `ebx` (kinds 1 and 4);
`[eax+msg]` is `E_OPERAND`, because the fixup machinery records an absolute RVA
and only the `ebx`-relative form has a slot in it.

Kind 4 is the one gate 4e added: a label *and* an index in a single operand, so
an array element is one instruction. `mov eax, [ebx+tab+ecx*4]` is
`8B 84 8B <disp32>` — mod 10 (a disp32 follows), rm 100 (a SIB follows), SIB =
`2<<6 | 1<<3 | 3`. The base is `ebx` by construction, the index may not be
`esp`, and the scale is checked by the verifier (1, 2, 4, 8) before either
encoder sees the line. Without it, stage 3 emitted `lea esi, [ebx+tab]` and then
`mov eax, [esi+eax*4]`: the same address, one instruction more, and `esi` spent
on it.

## 2. Encoder invariants

These are not style choices; the fixpoint and the two-stage byte comparison depend
on them.

* **One shape per statement.** The encoding is a function of the *mnemonic and
  operand kinds*, never of the operand values. `and eax, 255` is `81 /4 id` with a
  full four-byte immediate even though `83 /4 ib` would be shorter, and
  `add eax, 1` is `81 /0 id`, not `05 id` and not `40`. `[ecx+4]` is always
  `mod 10` with a `disp32`, never the `mod 01` `disp8` form a real assembler would
  pick. A value-dependent encoder would still be correct, but it would make the two
  implementations agree only by coincidence — every value would need a test.
* **All branches are `rel32`.** No short (`rel8`) form, no branch relaxation.
  `jne qq` at distance 4 still emits six bytes. This keeps the fixup table one
  record shape (`docs/PHASE1.md` §4) and keeps pass 2 value-free.
* **`mod=11` for register-only forms.** `not`/`neg`/`div` emit `F7` with a
  `modrm` byte of `0xF0 | digit<<3 | rm`, so no memory operand can be spelled.
* **SIB only where it is required.** A SIB byte appears for kind 3 and for kind 2
  with base `esp`; every other memory form uses the base register directly as `rm`.
  A base of `ebp` in kind 3 takes mod 10 and a zero `disp32` rather than the
  `disp8 = 0` a real assembler would emit.
* **A statement ends at the newline.** Handlers consume their whole syntax,
  brackets included, and `stmt_done` checks `at_eol`. Anything left over is
  `E_UNKNOWN_STATEMENT` — the same inputs the verifier rejects, so the two cannot
  disagree about what a line means.
* **No operand is computed in a register across a helper call.** Handlers park
  operands in the scratch slots (`r_dst`, `r_src`, `r_imm`, `r_op`, `r_op2`,
  `mem_disp`, `mem_base`, `mem_index`, `mem_value`); the helpers clobber registers
  freely. This is the bug class that cost the most time in Phase 3
  (`docs/PHASE3.md` §6), so it is a rule, not a habit.

## 3. What has been added, and why

### 3.2a `int` and the two-operand `imul` (37 → 38, and a second form)

The assembler had no way to issue a software interrupt, and no multiply that
did not go through the three-operand `imul`'s immediate. Both were added for
the Linux ELF target (§3 of `docs/PHASE7.md`): the ELF import shims are Indus
assembly, so the subset itself has to be able to say `int 0x80`, and the code
generator wants `imul eax, ecx` instead of a shift-and-add loop.

* **`int <imm>` — `CD ib`.** The immediate is one byte, so it is *range
  checked*: 0..255, `E_RANGE` otherwise. That is the first operand range in the
  set, and it is why the verifier's mnemonic table now carries a range per
  mnemonic instead of a single arity (see `docs/PHASE2.md`).
* **`imul <reg>, <reg>` — `0F AF /r`.** The existing `imul <reg>, <reg>, <imm32>`
  (`69 /r id`) is unchanged; the two forms are told apart by the comma after the
  second operand, and a register name is never a number, so the grammar stays
  canonical and value-free. `dst` is the `reg` field, `src` the `rm` field:
  `imul edx, ebx` is `0F AF D3`.

Neither addition changes an existing encoding, and `tests/phase1.sh` §6f states
that as a byte fixture before it tests the new forms: the old twelve bytes of
`and/or/xor/not/neg/shl/shr/nop` and the old `imul reg, reg, imm` are asserted
verbatim.

### 3.2b The `target` line, and the two containers' RVA bases

`target pe32|elf32` is a *directive*, not an instruction: it changes nothing in
the encoder and everything about where the bytes go. The two targets differ only
in their RVA bases and their import mechanism (see `docs/PHASE7.md` §2), and no
instruction gains a per-target form. The one visible consequence inside the set is
that `call importN` is `FF 93 /r` (IAT) on pe32 and `E8 rel32` (shim label) on
elf32 -- same source line, same semantics, different encodings by target.

### 3.1 Signed control flow and bit manipulation (25 → 35 mnemonics)

* **Signed control flow.** The compiler could only branch on unsigned conditions.
  Any code that reasons about negative numbers — a fixpoint registry, a signed
  comparison, a `while i > 0` that walks through zero — had to be written around the
  gap. `jl`, `jge`, `jle`, `jg` close it with the `0F 8x` family already used by the
  unsigned branches: `8C`, `8D`, `8E`, `8F`.
* **Bit manipulation.** Shifts and bitwise operators were missing entirely, so
  masking, flag synthesis, multiplication by powers of two and field packing were
  impossible to express. `and`, `or` (register and immediate forms), `not`, `neg`,
  `shl`, `shr` (immediate count) close it. `xor` already existed for registers only;
  it now takes an immediate too, through the same `ins_alu` path.

### 3.2 General memory operands and memory-source ALU forms

The subset could address exactly two things: a bare register, and `[ebx+<label>]`.
That is enough for named globals and nothing else — no arrays, no pointers, no stack
frames, and every ALU operation needed its operand in a register first. Two changes:

* **`mem_operand` gained kinds 2 and 3** (`[<reg>+<imm>]`, `[<reg>+<reg>]`), and
  `modrm00` grew the SIB and disp32 paths. `esp`/`ebp` stopped being special in the
  displacement form (they still are in `[<reg>]`, where mod 00 has no encoding for
  them), which is what makes `[ebp-4]` — the shape every real compiler emits for a
  local — work at all.
* **The six ALU mnemonics accept a memory source**, at `r_op2 + 2` (the x86
  `reg ← r/m` direction bit), and `cmp <reg8>, [mem]` is `3A /r`. The
  register-register and register-immediate bytes are unchanged, so every existing
  program emits the same image it did before.

### 3.3 Scale, signed bytes, signed division and variable shifts

The last four gaps that a code generator actually trips over:

* **`[<reg>+<reg>*scale]`** — SIB bits 6-7 were always zero, so indexing an array of
  dwords meant `shl`ing the index first. `scale` must be 1, 2, 4 or 8; anything else
  is `E_OPERAND`.
* **`mov [<mem>], <imm32>`** (`C7 /0 id`) — initialising a slot no longer needs a
  spare register, and it is what `examples/array.indus` uses for `[ebx+x]`.
* **`movsx`** (`0F BE /r`) — `movzx` existed, so a signed byte could only be loaded
  by hand. Without this, `char` cannot exist.
* **`idiv`** (`F7 /7`) and **`shl`/`shr` by `cl`** (`D3 /4`, `D3 /5`) — signed division
  (printing negative numbers) and variable shift counts.
* **`zero <n>`** — a data directive rather than an instruction, but the same gap: an
  array of 32 bytes needed thirty-two `\0` escapes. `zero 32` is now the spelling.

### 3.4 A label and an index in one operand (phase 7 gate 4e)

`[ebx+<label>+<reg>*scale]` — operand kind 4 — is the form a C compiler would
call `array[i]` on a global. Before it, an element access was `lea esi,
[ebx+tab]` and then `mov eax, [esi+eax*4]`: two instructions, plus `esi` held
hostage on the critical path. Now it is one instruction:

```
mov eax, [ebx+tab+ecx*4]        ; 8B 84 8B <disp32>
mov [ebx+tab+ecx*4], ecx        ; 89 84 8B <disp32>
```

mod 10 because a disp32 follows, rm 100 because a SIB follows, SIB =
`scale<<6 | index<<3 | 3`, base `ebx` by construction, and the disp32 resolved
from the label table by the same fixup machinery kind 1 uses. The label is
copied out of `namebuf` before the index register is parsed, because parsing a
register reuses that buffer — the one subtlety in the parser. The index may not
be `esp`, and a label on any other base is still `E_OPERAND`.

The verifier owns the scale now: it scans the instruction for `<reg>*<n>` and
refuses anything but 1, 2, 4, 8 with `E_RANGE` before either encoder sees the
line, so stage 1 and stage 2 cannot disagree about it. `x_range` says so in
words: "an immediate in range, or a scale of 1, 2, 4 or 8".

The statement-end rule came with it: every handler now consumes its whole syntax
(`lea` never used to consume its closing bracket, which nothing noticed until the
check existed) and `stmt_done` requires end-of-line.

Evidence for all three: the byte-level assertions in `tests/phase1.sh` §6c, §6d and
§6e, the 30 new forms in `tests/phase3.sh`, and two examples whose output depends on them —
`examples/bits.indus` (`144`, shifts and masks, signed loop) and
`examples/array.indus` (`212`, eight dwords stored and summed through `[eax+ecx]`,
plus `[eax+4]` and a `[ecx]` pointer) — along with a signed-branch probe whose exit
code diverges if any of the four jumps were encoded with an unsigned condition.

## 4. Adding an instruction

Four places, in this order, then the tests. Missing any one produces a compiler
that is right in one stage and wrong in the other — the fixpoint check catches it,
but only after the ladder is rebuilt.

1. **`compiler/indus.s`** — a dispatch entry before `jmp err_unknown`, the
   `ins_*` handler (operands via `rd_reg`/`rd_reg8`/`rd_num`/`rd_ident`/
   `mem_operand`, `skip_sep` between them, results in the scratch slots), and its
   `i_*` string in `.rodata`. Handlers end with `jmp stmt_done`, never `ret`.
2. **`stage2/compiler.indus`** — a numbered chain block (`d24:` … `jmp err_unknown`
   at the end), the same handler in Indus, and its `k_*` string in `data`. The
   condition for `jcc` handlers arrives in `eax`; `ins_alu`, `ins_unary` and
   `ins_shift` take their group digit in `eax` and store it in `r_op`.
3. **`stage2/frontend.indus`** — one `mn_*` entry in `mntab` (8-byte padded name,
   then `bytes "<arity>\0\0\0"`, 12 bytes per entry) **and** the entry count in
   `mnem_find` (`cmp edx, 37`). The table is scanned linearly; forgetting the count
   bound makes the last entry invisible. A new *operand shape* for an existing
   mnemonic needs no change here — arity is per mnemonic, not per shape.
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
```

## 5. What is still missing — plainly

The set is still assembler-level and small. In rough order of what the next steps
need:

| gap | needed for | note |
|---|---|---|
| `imul <reg>, <reg>` | multiplying without a literal operand | three-operand `69 /r id` only; the verifier's arity table has one arity per mnemonic |
| byte forms beyond `al cl dl bl` | real `char` handling | only the four low byte registers are nameable |
| `setcc`, `cmovcc` | branchless expressions, the usual route from a `cmp` to a boolean | every comparison is a branch today |
| `mul`, `adc`/`sbb`, `xchg` | multi-precision arithmetic | not needed yet; listed so the absence is deliberate |
| `[<reg>+<label>]` | position-independent tables | label displacements are `ebx`-relative only |

Two language-level gaps that are *not* instruction gaps and belong to Phase 6
(`README.md` roadmap): `#` comments are the only comment form, and trailing text
after a complete statement is **not** part of the language — stage 1 happens to
ignore it, the verifier counts it as operands, so a trailing comma is one of the
few inputs where the two disagree. Do not rely on it in programs.

## 6. Deliberate non-choices

* No short branches, no `83` sign-extended immediates, no `disp8` displacements, no
  accumulator `25`/`2D` shortcuts, no `xor eax, eax` → `31 C0` special case beyond
  what the general `rmrr` path emits. Real assemblers pick the shortest form; this
  one picks the fixed one, which is why `and eax, 255` is six bytes and not three,
  and `[ecx+4]` is `mod 10` instead of `mod 01`. The cost is code size (`.text` is
  capped at 32 KiB since phase 9, and the compiler itself needs 0x26c3 of it); the benefit is that
  stage 1 and stage 2 cannot drift.
* `esp`/`ebp` are refused as a base register in `[<reg>]` (`E_OPERAND`): mod 00 has
  no encoding for either. Both work with a displacement.
* No auto-increment or implicit-operand instructions (`mul`, `stos`): every
  instruction that writes a register names it.

## 7. Evidence

| claim | how it is checked |
|---|---|
| 38 mnemonics, one encoding each (two forms for `imul`) | `docs/PHASE1.md` table; `tests/phase1.sh` §6c/§6d/§6f byte assertions |
| every form encodes identically in stage 1 and stage 2 | `tests/phase3.sh` §2, 80 instruction/operand forms |
| the shipped binary knows them too | `tests/phase4.sh` §3, six examples byte-identical to stage 1's |
| the verifier agrees on the set and its arity | `tests/phase2.sh` §3, every example + its own source |
| the new forms compute what they should | `examples/bits.indus` prints `144`; `examples/array.indus` prints `212`; the signed-branch probe exits `7` |
| nothing regressed | the ladder is still a fixpoint: `cmp cc1.exe cc2.exe` prints nothing |
