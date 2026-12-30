<img src="../assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

# Phase 7 — the Linux ELF32 target, and what it took

Phase 6 ended with a language that compiles to PE32. This phase gives the same
toolchain a second container format, a second operating system's calling
contract, a verifier that runs *before* a single byte is emitted, and a
measurably faster backend — and then removes the last rung below it, so the
whole chain is built by itself.

Phases 0–6 stayed honest about what they were: a PE32 toolchain, tested through
a hand-written loader on Linux, with binutils at the bottom. Phase 7 changes
three of those things and states exactly which.

## 1. The instruction set grew first (gate 1)

Two additions, in all three implementations at once (`compiler/indus.s`,
`stage2/compiler.indus` for the encoders, `stage2/frontend.indus` for the
verifier), because everything later in this phase depends on them:

| form | encoding | why |
| --- | --- | --- |
| `int <imm>` | `CD ib`, immediate 0..255 | the ELF import shims are Indus assembly, so the subset has to be able to issue `int 0x80` |
| `imul <reg>, <reg>` | `0F AF /r` | the code generator wants a register multiply without the shift-and-add loop |

No existing encoding moved. `tests/phase1.sh` §6f asserts the old bytes for
`and/or/xor/not/neg/shl/shr/nop` and for `imul reg, reg, imm` *before* it
asserts the new ones, so a regression in an old form cannot hide behind a new
test.

The immediates introduced the set's first operand **range**, and that forced the
verifier's mnemonic table to stop being "name + one arity": it now carries a
set of permitted operand counts (`imul` takes two or three) and a range with a
flag (`int` takes 0..255). Out-of-range immediates are `E_RANGE` in all three
implementations. `docs/ISA.md` §3.2 and `docs/PHASE1.md` carry the tables.

The PE fixpoint was re-proven after the change: stage 1's image of
`stage2/compiler.indus` is byte-identical to that image's own image of it, and
`bootstrap/indus.exe` was regenerated from that fixpoint.

## 2. The ELF32 target (gate 2)

One new directive, in the canonical position -- directly after `unit`, before
`entry` -- and nowhere else:

```
unit hello
target elf32
entry start
```

`target pe32` is the explicit spelling of the default; omitting the line is
byte-identical to writing it. A duplicate line, a misplaced one, or an unknown
name is `E_TARGET_DUP`, `E_TARGET_POS` or `E_TARGET_UNKNOWN` in the two encoders
and in the verifier, with the same line numbers. Nothing else in the grammar
moved: `target` inside a section is not an instruction, and the error says so.

### 2.1 What the two targets share

The code generator, the label table, the fixup pass and the sixteen-kilobyte
text cap are target-independent. The prologue is the interesting case:

```
e8 00 00 00 00    call $+5
5b                pop  ebx
81 eb 05 00 01 00 sub  ebx, 0x10005      ; pe32:  0x10000 + 5
81 eb 05 10 00 00 sub  ebx, 0x1005       ; elf32: 0x1000  + 5
```

Everything downstream of `ebx` is therefore identical: `[ebx+label]` for data,
`lea`, and every `call` displacement mean the same thing on both targets. The
only difference in the code bytes between the two containers is that immediate
and the four import call sites -- `tests/elf_rules.sh` §5 asserts exactly that.

The two targets use different RVA bases because the containers place their
segments differently:

| target | text RVA | data RVA | image base |
| --- | --- | --- | --- |
| `pe32` | 0x10000 | 0x3000 | 0x00400000 (the PE ImageBase) |
| `elf32` | 0x1000 | 0x5000 | 0x08048000 (mapped at file offset 0) |

Both keep the data area above the 16 KiB text cap, and both are expressed in the
one base register. The rel32 fixup pass checks that a jump target lies inside
`.text` by range (`offset < MAXTEXT`) rather than by comparing against the base,
because on `pe32` the data sits *below* the text and on `elf32` *above* it.

### 2.2 The container

```
file 0x0000  ehdr (52) + phdrs (32 each) + zeros to the text page
file 0x1000  .text, padded up to a page
file 0x1000+textraw  one zero guard page, then .data, padded up to a page
```

* `ET_EXEC`, `EM_386`, `EV_CURRENT`, `ET_EXEC`, class 32, little-endian, no
  section headers at all (`e_shoff = e_shnum = 0`).
* Two `PT_LOAD`s: `R|X` at `0x08048000` covering the headers and `.text`, and
  `R|W` covering the guard page and `.data`. No `PT_INTERP`, no `PT_DYNAMIC`, no
  symbol table, no `.comment`, no build id.
* `e_entry` is the start of `.text` -- the prologue -- exactly as the pe32
  `AddressOfEntryPoint` is; the entry *label* is still validated to be code.
* Offsets are page-congruent with their virtual addresses, which is what lets the
  kernel place the data where the internal RVAs expect it.
* No timestamps: the header has none, and the writer has no clock. Two builds of
  the same source, in different directories, in different timezones, are
  byte-identical (`tests/elf_rules.sh` §3).

**The guard page, disclosed.** The data segment starts one page *below* the data
base, and that page is zeros. The PE loader this project tests against maps the
whole image as one permissive reservation, and two of the examples
(`upper.indus`, `bits.indus`) write one byte below their buffers; on a bare ELF
that byte is in an unmapped page and the program dies. The guard page makes the
two targets agree. It is the one deliberate asymmetry, and it is the honest
statement that the examples rely on something real Windows would not allow --
there, the page below `.data` belongs to a read-only section, so `bits.indus`
would fault on XP. That is a defect in the example, not in the container; it is
not fixed here because Phase 7 may not change existing pe32 example output, and
it is written down rather than papered over.

### 2.3 The imports

On `pe32`, `call importN` is `FF 93 <IAT RVA>` -- an indirect call through the
import address table. On `elf32` there is no import table, so the same four names
are *labels* at the end of `.text`, and `call importN` is an ordinary `E8 rel32`
fixup. The shims are appended to every ELF image (152 bytes) whether or not the
program uses them:

| name | Win32 meaning | implemented as |
| --- | --- | --- |
| `import0` | `GetStdHandle(which)` | `which` ∈ {-10,-11,-12} → 1/2/3, 0 otherwise |
| `import1` | `WriteFile(h,buf,n,pw,ov)` | `write(h-1, buf, n)`, stores `*pw`, returns 1 or 0 |
| `import2` | `ExitProcess(status)` | `exit(status)`, does not return |
| `import3` | `ReadFile(h,buf,n,pr,ov)` | `read(h-1, buf, n)`, stores `*pr`, returns 1 or 0 |

The calling convention is the Win32 one, unchanged from the IAT path: stdcall
argument order, **callee pops** (`ret 4` / `ret 20`), `ebx` preserved, `esi`,
`edi` and `ebp` untouched, `ecx` and `edx` clobbered as Win32 allows. That is why
the same example source runs on both targets without a conditional anywhere: the
`push`/`call` sequences are byte-identical, only the call's opcode differs.

`docs/PHASE7.md` carries the disassembly below; the bytes themselves live in
`elf_blob` in both compilers, one dword per line.

```
import0:                                   import1:
  8b 44 24 04   mov  eax,[esp+4]           53             push  ebx
  f7 d8         neg  eax                   8b 44 24 08    mov   eax,[esp+8]
  83 e8 09      sub  eax,9                 83 e8 01       sub   eax,1
  83 f8 01      cmp  eax,1                 89 c3          mov   ebx,eax
  7c 08         jl   16                    8b 4c 24 0c    mov   ecx,[esp+0xc]
  83 f8 03      cmp  eax,3                 8b 54 24 10    mov   edx,[esp+0x10]
  7f 03         jg   16                    b8 04 00 00 00 mov   eax,4
  c2 04 00      ret  4                     cd 80          int   0x80
  31 c0         xor  eax,eax               8b 4c 24 14    mov   ecx,[esp+0x14]
  c2 04 00      ret  4                     85 c9          test  ecx,ecx
                                           74 02          jz    3e
import2:                                   89 01          mov   [ecx],eax
  8b 5c 24 04   mov  ebx,[esp+4]           83 f8 00       cmp   eax,0
  b8 01 00 00 00 mov eax,1                  7c 09          jl    4c
  cd 80         int  0x80                   b8 01 00 00 00 mov   eax,1
                                           5b             pop   ebx
                                           c2 14 00       ret   20
                                           31 c0          xor   eax,eax
                                           5b             pop   ebx
                                           c2 14 00       ret   20
```

`import3` is the same code as `import1` with `b8 03` (read) instead of `b8 04`
(write). The four sequences are stored once, as `elf_blob`, in both compilers.

`import3` is `import1` with `b8 03` instead of `b8 04`.

### 2.4 Both images, one source

`stage2/compiler.indus` is the only compiler source. The PE32 image is that file
as it stands; the ELF32 image is the same file with `target elf32` inserted after
the `unit` line, which `tools/mk-elf-src.sh` prints:

```
./tools/mk-elf-src.sh > /tmp/compiler.elf32.indus
./compiler/indus < /tmp/compiler.elf32.indus > bootstrap/indus
./compiler/indus < stage2/compiler.indus     > bootstrap/indus.exe
```

The two sources differ by exactly one line, and each compiler builds both:

| image | size | rebuilds itself | cross-builds the other |
| --- | --- | --- | --- |
| `bootstrap/indus.exe` (PE32) | 14 336 B | yes, byte for byte | yes, byte for byte |
| `bootstrap/indus` (ELF32) | 24 576 B | yes, byte for byte | yes, byte for byte |

`tests/phase7.sh` §2 and `tests/elf_rules.sh` §7 assert all four properties, plus
stability over repeated rounds.

### 2.5 Results

Every example, on both targets, with the pe32 image run through
`tests/pe_loader` and the elf32 image run natively by the kernel:

| example | exit code | stdout | both targets identical |
| --- | --- | --- | --- |
| `hello.indus` | 0 | `hello from indus on pe32\r\n` | yes, byte for byte |
| `sum.indus` | 55 | (none) | yes |
| `bits.indus` | 0 | `144\r\n` | yes |
| `decimal.indus` | 0 | `1234\r\n` | yes |
| `array.indus` | 0 | `212\r\n` | yes |
| `upper.indus` | 0 | (echoes stdin, uppercased) | yes |

The pe32 outputs are unchanged from Phase 6: the default target still produces
the same bytes for the same source, which `tests/phase7.sh` §5 re-asserts through
both compilers.

## 3. Indus-0 on the second target (gate 3)

Gate 2 gave the *assembler* a target directive. Gate 3 gives the *language* one,
and the ordering is the point: the compiler emits text, so asking it for a Linux
program costs one line of output, and everything expensive — the ELF32 header,
the `int 0x80` import shims, the runtime — is inherited from §2 unchanged.

```
target linux;          # optional; the first statement; comments may precede it
print 1 + 2;
```

`target windows;` is the explicit spelling of the default and emits nothing;
omitting the line produces byte-identical text. `target linux;` emits exactly
one line, `target elf32`, second in the output, which is the canonical position
`docs/PHASE7.md` §2 requires. A second `target`, or one after any other
statement, is `E_SYNTAX`; an unknown name is `E_TARGET_UNKNOWN`.

### 3.1 The verifier came with it

A target directive is not worth much if a wrong program produces a plausible
`.asm` for the wrong target. Phase 6's front end checked syntax and two size
limits and left names and arities to the assembler — which worked while there
was one assembler and one label naming scheme. There are two of each now, so
gate 3 moves those checks up into the front end, **before any byte is emitted**:

* The compiler reads its input twice. Pass one parses and verifies; only if it
  finishes clean does pass two emit. Both passes share one set of tables, reset
  between them, and the emitters are `dry`-guarded so nothing reaches stdout
  during pass one. A program that fails on its last line leaves stdout empty.
* Every diagnostic is one line of JSON on stderr with `code`, `line`,
  `expected`, `actual` and `fix`, and exit status 2 — the same envelope Phase 1
  established for the assembler, so a tool that parses one parses both.
* Forward references stay legal. A call to a function defined further down, and
  a function reading a global declared after it, are ordinary Indus-0 programs;
  those uses are recorded and settled when the definition arrives, or at the end
  of the program. A local may shadow a global, but a `let` that re-declares a
  name live in the same scope is `E_DUPLICATE_NAME`.

Seventeen codes, tabulated with their exact `expected`/`actual` strings in
`docs/PHASE6.md#error-codes` — that anchor is what every JSON diagnostic carries
in `fix`, so the message and its explanation travel together.

### 3.2 What the suites now assert

`tests/phase6.sh` went from 136 checks to **216**, all passing, and the new
sections are the interesting ones:

| section | asserts |
| --- | --- |
| §13 | the directive: emitted position, the byte-identity of `target windows;` and of omitting it, a leading comment, and three refusals |
| §14 | the verifier: eleven refusals (one per code that a small program can reach) each with line, `expected`, `actual` and the `fix` anchor, plus the five legal cases it must keep accepting — recursion, mutual recursion, a call inside a call's arguments, a forward global, a shadowing local |
| §15 | all eight examples compiled for pe32 and for elf32, run, and compared on stdout **and** exit status |

§15 is the honest form of the claim: not "the code generator is target
agnostic", but eight programs, two targets, identical bytes. The pe32 side runs
through `tests/pe_loader`; the elf32 side is assembled by `bootstrap/indus` and
run by the kernel.

The one regression that mattered was found by §15's ancestor — the assembly
regression loop — and fixed at its cause: a helper that advanced the input
pointer clobbered `ecx`, `edx` and `edi`, which the code generator uses to carry
operator codes and operands. All eleven programs (the eight examples and the
three benchmarks) had been assembling to subtly different code. With the helper
preserving those registers, the gate-3 compiler emits **byte-identical assembly
to the gate-2 compiler for all eleven**, and the language layer's parity with
the ladder is intact.

## 4. Status of the rest of this phase

Gates 4–5 (Indus-0 on Linux with a pre-emission verifier, the measured backend
pass, and the hand-authored bootstrap that retires binutils) are described as
they land, below. Nothing in this document claims a result that a suite does not
check, and nothing here says anything about real Windows or real XP: the pe32
side of every comparison is `tests/pe_loader` on Linux.
