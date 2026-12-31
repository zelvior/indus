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
| `let <name>[<expr>];` | declare an array whose length is a runtime value, in the program's pool (phase 8.5) |
| `let <name> = "<text>";` | declare a string variable, bound to an interned literal (phase 8.5) |
| `let <name> = <string>;` | declare one over any string expression: a literal, another variable, a concatenation (phase 9) |
| `<name> = "<text>";` | rebind a string variable |
| `<name>[<expr>]` | read an element; for a string, a byte 0..255 checked against its length (phase 9) |
| `len(<name>)`, `len("<text>")` | a string's length (phase 9) |
| `<name>[<expr>] = <expr>;` | write an element; the index is checked against the declared size |
| `print "<text>";` | write a string literal, escapes decoded, no newline added |
| `<name> = <expr>;` | assign to a variable that was declared |
| `print <expr>;` | write the value in decimal, then CRLF |
| `print <name>;` | write a string variable's bytes, no newline (phase 8.5) |
| `exit <expr>;` | terminate with that status |
| `if <expr> { ... }` | run the block when the value is not zero |
| `if <expr> { ... } else { ... }` | with an optional else block |
| `if <expr> { ... } else if <expr> { ... }` | an else may be followed by an `if` instead of a block (phase 8.4) |
| `while <expr> { ... }` | loop while the value is not zero |
| `for <name> in <lo> to <hi> { ... }` | count from `lo` to `hi`, both bounds included, the limit read once (phase 8.5) |
| `break;` | leave the innermost `while` (phase 8.4) |
| `continue;` | skip to the next turn of the innermost `while` (phase 8.4) |
| `{ ... }` | a bare block is a statement |
| `fn <name>(<a>, <b>) { ... }` | declare a function, top level only, up to 16 parameters |
| `fn <name>(<a>[], <b>) { ... }` | declare a function that takes an array as `a` (phase 8.3) |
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
which every function can read and write. Falling off the end of a function
returns 0.

A block is a scope (phase 8.4). A local declared between braces is visible from
its `let` to the closing brace and no further, a nested block may shadow a name
from an enclosing one (including a parameter), and a second `let` for a name
that is already live in the *same* block is `E_DUPLICATE_NAME`. The frame slots
a block used are not handed out again, so the offsets of everything declared
before or after it are the same as they would have been without the block. At
the top level there is no frame, so a `let` there is a global and a block does
not end its life — a global lives for the whole program.

`break;` and `continue;` belong to the innermost `while` whether or not it is
inside an `if`, and a `break` or `continue` with no loop around it is
`E_OUTSIDE_LOOP`. `else if` is not a separate statement: `else` may be followed
by an `if` statement instead of a block, and the chain nests the same way.

An `a[]` parameter is an *array* parameter (phase 8.3). The caller passes two
words — the array's length first, then a pointer to its first element — and the
callee sees them as one parameter that `a[i]` addresses. The length is therefore
whatever the caller passed, not a constant: `a[i]` checks `i` against it with
the same single unsigned compare, and an index at or past it traps the same way
a global array's does. A parameter descriptor is a *copy*: the pointer points at
the caller's storage, so writes through `a` are visible to the caller (that is
how `sort.lang` sorts), and the parameter itself cannot be reseated. Passing one
array parameter to another function passes its descriptor on. A recursion over
the same array gets a fresh pair of descriptor slots in each frame.

What the verifier refuses, all as structured JSON: a scalar where the `fn` wants
an array (`E_SCALAR_ARG`), an array where it wants a scalar (`E_ARRAY_ARG`), an
array named as a value rather than indexed (`E_ARRAY_VALUE`), and the wrong
number of arguments (`E_ARITY`).

A comparison is a *value*, not just a condition, so `print 1 < 2;` prints `1`
and `x = a < b;` is legal. `/` truncates toward zero and `%` takes the sign of
the dividend, both because they are `idiv` (the arithmetic a C programmer
expects, not a Python programmer's floor division).

`print "text";` writes the literal exactly: it does *not* append a newline, so a
line needs `\r\n` in the literal. The escapes are the assembler's (`\r`, `\n`,
`\t`, `\0`, `\\`, `\"`), because the literal is copied verbatim into a `bytes`
directive and the assembler decodes it — and the lexer counts the decoded bytes as
it goes, so the compiler knows every literal's length without scanning for
anything (phase 9; see the next section).

### Strings carry their length (phase 9)

A string is a *descriptor*: a pointer and a length, in that order, and the
length is never guessed by scanning for a NUL. A string variable has two words
in the frame or in `.data` — the pointer in the variable's own slot, the length
in a hidden slot declared just before it — and the compiler knows each literal's
length because the lexer counts the bytes it copies, escapes included, while it
writes the literal out. `"a\0b"` is three bytes and `print` writes three bytes.

| form | meaning |
|---|---|
| `let s = "<text>";` | a string variable over an interned literal |
| `let s = <string>;` | any string expression: a literal, another variable, a concatenation |
| `s = <string>;` | rebind, same forms |
| `print s;` | writes the length's worth of bytes, no newline |
| `len(s)` / `len("<text>")` | the length, an integer |
| `s[i]` | byte *i* as an integer 0..255, bounds checked against the length (exit 3) |
| `s + t` | a new string copied into the string pool (exit 4 when it is exhausted) |
| `s < t` … all six | lexicographic over unsigned bytes, `-1`/`0`/`1` from `p_scmp`, turned into 0 or 1 |

Strings are **immutable**: `s[i] = c` is `E_TYPE`. Mixing a string and an
integer in one operator is `E_TYPE` in either direction (`s == 1`, `1 == s`,
`s < n`), because there is no implicit conversion and no truthiness. A string is
never an integer value either: naming one where a number is expected gives the
same `E_TYPE` the language has always given for `x = s;`.

The comparison cost is one runtime routine: `p_scmp` compares the overlapping
prefix byte by byte, then the lengths. Concatenation is `p_cat`, which asks
`p_salloc` for `len(s) + len(t)` bytes from a 16 KiB string pool of its own
(separate from the array pool, because nothing ever reclaims string storage:
a program that concatenates in a loop will trap out of pool, and that is the
documented behaviour rather than a leak that silently corrupts).

**What the parser cannot tell apart.** A `let` initialiser decides the kind from
its first token, so a string operand at the start of a `let` makes a string
variable. That means a *comparison* cannot be the whole initialiser of a `let`
(`let b = s == t;` reads as a string declaration and is refused); put the
comparison in a condition, or inside an expression that does not begin with a
string. Likewise `print` takes a name, so `print s[1];` is a syntax error — bind
the byte first (`let b = s[1]; print b;`).

String *parameters and results* keep the same descriptor shape the array
parameter has — two stack words — but the phase-9 compiler does not implement
them; see `docs/PHASE9.md` for why and what is left.

`#` starts a comment; it runs to the end of the line. A statement ends at `;`.
Names are `[A-Za-z_][A-Za-z0-9_]*` and are limited to 14 characters (the
assembler caps a label at 15 and variables are spelled `v_<name>`).

## 3. How it compiles

The compiler is a recursive-descent parser that emits assembly as it parses, so
there is no AST and no second traversal — it reads the program twice, once to
verify and once to emit, and both times front to back, but there is never an
intermediate representation. Values live in `eax`; a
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
and refuses a function that would need more (`E_FRAME_FULL`), so there is no
stack probing and no runtime support at all.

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
front of `end`. Since phase 9 the same pass counts the literal's decoded bytes
(`strlit_copy` increments `slen` once per byte and once per escape), and that
count is what `print` passes to `p_strv`: a literal is printed by length, not by
scanning for a NUL.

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
* `p_str0` — writes the NUL-terminated string at `edi`, length by scanning. Since
  phase 9 this is used only for the compiler's own trap messages, where the text
  is a constant and the scan happens once per trap; a program's own `print` of a
  string goes through `p_strv`.
* `p_strv` — writes `ecx` bytes at `edi`, no newline. Emitted only for a program
  that uses strings (phase 9).
* `p_cp`, `p_salloc`, `p_cat`, `p_scmp` — the string runtime: copy (phase 9), bump
  the 16 KiB string pool with an exit-4 trap, concatenate two descriptors, and
  compare two descriptors byte by byte then by length, returning −1/0/1. Also
  emitted only when a program uses strings.
* `p_mul` — `eax * ecx`, signed, by shift-and-add, because the subset has only
  three-operand `imul`. It costs a loop per multiply; a two-operand `imul`
  encoding (`0F AF /r`) is the obvious next addition, and would need the
  verifier's one-arity-per-mnemonic table to learn ranges.

Both are emitted as text from string literals inside `lang.indus` — one source
line per block, with `\n` escapes inside the string, because the assembler
allows one statement per line. That the runtime can be written this way at all
is a consequence of Phase 7's `zero` directive and immediate stores.

## 5. Diagnostics

The front end reports one thing at a time, as a single line of JSON on stderr,
then exit 2 — and nothing at all on stdout. A program either compiles whole or
leaves no bytes behind:

```
$ tests/pe_loader lang.exe <<< 'print y;'
{"code":"E_UNDEFINED_NAME","line":1,"expected":"a declared name","actual":"y","fix":"docs/PHASE6.md#error-codes"}
$ echo $?
2
```

Every diagnostic carries the same five fields: `code`, `line`, `expected`,
`actual`, and `fix` — a pointer back to the table below, so a reader who has the
message has the explanation. `line` is the line of the offending statement, not
the end of the file.

That shape is only possible because the compiler reads its input **twice**. The
first pass parses and verifies; only if it finishes clean does the second pass
emit. The two passes share one set of tables, reset between them, and the
emitters are guarded by a `dry` flag so that nothing reaches stdout while the
first pass runs. This is what makes "zero bytes on stdout" true for a program
that fails on its last line.

### Why a verifier now

Phase 6's front end checked syntax and two size limits and let the *assembler*
catch everything below: an undeclared name became an undefined `v_<name>` label,
a duplicate function became a duplicate `p_<name>` label. That worked, and it
had one thing going for it — no duplicated symbol table. It also had two
problems. It leaked: a program that was wrong produced a complete, plausible
`.asm`. And on the ELF32 target the labels differ (`docs/PHASE7.md` §2), so
"the assembler will catch it" stops being a portable story. Gate 3 moves the
checks up: names, kinds, arities and frames are settled before emission, and the
front end now owns the symbol table it was already keeping.

### Error codes

`fix` points here. Codes are stable; the message text may grow.

| code | when | `expected` | `actual` |
| --- | --- | --- | --- |
| `E_UNDEFINED_NAME` | a variable is read, written or indexed that was never declared | `a declared name` | the name |
| `E_UNDEFINED_NAME` | an assignment's target was never declared | `a declared name` | the name |
| `E_DUPLICATE_NAME` | a `let` re-declares a name that is live in the same scope | `a fresh name` | the name |
| `E_KIND` | a scalar is indexed | `scalar or array, as declared` | the name |
| `E_ARRAY_VALUE` | an array is named where a value is expected | `a scalar value` | the name |
| `E_SCALAR_ARG` | an argument is a scalar where the `fn` takes an array | `an array argument` | the name |
| `E_ARRAY_ARG` | an argument is an array where the `fn` takes a scalar | `a scalar argument` | the name |
| `E_UNDEFINED_FUNCTION` | a call names a function that is never defined | `a declared function` | the name |
| `E_DUPLICATE_FUNCTION` | two `fn`s share a name | `a fresh name` | the name |
| `E_ARITY` | a call passes a different number of arguments than the `fn` declares | `the declared arity` | the name |
| `E_RETURN_OUTSIDE_FUNCTION` | `return` at the top level | `inside a function` | `return` |
| `E_OUTSIDE_LOOP` | `break` or `continue` with no `while` around it | `a loop` | `break` or `continue` |
| ~~`E_DYNAMIC_GLOBAL`~~ | retired in phase 10 gate 1: a top-level `let a[expr];` is supported | — | — |
| `E_TYPE` | a string variable used as an integer, or assigned one | `an integer value` / `a string value` | the name |
| `E_FRAME_FULL` | a function's parameters and locals exceed 240 bytes | `a frame under 240 bytes` | the function |
| `E_LOCALS_FULL` | more locals than the slot table holds | `a frame under 240 bytes` | the function |
| `E_NAME_LONG` | a function name longer than 12 characters | `a name of at most 12 chars` | the name |
| `E_STRINGS_FULL` | more string literals than the literal table holds | `a free table slot` | the literal |
| `E_TABLE_FULL` | any symbol table is out of slots: 60 globals, 32 functions, 16 parameters, 12 locals | `a free table slot` | — |
| `E_SYNTAX` | a statement does not parse: a missing `;`, a stray `}`, a statement that starts with the wrong token | `a valid statement` | the token |
| `E_EXPRESSION` | an expression is missing or malformed: `let x = ;`, an unbalanced parenthesis, a call's argument list that does not close | `a value` | the token |
| `E_TARGET_UNKNOWN` | `target` names something other than `linux` or `windows` | `linux or windows` | the name |

Three of these deserve a note.

*Forward references are legal, so nothing is decided at the use site.* A call to
a function defined further down, or a function that reads a global declared
after it, is a normal Indus-0 program. The verifier therefore records each call
and each not-yet-declared global read in a pending table and settles them when
the definition arrives — or at the end of the program, which is where an
`E_UNDEFINED_FUNCTION` or `E_UNDEFINED_NAME` that nothing resolved is reported.
That is also why the `line` in those two messages may be earlier than the line
the compiler was reading when it noticed.

*A local may shadow a global but may not re-declare its neighbour.* Because a
name lookup walks locals first and globals second, `let x` inside a function
with a global `x` is legal and hides it. Duplicate detection is the narrower
question — "is this name live in the scope I am declaring into" — and uses a
different lookup for exactly that reason.

*One pass, one line number.* Because verification happens before emission and
before any table is reused, the line reported is always the offender's own.

### The target directive

`target linux;` and `target windows;` are Indus-0 statements, not assembler
directives: they are the first statement of the program, may be preceded only by
comments, and are optional. Omitting the line is byte-identical to
`target windows;` and emits nothing at all; `target linux;` emits exactly one
line, `target elf32`, second in the output, where Phase 7's assembler wants it.
A second `target`, a `target` after any other statement, or an unknown name is
refused — the last one as `E_TARGET_UNKNOWN`, the first two as `E_SYNTAX`,
because once the first statement has been read, `target` is just an unknown
statement.

The interesting part is that the compiler emits *text*, so the directive is a
one-line change to its output and the whole Linux backend — the import shims,
the `int 0x80` runtime, the ELF32 header — is inherited from Phase 7 unchanged.
Section 15 of the suite proves it the only way worth doing: all nine examples
are compiled twice and run, and the bytes and exit statuses match.

## 6. What is not there

Stated plainly, because the gap list is the roadmap:

| missing | consequence | what it needs |
| --- | --- | --- |
| ~~dynamic arrays~~ | **closed in phase 8 gate 8.5** for a function's locals: `let a[n]` takes a runtime length, the storage comes from a 16 KiB pool and an overflow traps; and phase 10 gate 1 gave the top level the same treatment | a heap that can free, if that is ever wanted |
| ~~string variables~~ | **closed in phase 8 gate 8.5** for literals: `let s = "text"`, `s = "other"`, `print s` | — |
| ~~string concatenation, comparison, `len`, indexing~~ | **closed in phase 9 gate 1**: a string is a pointer and a length, so `s + t`, all six comparisons, `len(s)`, `len("text")` and `s[i]` (bounds-checked, exit 3) work, and printing never scans for a NUL | — |
| string parameters and returns | a string cannot be passed to a function or returned from one: the call's argument parse is an integer/array parse, so it is a structured refusal, not a crash | two-word argument passing for kind 2, and a return-value protocol for a descriptor (`docs/PHASE9.md` §1) |
| mutable strings | `s[i] = c` is `E_TYPE`: a string is immutable this phase | a decision about aliasing, not a missing encoding |
| string storage is never reclaimed | concatenation allocates from a 16 KiB pool and an overflow exits 4, so a loop that concatenates traps | a heap that can free (`docs/PHASE9.md` §1.2) |
| ~~arrays as parameters~~ | **closed in phase 8 gate 8.3**: `fn swap(a[], i, j)` takes a pointer and a length, and the callee bounds checks against the length | — |
| ~~short-circuit `&&` `||`~~ | **closed in phase 7 gate 4c**: `&&`/`||` jump over the right operand, and a comparison used as a condition jumps directly | — |
| ~~fixed 256-byte frames~~ | **closed in phase 7 gate 4b**: the frame is computed from the locals in use, aligned to 4, and omitted when it is 0 | — |
| ~~block scoping~~ | **closed in phase 8 gate 8.4**: a `let` dies at its block's closing brace, a nested block may shadow, and the frame slots stay monotonic so no offset moves | — |
| ~~`else if`, `break`, `continue`~~ | **closed in phase 8 gate 8.4**: `else` may be followed by an `if`, and the two loop statements belong to the innermost `while` | — |
| ~~`for`~~ | **closed in phase 8 gate 8.5**: `for i in 0 to n { }`, inclusive, limit read once | — |
| explicit type annotations | there is no syntax for one, and none is needed: the initialiser says what a variable is | a second spelling of a declaration, which this language does not want (`docs/PHASE8.md` §5) |
| 8/16-bit types, unsigned, floats | everything is a 32-bit int; gate 4A/4B and the floats note are designed in `docs/PHASE9.md` §5–§6 and not implemented | independently large, and blocked by the compiler's own size ceiling (`docs/PHASE9.md` §2) |
| ~~top-level runtime-sized arrays~~ | **closed in phase 10 gate 1**: `let a[n];` at the top level takes its block from the pool, its length in the visible slot and its zeroed elements, and the pool cursor is put back at the end of every block | a heap that can free, if that is ever wanted |
| no register allocation | every value goes through `eax`/`ecx`; a value that must survive another evaluation still goes on the machine stack, and nothing survives a statement boundary | a codegen rewrite, and the biggest single win left (see `BENCHMARKS.md`); gates 4a–4e took the cheap wins below it, and the leaf-operand change (`docs/PHASE7.md` §4.2) took the stack out of the leaf cases |
| ~~`imul reg,reg`~~ | **closed in phase 7 gate 4a**: multiplication is one `imul eax, ecx` | — |
| ~~two instructions per array access~~ | **closed in phase 7 gate 4e**: `[ebx+label+reg*4]`, one `mov` | — |
| ~~redundant store→load~~ | **closed in phase 7 gate 4d**: a one-line-true peephole drops it | a wider window needs the register allocator to know what a call clobbers |

None of these is blocked by the assembler; the subset now has every instruction
a conventional code generator reaches for, frames included.

## 7. What the suite proves

`sh tests/phase6.sh` — **321 checks**, all passing:

| claim | how |
| --- | --- |
| the compiler is a normal Indus program | assembled by the shipped binary; the image is a PE32 with the signature where the loader wants it |
| stage 1 and stage 2 agree | both builds of `lang.exe` are byte-identical, and both emit the same assembly for every example |
| arithmetic is right | precedence, associativity, unary minus, `/` and `%` on negative operands, and `-2147483648` |
| comparisons are values | all six operators, printed |
| control flow is right | `while` (taken and skipped), `if`/`else`, `if` without `else`, two-level nesting, 0 as false, non-zero as true |
| a block is a scope | a block's `let` is gone after the brace (`E_UNDEFINED_NAME`), a nested block shadows an enclosing name and a parameter without touching either, a same-block redeclare is `E_DUPLICATE_NAME`, a later local takes a fresh slot (offsets unchanged) |
| the loop statements land where they should | `break` and `continue` in the innermost of two nested loops, in a promoted loop (store-back before a `break`, none before a `continue`), and `E_OUTSIDE_LOOP` for both outside any loop |
| `else if` chains | four-way classification, and one test per condition in the emitted assembly |
| `for` counts correctly | an inclusive bound, a limit read once, `break` and `continue` inside it, a nest of two, and the loop variable dying at the closing brace |
| a runtime length works | `let a[n]` filling and summing, passed on to an array parameter, one per recursive frame, a bounds trap against the runtime length, and an pool overflow trapping instead of writing past itself |
| strings hold bytes | a literal bound to a variable, rebound, printed, printed from inside a function, and refused where a number is wanted |
| functions are right | a call and its return value, two arguments in the right order, arguments evaluated into the callee's parameters, three and sixteen parameters, twelve locals in one frame, a call nested in a call, a function with no `return` yielding 0, `return` from inside a loop, a call before the definition, two functions calling each other |
| recursion is right | `fib(10)`/`fib(15)`, `fact(6)`, and 200 nested frames — each recursive call getting its own copy of the parameters |
| logical operators are right | `&&`, `||`, `!`, and a combination of a comparison with a comparison |
| a function can see a global | reads and writes a top-level variable, and a parameter of the same name shadows it without touching it |
| strings are right | escapes, an escaped quote, the empty literal, `#`/`;` inside a literal, two literals in one program, a literal followed by a number |
| arrays are right | zeroed start, independent elements, expressions as indices, a loop over an array, `a[i] = a[i] + 1`, and an indexed load inside an assignment to a different variable |
| bounds are checked | a read past the end, a write past the end, a negative index, a computed index, and an access from inside a function all print the message and exit 3; the first and last elements stay in range, and a thousand writes to element 0 of a one-element array are fine |
| the examples are right | 5050 / 338350, the first twelve Fibonacci numbers, the primes below 50, 111 steps of Collatz, a hello programme, a filled array printed backwards with its sum (285), recursive and iterative Fibonacci agreeing, and a bubble sort through helper functions (1 3 4 7 11 19 23 42 56 88) |
| exit status | `exit 7` leaves status 7, an expression works, falling off the end is 0 |
| bad source is refused | twelve syntax fixtures in §11, plus the verifier's own eleven in §14 — every one exit 2, one line of JSON on stderr, nothing on stdout |
| the verifier is right | §14: undefined and duplicate names, an assignment to an undeclared name, a scalar indexed, an array used bare, `return` at top level, too many and too few arguments, an undefined function, a duplicate function, a full frame — each with the code, a line number, both `expected` and `actual`, and the `fix` anchor; and the legal cases it must keep allowing: recursion, mutual recursion, a call inside a call's arguments, a function reading a global declared later, a local shadowing a global |
| the target directive is right | §13: `target linux;` emits `target elf32` on line 2 and nothing else changes, `target windows;` is byte-identical to omitting it, a leading comment does not displace it, and a bad name, a missing name and a late directive are refused |
| both targets agree | §15: all nine examples compiled for pe32 and for elf32, run, and compared on stdout and exit status — not a claim about the code generator, a measurement |
| determinism | the same source gives byte-identical assembly and a byte-identical executable |

The eight programs in `examples/lang/` are the acceptance fixtures, and their
expected output is the arithmetic kind you can check by hand (or with a
calculator), which is the point: the numbers are known before the compiler runs.

## 8. Where the chain stands

```
seed.exe        hand-written hex, docs/SEED.md            (not rebuilt from source)
  └─ compiler/indus     stage 1, binutils-built ELF, docs/PHASE1.md
      └─ stage2/compiler.indus   stage 2: self-hosted, fixpoint, docs/PHASE3.md
          ├─ bootstrap/indus.exe  the shipped 14 848-byte PE32 image, docs/PHASE4.md
          └─ bootstrap/indus      the same source as ELF32, 24 576 bytes, docs/PHASE7.md
              └─ stage3/lang.indus  Indus-0 compiler  ← this document
                  └─ your program  *.lang → *.indus → *.exe (pe32) or *.elf (elf32)
```

The language layer sits above the gate-2 assembler, so it inherits the choice of
container for the price of one line of output (`target linux;`), and its output
is assembled by whichever of the two images is at hand — they are one source.

The layer below it has since moved: phase 5 retired the binutils step, so the
ladder now starts at shipped bytes (`bootstrap/seed2.hex`) and `compiler/indus` is
kept only as legacy, frozen and pinned, as the definition of the phase-1 corpus
(`docs/PHASE5.md`).

Two things stay open and are documented where they belong: the backend gaps in
`docs/PHASE6.md` (§6), and the language above is Indus-0, not the
language the README promises (`README.md` "What is not there yet"). Both are now
ordinary engineering work on a toolchain that has already stopped needing
anything but itself.
