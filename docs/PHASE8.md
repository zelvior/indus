# Phase 8 — the code generator, one gap at a time

**Status: closed. Gates 8.1 (the clobber model), 8.2 (the cache across a call),
8.3 (array parameters), 8.4 (block scope, `break`/`continue`, `else if`) and
8.5 (`for`, runtime-sized arrays, string variables) are done and tested.** This document is
the record of what the code generator may rely on when it keeps a value in a
register across a call, plus what each remaining gate changes and what it must
not.

The rule that governs all of phase 8: **no new mnemonics, directives or operand
forms.** seed2's CORE is frozen at what `stage1/compiler.indus` calls for
(`docs/PHASE5.md`), so anything the language compiler emits from here on has to
be expressible in the 29-mnemonic subset. `tests/phase8.sh` §4 pins that.

---

## 1. Gate 8.1 — the calling convention, measured (done)

`BENCHMARKS.md` gap #1 says the remaining `fib` gap is the shape of a recursive
call, and `docs/PHASE7.md` §4.4 says a register cache stops at the first call
because the compiler cannot prove what a call destroys. The first thing a
call-surviving cache needs is therefore not code, it is the model — and the
model is measurable, so it is measured rather than asserted.

### What was measured, and how

`tests/phase8.sh` builds two probes in `.indus` assembly and runs them in both
containers (PE32 through `tests/pe_loader`, ELF32 natively). Each probe puts a
distinct sentinel in `eax`, `ecx`, `edx`, `esi` and `edi`, makes the call under
test, and writes the five values out — a register that comes back with its
sentinel survived the call.

| call | clobbers | preserves | how it was measured |
|---|---|---|---|
| `import0` = `GetStdHandle` / ELF shim | `eax` | `ecx edx esi edi ebx` | probe A, both containers |
| `import1` = `WriteFile` / ELF `write` shim | `eax ecx edx` | `esi edi ebx` | probe B, both containers |
| `import2` = `ExitProcess` / ELF `exit` shim | — never returns — | | `psc_*` path |
| `p_mul` (emitted) | `eax` | `ecx edx esi edi` | emitted source, §2 |
| `p_print` (emitted) | `eax ecx edx esi edi` | `ebx ebp esp` | emitted source, §2 |
| `p_str0` (emitted) | `eax ecx esi edi` | `ebx ebp esp` | emitted source, §2 |
| `p_chr` (emitted) | `eax ecx edx esi edi` | `ebx ebp esp` | emitted source, §2 |
| `Lbad` (bounds trap) | — exits 3 — | | emitted source, §2 |
| user function | `eax ecx edx`, and `esi edi` when its body promotes a loop | `ebx ebp esp` | §4.4 promotion |

The measured numbers, so the next reader does not have to re-run them: after
`import0`, `eax` holds the returned handle and `ecx edx esi edi` still hold
`0x63 0x64 0x65 0x66`; after `import1`, `ecx` and `edx` hold a pointer and `1`
respectively, while `esi` and `edi` still hold `0x65 0x66`.

### The finding, and what it means for the cache

**The only registers a generated program may rely on across any call are `ebx`,
`ebp` and `esp`.** The intersection matters, not the per-call rows:

* the ELF `write` shim clobbers `ecx` and `edx` (they are its syscall
  arguments), so 8.1 measured them *moving*, not surviving;
* `p_print` uses `edi` as its digit cursor and `esi` for the handle, so a cache
  in `esi`/`edi` dies at every `print`;
* a user function may promote a loop of its own, which uses `esi`/`edi` — so a
  caller cannot assume a callee leaves them alone either.

That is why the 4.4 promotion refuses a body that calls anything: it is not
conservatism, it is the model. A cache that survives a call therefore needs one
of three things, and gate 8.2 has to pick one deliberately:

1. **caller-side spill/restore** — `push esi; push edi` around the call, `pop`s
   after: correct with no convention change, and it costs four instructions per
   call, which is more than the two it saves in `fib(n-1) + fib(n-2)`;
2. **a callee-save convention** — every generated function pushes and pops
   `esi`/`edi` in its prologue/epilogue: four instructions per *call*, which
   `fib`'s 2.7 million calls would feel directly;
3. **narrowing the cache to values that are dead across the call** — the honest
   version of "left operand into `esi`", and the only one that pays in `fib`.

The old gap text said a call-surviving cache would close the `fib` gap. The
measurements in this repository say something more specific: `gcc -O2
-fno-inline` is still 28 ms on `fib.c` because gcc turns the double recursion
into a loop, and inlining is worth 7 ms of the 20. Neither is register
pressure. So gate 8.2 is scoped to what the model allows — a spill that is
provably cheaper than the reload it replaces — and `BENCHMARKS.md` will only
claim a number it measured.

## 2. Gate 8.2 — a cache that survives a call (done)

### The decision, and the measurement behind it

Gate 8.1 offered three ways to keep a value in a register across a call
(caller-side push/pop, a callee-save convention, or narrowing the cache to
values that are dead across the call). The gate was settled by measurement, and
the measurement picked **a caller-side store and reload around the call, with no
change to the calling convention at all**:

| variant | per call, per live cached variable | measured on `two.lang`, 4 M iterations, elf32, min of 15 interleaved rounds |
|---|---|---|
| A: no cache across a call (8.1 behaviour: the loop is not promoted) | 0, but every use is a memory access (5 per iteration) | 8.79 ms |
| **B: store before the call, reload after (landed)** | 2 (one store, one load) | **7.48 ms — 1.18× faster than A** |
| C: B plus a callee-save prologue/epilogue (`push esi; push edi` … `pop edi; pop esi`) in every function that touches the pair | 2, plus 4 in the callee on every call | 9.93 ms — 33 % slower than B, and slower than doing nothing |

`B` wins for a reason that is visible in the emitted code rather than in the
timings: the cached variable has a memory home anyway, and that home must be
current at every loop exit, `return` and `exit`. Storing it before a call is the
same instruction that the exit path already needs; `C` pays four *extra*
instructions on every call into a promoting function and does not remove the
store, because the callee reads the variable through its home. `C` only starts
to pay when a function promotes three or more locals that are live across calls
to *code it knows preserves the pair* — and `p_print`, `p_str0` and `p_chr`
(clobber `esi`/`edi`, §1) are the calls that actually appear inside loops, so
`C` would have had to change the emitted runtime as well.

The consequence for the model is important and is the reason §1 above still
reads exactly as it did: **the calling convention did not change.** A generated
user function still clobbers `eax ecx edx` and still uses `esi`/`edi` when it
promotes a loop; the 8.1 sentinel probes still pass unchanged, and the emitted
prologue is still `push ebp / mov ebp, esp / sub esp, N`.

### What the compiler emits now

A promoted loop body may contain a call, `print`, `print "text"` and `return`.
Around every one of them the compiler stores the cached variables back and
reloads them afterwards:

```
L3:  cmp edi, 5              ; the counter in edi, the accumulator in esi
     jge L4
     mov eax, esi
     push eax
     mov [ebx+v_k], esi      ; store before the call
     mov [ebx+v_i], edi
     call p_step
     mov esi, [ebx+v_k]      ; reload after it
     mov edi, [ebx+v_i]
     add esp, 4
     mov esi, eax
     add edi, 1
     jmp L3
```

* the store/reload pair is emitted only when a variable is cached; a loop with
  no call pays nothing at all for the machinery (one store each at the exit);
* `return` from inside a promoted loop stores back before jumping to the
  epilogue, and `exit` stores back before leaving, so the memory home is always
  current at a control-flow boundary;
* the promotion scanner now accepts `print`, `print "text"`, a call (including
  a nested call) and `return` inside a body. It still refuses a nested `while`,
  an `if`/`else`, a `let` and indexing a *local* array, because those need state
  the scanner cannot keep coherent — `tests/phase8.sh` §6 pins both halves.

### The capacity change this gate needed

`stage3/lang.indus` grew past what the shipped assembler could hold: 720 labels
and 4 373 lines tripped `E_TABLE_FULL` at the label/reference tables. The tables
were widened from 1 024 × 20 B / 2 048 × 28 B to **1 536 × 20 B / 3 072 × 28 B**
in `stage1/compiler.indus`, `stage2/compiler.indus` and the legacy floor
(`compiler/indus.s`, rebuilt and re-pinned), and the whole ladder re-verified:
seed2 reproduces stage 1 byte for byte, the floor reproduces stage 1 byte for
byte, and the language source assembles identically through both. This is a
capacity change, not a grammar one: no mnemonic, directive or operand form was
added, and seed2's CORE is still the frozen 29 (`tests/phase8.sh` §4).

## 3. Gate 8.3 — array parameters (done)

One canonical syntax, no synonyms: `fn f(a[], n)`. `a` is an array parameter,
everything else is a scalar.

### The descriptor, and the push order

An array argument is two words. The caller pushes the **length first, then the
pointer**, which puts the pointer at the lower address:

```
push <length>          ; 4
push <pointer>         ; ...so this lands just below it
push <n>
call p_f
add esp, 12            ; three words for two arguments
```

and in the callee's frame — where the last-pushed word sits at `[ebp+8]`, with
the return address at `[ebp+4]` — an `a[]` parameter reads as

```
[ebp+off]     the pointer to element 0
[ebp+off+4]   the length the caller passed
```

The frame slots are assigned right to left, so `fn sum(a[], n)` has
`n` at `[ebp+8]`, the pointer at `[ebp+12]` and the length at `[ebp+16]`. An
array parameter costs two slots of the sixteen the frame allows, which is why
the frame is still capped at 240 bytes.

Where the two words come from depends on what the argument is:

| argument | length | pointer |
|---|---|---|
| a global array `let b[3]` | `mov eax, 3` | `lea eax, [ebx+v_b]` |
| a local array `let c[4]` | `mov eax, 4` | `mov eax, ebp` / `sub eax, 16` |
| another `a[]` parameter | `mov eax, [ebp+off+4]` | `mov eax, [ebp+off]` |

(`lea` has no `ebp`-relative form in the subset — the same reason a local array
is addressed as `mov esi, ebp; sub esi, N` — so a local array's pointer is built
with `mov`/`sub`.)

### Access, and the bounds check

`a[i]` inside the callee is

```
cmp eax, [ebp+off+4]      ; one unsigned compare, against the runtime length
jae Lbad
mov esi, [ebp+off]
mov eax, [esi+eax*4]      ; [esi+eax*4] is operand kind 3
```

— the same single-compare trap a global or local array uses, with the length
read from the descriptor instead of an immediate, and the same
`indus: array index out of bounds` / exit 3 on failure. A negative index is
still caught by the same compare, because it is a very large unsigned number.

### Aliasing, documented rather than prevented

The pointer is the caller's storage. Two parameters can be handed the same
array, or the same array and the array's own elements, and the callee that
writes through one is visible through the other — the descriptor is a copy of
the *address*, not of the data. That is what makes `sort.lang` work (the swap
helper writes the caller's array) and it is the documented semantics; nothing
checks for overlap, because checking for overlap at run time costs a comparison
per access and rules out the shapes that make array parameters worth having.

### What the verifier refuses

| what | code | `expected` | `actual` |
|---|---|---|---|
| a scalar passed to an `a[]` parameter | `E_SCALAR_ARG` | `an array argument` | the name |
| an array passed to a scalar parameter | `E_ARRAY_ARG` | `a scalar argument` | the name |
| an array named where a value is expected | `E_ARRAY_VALUE` | `a scalar value` | the name |
| the wrong number of arguments | `E_ARITY` | `the declared arity` | the callee |

All four carry the line, the code, `expected`, `actual` and the `fix` URL, like
every other diagnostic. The array-or-not decision needs the callee's signature,
which a call site may precede, so the check runs in the emitting pass, where
every `fn` is known: a bare name that resolves to a declared array is parsed as
a descriptor in both passes (the parses must agree) and only priced in the
second. Wrong arity keeps its own deferred check, which compares the recorded
argument count against the function table at the end of the first pass.

### The example that migrated

`examples/lang/sort.lang` sorted a global array and reached it from two
functions. It now passes the array: `fn swap(a[], i, j)`, `fn greater(a[], i, j)`,
`fn sort_n(a[], n)`, called as `sort_n(g, 10)`. The output is byte-identical —
`tests/phase8.sh` §8 compares it on both containers — and the file no longer
needs a module-level array to be sortable.

## 4. Gate 8.4 — block scope, `break` and `continue`, `else if` (done)

Locals were one flat table per function (`loctab`, `loccnt`), so a `let` inside
a block stayed visible to the end of the function and two sibling blocks could
not both declare `i`. The gate gives every local a depth, adds the two loop
statements and lets `else` be followed by `if`, without a new mnemonic or a new
form of any existing one.

### The depth tag

`parse_block` is the scope boundary. It records `loccnt` on entry, raises
`blkdepth` by one, and on the closing brace restores both — so the names a
block declared leave the table exactly when the brace is compiled, and a use
after the block is the ordinary undeclared-name path:

```
fn f() { let s = 0; while s < 2 { let t = 7; s = s + 1; } return t; }
$ tests/pe_loader lang.exe < leak.lang
{"code":"E_UNDEFINED_NAME","line":2,"expected":"a declared name","actual":"t", ...}
```

`declare` stamps each slot with the current depth in a parallel dword array
(`locdepth`, one entry per local). `lkclose` — the duplicate check — now
collides only with an entry at the *same* depth, so a nested block may shadow a
name from an enclosing one. A parameter is stamped with depth 1, the function
body's own block, which is why `fn f(a) { let a = 2; }` is still refused while

```
fn f(a) { let b = 2; if a > 0 { let a = 10; b = a + b; } return a * 100 + b; }
print f(1);        # 112 -- the shadow is local, the parameter keeps its value
```

is not. Lookup had to follow: every local-table scan (`lkvar`, `findlocal`,
`put_addr`, `arrlen`, `findpar`) now walks the table **backwards**, because the
innermost binding is the last one declared. Without that, a shadowing `let`
would silently write the enclosing variable, which is exactly what the first
draft did (`f` above returned 100 instead of 51 in its first form).

### The slots do not move

`framepos` is still never rewound, and a block does not give its slots back.
Every offset the compiler emitted before this gate is therefore unchanged, and
the only visible effect of the gate on an existing program is that names go out
of scope. The fixture that pins it:

```
fn g(n) { let a = 1; if n > 0 { let b = 2; let c = 3; } let d = 4; return a + d; }
```

compiles to `sub esp, 16`, `a` at `[ebp-4]`, `b` at `[ebp-8]`, `c` at
`[ebp-12]` and `d` at `[ebp-16]` — `d` does not reuse `b`'s slot, and nothing
that was already emitted has to be renumbered.

The example corpus was audited for scope leaks and needed no change: every
`let` in `examples/lang/*.lang` and `bench/indus/*.lang` is used inside the
block that declares it, and all of them still print the same bytes on both
containers.

### The top-level asymmetry, stated on purpose

At the top level there is no frame, so a `let` there is a global, and a global
lives for the whole program (`docs/PHASE6.md` §2). A block at the top level
therefore does **not** take its `let` away, and `tests/phase8.sh` §9 pins that
with a program that reads such a variable after the block. Making top-level
blocks scope would mean renaming the data labels a block's globals already
emitted, which is a change to every program's assembly for no gain in safety;
the rule is stated instead of half-implemented.

### `break` and `continue`

Two statements, one form each, and both belong to the innermost `while`. The
loop keeps its two target labels in `lstart` (the loop top, which `promo_begin`
already reloads the cache at) and `lend` (the exit label). `while` saves the
enclosing pair and the loop depth around the body, so a nested loop simply
overwrites them and gets them back afterwards — the inner loop owns `break`,
which is what a reader expects:

```
let i = 0; let s = 0;
while i < 3 { let j = 0; while j < 5 { if j == 2 { break; } s = s + 1; j = j + 1; } i = i + 1; }
print s;           # 6, not 0
```

Outside any loop both are compile-time errors, and the reported line is the
statement's own:

```
$ ... < outside.lang
{"code":"E_OUTSIDE_LOOP","line":1,"expected":"a loop","actual":"break",
 "fix":"docs/PHASE6.md#error-codes"}
```

### What the cache does at each jump

Gate 8.2's rule is that a promoted variable lives in its register for as long as
the loop body runs, and memory is written at the loop's edges. The two
statements sit on opposite sides of that rule, so they are generated
differently:

* **`break`** leaves the loop, so the cached registers are written back
  (`spill_re`) before the jump, and the loop's own store-back runs again at the
  exit label — the same value twice, which is free and keeps the invariant
  local.
* **`continue`** stays in the loop and jumps to the loop top, which is the
  normal reload point *after* the cache was filled, so the registers are still
  live and nothing is stored. `docs/PHASE8.md` §2's reload loop is the only
  place the cache is filled.

`tests/phase8.sh` §9 pins both shapes in the assembly: the breaking fixture has
exactly one store followed by a jump, the continuing fixture has none.

### `else if`

No new statement. `ps_if`'s else arm peeks at the next word without consuming
it, and when that word is `if` it calls `parse_stmt`, so the chain is a nested
`if` with its own labels:

```
fn cls(n) { if n < 10 { return 1; } else if n < 100 { return 2; } else { return 3; } }
```

emits `jge L3` … `L3:` `jge L5` … `L5:` …, one test per condition and one exit
label per `if`, which is also how the dangling `else` keeps binding to the
nearest `if`.

**Deferred, and this is the list people will look for:** `for`, string
variables, dynamic arrays, and explicit type annotations. Each needs parser
work this phase does not do. `for` and string variables closed in this gate 8.5;
the parts of strings this phase could not carry — concatenation, comparison,
`len`, indexing, which all need a length rather than a NUL scan — closed in
phase 9 gate 1 (`docs/PHASE9.md` §1).

## 5. Gate 8.5 — `for`, runtime-sized arrays and string variables (done)

The last gate spends the frozen instruction set on three language features the
deferred list named. Nothing here adds a mnemonic, a directive or an operand
form; the only new emitter output is `p_alloc`, a runtime routine like the four
that were already emitted into every program.

### `for i in <lo> to <hi> { ... }`

One statement, one spelling, English words, and the bound is **inclusive** —
`for i in 0 to 4` runs five times, which is what `to` says and what the
`while i <= 100` example in `docs/PHASE6.md` already did.

The limit is a value, not an expression that is re-read: it is evaluated once,
before the first turn, into a variable the program cannot name (`_for0`,
`_for1`, … — the sequence number is the compiler's, and the name is generated by
the same routine that makes the pool's hidden pointer names). The fixture that
pins it counts the calls to the function that supplies the bound and prints 1.

The loop compiles so that the increment is emitted *before* the body, even
though it runs after it:

```
  i <- lo
  lim <- hi
  jmp Lchk
Linc:
  mov eax, [i]
  add eax, 1
  mov [i], eax
Lchk:
  mov eax, [i]
  cmp eax, [lim]
  jle Lbody
  jmp Lend
Lbody:
  <body>
  jmp Linc
Lend:
```

That ordering is why `continue` is free: it jumps to `Linc`, which is the
statement's own reload point, and the increment cannot be skipped. It also means
the two name buffers the emitter needs are still valid when the increment is
written — a nested `for` overwrites them, and the outer loop never needs them
again. `break` jumps to `Lend` as it does in a `while`.

The test is `jle` plus a `jmp` rather than one `jg`, because `jg` is one of the
nine mnemonics seed2 refuses (`docs/PHASE5.md`): the subset's conditional jumps
are `jl`, `jle`, `jge`, `je` and `jne`, so "leave when `i > hi`" is written as
"stay while `i <= hi`". `tests/phase8.sh` §4 would have caught the shortcut.

The loop variable is a local like any other, so it obeys §4: it is declared in
the loop's own scope and is gone at the closing brace —

```
fn f() { for i in 0 to 2 { print i; } return i; }
$ tests/pe_loader lang.exe < leak.lang
{"code":"E_UNDEFINED_NAME","line":1,"expected":"a declared name","actual":"i", ...}
```

— while at the top level it is a global, exactly like a top-level `let`.

A `for` loop is not register-promoted; the promotion scanner still only walks a
`while` body. The cost is the same one `docs/PHASE7.md` already prices, and no
existing program got slower, because no existing program contains a `for`.

### Pool arrays: `let a[n]`

`let a[4]` keeps its meaning (storage in the frame, or in `.data` for a global,
an immediate bounds check). `let a[n]`, where the size is any expression, is a
different shape because the size is not known while the code is being written:

* the **frame** (or the global's storage) holds the **length**, one word, in the
  array's own slot;
* a **hidden variable** holds the **pointer** into the program's pool;
* `p_alloc` — emitted only into programs that declare one — bumps a 16 KiB
  pool in the program's `.data`:

```
p_alloc:
  cmp eax, 0
  jl Lpool
  mov ecx, [ebx+ppoolx]
  lea edx, [ebx+ppool]
  add edx, ecx
  add ecx, eax
  cmp ecx, 16384
  jle ppool_ok
  jmp Lpool
ppool_ok:
  mov [ebx+ppoolx], ecx
  mov eax, edx
  ret
```

* indexing is `cmp eax, [a]` / `jae Lbad` — the length is a memory operand, so
  the check costs one compare against the array's slot, the same shape the
  array-parameter check has used since §3 — and then `mov esi, [<hidden>]` /
  `mov eax, [esi+eax*4]`;
* the array is still `a[]` in an argument list: passing it on to an array
  parameter pushes the length and the pointer it already has, so the callee
  cannot tell the difference;
* a negative size, or one that would run past the pool, is not a silent
  overwrite: both trap with `indus: out of pool` and exit 4, which is the same
  shape as the bounds trap's exit 3.

The pool is a bump allocator and nothing is ever freed, so a `let a[n]` inside
a loop allocates on every turn. That is stated here rather than hidden: a
program that allocates in a loop must stay inside 16 KiB, and the trap is what
says when it did not.

At the top level the size of a global array *is* its storage, so a runtime
length there is refused rather than silently given a fixed slot:

```
{"code":"E_DYNAMIC_GLOBAL","line":2,"expected":"a compile-time size at the top level","actual":"a", ...}
```

### String variables

Two syntax changes, both on the left of the `=`:

```
let s = "text";      a string variable, initialised from a literal
s = "other";         the same variable, rebound
print s;             written by the same routine that writes a literal
```

A string variable holds the address of an interned literal — the literal table
already existed for `print "text"`, and the runtime already writes a
NUL-terminated string from an address (`p_str0`), so a string variable costs one
frame word and no new runtime. `print s` adds no trailing newline, exactly like
`print "text"`, so the two forms are interchangeable in output.

> **Superseded by phase 9 gate 1.** A string is now a *pointer and a length*: a
> second hidden slot holds the length, `print` goes through `p_strv` and never
> scans for a NUL, and `p_str0` survives only for the compiler's own trap
> messages. Because a string now has a length, `s + t`, the six comparisons,
> `len(s)` and `s[i]` exist as well. `docs/PHASE9.md` §1 and `docs/PHASE6.md` §2
> are the current description; what follows in this section is the phase-8.5
> shape, kept because the phase-8 suite still tests it.

A string is not a number: using one where a value is expected, or assigning a
number to one, is `E_TYPE` with the value's shape in the message, and the
promotion scanner now refuses to put a string in a register (§2's cache is for
integers) — a loop that rebinds a string and prints it was the fixture that
caught that.

### Type annotations: dropped, not deferred

The gate list said "annotations" first, on the theory that strings and dynamic
arrays would need a way to write a type. They do not: the initialiser says it.
`let x = 5;` is an integer, `let s = "text";` is a string, `let a[4];` is a
static array and `let a[n];` is a runtime one. A `let x: int = 5;` form would be
a second spelling of a declaration the compiler already knows, which the
project's own rule ("one canonical syntax per construct") forbids, so it is
dropped rather than implemented — the capability is here, the synonym is not.

### What is left

String concatenation and comparison, a runtime length at the top level, and
types beyond `int`, `str` and arrays. Each is a gate of its own, and none of
them needs a mnemonic the subset does not have.

## 6. What is verified today

```
sh tests/phase8.sh      # 222 checks: the clobber model, the emitted runtime's
                        # register sets, the cache across a call, array
                        # parameters, block scope, break/continue, else if, for,
                        # runtime-sized arrays and string variables (assembly-level
                        # fixtures plus fib/fact/mutual/nested/print/trap
                        # programs on both containers), CORE protection
```

and the rest of the suite is at 1 347 checks over the other nine files.
