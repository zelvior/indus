<img src="../assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

# Indus 1.0.0-rc1

**This is a release candidate, not 1.0.0.** The definition of done for 1.0.0
included four things this candidate does not have — integer kinds, floats,
string parameters and returns, a real Windows XP run — and shipping a 1.0.0 tag
over them would make every later claim about the tag a claim about a program
that was never run. `VERSION` says `1.0.0-rc1` and this file says why.

Everything below was measured in this tree; nothing is projected.

## What is here, and proven

| | |
|---|---|
| source → native | `.lang` → `.indus` (assembly) → PE32 or ELF32, entirely by the Indus toolchain |
| containers | byte-identical stdout and exit status on every program in `examples/`, both targets (`tests/phase7.sh`) |
| the compiler | 55 808 B PE32, `.text` 21 238 / 32 768, `.data` 33 407 / 49 152, 4 316 emitted instructions |
| bootstrap | seed2 (2 KiB, hand-written) → stage1 → stage2 → bootstrap, each rung rebuilding the next byte-identically and re-proven after every assembler-affecting gate (`tests/phase8.sh`) |
| suites | twelve, 1 642 checks, 0 failed (`tests/phase0.sh` … `tests/phase10.sh`, `tests/elf_rules.sh`) |
| hashes | 77 shipped files pinned in `SHA256SUMS`; the release bundle pins itself |
| benchmarks | `fib` 71.8 ms, `loop` 21.3, `array` 17.9, `callloop` 8.5 against `gcc -O2`'s 20.2 / 21.6 / 15.4 / 2.2 on the machine `BENCHMARKS.md` names |
| language | `docs/LANGUAGE.md`: integers, strings with their length, static and runtime arrays, functions, `if`/`else if`, `while`, `for … in … to`, blocks, `break`/`continue`, structured JSON diagnostics |

Phase 10's own gates 0, 1, 2 and 6 are complete and are recorded with their
measurements in `docs/PHASE10.md`.

## What is not here — the blockers, each with its reason

1. **Floats (phase 10 gate 5).** Not implemented. The design and its cost are in
   `docs/PHASE9.md` §6: x87 needs eight new instruction encodings in seed2 and
   the assembler, a new kind in the verifier, and a print routine that converts
   to fixed point — about 700 bytes of compiler that does not exist, plus a
   re-derivation of the seed chain that phase 5 froze. Gate A of phase 9 raised
   the text ceiling to 32 768 bytes and the compiler now uses 21 238, so the
   *space* exists; the work does not.
2. **Integer kinds (gate 3).** `byte`/`word`/`uint`/`sint`, the kind lattice,
   unsigned division and comparisons, and `E_TYPE` on mixed signedness are not
   implemented. `E_RANGE` arrived early, in gate 6, because the hardening corpus
   needed it.
3. **Strings as parameters and returns (gate 4).** A string is a local
   descriptor; passing one or returning one is refused (today with
   `E_EXPRESSION`, which is a poor diagnostic rather than a wrong program).
   `s + t` between two variables is refused; only a literal concatenates.
4. **A real Windows XP SP3 run (gate 7).** No claim is made that any image here
   runs on XP. `docs/XP-RESULTS.md` records the state as *pending*, Wine is not
   evidence, and the PE32 side of every comparison in the suites is
   `tests/pe_loader`, this project's own loader — not Windows.
5. **Code generation (gate 2).** Value numbering, bounds-check elision and direct
   `&&`/`||` jumps were each measured and declined on the measurement, not on a
   hunch; the temp-slot alternative to `push`/`pop` was built and is *wrong*
   (it printed 18 for 9227465). All four results are in `docs/PHASE10.md` §2.

## Smaller gaps, named so they can be found

* `let fn = 1;` — a keyword is accepted as a variable name (`readname` does not
  know the keyword list). Pinned as accepted in `tests/phase10.sh` §3 so it
  cannot be forgotten.
* passing an array to a function when the array is declared *above* that
  function is refused with `E_SYNTAX` (a parser gap that predates phase 9, found
  while measuring gate 2 there).
* a `let` inside a top-level block is a global, not a block local: top-level
  `{ … }` scopes exist for the pool checkpoint, not for names.
* **the array pool and the string pool cannot both be in one program.** Each is
  16 KiB and the shipped assembler refuses a written word past 32 768 bytes of
  data (measured boundary: 32 760 assembles, 33 000 is `E_DATA_FULL`), so a
  program that allocates a runtime array *and* uses a string is refused at
  assembly time. Pinned in `tests/phase10.sh` §5. Fixing it means either raising
  the assembler's data ceiling — the sources say 49 152, the shipped image
  enforces 32 768, which is worth its own investigation — or making the pools
  share one arena, and neither belongs in a release candidate with this much
  else behind it.
* `docs/PHASE5.md` §6 carries a census line (`9 923 / 2 966 B`) that was written
  without a measurement; it is marked unverified rather than repeated here.

## How to check this release

```sh
sh tools/make-release.sh         # build dist/indus-1.0.0-rc1
sh dist/indus-1.0.0-rc1/verify.sh   # prove it with PATH set to the bundle only
sh tests/phase0.sh && … && sh tests/phase10.sh && sh tests/elf_rules.sh
sha256sum -c SHA256SUMS
```

## What 1.0.0 needs

Exactly the four blockers above, in this order: kinds (gate 3), strings as
parameters and returns (gate 4), floats under the CORE-v2 procedure (gate 5),
and an XP SP3 run on real hardware or in a real VM (gate 7). Nothing in this
candidate is expected to be thrown away to get them; each is an addition to a
compiler with 11 530 bytes of text headroom and 15 745 bytes of data headroom
left.
