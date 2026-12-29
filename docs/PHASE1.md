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
| `compiler/indus.s` | 34 498 B | the whole stage-1 assembler, i386 assembly (1 546 lines) |
| `compiler/indus` | 18 324 B | built binary — ELF32 i386, static, no libc, no shared libraries |
| `compiler/pe_template.inc` | 10 371 B | generated from `seed.exe`: 512-byte header + 0xA0-byte `.idata` (4 imports) |
| `examples/hello.indus` | — | prints a line, exits 0 |
| `examples/sum.indus` | — | loops 1..10, exits 55 |
| `examples/upper.indus` | — | reads stdin with `ReadFile`, uppercases a–z, writes it back |
| `examples/decimal.indus` | — | formats 1234 by repeated `div` into a buffer, byte stores |

`sh tests/phase1.sh` → **134 passed, 0 failed**. Peak memory: the compiler completes
with the address space capped at **256 KiB** (`ulimit -v 256`, asserted by the
suite), i.e. four orders of magnitude inside the 1 GB XP budget.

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
entry <label>          # entry point: must name a label defined in the program
text                   # start the code block
data                   # start the data block (bytes / dword only)
end                    # closes a block; a second end closes the unit
```

Inside `text`, a line is either a label definition (`name:`) or one instruction.
A label may share a line with an instruction.

Inside `data`, a line is `name: bytes "..."` or `name: dword <number>`.

### Instructions stage 1 encodes

| Statement | Encoding | Notes |
|---|---|---|
| `push <reg>` | `50+rd` | |
| `push <imm>` | `6A ib` / `68 id` | smallest form chosen automatically |
| `mov <reg>, <reg>` | `89 /r` | |
| `mov <reg>, <imm32>` | `B8+rd id` | |
| `mov <reg>, [<reg>]` | `8B /r` | load dword through a register |
| `mov [<reg>], <reg>` | `89 /r` | store dword through a register |
| `mov <reg8>, [<reg>]` | `8A /r` | `al cl dl bl`; load a byte |
| `mov [<reg>], <reg8>` | `88 /r` | store a byte |
| `movzx <reg>, [<reg>]` | `0F B6 /r` | zero-extend a byte into a 32-bit register |
| `lea <reg>, [ebx+<label>]` | `8D /r disp32` | `disp32` = label RVA, fixed up |
| `call import0` | `FF 93 3C 20 00 00` | `GetStdHandle` via the IAT slot at `0x203C` |
| `call import1` | `FF 93 40 20 00 00` | `WriteFile` at `0x2040` |
| `call import2` | `FF 93 44 20 00 00` | `ExitProcess` at `0x2044` |
| `call import3` | `FF 93 48 20 00 00` | `ReadFile` at `0x2048` |
| `call <label>` | `E8 rel32` | rel32 fixed up |
| `jmp <label>` | `E9 rel32` | |
| `jne`/`je`/`jb`/`jbe`/`ja`/`jae <label>` | `0F 8x rel32` | |
| `xor <reg>, <reg>` | `31 /r` | |
| `add <reg>, <reg>` / `<reg>, <imm32>` | `01 /r` / `81 /0 id` | |
| `sub <reg>, <reg>` / `<reg>, <imm32>` | `29 /r` / `81 /5 id` | |
| `cmp <reg>, <reg>` / `<reg>, <imm32>` | `39 /r` / `81 /7 id` | |
| `cmp <reg8>, <imm8>` | `80 /7 ib` | byte compare, e.g. `cmp al, 97` |
| `test <reg>, <reg>` | `85 /r` | |
| `div <reg>` | `F7 /6` | unsigned `edx:eax / reg`; remainder in `edx` |
| `imul <reg>, <reg>, <imm32>` | `69 /r id` | |
| `inc <reg>` / `dec <reg>` | `40+rd` / `48+rd` | |
| `ret`, `nop` | `C3`, `90` | |

Registers: `eax ecx edx ebx esp ebp esi edi` (x86 encoding order); byte registers
`al cl dl bl`. Numbers are decimal or `0x` hex, optionally negative (`push -11`).
`[<reg>]` is one base register with no displacement; `esp` and `ebp` are refused as a
base (`E_OPERAND`), because both need extra encoding bytes that this rung does not
emit. Byte data is reached the same way: `lea edx, [ebx+buf]` then `mov al, [edx]`.

### Limits (enforced, reported as errors)

| Limit | Value | Error |
|---|---|---|
| code + data bytes | 4096 (`.text` image) | `E_TEXT_FULL` |
| labels | 64 | `E_TABLE_FULL` |
| unresolved references | 128 | `E_TABLE_FULL` |
| imports available | 4 (`import0..3`) | `E_UNDEFINED_LABEL` |
| source size | 32 760 B (`MAXSRC` 0x8000 minus slack) | `E_SOURCE_FULL` |

## 3. How the output is built

The header is fixed; the rest is computed from the program. A program whose code
fits in one 512-byte alignment unit still produces exactly **1536 bytes**, like
`seed.exe`; a bigger program produces more pages of `.text` and the header fields
follow it. The suite compiles a 1 212-byte program (2 560 bytes on disk) and
asserts every field below.

1. **Prologue**, always first (12 bytes), so user code can use `ebx` as the image
   base:
   ```
   e8 00 00 00 00    call $+5
   5b                pop  ebx            ; ebx = image+5
   81 eb 05 10 00 00 sub  ebx, 0x1005    ; ebx = 0x00400000
   ```
2. **User code and data** assembled into `.text`, starting at RVA `0x1000`.
3. **Fixups**: forward references are recorded as `(offset, kind, name, line)`;
   after the last line, each is resolved (`rel32` for calls/jumps, absolute RVA for
   `lea`) and patched into the section image.
4. **Container**: `compiler/pe_template.inc` — `seed.exe`'s 512-byte header and the
   regenerated `0xA0`-byte `.idata` (descriptor, ILT, IAT, hint/name table for four
   `KERNEL32` imports), byte-for-byte.

### Sizing (all computed, nothing hard-coded)

| Field | Value |
|---|---|
| `.text` VirtualSize | exact code+data length |
| `.text` SizeOfRawData | `align(textlen, 0x200)`, at least `0x200` |
| `.text` PointerToRawData | `0x200` (right after the header) |
| SizeOfCode | same as `.text` SizeOfRawData |
| SizeOfInitializedData | `0x200` (the `.idata` alignment unit) |
| `.idata` VirtualAddress / VirtualSize | `0x2000` / `0xA0` |
| `.idata` PointerToRawData | `0x200 + textraw` |
| AddressOfEntryPoint | `0x1000 + offset of the entry label` |
| SizeOfImage | `0x3000` |
| file size | `0x200 + textraw + 0x200` |

Reusing the proven container is deliberate: the header layout that Phase 0
validated with 108 checks is the header layout every Indus executable gets, so a
container defect cannot silently appear in a compiler-emitted binary. The template
is regenerated from `seed.exe` by `tools/gen-pe-template.sh` (od + awk, with layout
assertions on every `.idata` offset), and `tests/phase1.sh` fails if the committed
template drifts from the seed.

Because `AddressOfEntryPoint` is where the `entry` label sits and the prologue is
12 bytes first, a program whose first label is `start:` on the line right after the
first statement gets entry `0x100C` — the test suite asserts exactly that.

## 4. Error report format

Source is rejected with a single-line JSON object on stderr and exit code **2**;
no partial executable is written to stdout. Every field is present:

```json
{"code":"E_UNDEFINED_LABEL","line":5,"expected":"label","actual":"nowhere","fix":"docs/PHASE1.md#error-codes"}
```

| Code | Meaning | Line reported |
|---|---|---|
| `E_UNKNOWN_INSTRUCTION` | mnemonic not in stage-1's table | the instruction |
| `E_UNKNOWN_STATEMENT` | statement outside `text`/`data` | the statement |
| `E_OPERAND` | wrong operand form (e.g. `mov eax` alone, `[esp]` as a base) | the statement |
| `E_NO_ENTRY` | `entry` names a label that does not exist | the `entry` line |
| `E_UNDEFINED_LABEL` | a reference never resolved | the line that made it |
| `E_UNTERMINATED_STRING` | `bytes "` with no closing quote | the string's line |
| `E_TEXT_FULL` | code + data exceeded 4096 bytes | the statement that overflowed |
| `E_TABLE_FULL` | more than 64 labels or 128 references | the statement that overflowed |
| `E_SOURCE_FULL` | input larger than the compiler's source buffer | the first line that did not fit |

Undefined-label and missing-entry reports point at the line the user wrote, not at
the end of input where resolution happens: each fixup records its source line, and
the `entry` statement records its own.

`E_SOURCE_FULL` exists because the alternative is worse: an earlier build simply
stopped reading at the buffer edge and compiled the prefix, which produced a binary
that silently lacked the program's tail. Input that does not fit is now refused
outright, with the line number where it ran out.

## 5. What Phase 1 proves

| Claim | Evidence |
|---|---|
| Indus source can become a PE32 executable | `hello.indus` → 1536-byte PE32 → runs |
| the output is a *valid* Windows image, not just parseable | all 13 loader-conformance rules from `tests/pe_rules.sh` pass on every emitted binary, the same gate Phase 0 applies to the seed |
| control flow and fixups are correct | `sum.indus` loops 1..10 and exits 55, verified by exit code |
| the container adapts to code that exceeds one page | a 1 212-byte program emits a 2 560-byte image with `SizeOfCode 0x600`, `.idata` at `0x800`, and still runs |
| a program can read its input | `upper.indus` reads stdin through `ReadFile` one byte at a time and writes the uppercased result through `WriteFile` |
| byte arithmetic and division work | `decimal.indus` divides 1234 down by 10, stores digits with `mov [edi], dl`, prints `1234` |
| output is reproducible | same source twice → byte-identical; `TimeDateStamp` 0 |
| failures are machine-readable and precise | 9 error classes, each asserted for code, line and envelope fields |
| the compiler fits the XP budget | runs with a 256 KiB address-space cap, asserted by the suite |
| no host language is involved | tree scan for `.py/.rs/.c/.cpp/.go/.js` returns nothing |

## 6. What Phase 1 does not do — plainly

* **No Indus language yet.** This is an *assembler-level* subset: instructions and
  data. There are no types, no functions, no variables, no expressions, no
  verification, no `if`/`while`, no string operations, no permissions model.
  Statements like `let x: int32 = 5` are not understood; that is Phase 2's front end
  and Phase 3's language.
* **4096-byte code limit.** One `.text` section, no `.rdata`, no second data section.
* **Four imports only**, fixed at link-of-the-template time; there is still no
  general import-table generator (it is a fixed `.idata` blob with asserted offsets).
* **No relocations**: output loads at `0x400000` or not at all (`RELOCS_STRIPPED`),
  same as the seed.
* **Compiler itself is a Linux ELF** for now (see §1); only its output is PE32.
* **binutils is still required to build stage 1**; removing that is the Phase 3
  fixpoint, not something achieved here.
* No shifts, no two-register `imul`, no `[reg+disp]` / `[reg+reg]` addressing, no
  `esp`/`ebp` base registers, no `push`/`pop` of byte registers.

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
sh tests/phase0.sh     # 108 checks: the seed and the container gate
sh tests/phase1.sh     # 134 checks: the compiler
```

## 8. Next: Phase 2

Phase 2 writes the Indus front end — lexer, parser, incremental verifier with the
structured error envelope — **in Indus**, and assembles it with stage 1. That is
what turns the assembler subset into a language, and it is the first rung where
Indus code (not assembly) is the input.

The groundwork for it is already in this rung, and it was added deliberately:
`ReadFile` is imported (a compiler that cannot read its input cannot compile
anything), `.text` grows past one page (a front end is bigger than 512 bytes of
code), and byte loads/stores, `cmp r8, imm8`, `div` and `movzx` cover the
character and digit handling a lexer needs. `docs/BOOTSTRAP.md` carries the plan.
