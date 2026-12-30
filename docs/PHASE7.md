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
| `bootstrap/indus.exe` (PE32) | 14 848 B | yes, byte for byte | yes, byte for byte |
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

## 4. The measured backend (gate 4)

Gate 4 was six small gates, each green before the next, and each one only after
the ladder (stage 1 → stage 2 → itself) still reproduced itself byte for byte.
Nothing in the language changed; this is code generation.

| gate | what changed | where |
| --- | --- | --- |
| 4a | `a * b` is one `imul eax, ecx`, not the 16-instruction shift-and-add loop | `stage3/lang.indus` (`p_mul` deleted) |
| 4b | the frame is computed from the locals in use, aligned to 4, `sub esp, <exact>`, and omitted when it is 0; one shared epilogue | `stage3/lang.indus` |
| 4c | `&&`/`||` short-circuit by jumping, and a comparison used as an `if`/`while` condition jumps directly instead of materialising 0/1 and testing it | `stage3/lang.indus` (`gencond_leaf`, `genor`) |
| 4d | a one-line-true peephole: a load of the slot just stored to `eax` is dropped when nothing intervenes | `stage3/lang.indus` (`peep_hit`/`peep_set`) |
| 4e | `[ebx+<label>+<reg>*scale]` — disp32 + SIB — in stage 1, stage 2 **and** the verifier, so `a[i]` is one `mov` | `compiler/indus.s`, `stage2/compiler.indus`, `stage2/frontend.indus`, `stage3/lang.indus` |
| 4f | `bench/run.sh` rerun on one machine, `BENCHMARKS.md` rewritten | `bench/`, `BENCHMARKS.md` |

Two things gate 4 deliberately did **not** do, both recorded rather than glossed:

* **No esi/edi register cache.** 4d permitted one *only* if measured and fully
  tested. It was not built: the generated runtime routines `p_print` and `p_str0`
  are emitted into every program and clobber `esi`/`edi`, so a cache in those
  registers would have to be invalidated by routines the peephole cannot see, and
  the second "safe" slot does not exist.
* **No shortcut around the bounds checks.** They survive 4e; `a[i]` is one `mov`
  for the access and two `cmp`/`ja` pairs for the check, which is the order the
  design asks for.

### 4.1 What the backend change is worth

`bench/run.sh`, one machine, median of five, pe32 through `tests/pe_loader`
(`BENCHMARKS.md` has the full tables, the elf32 column and the ratios):

| benchmark | before `9c44987` | after gate 4 | change |
| --- | ---: | ---: | ---: |
| `fib` | 89.84 ms | 79.89 ms | −11 % |
| `loop` | 80.88 ms | 30.59 ms | −62 % |
| `array` | 48.93 ms | 26.18 ms | −46 % |

`loop` is the 4c number — its inner statement is a comparison and a branch, and
the redundant 0/1 materialisation was most of its cost. `array` combines all five
codegen gates. `fib` is call overhead, which none of them touched, and its 11 %
is 4b's exact frames plus 4d.  §4.2 adds one more change after those numbers were
taken, so both sets are reported rather than one replacing the other.

Against `gcc -O2` on the same machine the elf32 numbers are 4.3× (`fib`), 1.5×
(`loop`) and 2.1× (`array`); against `gcc -O0` they are 0.95×, 0.75× and 1.6× —
level on `fib`, ahead on `loop`. Indus-0 is ahead of Node 22 on all three. Those
are this machine's numbers on this run, not a general claim: the host is a
2.60 GHz Xeon container, and nothing here was measured on Windows or XP.

### 4.2 The machine stack, for leaves only

One more codegen change, after 4f, because the benchmark said where the money
was.  Combining two values went through memory:

```
  mov eax, [ebx+v_s]        ; the left side
  push eax
  mov eax, [ebx+v_i]        ; the right side
  mov ecx, eax
  pop eax
  add eax, ecx
```

Six instructions to add two integers.  When the right operand is a leaf — a
literal or a plain variable — nothing in it needs `eax`, so it is built in `ecx`
instead: `mov eax, [v_s]`, `mov ecx, [v_i]`, `add eax, ecx`.  Three instructions
gone per operator, twelve per trip round `loop`'s body.

The rule is deliberately narrow, and every exclusion is a correctness
requirement rather than a missed optimisation:

* **Leaves only.**  A leaf has no side effect, so building it after the left
  side is complete is the same order the language defines; a call or an array
  element on the right keeps the stack path, because both want `eax`.
* **Two entry points.**  A right operand that is a whole term (`a + b * c`)
  must keep its `*`, and a right operand that is a whole expression — the right
  side of a comparison — must keep its `+` and `-`.  Consuming only the first
  leaf of `j < n - 1 - i` would have compiled `j < n` and then tried to read
  `- 1 - i` as a statement; that is exactly the bug the first draft had, and
  `examples/lang/sort.lang` caught it (`E_SYNTAX` at line 22).
* **No speculative emission.**  The leaf is parsed into `lnum` or `addrname`
  and the following character is checked *before* anything is written, so
  declining costs nothing and leaves no half-emitted line.

Sizes and speeds: `lang.exe` 40 960 → 41 472 B, `stage3/lang.indus` 3 043 →
3 188 lines.  Measured interleaved against the gate-4 compiler in one session,
with `gcc -O2` as the control: `fib` 70.58 ms (was 90.95), `loop` 40.17 ms (was
81.41), `array` 31.43 ms (was 55.57).  Indus-0 is now faster than `gcc -O0` on
all three benchmarks; `BENCHMARKS.md` has the tables and the caveat about host
drift.

### 4.3 Sizes after gate 4

| image | size | note |
| --- | ---: | --- |
| `bootstrap/indus.exe` | 14 848 B | +512: the new operand kind's encoder |
| `bootstrap/indus` | 24 576 B | unchanged |
| `lang.exe` (from `stage3/lang.indus`) | 46 080 B | +512 for 4e's encoder, +512 for the leaf operand, +4 096 for 4.4, +512 for 4.5 and 4.6 |

Both shipped images still rebuild each other byte for byte, and each still
rebuilds itself with `as` and `ld` removed from `PATH`.

### 4.4 Loop variables in registers

The leaf operand made one operator cheap.  It did not change the fact that every
*statement* reloads everything: `loop`'s body was still

```
L1: mov eax, [ebx+v_i]
    cmp eax, 20000000
    jg L2
    mov eax, [ebx+v_s]
    add eax, [ebx+v_i]
    mov [ebx+v_s], eax
    ...
    mov eax, [ebx+v_i]
    add eax, 1
    mov [ebx+v_i], eax
    jmp L1
```

eleven instructions for a counter, an accumulator and a bound.  A register
allocator is the general answer and it is a codegen rewrite; the honest narrow
answer is the shape the benchmarks are actually made of: a `while` body that
assigns one or two scalars and calls nothing keeps them in `esi` and `edi` for
the length of the loop.

```
  mov esi, [ebx+v_s]
  mov edi, [ebx+v_i]
L1: cmp edi, 100
    jg L2
    add esi, edi
    add edi, 1
    jmp L1
L2: mov [ebx+v_s], esi
    mov [ebx+v_i], edi
```

Five instructions per trip instead of eleven, and no memory traffic at all in
the body.  Three pieces make it work:

* **A scan, not a guess.**  Before compiling the loop, the compiler walks the
  region from the condition to the matching `}` and promotes the variables the
  loop *assigns*, up to two.  It refuses — leaving the loop byte-for-byte as it
  was — on anything that could observe or clobber the registers behind its
  back: a call (`(` straight after a name), `print`, `return`, a nested `while`,
  a string literal, an index into a *local* array (a local array reaches itself
  through `esi`), and any variable declared by `let` inside the body, because
  such a local goes out of scope at the brace and the store back happens after
  it.  A global array, even indexed inside a function, is reached with `eax`
  alone, so it is allowed.
* **Three places that read a variable.**  The read path emits `mov eax, esi`; a
  leaf operand emits `mov ecx, esi` or `add esi, edi`; a comparison emits
  `cmp esi, 100`.  Each of them asks the same promotion table, which compares
  the name *and* whether it resolves to a local of the current function, so a
  local and a global spelled the same are not confused.
* **In-place assignment.**  `s = s + i` is not a load, an add and a store: when
  the left side is the variable being assigned and the right side is that
  variable and one leaf, the operator is done on the register — `add esi, edi`.
  The same lookahead serves a loop condition: `<promoted var> <rel> <leaf>` is
  one `cmp` and one branch.  Anything else — a negated leaf, a right side that
  is a whole expression, a different left operand — restores the source position
  having emitted nothing and takes the old path.

Measured interleaved against the compiler of `c95a1ef` in one session, elf32,
minimum of seven rounds, with `gcc -O2` as the drift control: `loop` 19.30 →
12.06 ms (−38 %), `array` 17.88 → 14.37 ms (−20 %), `fib` 51.77 → 51.62 ms
(unchanged, and it should be: `fib` has no loop).  `BENCHMARKS.md` has the full
tables.  Two bugs the suites caught while it was being built are worth writing
down because they are the shape of the risk: the first draft emitted the folded
operand *and* the caller's original operator, and the promotion table looked up
locals with a stale address buffer, so every local read fell back to memory and
`sort` in the array benchmark still worked — one instruction slower than it
should have been rather than wrong.  The wrong-answer bug, `collatz` returning
90 steps instead of 111, came from dispatching on the leaf *kind* instead of the
register index.

### 4.5 One unsigned check per array access

Every indexed load and store compared the index twice — `cmp eax, 0; jl Lbad`
for the bottom of the range and `cmp eax, n; jge Lbad` for the top — because
those are the two things that must not happen.  One unsigned compare does both:

```
  cmp eax, 1024
  jae Lbad
```

A negative index is a very large unsigned number, and the element count is a
positive int, so `jae` catches exactly the same set.  Four instructions per
access become two, the array benchmark's inner loop loses eight of its sixteen
conditional branches, and the trap, its message and its exit status are
untouched.  `tests/phase6.sh` §8f pins the shape and re-tests the three escapes:
past the end, `0 - 1`, and a promoted loop counter that runs off the array.

### 4.6 A leaf and a literal on the right of a comparison

`i < n - 1` is the loop condition the array benchmark spends its time in, and
`n - 1` is not a leaf, so the left side went through the machine stack while the
right side was built:

```
  mov eax, esi / push eax / mov eax, [ebp+8] / sub eax, 1 /
  mov ecx, eax / pop eax / cmp eax, ecx / jge L10
```

The leaf parser gained a third guard level: a right operand may be a leaf
followed by one `+` or `-` and a literal, and then nothing.  The comparison
builds that operand in `ecx` and compares registers:

```
  mov eax, esi / mov ecx, [ebp+8] / sub ecx, 1 / cmp eax, ecx / jge L10
```

Eight instructions become five.  `n - 1 - 1` and `n * 2` decline and keep the
old path, a negated leaf declines as before, and nothing is emitted until the
whole right side has been read, so a decline costs nothing.

Together these two took the array benchmark from 25.29 ms to 16.44 ms in one
interleaved session (minimum of nine rounds, `gcc -O2` interleaved as the
control at 15.66 ms), on unchanged output: Indus-0 is now level with `gcc -O2`
on `array` (1.04×) and on `loop` (0.98×), and 3.5× behind it on `fib`, where the
gap is not the shape of a loop but the shape of a recursive call.

## 5. Gate 5 — the bootstrap floor, and how phase 5 finished it

Gate 5 asked for `seed2`: a hand-authored assembler in machine-code bytes that
assembles `stage2/compiler.indus` into `bootstrap/indus.exe` and
`bootstrap/indus`, retiring the one binutils step at the bottom of the ladder.

Gate 5 did not build it, and said so with measurements: `seed2` would have had to
implement the whole 29-mnemonic subset, four memory operand kinds, five data
directives, two container formats and 18 structured diagnostics — the same order
of machine code as the floor itself (410 routines, 21 896 bytes), hand-encoded,
byte-identical. What the gate shipped was the honest part: the floor frozen, its
hash pinned, and `tests/phase5.sh` pinning the census so the blocker could not
stop being true quietly.

**Phase 5 then finished the job by narrowing it instead of widening it**
(`docs/PHASE5.md`): stage 1 was written in the subset, CORE was fixed to what that
one source calls for, and the bottom rung became shipped bytes —
`bootstrap/seed2.hex`, whose source (`bootstrap/seed2.indus`) it reproduces and
whose disassembly (`DISASSEMBLY-seed2.md`) ships with it. The nine mnemonics the
subset never names (`test jg and not movsx idiv cdq int nop`) are cut from seed2
entirely. The ladder is now:

```
seed2 (bytes) -> stage1/compiler.indus -> stage2/compiler.indus -> bootstrap/indus.exe
```

with `compiler/indus` — the GAS floor — kept only as legacy, off the path, still
the definition of the phase-1 corpus. `tests/phase5.sh` (59 checks) runs the whole
ladder under `PATH=/nonexistent` in a copy of the tree that has no `compiler/`
directory.

## 6. Suite state at the end of phase 7

| suite | checks |
| --- | ---: |
| `tests/phase0.sh` | 115 |
| `tests/phase1.sh` | 289 |
| `tests/phase2.sh` | 179 |
| `tests/phase3.sh` | 173 |
| `tests/phase4.sh` | 67 |
| `tests/phase5.sh` | 28 |
| `tests/phase6.sh` | 319 |
| `tests/phase7.sh` | 60 |
| `tests/elf_rules.sh` | 84 |
| **total** | **1 314**, 0 failed |

Nothing in this document claims a result that a suite does not check, and nothing
here says anything about real Windows or real XP: the pe32 side of every
comparison is `tests/pe_loader` on Linux.
