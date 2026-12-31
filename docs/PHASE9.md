# Phase 9 — strings that know their length, and what the fan-out costs

Phase 9 was scoped as five gates: strings with a length, runtime-sized global
arrays with pool discipline, three backend optimisations, integer kinds, and an
XP bundle. **One gate is implemented and tested; the other four are not, and
this document says so with measurements rather than intentions.** The reason is
concrete and it is at the end of §2: the language compiler is an Indus program
that has to fit inside the assembler it is built by, and after gate 1 it has 56
bytes of text left.

| gate | state | where |
|---|---|---|
| A — capacity (32 768 text / 49 152 data, ladder re-proved) | **done**, `bd735d6` | §2 |
| 0 — baseline, deterministic rebuilds | **done**, `12b29fa` | `docs/PHASE5.md` §6, `tests/phase5.sh` |
| 1 — length-carrying strings | **done**, `109d9f3` | §1, `tests/phase9.sh`, `docs/PHASE6.md` §2 |
| 2 — top-level runtime arrays, pool checkpoint | attempted, blocked and measured | §3 |
| 3 — value numbering, range analysis, `&&`/`\|\|` | not implemented, designed | §4 |
| 4A/4B — `byte`/`word`/`uint` | not implemented, designed | §5 |
| 4C — floats | **design note only**, as scoped | §6 |
| 5 — XP bundle | checklist expanded in `docs/XP-CHECKLIST.md`; **no real XP run** | §7 |

---

## 1. Gate 1 — a string is a pointer and a length

Before this gate a string was an address and the runtime found the end with a
NUL scan (`p_str0`). That is not a string type, it is a convention with three
consequences the language could not avoid: a `\0` inside a literal truncated it,
`len` was impossible to answer without a scan, and a concatenation had no way to
know how much to copy. Gate 1 replaces the convention with a descriptor.

### 1.1 The representation

A string value is two words: **pointer, then length**. The length is the
*decoded* length the lexer counted while it copied the literal into the data
section, escapes included — `"a\0b"` is 3, `"a\nb"` is 3, `""` is 0.

A string variable keeps its pointer in the slot the variable would have had as an
integer, and its length in a **hidden companion slot declared immediately before
it** (`_len<seq>`, one per declaration, through the normal `declare` path). The
companion is a real declaration and not a computed offset, which is what keeps
shadowing correct: a local string that shadows a global one gets its own pair, and
the name lookup resolves both halves through the same table entry.

Nothing else in the compiler needed a new storage class: a string is
distinguishable from an integer by its declared *kind* (2), exactly as an array
is (1) and a scalar is (0).

### 1.2 The six operations, and their code

| form | implementation |
|---|---|
| `let s = <string expr>;` | store pointer, store length into the companion |
| `s = <string expr>;` | the same two stores, no re-declaration |
| `print s;` / `print "text";` | `lea edi, [ptr]` · `mov ecx, <len>` · `call p_strv` |
| `len(s)` / `len("<text>")` | load the companion / the literal's constant |
| `s[i]` | index, then compare against the **runtime** length, then `movzx` a byte |
| `s + t` | `p_cat`: `p_salloc(len1+len2)`, two `p_cp`s |
| `s < t` and the other five | `p_scmp` returns −1/0/1; the emitter turns it into 0/1 |

`print` writes exactly the descriptor's length — for a literal, for a variable,
and for a concatenation — and the program contains no NUL scan at all. `p_str0`
survives only for the compiler's own trap messages, where the text is a constant
in `.data` and the scan costs a few bytes once per trap, not per print.

The **comparison is lexicographic over unsigned bytes**, then by length, which is
what `strcmp` does: `"abc" < "abd"` (100 vs 99 at index 2), `"ab" < "abc"`
(prefix first). `p_scmp` returns −1/0/1 and the emitter's existing comparison
machinery (`gencmp` … `emit_cc`) turns that into the 0/1 a value context wants or
a branch a condition wants. There is exactly one code path: a condition is a
comparison whose result is tested against zero, so `if s < t` and
`let b = s < t;` cannot disagree.

**Indexing is bounds-checked against the length that is running**, not the length
the compiler saw: `let b = s[i];` emits the same unsigned `cmp`/`ja Lbad` the array
path already used, so `i = 5` and `i = -1` both trap with exit 3 and the message
`indus: array index out of bounds`. A byte is 0..255 (`movzx`).

**Concatenation allocates and does not free.** `p_cat` asks `p_salloc` for
`len1+len2` bytes out of a 16 KiB page (`sph`, cursor `sphx`); exhaustion is exit
4 with `indus: out of pool` — the same message and the same exit code the array
pool uses, because from the program's point of view there is one budget. This is
a documented design decision, not an oversight: there is no reference counting
and no tracing, so a program that concatenates in a loop traps after roughly
16 KiB of string data, and `tests/phase9.sh` pins that behaviour.

**Strings are immutable.** `s[i] = 65;` is `E_TYPE` (`a string value` / `s`).

**There is no implicit conversion, in either direction.** `s == 1`, `1 < s`,
`s + 1`, `s = 5`, `x = s`, `let n = 5; len(n)` are all `E_TYPE` with the offending
name and the shape that was expected. The promotion scanner and its register cache
refuse strings, exactly as Phase 8 made them refuse arrays: string slots stay in
memory.

### 1.3 What the parser cannot do, and why it is a refusal

The compiler's kind detection is one token of lookahead: `let` decides between
"scalar", "array" and "string" from the token after `=` (a `"` literal, or a name
that is already a declared string). That is enough for every program in the shape
`let s = "…"` / `let u = s + t`, but it means:

* a comparison cannot be the whole right-hand side of a `let` — `let b = s == t;`
  reads as a string declaration and is refused with a structured error; bind the
  operands first or put the comparison in a condition;
* `print` takes a name, so `print s + t;` is a syntax error — `let u = s + t;`
  `print u;` is the spelling (this is the same rule `print` has always had for
  `a[0] + 1`).

Both are documented in `docs/PHASE6.md` §2 rather than papered over, because the
alternative is a second full parse of every initialiser, which does not fit
(§2 below).

### 1.4 The runtime, and what it costs

Emitted only when a program uses strings, and in the frozen subset: no new
mnemonic, directive or operand form appears in any generated program.

| routine | what it does |
|---|---|
| `p_strv` | `WriteFile`/`write` of `ecx` bytes at `edi` |
| `p_cp` | copy `ecx` bytes from `esi` to `edi` |
| `p_salloc` | bump `sphx` by `eax`; `cmp`/`ja` against the 16 KiB end, else exit 4 |
| `p_cat` | two `p_cp`s into a `p_salloc`'d block |
| `p_scmp` | byte loop over the shorter prefix, then compare lengths; −1/0/1 |

`tests/phase9.sh` checks that a string program carries `p_strv`, `p_cat`,
`p_salloc`, `p_cp`, `p_scmp` and the 16 KiB pool, that a program without strings
carries none of them, and that every mnemonic in the emitted source is one of the
frozen subset's.

### 1.5 What it cost inside the compiler

The compiler is itself an Indus program, assembled by `bootstrap/indus.exe`, whose
limits are `MAXTEXT` 20 480 and `MAXDATA` 32 768 bytes.

| | before Phase 9 (gate 0) | after gate 1 |
|---|---|---|
| `lang.exe` | 51 712 | **53 760** |
| `.text` | 19 743 | **20 424** |
| `.data` | 30 285 | **31 975** |
| instruction lines in `stage3/lang.indus` | 3 950 | **4 119** |

Getting there took the usual squeezing: the string runtime was written once, not
five times; the emitted-runtime blobs were re-packed after the edit; and the
repeated `lea esi, [ebx+r_…]` / `call …` pairs became 28 thunks plus 9 two-line
call-pair helpers, which is worth about 1 100 bytes of source and 180 bytes of
text. That is the "what it cost" half of this phase, and it is also the subject of
§2.

### 1.6 The tests

`tests/phase9.sh` — 44 checks. Assignment and rebinding; concatenation chains;
the empty string; a `\0` inside both a literal and a variable printed by length
(the assertion is on raw bytes, not on a string comparison); all six comparisons
and prefix ordering; `len` of a variable, a literal, a concatenation and the empty
string; indexing the first, middle and an out-of-range byte (exit 3, both
directions of out-of-range); the pool trap (exit 4); the five refusals; the
presence and absence of the runtime; and **the same bytes and the same exit code
from the PE32 and the ELF32 build of every fixture**.

The pre-existing suites were updated rather than weakened: the PE32 size pin and
the instruction census moved to the measured values, and `docs/PHASE6.md` §2
gained the language reference for all of it. `SHA256SUMS` was regenerated, the
`bootstrap/` images are byte-identical to the ones Phase 8 shipped.

---

## 2. Gate A — the capacity was raised, as bootstrap work

Gate 1 ended with 56 bytes of text headroom, which is not enough for any of the
remaining gates. The decision for this phase was that **the ceiling goes up**,
and that it goes up in the bootstrap rather than as a local hack: the same
capacity has to hold in the shipped seed, the stage-1 and stage-2 compilers and
the legacy binutils floor, or the ladder stops being one program.

### 2.1 The new limits, and where each number comes from

| quantity | before | now | why this value |
|---|---|---|---|
| `MAXTEXT` | 20 480 (0x5000) | **32 768 (0x8000)** | 0x8000 is the largest text that keeps the PE32 layout safe: text starts at RVA 0x10000 and the ELF text page starts at 0x1000, and 0x8000 is a page multiple |
| `MAXDATA` | 32 768 (0x8000) | **49 152 (0xc000)** | PE32 `.data` sits at RVA 0x3000, so data must end below the text RVA: 0x3000 + 0xc000 = 0xf000 < 0x10000 |
| ELF32 `.data` RVA | 0x5000 | **0xa000** | data above text with a guard page between: text ends at 0x1000 + 0x8000 = 0x9000, the guard page is 0x9000..0xa000, data begins at 0xa000 |
| compiler stack | 302 336 B | **331 008 B** | source 131 072 + text 32 768 + data 49 152 + PE header 512 + labels 30 720 + fixups 86 016 + `.idata` 160 + 608 slack |
| labels / fixups | 1 536 / 3 072 | unchanged | `stage1/compiler.indus` still names 355 labels and 1 086 references, so seed2's 512 / 1 536 tables still hold it |

The compiler's whole workspace is therefore **331 KiB of stack** — under the
512 KiB cap `tests/phase1.sh` asserts for the target class, and trivial against
the 1 GB machine the project is aimed at. Nothing is allocated dynamically and
nothing moved to `.data`, so the budget is a compile-time fact rather than a
runtime hope.

### 2.2 The ladder was re-proved, not assumed

The change is six immediates per compiler plus the seed's own copy of the ELF
data RVA — but the seed is shipped as *bytes*, so it had to be regenerated and
every rung re-proved:

1. `compiler/indus.s` (the binutils floor) was rebuilt with `as`/`ld` and
   re-pinned in `tests/phase5.sh`; its `.space` buffers live in `.bss`, so the
   floor's file size did not move (21 896 B).
2. `bootstrap/seed2.indus` took the same ELF data-RVA constant, and seed2 was
   re-derived through the disclosed route (`compiler/indus < seed2.indus` for
   PE32, the `mk-elf-src.sh` variant for ELF32), then dumped to
   `bootstrap/seed2.hex` and disassembled again into `DISASSEMBLY-seed2.md` —
   in which exactly **one instruction row changed** (`mov $0x5000,%eax` →
   `mov $0xa000,%eax`) plus the four hash rows.
3. seed2 assembles `stage1/compiler.indus` to `bootstrap/indus.exe` (14 848 B)
   and to `bootstrap/indus` (24 576 B) byte for byte; stage1 rebuilds itself,
   rebuilds stage2 to the same bytes, and each container cross-builds the other.
4. The seed does **not** need wider tables: the source it assembles is
   unchanged in size and shape (1 981 instruction lines, 355 labels), so no
   mnemonic, directive or operand form was added anywhere — the phase-8 §4 pin
   still holds.

### 2.3 Headroom after the raise

| | used | capacity | free |
|---|---|---|---|
| `stage3/lang.indus` `.text` | 20 424 | 32 768 | **12 344** |
| `stage3/lang.indus` `.data` | 31 975 | 49 152 | **17 177** |

## 3. Gate 2 — top-level runtime arrays: attempted in phase 9, landed in phase 10

The capacity work in §2 made this gate *affordable* (12 344 bytes of text
headroom), so it was started rather than only designed. What that produced is a
precise map of the work, and one measured blocker; the changes were reverted
rather than shipped half-wired, because a dynamic global that aliases its own
length slot is worse than a refusal.

### 3.1 What was built, and what it proved

The prototype removed `E_DYNAMIC_GLOBAL`, restructured `ps_let_arr` so the local
and top-level paths share one body (`pla_dyn` → declares a hidden pointer slot,
declares the visible length slot, `genor` for the length, `mov [<visible>], eax`,
`imul eax, eax, 4`, `call p_alloc`, `mov [<hidden>], eax`), added an emitted
`p_zero` (byte-wise, `edi`/`ecx`) and a zeroing call after the pointer store, and
moved `ppoolx` into the always-emitted data block so a frame checkpoint could read
it in any program. Two things then worked end to end:

* top-level `let a[n];` compiled and ran, allocated from the 16 KiB pool with
  the exit-4 trap, and the block was zeroed;
* `len(a)` was extended to accept arrays at all — a constant for a static array,
  the visible slot for a dynamic one, the descriptor's second word for an
  `a[]` parameter (`arrlen` returns −1 / −2 / count for exactly those three
  cases).

### 3.2 The measured blocker

`arrlen` identifies a *local* dynamic array by the frame table's kind word
(`loctab+28 == 2`); a global has no such marker, so it falls through to
`varsz/4`, which for a dynamic global is **1** — the size of the slot, not the
element count. Two consequences, both observed in the prototype:

* `print len(a)` printed `1` instead of the runtime length;
* `a[0] = 7` wrote into the array's **own length slot**, because `abase`'s
  global path uses the visible slot as the base pointer, and for a dynamic array
  that slot is the length. `print a[0]` then printed the 7 back, which is how the
  alias was found: the read and the write agreed with each other and with
  nothing else.

Fixing it needs three coordinated changes, which is what a gate is:

1. a per-global dynamic marker (a `gdyn` flag table set at declaration) and an
   `arrlen` branch returning −2 for it, so `gl_dyn`/`bchr` bounds-check against
   the runtime length;
2. an `abase` branch for a dynamic global: the base is the *companion* slot the
   same way `comp_of` finds a string's length companion (one table entry below
   the visible slot), and `comp_of` already does exactly that walk;
3. the store path (`ab_glob_store`) must go through the base pointer rather than
   the visible slot, and the frame checkpoint (`ppoolx` saved in a hidden local
   at entry, restored before `mov esp, ebp`) has to be emitted only where the
   pool is emitted, or `ppoolx` has to stay unconditional as the prototype made
   it.

The escape rule is the easy half and already holds: `E_ARRAY_VALUE` refuses an
array named as a value, so `return a;` and `b = a;` cannot leak a local pool
block today. That check is why the gate is a *feature* gate rather than a safety
hole.

### 3.3 The gate as designed

* A top-level runtime array keeps the convention a local one uses: the visible
  slot holds the **length**, the hidden companion declared just before it holds
  the **pointer**, and the storage comes from the pool rather than `.data`.
* The allocation belongs in the startup block: evaluate the length, `p_alloc`
  (trap 4), zero the block, store both words. For the documented shape — the
  declaration first — emitting it at the declaration is equivalent, but the plan
  is a hoisted init (`call Ldyinit` after the prologue, the body emitted after
  the last statement where the symbol table is complete), because
  `print len(a)` must work as the *first* statement even if the declaration
  comes later.
* Locals: the pool cursor is saved in the frame at entry and restored in the
  shared epilogue, so a loop that allocates 100 000 times reuses one block and
  recursion costs pool proportional to depth.
* Tests this gate owes: global read/write/OOB, startup exhaustion, the 100 000
  allocation loop, recursion depth, both escape refusals, `print len(a)` first,
  identical on both containers.

Landed in phase 10 gate 1 (`docs/PHASE10.md`); `E_DYNAMIC_GLOBAL` is retired. Until then it stayed: a structured refusal is the honest
behaviour for a feature whose base pointer is not wired yet.

## 4. Gate 3, as designed (not implemented)

This gate was not started: gate 2 stopped first, and the three items below are
the plan of record rather than a partial state.

Three independent items, in the order `BENCHMARKS.md` ranks them:

* **Value numbering / coalescing.** Per basic block, remember which slot is in
  which register and which slot's value is already there; drop a load when it is
  known and a store when the same value is about to be reloaded. Invalidate at
  calls, labels, jumps, array stores and every runtime call — the Phase 8 clobber
  model table is exactly the input this needs. The fixture counts emitted loads,
  not milliseconds, so it cannot pass by accident.
* **Range analysis for bounds-check elision.** Narrow on purpose: constant-size
  arrays with index expressions the analyser can bound (`for i in 0 to n-1` over
  `let a[n]`), where the check is provably redundant. Everything unproven keeps
  the single unsigned `cmp`/`ja`, and the runtime trap stays for the unproven
  case. Assembly fixtures show an elided check next to a retained one.
* **`&&`/`||` in conditions.** In a condition, jump directly (`jz` to the false
  label / `jnz` to the true label) instead of materialising 0/1 and testing it;
  in a value context keep the 0/1. Short-circuit side effects get fixtures on
  both containers.

The fourth item in the plan — replacing the left-call `push`/`pop` with a
compiler temp slot — is explicitly conditional on measurement, and no measurement
was taken, so nothing was changed: the push/pop stays.

## 5. Gate 4A/4B, as designed (not implemented)

`byte(x)` / `word(x)` / `uint(x)` / `sint(x)` as the one conversion syntax, with
`byte` and `word` masked at run time (`and eax, 0xFF` / `0xFFFF` — both already in
the subset as `and`), an out-of-range *constant* refused at compile time as
`E_RANGE`, and the kinds promoted to int in arithmetic and comparisons. `uint`
wraps modulo 2^32 (free — the registers are 32 bits) but selects `div`, `ja`,
`jb` and friends instead of `idiv`, `jg`, `jl`; mixing a signed and an unsigned
kind without a conversion is `E_TYPE`.

The verifier side is the work: a kind lattice next to the existing scalar/array/
string kind, unsigned comparison and division selection in the emitter, and two
diagnostics. None of it needs a new mnemonic, which is why the plan expected it to
fit — it does not fit in 56 bytes.

## 6. Gate 4C — floats: the design note (nothing implemented, CORE not widened)

Floats are the one item scoped as a note, and this is the note.

**What the machine gives us.** The subset is integer x87-free: 29 mnemonics, no
floating point at all. x87 is available on every target that matters (i386 and
x86-64 in 32-bit mode, and the ELF/PE32 pair the compiler emits), so the cost is
not hardware support but *instruction encoding in seed2 and the verifier*:

| need | x87 instruction | operand form |
|---|---|---|
| load a constant | `fld dword [ebx+<label>]` | memory operand — **new form** |
| load a variable | `fld dword [ebx+v_x]` | memory operand |
| store | `fstp dword [ebx+v_x]` | memory operand |
| add/sub/mul/div | `faddp`/`fsubp`/`fmulp`/`fdivp` | stack form, no operand |
| compare | `fcomip st, st(1)` or `fcomip` + `fstp` cleanup | needs two x87 slots per compare |
| int ↔ float | `fild dword [mem]` / `fistp dword [mem]` | memory operand |
| printing | no x87 print exists: convert to fixed point and print digits | a runtime routine, ~120 B |

**What that costs.** Every memory-operand x87 instruction is a new *encoding* in
seed2's `do_bytes`/assembler table (`compiler/indus.s` and `bootstrap/seed2.indus`
both), because the frozen set has exactly one memory-operand form (`[ebx+disp]`
as the second operand of `mov`/`lea`, and `[esi+eax*4]`). Each new instruction
there is 30–60 bytes of assembler, and the assembler is itself built by the seed
chain — so **CORE grows**, which is precisely what Phase 5 froze. Estimate: 8
instructions × ~45 B ≈ 360 B in each of stage 2 and stage 3, plus the verifier's
float kind (~200 B), plus the print conversion (~120 B) — about **700 bytes** of
compiler that does not exist today, on top of the 56 bytes of headroom.

**What floats would mean for the language.** A `float` kind with C-like promotion
in mixed arithmetic, `float(x)`/`int(x)` conversions, ordered comparison with the
NaN question answered explicitly (the plan's choice: `==` and `<` are false for
NaN, no trap), and `print` of a float with `%f`-style formatting — which is the
print conversion above, and is where the byte budget really goes.

**What would have to be decided first.** Whether widening CORE is acceptable at
all. If it is not, floats cannot happen, because there is no float instruction in
the frozen set and no way to synthesise one from integer instructions (there are
no shifts wider than 32 bits and no `adc`). That decision belongs to the bootstrap,
not to this phase.

## 7. Gate 5 — XP bundle

`docs/XP-CHECKLIST.md` was expanded: it is now the complete package a person needs
to run the language on a Windows XP SP3 machine — the two bootstrap compilers and
`seed.exe`, the exact commands that build `lang.exe` from `stage3/lang.indus`, and
every `examples/lang` program with its expected stdout and exit code, including the
new string programs. `docs/XP-RESULTS.md` states the truth:

**No real Windows XP SP3 machine or VM was available in this session, so real-XP
confirmation is pending.** Nothing in this repository has run on Windows XP. The
`tests/pe_loader` harness is a loader model — it checks the image structure and
executes the same instructions, but it is not Windows XP, and the phase-7
documentation's claim "runs on XP" rests on the ABI rules that harness checks,
not on a run.

## 8. Status

| | |
|---|---|
| suites | `phase0` 115, `phase1` 289, `phase2` 179, `phase3` 173, `phase4` 67, `phase5` 61, `phase6` 322, `phase7` 60, `phase8` 222, `phase9` 44, `elf_rules` 84 — **1 616 checks, 0 failed** |
| compiler | `lang.exe` 53 760 B (`.text` 20 424 / 32 768, `.data` 31 975 / 49 152 — free 12 344 / 17 177) |
| bootstrap | unchanged: `bootstrap/indus` 24 576, `bootstrap/indus.exe` 14 848, `compiler/indus` 21 896 |
| benchmarks | no codegen change in gate 1 that could move them: the string runtime is not on any benchmark's path. Gate 0's interleaved session (`/tmp/p9/bench0.md`, quoted in `BENCHMARKS.md`) stands as the baseline |
