<img src="../assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

# Phase 11 — the road to 1.0.0

Phase 10 shipped a release candidate and named four blockers. Phase 11 closes
them, in order, and this file is the record: what was measured, what was
changed, and what is still missing. Every number below was produced in the
session that wrote the line; nothing is projected.

## Gate 0 — the baseline, locked

| | |
|---|---|
| starting commit | `ff45fb8` (phase 10, PR #11) |
| `VERSION` | `1.0.0-rc1` |
| `SHA256SUMS` | 77 files, all OK |
| suites | phase0 115, phase1 289, phase2 179, phase3 173, phase4 67, phase5 61, phase6 322, phase7 60, phase8 222, phase9 57, phase10 16, elf_rules 84 — **1 645 checks, 0 failed** |
| compiler | `lang.exe` 55 808 B, `.text` 21 238 / 32 768, `.data` 33 407 / 49 152 |

Benchmark session, same machine as `BENCHMARKS.md` states (Intel Xeon @ 2.60 GHz,
2 vCPU, Linux 6.1.158+ x86_64 container), interleaved, medians of five:

| benchmark | Indus-0 (pe32) | Indus-0 (elf32) | C -O2 | C -O0 | Python 3 | Node |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `fib` | 74.11 | 74.29 | 24.69 | 84.34 | 1276.95 | 130.91 |
| `loop` | 24.48 | 21.80 | 21.73 | 53.56 | 2448.05 | 54.72 |
| `array` | 15.43 | 16.66 | 15.52 | 35.80 | 560.49 | 52.51 |
| `callloop` | 9.51 | 8.34 | 2.29 | 12.43 | 360.56 | 31.68 |

This is the comparison point for every later gate: a gate that does not touch an
emitter path has to reproduce these within the machine's noise, and a gate that
does has to show the delta in a fresh interleaved session.

## Gate 1 — the dual-pool ceiling: root cause, fix, and the measurements

### What actually enforced 32 768

`docs/RELEASE-1.0.md` recorded the symptom (a written word past 32 768 bytes of
data is `E_DATA_FULL`) without a cause. The cause is one instruction, in two
files: the assembler keeps two emitters for the data segment, `db` for a byte
and `dd` for a word, and in `stage1/compiler.indus` and `stage2/compiler.indus`
they disagreed:

```
db:  cmp ecx, 49152      <- the real ceiling, written during gate A
dd:  cmp ecx, 32764      <- the pre-gate-A ceiling, never raised
```

The shipped `bootstrap/indus.exe` **is the stage-1 image** — `seed2.exe <
stage1/compiler.indus` reproduces it byte for byte, which is what
`tests/phase8.sh` has been pinning all along — so every user program in the tree
was assembled by the rung whose *word* emitter still held the old constant.
`zero` reservations do not go through `db`/`dd` at all: they advance the length
counter and are materialised when the image is written. That is why the
compiler's own image assembles while its `.data` is 33 407 bytes: its written
words all sit below 32 764, and the 16 KiB reservations come after them.

Which rungs carried the limit, before this gate:

| rung | `db` | `dd` | mattered because |
|---|---:|---:|---|
| `bootstrap/seed2.indus` | 32 768 | 32 764 | only ever assembles stage 1, whose data segment is a few hundred bytes — untouched |
| `stage1/compiler.indus` | 49 152 | **32 764** | the shipped assembler, so every user program |
| `stage2/compiler.indus` | 49 152 | **32 764** | the fixpoint rung; a stage-2 build would keep the bug alive |
| `compiler/indus.s` (legacy) | `MAXDATA` | `MAXDATA - 4` | already correct, and off the path |

### The fix

Both `dd` emitters now compare against 49 148 (the last offset at which a
four-byte write still fits 49 152), so the written-data ceiling is `MAXDATA`
everywhere. No mnemonic, directive or operand form changed; the patch is two
immediates. The shipped images were rebuilt through the ladder — `seed2 <
stage1/compiler.indus` for `bootstrap/indus.exe` and the same source with the
one `target elf32` line for `bootstrap/indus` — and the ladder re-proved
byte-identically: `seed2 → stage1` reproduces the shipped image, stage 1 builds
stage 2, stage 2 rebuilds itself (same sha256 from both steps), all inside
`tests/phase11.sh` §3.

### Measured after the fix

| fixture | result |
|---|---|
| `let n=4; let a[n]; … let s = "indus " + "pools";` — one program, both pools | assembles, runs, `.data` VirtualSize **33 079**, output `42`, `4`, `indus pools`, `11` on PE32 and on ELF32, byte for byte |
| written word at 49 144 | assembles (image 50 688 B) |
| written word at 49 148 | `E_DATA_FULL` |
| `bytes "ab"` at 49 150 (ends exactly at 49 152) | assembles |
| `bytes "ab"` at 49 152 | `E_DATA_FULL` |

`tests/phase10.sh` §5 — which pinned the old 32 760/33 000 boundary — now pins
the measured 49 144/49 148 and 49 150/49 152 boundaries and cites this section as
the reason they moved. `tests/phase11.sh` is the new suite: both-pools program on
both containers, the emitted pools, the ceiling in both rungs, the boundaries,
and the ladder.

Suites: twelve plus the new one, 1 661 checks, 0 failed.

## Gate 2 — the parser's leftovers, three of them

### 2.1 A reserved word is never a name

`let fn = 1;` compiled. The cause was not one door: a name enters the compiler at
four places — a variable, a parameter, a function and an array — and none of them
consulted the keyword list. All four now do, through one routine (`kwq`) and one
new diagnostic:

```
{"code":"E_RESERVED","line":1,"expected":"a name that is not a reserved word","actual":"fn","fix":"docs/PHASE6.md#error-codes"}
```

The reserved set is `let print exit if while for in to else fn return break
continue` and the builtin `len`. `target`, `linux` and `windows` were in the
first cut and came out again: they are *directives*, read only at the start of a
program, and `examples/lang/strings.lang` — the shipped string example — has a
variable called `target`. Refusing them broke that example, which is how the
distinction was found; the test now pins that `let target = 1;` still compiles.

Pinned in `tests/phase11.sh` §4: one refusal per class (variable, parameter,
function, array), the word named in `actual`, and nothing on stdout. The old
`tests/phase10.sh` §3 "known gap" assertion is inverted to require the refusal.

### 2.2 The array-above-function gap does not exist

The recorded gap was a misdiagnosis. The fixture that failed was

```
fn f(x[]) { print x[0]; }
let b[3];
f(b);
```

and it fails in *both* declaration orders, because `f(b);` is not a statement in
this language: a statement starts with a keyword, and a call is an expression
that has to be used (`let r = f(b);`) or printed. With that fixed, both orders
compile, run, and agree on both containers, including a callee that writes
through the parameter and a caller that reads the change back
(`tests/phase11.sh` §5). No parser change was needed; the release note was wrong
and is corrected.

### 2.3 A top-level block's `let` is a global — frozen, on purpose

A top-level `{ }` block has no frame, so a `let` in one cannot be a frame slot;
it is registered as a global. That is now stated in `docs/LANGUAGE.md` §5 and
pinned in `tests/phase11.sh` §6: the name outlives the block, a second block
cannot redeclare it (`E_DUPLICATE_NAME`), and it cannot shadow an outer name. The
alternative — giving top-level blocks a frame or a heap — buys nothing the
language needs and would have to be paid for in the emitter.

Suites: thirteen, 1 680 checks, 0 failed.  The compiler image is 56 320 B with
4 406 emitted instructions (was 55 808 / 4 316); `.text` is inside its ceiling.

## Gate 3 — kinds, and the two ceilings that got in the way

### 3.1 What was built

`byte`, `word`, `uint` and `sint` are conversion primaries, and a variable takes
its kind from the initialiser that holds one — the annotations stay out of the
language, so `let b = byte(0);` is how a byte is written. The kind lives beside
the name (`kvloc`, `kvglob`), a `byte` or `word` is masked on **every** store so
the slot can never hold a value of another width, and `uint`/`sint` change no
storage at all.

What the operators do is then decided per site, from the operands' kinds read
from the source (`peekkind`) rather than from a remembered "last kind", which
would be stale after any compound expression:

| | signed | unsigned |
|---|---|---|
| divide, remainder | `cdq` / `idiv` | `xor edx, edx` / `div` |
| compare | `jl jle jg jge` | `jb jbe ja jae` |
| equal, not equal | `je`, `jne` | the same |

A literal is exact and adopts the other side's signedness, so `u < 5` compiles;
two *variables* of mixed signedness with no conversion are `E_TYPE`; and
`byte(300)` / `word(70000)` are `E_RANGE` at compile time while `byte(-1)` is
255. Measured (PE32 and ELF32 identical):

```
let b = byte(200); b = 300;      print b;   ->   44
let w = word(65530); w = w + 10; print w;   ->   4
print byte(-1);  print word(-1);            ->   255, 65535
let u = uint(-8);  print u / 16;            ->   268435455
let n = -8;        print n / 16;            ->   0
print byte(200) + 100;                      ->   300
```

Three mistakes were made and fixed while measuring, all of them the same shape:
the first cut kept the last kind in a memory slot, which is stale as soon as an
operand is an expression; the second read the kind in the *flag* emitter, which
the string comparison path also uses (it materialises its own 0/1 and then
branches on it), so a string `==` became an unsigned `jb`; and the third lost
`eax` — which carries the label number — between `newlabel` and `emit_cc`,
emitting `je L0` for a label that was never defined. The fix in each case was to
compute the answer where the syntax is known and to guard the flag path with
`krel`, set only by a real integer relational.

### 3.2 Two ceilings the gate hit, and one memory-model bug it exposed

Nothing about kinds could be tested until the compiler could hold its own
source. It could not: `stage3/lang.indus` had grown to **132 137 bytes** and the
assembler's source buffer was 131 072 (`E_SOURCE_FULL`, and before 3.1 landed,
a corrupted parse when the buffer filled). The fixup table was the second wall:
3 072 records of 28 bytes, and the language compiler needs more.

| | before | after |
|---|---|---|
| source buffer (`E_SOURCE_FULL` past it) | 131 072 | 196 608 |
| fixups (`E_TABLE_FULL` past it) | 3 072 | 6 144 |
| arena reservation (`sub esp`) | 331 008 | 483 328 |

Both rungs (`stage1/compiler.indus`, `stage2/compiler.indus`) carry the same
numbers, the ladder was rebuilt and re-proved byte-identical, and the shipped
`bootstrap/indus.exe` (14 848 B) and `bootstrap/indus` (24 576 B) are what
`seed2` makes of the new source.

A third thing surfaced here and is worth naming, because it is what a real
Windows XP run will exercise: the compiler's arenas used to be addressed *above*
`ebp`, that is above the entry `esp`, and they only fitted because Linux hands
out a large stack. The reservation is now what the program reserves with
`sub esp` and the arenas live below it, so the 472 KiB the compiler needs is
inside the 1 MiB `SizeOfStackReserve` the pe32 header asks for — the same
reservation Windows honours. Gate 7 still owns the XP evidence; what changed
here is that the layout no longer depends on the host being generous.

One test changed for an honest reason: `tests/phase6.sh` compared the language
compiler's output against `compiler/indus` — the *frozen floor*, built from
`compiler/indus.s` — as "the ELF build of the same compiler". The floor's
`MAXSRC` is 131 072 bytes and it refuses anything larger, so it can no longer
assemble a 132 KiB compiler; the comparison now uses `bootstrap/indus`, which is
the ELF rung the ladder ships. The floor stays frozen and pinned: phase 1 and
phase 4 still prove it rebuilds bit-identically from `compiler/indus.s`.

Measured after gate 3: the language compiler image is 59 392 bytes with 4 822
emitted instructions (was 56 320 / 4 406); thirteen suites, 1 695 checks, 0
failed.

## Gate 4 — strings: characterized, then the pool learned to give memory back

### 4.1 The characterization (measured, not assumed)

A string in this language is a four-byte descriptor in the data segment pointing
into the 16 KiB string pool, a hidden dword holding the byte length, no NUL
discipline anywhere (a zero byte is an ordinary byte), and a runtime bounds check
on every subscript. Pinned in `tests/phase11.sh` §9:

| fixture | result |
|---|---|
| `let s = "a\0bc"; len(s)` | 4 |
| `s[0]`, `s[3]` | 97, 99 |
| `print s;` | the four bytes, the zero included (`61 00 62 63` in the image output) |
| `s == t`, `s < "b"` | 1, 3 — byte-wise, length-aware |
| `s[5]`, `s[-1]` | exit 3, `indus: array index out of bounds` |
| `a[0] = "z";` | `E_TYPE` — assigning into a string is refused, and this row of PHASE6 §6 is now closed |

### 4.2 The pool cursor: what was wrong

`print` already wrote by length for literals and variables, but the *block
checkpoint* only covered the array pool, and only in programs that used runtime
arrays. So:

```
let a = "abcdefgh";
let n = 0;
while n < 100000 { let t = a + a; n = n + 1; }   # 100 000 × 16 bytes
print n;
```

answered `4` (`indus: out of pool`) for a 16 KiB pool it never had to exceed:
every iteration allocated and every iteration's string was dead.

A block now checkpoints **both** cursors (`pck` for the array pool, `pcks` for
the string pool) whenever the program uses either pool (`needpck`), and restores
them at exit unless a string escaped the block. The escape rule is the lifetime
design: an *assignment* (`s = a + a;`, as opposed to a `let`) whose target was
declared outside the block, or is a global, pins that block — the cursor is not
rolled back over bytes the program can still reach. Measured:

| fixture | before | after |
|---|---|---|
| 100 000 dropped concatenations in a loop | exit 4 | exit 0, prints 100000 |
| `{ s = a + a; } let t = a + a + a; print s;` | (untested) | `xyxy` — the later concatenation does not overwrite it |
| 100 000 *kept* concatenations (`keep = keep + s;`) | exit 4 | exit 4, still `indus: out of pool` |

Both containers agree byte for byte on all of it.

A real bug fell out of this and is worth recording, because it was latent in the
phase-9 array checkpoint too: the checkpoint emitter used `edi` as its scratch
base, and `edi` (with `esi`) is a *promoted local* in a loop — so a checkpointed
loop body overwrote the loop variable with a table address and the program
printed garbage (`1850498916` where `0` was due). The emitters now use `edx`,
which no live value occupies at a statement boundary.

### 4.3 What did NOT land in gate 4, and why

* **`print <string expression>;`** — `print a + b;` is still `E_SYNTAX`; the
  workaround is `let t = a + b; print t;`, which is pinned and works. Two
  routes were tried. Routing a string *variable* through the general
  string-expression generator (`genstr`) answers `E_TYPE` in print position: its
  atom code asks `comp_of` for the companion-length slot of the name in
  `addrname`, and that lookup is only satisfied by the declaration context
  (`sdecl_rest`) that a `print` statement does not set up. Unpacking the
  generator's (length, pointer) stack pair with `mov ecx, [esp]` is not
  expressible either: `esp` is not a base register in this assembler
  (`E_OPERAND`, "register or immediate"). `pop ecx` / `pop edi` would work, but
  the generator itself is the blocker, not the pop.
* **String parameters and string returns** — not started. A descriptor parameter
  needs a two-slot calling convention on both sides of the call emitter and the
  prologue binder; a return needs the escape rule extended from blocks to
  frames. Both are design work on top of §4.2, not a bug fix.

These are the honest state of the road: gates 1–3 are closed, gate 4 is closed
for the pool discipline, the characterization and `s[i] = c`, and open for
string-valued calls. VERSION stays `1.0.0-rc1` for that reason; `v1.0.0` is not
tagged.

Suites at this commit: thirteen, 1 717 checks, 0 failed.
