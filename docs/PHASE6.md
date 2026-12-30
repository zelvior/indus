<img src="../assets/indus-logo-black.svg" alt="Indus" width="96" align="right">

# Phase 6 — Indus-0, the language

Phase 5 is the removal of binutils from the bottom rung
(`docs/BOOTSTRAP.md` §"what is left"); this phase is the other half of the
promise in the README: a language you would actually write a program in,
sitting on top of the assembler subset that Phases 1–4 made self-hosting.

Indus-0 is deliberately small. It is the smallest language that can express real
programs — variables, loops, branches, signed arithmetic, arrays, functions and
recursion — and be compiled by a program written in the subset, on the same
toolchain, with no new dependencies.
Nothing here is interpreted: the output is assembly, the assembly is a PE32, and
the PE32 is what runs.

## 1. The pipeline

The language compiler is an ordinary Indus program (`stage3/lang.indus`), so the
ladder builds it like anything else:

```
$ tests/pe_loader bootstrap/indus.exe < stage3/lang.indus > lang.exe   # assembler
$ tests/pe_loader lang.exe < examples/lang/sum.lang > sum.indus        # compiler
$ tests/pe_loader bootstrap/indus.exe < sum.indus > sum.exe            # assembler
$ tests/pe_loader sum.exe
5050
338350
50
50
```

Two steps, two programs, no driver script: `lang.exe` writes assembly text and
the assembler consumes it exactly as it would consume a hand-written file. That
is the same shape as `cc → as → ld`, with the last two steps already collapsed
into one self-hosted binary.

## 2. The language

```
# sum.lang -- 1 + 2 + ... + 100, then a few checks on the same numbers.
let i = 1;
let total = 0;
while i <= 100 {
  total = total + i;
  i = i + 1;
}
print total;
```

```
# fibrec.lang -- recursion and iteration, side by side.
fn fib(n) {
  if n < 2 {
    return n;
  }
  return fib(n - 1) + fib(n - 2);
}

let i = 0;
while i < 15 {
  print fib(i);
  i = i + 1;
}
```

Statements:

| form | meaning |
| --- | --- |
| `let <name> = <expr>;` | declare a variable (32-bit signed integer) and initialise it |
| `let <name>[<n>];` | declare an array of `n` integers, zeroed |
| `<name>[<expr>]` | read an element |
| `<name>[<expr>] = <expr>;` | write an element; the index is checked against the declared size |
| `print "<text>";` | write a string literal, escapes decoded, no newline added |
| `<name> = <expr>;` | assign to a variable that was declared |
| `print <expr>;` | write the value in decimal, then CRLF |
| `exit <expr>;` | terminate with that status |
| `if <expr> { ... }` | run the block when the value is not zero |
| `if <expr> { ... } else { ... }` | with an optional else block |
| `while <expr> { ... }` | loop while the value is not zero |
| `{ ... }` | a bare block is a statement |
| `fn <name>(<a>, <b>) { ... }` | declare a function, top level only, up to 16 parameters |
| `return <expr>;` | leave the function with that value |
| `<name>(<a>, <b>)` | call a function; a call is an expression, so it nests |

Expressions, loosest first:

| level | operators | notes |
| --- | --- | --- |
| comparison | `< <= > >= == !=` | yields 0 or 1; non-associative |
| additive | `+ -` | left associative |
| multiplicative | `* / %` | left associative, binds tighter than `+ -` |
| logical | `&&` `||` | yields 0 or 1; both sides are always evaluated |
| unary | `-` `!` | `- -x` is legal; `!x` is 1 when `x` is 0 |
| primary | literal, name, `( ... )` | decimal literals only |

A function is declared at the top level and may be called from anywhere in the
program, including before its own definition and from inside itself, so
recursion needs no forward declarations. Its parameters and its `let`
variables are *locals*: they live in a fresh 256-byte frame on every call, so
two calls to the same function cannot see each other's values, and a recursive
call gets its own copy of `n`. `let` at the top level still declares a global,
which every function can read and write — that is how a function gets at an
array, because an array parameter is not a thing yet. Falling off the end of a
function returns 0.

A comparison is a *value*, not just a condition, so `print 1 < 2;` prints `1`
and `x = a < b;` is legal. `/` truncates toward zero and `%` takes the sign of
the dividend, both because they are `idiv` (the arithmetic a C programmer
expects, not a Python programmer's floor division).

`print "text";` writes the literal exactly: it does *not* append a newline, so a
line needs `\r\n` in the literal. The escapes are the assembler's (`\r`, `\n`,
`\t`, `\0`, `\\`, `\"`), because the literal is copied verbatim into a `bytes`
directive and the assembler decodes it — the compiler never counts a string's
length, the runtime finds the terminating NUL.

`#` starts a comment; it runs to the end of the line. A statement ends at `;`.
Names are `[A-Za-z_][A-Za-z0-9_]*` and are limited to 14 characters (the
assembler caps a label at 15 and variables are spelled `v_<name>`).

## 3. How it compiles

The compiler is a single-pass recursive-descent parser that emits assembly as it
parses, so there is no AST and no second traversal. Values live in `eax`; a
binary operator evaluates the left operand, `push eax`, evaluates the right into
`eax`, moves it to `ecx`, restores the left with `pop eax`, and combines. Two
operands in flight, so the depth of the expression stack *is* the nesting depth
of the expression.

Where a variable lives is decided by the scope it was declared in, and one
helper (`set_addr`) turns a name into the operand text the rest of the compiler
emits:

| declared | operand | resolved by |
| --- | --- | --- |
| top level | `[ebx+v_<name>]` | the assembler, as a label |
| parameter `i` of a function with `n` parameters | `[ebp+8+4*(n-1-i)]` | the compiler, at the call site |
| `let` inside a function | `[ebp-4-4k]` | the compiler, `k` counting from 0 |

Parameters are pushed left to right, so after `call` the last argument is at
`[ebp+8]` and the first at the top of the argument block. The caller does the
cleaning up (`add esp, 4*n`). A function is emitted out of line, behind a
jump, with the usual prologue and one shared epilogue:

```
  jmp Lskip
p_fib:
  push ebp
  mov ebp, esp
  sub esp, 256          # every frame is the same size
  ...body...
  mov eax, 0            # falling off the end returns 0
Lret:
  mov esp, ebp
  pop ebp
  ret
Lskip:
```

`return` is a `jmp Lret` with the value in `eax`, which is why a `return`
inside a loop or an `if` needs no unwinding: one epilogue, one target. Frames
are 256 bytes and not a byte more — the compiler counts locals and parameters
and refuses a function that would need more (`lang: function frame is full
(240 bytes)`), so there is no stack probing and no runtime support at all.

`while` becomes a label pair:

```
  gencmp                      # value in eax
  cmp eax, 0
  je L<end>
  <body>
  jmp L<top>
L<end>:
```

and a comparison becomes a branch that leaves 0 or 1 behind, because the subset
has no `setcc`:

```
  {left}  push eax  {right}  mov ecx, eax  pop eax
  cmp eax, ecx
  mov eax, 0
  j<cc> L<true>
  jmp L<done>
L<true>:
  mov eax, 1
L<done>:
```

`&&` and `||` combine two of those values the same way — both operands are
evaluated, the left in `eax`, the right in `ecx`, and a branch pair normalises
the pair back to 0 or 1 (`je` twice for `&&`, `jne` twice for `||`). Nothing
short-circuits, which is sound here because an expression cannot assign or call
anything with a side effect that matters; a `&&` chain is therefore a chain of
label pairs, not a jump over the right-hand side.

An array is a block of zeroed data and `a[i]` is one instruction, because the
subset has a scaled index:

```
  {index} -> eax
  lea esi, [ebx+v_a]
  mov eax, [esi+eax*4]        # a[i] as a value
  mov [esi+eax*4], ecx        # a[i] = value, with the index pushed meanwhile
```

Every one of those accesses is preceded by two compares and a jump, because the
compiler knows the length: `let a[10]` records 40 bytes in the variable table,
so `a[i]` emits

```
  cmp eax, 0
  jl Lbad
  cmp eax, 10
  jge Lbad
```

before the load or the store, and `Lbad` is a label the runtime always carries:
it prints `indus: array index out of bounds` and exits 3. The check touches
nothing but the flags, so it slots between computing an index and using it
without disturbing the value in `eax` or the value being stored in `ecx`. It
costs about 8 % on the array benchmark and buys the property that an
out-of-range access is a clean failure instead of silent corruption.

A string literal is deferred: the code for `print "text"` is emitted where the
statement is, but its `bytes` line belongs in the data section, so the compiler
collects those lines in a buffer and splices them in after the variables, in
front of `end`. The runtime finds the length by scanning for the NUL, which is
why no length has to be computed at compile time.

That is the whole of the code generator. Its correctness rests on two rules that
the compiler follows everywhere, both learned the hard way:

* **State that has to survive a parse lives on the machine stack, not in a
  global slot.** Labels for an enclosing `while`/`if` and the comparison code
  are pushed before the nested construct is parsed and popped after, so
  arbitrary nesting works (`examples/lang/primes.lang` nests a `while` inside a
  `while` inside a `while`).
* **Anything that must survive a Win32 call lives in memory.** The runtime
  fetches its handle once and keeps it in a data slot, because a call destroys
  `ecx` and `edx`.

## 4. The runtime

Two routines are emitted at the end of every program, in the same assembly the
compiler itself is written in:

* `p_print` — prints `eax` in decimal with a trailing CRLF. It negates and prints
  `-` first, then emits digits by dividing (`div`, unsigned, on the absolute
  value: that way `-2147483648` prints correctly, which a signed `idiv` would
  not), writing pointers backwards from the end of a 12-byte buffer.
* `p_str0` — writes the NUL-terminated string at `edi`, length by scanning.
* `p_mul` — `eax * ecx`, signed, by shift-and-add, because the subset has only
  three-operand `imul`. It costs a loop per multiply; a two-operand `imul`
  encoding (`0F AF /r`) is the obvious next addition, and would need the
  verifier's one-arity-per-mnemonic table to learn ranges.

Both are emitted as text from string literals inside `lang.indus` — one source
line per block, with `\n` escapes inside the string, because the assembler
allows one statement per line. That the runtime can be written this way at all
is a consequence of Phase 7's `zero` directive and immediate stores.

## 5. Diagnostics

The front end reports three things — `lang: syntax error`, `lang: expected a
value`, and the two size limits below — on stderr, then exit 2, which is
deliberately the same contract the assembler has: message on stderr, nothing on
stdout, non-zero exit. Everything below the syntax layer is *not* re-checked:
using an undeclared variable emits `[ebx+v_<name>]` and lets the assembler fail
with `E_UNDEFINED_LABEL`, which already has a line number and a fixture path.
Two layers, two error styles, no duplicated symbol table. The same division of
labour covers functions: the front end keeps no table of function names, so two
definitions of the same name are emitted as two `p_<name>:` labels and the
assembler refuses them with `E_DUP_LABEL` — and a local used outside the
function that declared it is `v_<name>`, which does not exist.

A function has two hard limits, and both are front-end errors with their own
message because the assembler could not diagnose them:

| limit | message | why |
| --- | --- | --- |
| 12 characters in a function name | `lang: function name is longer than 12` | the label is `p_<name>`, and the assembler caps a label at 15 |
| 240 bytes of parameters and locals | `lang: function frame is full (240 bytes)` | every frame is a fixed 256 bytes, and 8 are taken by the saved `ebp` and the return address |

Verified refusals (`tests/phase6.sh` §11): a missing semicolon, an unclosed
brace, `let x = ;`, an unbalanced parenthesis, `let = 5;`, an unknown statement,
`= 5;`, an unterminated string literal, `let a[] = 1;`, `return` outside a
function, `fn` inside a function, seventeen parameters, a function name that is
too long — each with exit 2, a message on stderr and nothing on stdout; plus an
assignment to an undeclared name and a duplicate function name, both of which
the assembler catches.

## 6. What is not there

Stated plainly, because the gap list is the roadmap:

| missing | consequence | what it needs |
| --- | --- | --- |
| dynamic arrays | a size is a compile-time constant; `let a[n];` does not take a variable | array descriptors, or a heap |
| string variables (only literals exist) | you cannot build a string | a heap, or a fixed buffer type and a length |
| arrays as parameters | a function reaches an array through a global | a calling convention for pointers; the subset has the instructions |
| short-circuit `&&` `||` | both sides are always evaluated | harmless today (an expression cannot assign), but a jump over the right operand is the honest fix |
| fixed 256-byte frames | a function with more than about sixty locals is refused | compute the frame size at the end of the function, or `sub esp` per block |
| block scoping | a `let` inside a block lives until the end of the *function* | a symbol table with depth; today a repeated `let` shadows the earlier one |
| `for`, `else if`, `break`, `continue` | sugar only; all expressible today | — |
| 8/16-bit types, unsigned, floats | everything is a 32-bit int | independently large |
| no register allocation | every value goes through `eax`/`ecx` and the machine stack | a codegen rewrite, and the biggest single win (see `BENCHMARKS.md`) |
| `imul reg,reg` | multiplication costs a loop | a second arity for `imul` in `mntab` |

None of these is blocked by the assembler; the subset now has every instruction
a conventional code generator reaches for, frames included.

## 7. What the suite proves

`sh tests/phase6.sh` — **136 checks**, all passing:

| claim | how |
| --- | --- |
| the compiler is a normal Indus program | assembled by the shipped binary; the image is a PE32 with the signature where the loader wants it |
| stage 1 and stage 2 agree | both builds of `lang.exe` are byte-identical, and both emit the same assembly for every example |
| arithmetic is right | precedence, associativity, unary minus, `/` and `%` on negative operands, and `-2147483648` |
| comparisons are values | all six operators, printed |
| control flow is right | `while` (taken and skipped), `if`/`else`, `if` without `else`, two-level nesting, 0 as false, non-zero as true |
| functions are right | a call and its return value, two arguments in the right order, arguments evaluated into the callee's parameters, three and sixteen parameters, twelve locals in one frame, a call nested in a call, a function with no `return` yielding 0, `return` from inside a loop, a call before the definition, two functions calling each other |
| recursion is right | `fib(10)`/`fib(15)`, `fact(6)`, and 200 nested frames — each recursive call getting its own copy of the parameters |
| logical operators are right | `&&`, `||`, `!`, and a combination of a comparison with a comparison |
| a function can see a global | reads and writes a top-level variable, and a parameter of the same name shadows it without touching it |
| strings are right | escapes, an escaped quote, the empty literal, `#`/`;` inside a literal, two literals in one program, a literal followed by a number |
| arrays are right | zeroed start, independent elements, expressions as indices, a loop over an array, `a[i] = a[i] + 1`, and an indexed load inside an assignment to a different variable |
| bounds are checked | a read past the end, a write past the end, a negative index, a computed index, and an access from inside a function all print the message and exit 3; the first and last elements stay in range, and a thousand writes to element 0 of a one-element array are fine |
| the examples are right | 5050 / 338350, the first twelve Fibonacci numbers, the primes below 50, 111 steps of Collatz, a hello programme, a filled array printed backwards with its sum (285), recursive and iterative Fibonacci agreeing, and a bubble sort through helper functions (1 3 4 7 11 19 23 42 56 88) |
| exit status | `exit 7` leaves status 7, an expression works, falling off the end is 0 |
| bad source is refused | twelve fixtures: exit 2, a message on stderr, nothing on stdout — two of them check the message text, and two more check that the *assembler* refuses what the front end does not |
| determinism | the same source gives byte-identical assembly and a byte-identical executable |

The eight programs in `examples/lang/` are the acceptance fixtures, and their
expected output is the arithmetic kind you can check by hand (or with a
calculator), which is the point: the numbers are known before the compiler runs.

## 8. Where the chain stands

```
seed.exe        hand-written hex, docs/SEED.md            (not rebuilt from source)
  └─ compiler/indus     stage 1, binutils-built ELF, docs/PHASE1.md
      └─ stage2/compiler.indus   stage 2: self-hosted, fixpoint, docs/PHASE3.md
          └─ bootstrap/indus.exe  the shipped 12 800-byte image, docs/PHASE4.md
              └─ stage3/lang.indus  Indus-0 compiler  ← this document
                  └─ your program  *.lang → *.indus → *.exe
```

Two things stay open and are documented where they belong: the bottom rung is
still binutils (`docs/BOOTSTRAP.md`), and the language above is Indus-0, not the
language the README promises (`README.md` "What is not there yet"). Both are now
ordinary engineering work on a toolchain that has already stopped needing
anything but itself.
