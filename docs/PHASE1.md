<img src="../assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

# Phase 1 — stage-1 assembler

Phase 1 delivers the first real Indus tool: a program that reads Indus source and
writes a working i386 PE32 executable. It is the rung that makes everything after
it possible — once source can be turned into a PE32, the rest of the compiler can
be written *in* Indus.

```
$ ./compiler/indus < examples/hello.indus > hello.exe
$ tests/pe_loader hello.exe
hello from indus on pe32
$ echo $?
0
```

| Artifact | Size | Role |
|---|---|---|
| `compiler/indus.s` | 43 721 B | the whole stage-1 assembler, i386 assembly (2 638 lines) |
| `compiler/indus` | 21 896 B | built binary — ELF32 i386, static, no libc, no shared libraries |
| `compiler/pe_template.inc` | 10 443 B | generated from `seed.exe`: 512-byte header (with `.data` header patched in) + 0xA0-byte `.idata` (4 imports) |
| `examples/hello.indus` | — | prints a line, exits 0 |
| `examples/sum.indus` | — | loops 1..10, exits 55 |
| `examples/upper.indus` | — | reads stdin with `ReadFile`, uppercases a–z, writes it back |
| `examples/decimal.indus` | — | formats 1234 by repeated `div` into a buffer, byte stores |

`sh tests/phase1.sh` → **225 passed, 0 failed**. Peak memory: the compiler completes
with the address space capped at **512 KiB** (`ulimit -v 512`, asserted by the
suite), i.e. two orders of magnitude inside the 1 GB XP budget. The cap moved up
from 384 KiB in Phase 3, when the label and fixup tables were widened to 1024 × 20 B
and 2048 × 28 B so that stage 2's own 33 KiB source fits (`docs/PHASE3.md`), and
again in Phase 8, when the language compiler outgrew 1 024 labels and the tables
became 1 536 × 20 B and 3 072 × 28 B (`docs/PHASE8.md` §2).

---

## 1. Why this rung is assembly, and why that is not a violation

The locked rule is: no host/building language in the toolchain — no Python, Rust,
C, Go, JS, no transpilation, no runtime dependency. Stage 1 contains none of those.
It is i386 assembly, assembled by binutils (`as`, `ld`), the same tools the Phase 0
test bench already uses, and it links no libc.

It has to be assembly because of the bootstrap order: to write a compiler in Indus,
an Indus compiler must already exist. The ladder is

```
hand-authored bytes (Phase 0 seed)
    -> stage 1: assembler, written in assembly          <- this phase
        -> stage 2: Indus front end, written in Indus and assembled by stage 1
            -> stage 3: self-hosted compiler
                -> Phase 3 fixpoint: sha256(stage2) == sha256(stage2')
```

The binutils dependency is a property of *this rung only*. It disappears when
stage 2 can assemble stage 3, and `docs/BOOTSTRAP.md` records that as the Phase 3
exit criterion. Nothing produced by stage 1 depends on binutils: emitted `.exe`
files are pure PE32 that import four `kernel32` functions and nothing else.

`compiler/indus` itself is an **ELF32 binary for Linux**, not a PE32 for XP: it
talks to the host kernel directly (`read` on stdin, `write` on stdout), which is
the shortest path for this rung. That is now a *choice*, not a gap: the import table
carries `ReadFile` as well as `GetStdHandle`/`WriteFile`/`ExitProcess`, so a stage-1
program can read input and write output with nothing but `kernel32` — the reason the
import set was widened (Phase 2 groundwork). Emitted binaries remain XP SP3 class:
no SSE2, no Vista-era API, subsystem 3.

## 2. The input language (canonical subset)

Line-oriented. Statements are single lines; blocks close with `end`. Indentation is
formatting only — the parser never looks at column position. Comments start with
`#` and run to end of line. Tokens are separated by spaces, tabs or commas.

```
unit <name>            # unit header; the name is recorded and otherwise unused
target pe32|elf32      # optional, only here: the output container. Omitted means
                       # pe32, which is byte-identical to writing "target pe32"
entry <label>          # user entry: must name a code label; the label marks where
                       # user code starts, immediately after the 12-byte prologue
                       # (the container's entry point is the prologue itself)
text                   # start the code block
data                   # start the data block (bytes / dword only)
end                    # closes a block; a second end closes the unit
```

`target` may not appear anywhere else: not twice, not after `entry`, not inside a
section. All three mistakes are structured errors (`E_TARGET_DUP`,
`E_TARGET_POS`, `E_TARGET_UNKNOWN`), not silent fallbacks. `docs/PHASE7.md` §2
describes what the two containers are.

Inside `text`, a line is either a label definition (`name:`) or one instruction.
A label may share a line with an instruction.

Inside `data`, a line is `name: bytes "..."`, `name: dword <number>` or
`name: zero <count>` (that many zero bytes — the way to reserve space for an array).

### Instructions stage 1 encodes

The complete set is 38 mnemonics; `docs/ISA.md` gives the family breakdown, the
encoder invariants (fixed-width immediates, `rel32`-only branches) and the list of
what is still missing.

| Statement | Encoding | Notes |
|---|---|---|
| `push <reg>` | `50+rd` | |
| `pop <reg>` | `58+rd` | |
| `push <imm>` | `6A ib` / `68 id` | smallest form chosen automatically |
| `mov <reg>, <reg>` | `89 /r` | |
| `mov <reg>, <imm32>` | `B8+rd id` | |
| `mov <reg>, [<mem>]` | `8B /r` | load a dword through any memory operand (see below) |
| `mov [<mem>], <reg>` | `89 /r` | store a dword through any memory operand |
| `mov <reg8>, [<mem>]` | `8A /r` | `al cl dl bl`; load a byte |
| `mov [<mem>], <reg8>` | `88 /r` | store a byte |
| `mov <reg>, [ebx+<label>]` | `8B /r disp32` | load a dword from `.data` in one instruction |
| `mov [ebx+<label>], <reg>` | `89 /r disp32` | store a dword to `.data` |
| `mov <reg8>, [ebx+<label>]` / `mov [ebx+<label>], <reg8>` | `8A /r` / `88 /r` | byte forms of the two above |
| `movzx <reg>, [<mem>]` | `0F B6 /r` | zero-extend a byte into a 32-bit register |
| `movsx <reg>, [<mem>]` | `0F BE /r` | sign-extend a byte into a 32-bit register |
| `mov [<mem>], <imm32>` | `C7 /0 id` | store a literal without a spare register |
| `lea <reg>, [ebx+<label>]` | `8D /r disp32` | `disp32` = label RVA, fixed up |
| `call import0` | `FF 93 3C 20 00 00` | `GetStdHandle` via the IAT slot at `0x203C` |
| `call import1` | `FF 93 40 20 00 00` | `WriteFile` at `0x2040` |
| `call import2` | `FF 93 44 20 00 00` | `ExitProcess` at `0x2044` |
| `call import3` | `FF 93 48 20 00 00` | `ReadFile` at `0x2048` |
| `call <label>` | `E8 rel32` | rel32 fixed up |
| `jmp <label>` | `E9 rel32` | |
| `jne`/`je`/`jb`/`jbe`/`ja`/`jae <label>` | `0F 8x rel32` | unsigned conditions, `CF`/`ZF` |
| `jl`/`jge`/`jle`/`jg <label>` | `0F 8C`/`8D`/`8E`/`8F rel32` | signed conditions, `SF`/`OF` |
| `xor <reg>, <reg>` / `<reg>, <imm32>` | `31 /r` / `81 /6 id` | |
| `and <reg>, <reg>` / `<reg>, <imm32>` | `21 /r` / `81 /4 id` | |
| `or <reg>, <reg>` / `<reg>, <imm32>` | `09 /r` / `81 /1 id` | |
| `not <reg>` / `neg <reg>` | `F7 /2` / `F7 /3` | one register, mod 11 |
| `shl <reg>, <imm8>` / `shr <reg>, <imm8>` | `C1 /4 ib` / `C1 /5 ib` | logical shifts; count is a literal |
| `shl <reg>, cl` / `shr <reg>, cl` | `D3 /4` / `D3 /5` | variable count; only `cl` is accepted |
| `add <reg>, <reg>` / `<reg>, <imm32>` | `01 /r` / `81 /0 id` | |
| `sub <reg>, <reg>` / `<reg>, <imm32>` | `29 /r` / `81 /5 id` | |
| `cmp <reg>, <reg>` / `<reg>, <imm32>` | `39 /r` / `81 /7 id` | |
| `cmp <reg8>, <imm8>` | `80 /7 ib` | byte compare, e.g. `cmp al, 97` |
| `cmp <reg8>, [<mem>]` | `3A /r` | byte compare against memory |
| `add`/`sub`/`and`/`or`/`xor`/`cmp` `<reg>, [<mem>]` | `03`/`2B`/`23`/`0B`/`33`/`3B /r` | the register is the destination |
| `test <reg>, <reg>` | `85 /r` | |
| `div <reg>` | `F7 /6` | unsigned `edx:eax / reg`; remainder in `edx` |
| `idiv <reg>` | `F7 /7` | signed `edx:eax / reg`; remainder in `edx` |
| `imul <reg>, <reg>, <imm32>` | `69 /r id` | |
| `imul <reg>, <reg>` | `0F AF /r` | `dst = dst * src`, the two-operand form a code generator wants |
| `int <imm8>` | `CD ib` | `int 0x80` is the Linux system call gate; the immediate must be 0..255 |
| `inc <reg>` / `dec <reg>` | `40+rd` / `48+rd` | |
| `ret`, `nop` | `C3`, `90` | |

Registers: `eax ecx edx ebx esp ebp esi edi` (x86 encoding order); byte registers
`al cl dl bl`. Numbers are decimal or `0x` hex, optionally negative (`push -11`).

A **memory operand** is one of four shapes:

| shape | encoding | notes |
|---|---|---|
| `[<reg>]` | mod 00 | `esp` and `ebp` are refused (`E_OPERAND`): neither has a mod-00 encoding |
| `[<reg>+<imm32>]`, `[<reg>-<imm32>]` | mod 10 disp32 | any base, including `esp` (which then gets a SIB byte) and `ebp` |
| `[<reg>+<reg>]`, `[<reg>+<reg>*1|2|4|8]` | mod 00, rm 100, SIB | the index may not be `esp`; a base of `ebp` adds a zero `disp32` |
| `[ebx+<label>]` | mod 10 disp32 | `ebx` is `ImageBase` (the compiler emits a fixed prologue that loads it), so `[ebx+msg]` addresses `msg` directly, and the `disp32` is an absolute RVA fixed up once the label table is complete |

The displacement is always four bytes — the encoder never shortens `[ecx+4]` to a
`disp8` form, so an operand's encoding does not depend on its value (`docs/ISA.md` §2).
`[<reg>+<label>]` is not a shape: a label displacement is only encoded against `ebx`.

A statement ends at the newline. Anything left over after the last operand — an
extra word, a `;` and the text after it — is `E_UNKNOWN_STATEMENT`, not silently
ignored. `#` is the only comment form, and it may follow a complete statement or
start a line.

Labels are 1–15 characters. Ordinary labels are defined once — a second definition
is `E_DUP_LABEL` — but a **numbered local label** (`1:` … `9:`) may repeat: each digit
counts its own definitions in source order, so `1:` is internally `.L1_1`, `.L1_2`, …,
and a reference `1f` means the *next* definition of digit 1 while `1b` means the most
recent one. That is what makes short local labels usable in a large hand-written
program.

### Limits (enforced, reported as errors)

| Limit | Value | Error |
|---|---|---|
| code bytes (`.text`) | 16 384 | `E_TEXT_FULL` |
| data bytes (`.data`) | 32 768 | `E_DATA_FULL` |
| labels (name 16 B + RVA 4 B each) | 1 536 | `E_TABLE_FULL` |
| unresolved references (28 B each) | 3 072 | `E_TABLE_FULL` |
| imports available | 4 (`import0..3`) | `E_UNDEFINED_LABEL` |
| source size | 131 064 B (`MAXSRC` 0x20000 minus slack) | `E_SOURCE_FULL` |

## 3. How the output is built

The header is fixed; the rest is computed from the program. A program with neither
code nor data past one 512-byte page is 1536 bytes like `seed.exe`; a program with
data gets a third section and is 2048 bytes; a program with more code gets more
`.text` pages and the header fields follow it. The suite compiles a 1212-byte
program (2560 bytes on disk) and asserts every field below.

1. **Prologue**, always first (12 bytes), so user code can use `ebx` as the image
   base:
   ```
   e8 00 00 00 00    call $+5
   5b                pop  ebx                   ; ebx = 0x0041000A, .text+5
   81 eb 05 00 01 00 sub  ebx, 0x00010005      ; ebx = 0x00400000
   ```
   `AddressOfEntryPoint` is `0x10000` — the *start of `.text`*, i.e. the prologue —
   so the prologue always executes. This matters: Windows leaves the registers
   undefined at process entry, so a binary entered at the first statement would be
   relying on whatever a loader happened to leave in `ebx`. Phase 3 fixed exactly
   that (`docs/PHASE3.md` §4).
2. **Instructions** assembled into `.text` at RVA `0x10000`; **`bytes`/`dword`
   data** into `.data` at RVA `0x3000`. Code is `RX`, data is `RW` and not
   executable — the loader gate rejects any image where that is not true. This
   matters on real Windows: an Indus program writes its buffers, and writing into
   `.text` would fault on XP even though the test harness tolerates it.
3. **Fixups**: forward references are recorded as `(offset, kind, name, line)`;
   after the last line, each is resolved (`rel32` for calls/jumps, absolute RVA for
   `lea`) and patched into the section image. A jump or call aimed at a `.data`
   label is refused with `E_LABEL_SECTION`, and an `entry` naming a data label with
   `E_ENTRY_DATA`.
4. **Container**: `compiler/pe_template.inc` — `seed.exe`'s 512-byte header, with
   `NumberOfSections` and a `.data` section header patched in by the generator, plus
   the regenerated `0xA0`-byte `.idata` (descriptor, ILT, IAT, hint/name table for
   four `KERNEL32` imports), byte-for-byte.

### Sizing (all computed, nothing hard-coded)

| Field | Value |
|---|---|
| `.text` VirtualAddress | `0x10000` (above `.idata`/`.data`, so code may grow) |
| `.text` VirtualSize | exact code length |
| `.text` SizeOfRawData | `align(textlen, 0x200)`, at least `0x200` |
| `.text` PointerToRawData | `0x200` (right after the header) |
| SizeOfCode | same as `.text` SizeOfRawData |
| `.idata` VirtualAddress / VirtualSize | `0x2000` / `0xA0` |
| `.idata` PointerToRawData | `0x200 + textraw` |
| `.data` VirtualSize / SizeOfRawData | exact data length / `align(datalen, 0x200)` |
| `.data` PointerToRawData | `0x400 + textraw` |
| SizeOfInitializedData | `0x200 + dataraw` |
| AddressOfEntryPoint | `0x10000` — the prologue, always, whatever the entry label is |
| NumberOfSections | `2` without data, `3` with |
| SizeOfImage | `align(0x10000 + textlen, 0x1000)`; the data area ends below `0x10000` |
| file size | `0x200 + textraw + 0x200 + dataraw` |

Reusing the proven container is deliberate: the header layout that Phase 0
validated is the header layout every Indus executable gets, so a container defect
cannot silently appear in a compiler-emitted binary. The template is regenerated
from `seed.exe` by `tools/gen-pe-template.sh` (od + awk, with assertions on every
`.idata` and section-header offset), and `tests/phase1.sh` fails if the committed
template drifts from the seed.

## 4. Error report format

Source is rejected with a single-line JSON object on stderr and exit code **2**;
no partial executable is written to stdout. Every field is present:

```json
{"code":"E_UNDEFINED_LABEL","line":5,"expected":"label","actual":"nowhere","fix":"docs/PHASE1.md#error-codes"}
```

| Code | Meaning | Line reported |
|---|---|---|
| `E_UNKNOWN_INSTRUCTION` | mnemonic not in stage-1's table | the instruction |
| `E_UNKNOWN_STATEMENT` | statement outside `text`/`data`, or text left over after a complete statement | the statement |
| `E_OPERAND` | wrong operand form (e.g. `mov eax` alone, `[esp]` as a base, `[eax+ecx*3]`, `imul eax, 7`) | the statement |
| `E_RANGE` | an immediate outside the range the instruction allows (`int 256`, `int -1`) | the statement |
| `E_TARGET_UNKNOWN` | `target` names something other than `pe32` or `elf32` | the `target` line |
| `E_TARGET_DUP` | a second `target` line | the second line |
| `E_TARGET_POS` | `target` anywhere but directly after `unit` | the `target` line |
| `E_NO_ENTRY` | `entry` names a label that does not exist | the `entry` line |
| `E_ENTRY_DATA` | `entry` names a `.data` label, so execution would start in data | the `entry` line |
| `E_UNDEFINED_LABEL` | a reference never resolved | the line that made it |
| `E_LABEL_SECTION` | a `jmp`/`call` target is a `.data` label | the line that made it |
| `E_UNTERMINATED_STRING` | `bytes "` with no closing quote | the string's line |
| `E_TEXT_FULL` | code exceeded 16 384 bytes | the statement that overflowed |
| `E_DATA_FULL` | data exceeded 32 768 bytes | the statement that overflowed |
| `E_TABLE_FULL` | more than 1 536 labels or 3 072 references | the statement that overflowed |
| `E_NAME_LONG` | a label or reference name over 15 characters | the statement |
| `E_DUP_LABEL` | the same label name defined twice | the second definition |
| `E_SOURCE_FULL` | input larger than the compiler's source buffer | the first line that did not fit |

Undefined-label and missing-entry reports point at the line the user wrote, not at
the end of input where resolution happens: each fixup records its source line, and
the `entry` statement records its own.

`E_SOURCE_FULL` exists because the alternative is worse: an earlier build simply
stopped reading at the buffer edge and compiled the prefix, which produced a binary
that silently lacked the program's tail. Input that does not fit is now refused
outright, with the line number where it ran out. `E_LABEL_SECTION` and
`E_ENTRY_DATA` exist for the same reason: a program that jumped into its own data
would assemble happily and crash on the target.

## 5. What Phase 1 proves

| Claim | Evidence |
|---|---|
| Indus source can become a PE32 executable | `hello.indus` → 2048-byte PE32 (3 sections) → runs |
| the output is a *valid* Windows image, not just parseable | all 15 loader-conformance rules from `tests/pe_rules.sh` pass on every emitted binary, the same gate Phase 0 applies to the seed |
| code is never writable and data is never executable | the gate fails any image whose section characteristics disagree; a program that writes a buffer therefore cannot work by accident on a writable `.text` |
| control flow and fixups are correct | `sum.indus` loops 1..10 and exits 55, verified by exit code |
| the container adapts to code that exceeds one page | a 1212-byte program emits a 2560-byte image with `SizeOfCode 0x600`, `.idata` at `0x800`, and still runs |
| a program can read its input | `upper.indus` reads stdin through `ReadFile` one byte at a time and writes the uppercased result through `WriteFile` |
| byte arithmetic and division work | `decimal.indus` divides 1234 down by 10, stores digits with `mov [edi], dl`, prints `1234` |
| bit manipulation and signed control flow work | `bits.indus` builds 144 with `shl`/`shr`/`not`/`neg`/`and`/`or` across a `jg`-controlled loop and prints it; a signed-branch probe exits 7 only if `jl`/`jg`/`jle`/`jge` follow `SF`/`OF` and not `CF` |
| memory operands are general | `array.indus` stores and sums eight dwords through `[eax+ecx]`, adds `[eax+4]`, keeps the total through a plain `[ecx]` pointer and prints 212 |
| output is reproducible | same source twice → byte-identical; `TimeDateStamp` 0 |
| failures are machine-readable and precise | 14 error classes, each asserted for code, line and envelope fields |
| the compiler fits the XP budget | runs with a 512 KiB address-space cap, asserted by the suite |
| no host language is involved | tree scan for `.py/.rs/.c/.cpp/.go/.js` returns nothing outside `bench/`, which holds the other languages `BENCHMARKS.md` compares against and is never built by the toolchain |

## 6. What Phase 1 does not do — plainly

* **No Indus language yet.** This is an *assembler-level* subset: instructions and
  data. There are no types, no functions, no variables, no expressions, no
  verification, no `if`/`while`, no string operations, no permissions model.
  Statements like `let x: int32 = 5` are not understood; that is Phase 2's front end
  and Phase 3's language.
* **16 KiB of code and 32 KiB of data per program.** One `.text` section, one `.data`
  section, no `.rdata`, no `.bss` (uninitialised data would still be file bytes).
* **Four imports only**, fixed in the template; there is still no general
  import-table generator (it is a fixed `.idata` blob with asserted offsets).
* **No relocations**: output loads at `0x400000` or not at all (`RELOCS_STRIPPED`),
  same as the seed.
* **Compiler itself is a Linux ELF** for now (see §1); only its output is PE32.
* **binutils is still required to build stage 1**; removing that is the Phase 3
  fixpoint, not something achieved here.
* No `[reg+disp]` / `[reg+reg]` addressing, no `esp`/`ebp` base registers, no
  `push`/`pop` of byte registers, no variable shift counts, no sign-extending load,
  no signed `idiv`. `docs/ISA.md` §5 lists the remaining gaps and what each blocks.

## 7. Reproduce

```sh
# build stage 1 from source (binutils only, no libc)
as --32 -o /tmp/indus.o compiler/indus.s
ld -m elf_i386 -static -nostdlib -o compiler/indus /tmp/indus.o

# regenerate the PE template from the Phase 0 seed and check it matches
sh tools/gen-pe-template.sh /tmp/tpl.inc && cmp /tmp/tpl.inc compiler/pe_template.inc

# compile and run
./compiler/indus < examples/hello.indus > /tmp/hello.exe
tests/pe_loader /tmp/hello.exe ; echo "exit=$?"

# a program that reads stdin
./compiler/indus < examples/upper.indus > /tmp/upper.exe
printf 'Hello, World 123\n' | tests/pe_loader /tmp/upper.exe

# inspect what was emitted
objdump -h /tmp/hello.exe
objdump -p /tmp/hello.exe | sed -n '/Import Tables/,/^$/p'
objdump -D -b pei-i386 -m i386 -M intel --start-address=0x401000 /tmp/hello.exe

# full suites
sh tests/phase0.sh     # 110 checks: the seed and the container gate
sh tests/phase1.sh     # 154 checks: the compiler
sh tests/phase2.sh     # 103 checks: the Phase 2 front end, written in Indus
```

## 8. Phase 2

Phase 2 writes the Indus front end — lexer, parser, incremental verifier with the
structured error envelope — **in Indus**, and assembles it with stage 1. That is
what turns the assembler subset into a language, and it is the first rung where
Indus code (not assembly) is the input. That front end now exists and is green:
`stage2/frontend.indus` verifies Indus programs and reports
`{"status":"ok","lines":N,"statements":M,"labels":K}` or a one-line error object;
see `docs/PHASE2.md`. Code generation from Indus is what remains before Phase 3.

The groundwork for it is already in this rung, and it was added deliberately:
`ReadFile` is imported (a compiler that cannot read its input cannot compile
anything), `.text` grows past one page (a front end is bigger than 512 bytes of
code), and byte loads/stores, `cmp r8, imm8`, `div` and `movzx` cover the
character and digit handling a lexer needs. `docs/BOOTSTRAP.md` carries the plan.
