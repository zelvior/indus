# Phase 8 — the code generator, one gap at a time

**Status: open. Gate 8.1 (the clobber model) is done and measured; gates 8.2–8.4
are not started.** This document is the record of what the code generator may
rely on when it keeps a value in a register across a call, plus what each
remaining gate changes and what it must not.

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

## 2. Gate 8.2 — a cache that survives a call (not started)

Planned, in the order the model above permits:

* evaluate the left operand of `+`/`-`/`*`/comparisons into `esi` when the
  right side contains a call, instead of `push eax` / `pop eax` — no convention
  change, because the value is dead across exactly one call and `esi` is free
  unless the callee is `p_print`/`p_str0`/`p_chr`, which the emitter knows by
  name;
* let a promoted loop keep its variables across a call when the callee is
  `p_mul` (which preserves `esi`/`edi`, measured above) — the `*` benchmark
  shape, and no spill needed;
* only then consider a callee-save convention, measured before and after with
  `gcc -O2` interleaved as the control.

Every step keeps the phase-6 tests byte-identical in *output*; they are allowed
to change in *code*, which is what a codegen change is.

## 3. Gate 8.3 — array parameters (not started)

One canonical syntax, no synonyms: `fn f(a[], n)`. The descriptor is a hidden
pointer (`lea` of the backing store) plus the declared length, passed on the
stack in that order; `a[i]` inside the function compiles to the same
pointer + index + bounds check it does at global scope, with the length taken
from the descriptor instead of a constant. Aliasing is documented, not
prevented. The verifier reports kind and arity errors as structured JSON, and
the bounds check stays a single unsigned compare. `examples/lang/sort.lang`
migrates to a helper only if its output stays identical.

## 4. Gate 8.4 — block scoping, `break` and `continue` (not started)

Locals are one flat table per function today (`loctab`, `loccnt`), so a `let`
inside a block is visible to the end of the function. The gate gives the table a
depth: nested shadowing is legal, a redeclare in the same scope is refused, a
use after the block is refused (`E_UNDEFVAR`), and the frame slots stay
monotonic so the emitted offsets do not move. `break;` and `continue;` jump to
the innermost loop's end and counter labels, and both invalidate the promoted
registers — a promoted loop whose body breaks must store back before the jump.

**Deferred, and this is the list people will look for:** `for`, string
variables, dynamic arrays, and explicit type annotations. Each needs parser
work this phase does not do.

## 5. What is verified today

```
sh tests/phase8.sh      # 37 checks: the clobber model, both containers,
                        # the emitted runtime's register sets, CORE protection
```

and the rest of the suite is unchanged at 1 345 checks over nine files, plus
these 37.
