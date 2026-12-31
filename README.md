<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/indus-logo-white.svg">
    <img src="assets/indus-logo-black.svg" alt="Indus" width="180">
  </picture>
</p>

# Indus

A general-purpose programming language for AI agents, built to compile straight to
native Windows executables — and to give i386 machines from the Windows XP era a
reason to keep running.

**Status: 1.0.0-rc1 — a release candidate, not 1.0.0.** `VERSION` says so and
`docs/RELEASE-1.0.md` says why: integer kinds, floats, strings as parameters and
returns, and a real Windows XP SP3 run are still missing, so nothing here claims
to be 1.0.0. What *is* here: the language and its compiler, twelve test suites
(1 645 checks), a bundle that builds and verifies itself with no host toolchain
(`sh tools/make-release.sh`, then `sh dist/indus-1.0.0-rc1/verify.sh`), and a
canonical language reference in `docs/LANGUAGE.md`.

Phases 0–9 are complete: the compiler is written in Indus, the fixpoint holds,
there is a language on top of it, and that language compiles to a measurably
faster binary on both containers. Indus
source compiles to a working i386 PE32 executable, the executable runs, and the
compiler that does the compiling is itself Indus source (`stage2/compiler.indus`,
2 743 lines) that reproduces stage 1's output — and its diagnostics — byte for
byte. Compiling that source with itself yields the *same 14 848-byte image*, so
stage 3, stage 4 and every later stage are the same binary. Above it sits **Indus-0**
(`stage3/lang.indus`), a compiler for a small but real language — integers,
variables, arrays, string literals, expressions with precedence, `&&`/`||`/`!`,
`if`/`else`/`else if`, `while` with `break`/`continue`, `for`, block scope,
signed division, **functions with parameters, locals, `return` and
recursion**, bounds-checked arrays (fixed and runtime-sized), string
variables and `print` — written in the
same subset and built by the same binary, so
`examples/lang/primes.lang` is source code in a programming language, compiled by
self-hosted Indus, running natively (`docs/PHASE6.md`).
What does *not* exist yet: types. The bottom rung of the build is no longer
binutils: phase 5 retired it — the ladder starts at shipped bytes
(`bootstrap/seed2.hex`) and needs no host assembler, linker or language
(`docs/PHASE5.md`). The language is now **level with
`gcc -O2` on `loop` and on `array`** (0.98× and 1.05×) and 3.5× slower on `fib`,
where the gap is the shape of a recursive call rather than the shape of a loop;
it is 2–3.5× faster than `gcc -O0` on all three — measured on one machine,
before and after each backend change, in `BENCHMARKS.md` rather than asserted
here.

Since Phase 4 the subset itself has grown where it was thinnest: **38 mnemonics now**, up from 25 — signed branches
(`jl`/`jge`/`jle`/`jg`), bitwise `and`/`or`/`not`/`neg`, immediate shifts, an
immediate form for `xor`, `int <imm>`, two-operand `imul` and a `target`
directive. Both stages and the verifier encode all of it, the fixpoint still
holds, and `examples/bits.indus` exercises every addition. Memory operands are
general — `[<reg>]`, `[<reg>+<imm>]`, `[<reg>+<reg>*1|2|4|8]` and
`[ebx+<label>+<reg>*1|2|4|8]` — and the six ALU mnemonics take a memory source,
so an array can be stored, indexed and summed without a detour through a
register; `examples/array.indus` does exactly that, and Indus-0 now emits one
`mov` per element access through the label-plus-index form.
`movsx`, `idiv`, `shl`/`shr` by `cl`, immediate stores and a `zero <n>` data
directive close the rest of the gaps a code generator trips over, and a statement
now has to end at the newline instead of trailing text being quietly ignored
(`docs/ISA.md` §3.3). Every claim below is scoped to what has
actually been run; `docs/SEED.md` §5 and `docs/XP-CHECKLIST.md` state exactly which
environment was used.

```
$ ./compiler/indus < examples/hello.indus > hello.exe
$ tests/pe_loader hello.exe
hello from indus on pe32
$ echo $?
0

$ ./compiler/indus < stage2/compiler.indus > cc1.exe        # stage 1 builds stage 2
$ tests/pe_loader cc1.exe < stage2/compiler.indus > cc2.exe # stage 2 builds stage 3
$ cmp cc1.exe cc2.exe && echo fixpoint
fixpoint

$ tests/pe_loader bootstrap/indus.exe < stage3/lang.indus > lang.exe   # build the language
$ tests/pe_loader lang.exe < examples/lang/sum.lang > sum.indus        # Indus-0 -> assembly
$ tests/pe_loader bootstrap/indus.exe < sum.indus > sum.exe            # assembly -> PE32
$ tests/pe_loader sum.exe
5050
338350
50
50

$ tests/pe_loader lang.exe < examples/lang/fibrec.lang > fibrec.indus
$ tests/pe_loader bootstrap/indus.exe < fibrec.indus > fibrec.exe
$ tests/pe_loader fibrec.exe        # fib(0..14) recursively, then iteratively
0 1 1 2 3 5 8 13 21 34 55 89 144 233 377
0 1 1 2 3 5 8 13 21 34 55 89 144 233 377

$ tests/pe_loader bootstrap/indus.exe < stage2/compiler.indus | cmp - bootstrap/indus.exe
$ echo $?
0
```
---

## Why

Existing toolchains ask an old machine to pay for modern abstractions: a runtime, a
package manager, a 300 MB download, a CPU with SSE2. Indus asks the opposite: one
canonical grammar, compile-time-only verification, zero runtime cost, and output
that is a plain PE32 `.exe` using only Win32 calls that existed before 2003.

* **Primary target** — i386, 1 GB RAM, Windows XP SP3 class: PE32 executables,
  `kernel32`/`user32` surface from the XP era, i686 baseline, **no SSE2-only code**.
* **Toolchain shape** — a single small folder on a USB stick, no installer, no
  internet, no compiler to bootstrap from a download.
* **Language** — English keywords, `.indus` files, line-oriented statements closed
  with `end`, indentation is formatting only. Strict types at function boundaries.
  Every line and function verified incrementally at compile time; any failure is a
  structured JSON error carrying `line`, `code`, `expected`, `actual`, `fix`.
* **No host language** — no Python, Rust, C, Go or JavaScript anywhere in the final
  toolchain, no transpilation, no runtime dependency. `.indus` → native binary.

x86-64 and Linux targets are planned later and are explicitly *not* allowed to
block the i386/XP goal.

## Phase 0 deliverable — the seed

| Item | Value |
|---|---|
| `compiler/indus` | 21 896-byte stage-1 compiler — ELF32 i386, static, **no libc** |
| source | `compiler/indus.s`, 43 721 bytes of i386 assembly (1887 lines) |
| input | Indus assembly subset on stdin (labels, 31 instruction forms, `bytes`/`dword`) |
| output | i386 PE32 executable on stdout (1 536 B small, 2 048 B with data, more pages as code grows), byte-reproducible |
| sections | `.text` RX at `0x10000`, `.idata` RW at `0x2000`, `.data` RW at `0x3000` (only when the program has data) |
| container | `seed.exe`'s validated header + a 4-import `.idata`; entry point, section sizes and raw pointers computed per program |
| imports | `GetStdHandle`, `WriteFile`, `ExitProcess`, `ReadFile` — the four a compiler needs |
| limits | 16 KiB of code, 32 KiB of data, 1 536 labels, 3 072 fixups, 131 064 B of source |
| errors | 12 codes, single-line JSON on stderr, exit 2, no partial output |
| tests | `sh tests/phase1.sh` → **154 passed, 0 failed** |
| memory | compiler completes with address space capped at **512 KiB**, asserted by the suite |
Every executable stage 1 emits is put through the *same* 15 loader-conformance
rules Phase 0 applies to `seed.exe` (`tests/pe_rules.sh`), so a container defect
cannot hide in compiler output. Language reference, encoding table, limits and the
list of things this rung cannot do: `docs/PHASE1.md`.


## Test environment — stated exactly

The host is a **Linux x86-64** machine that runs 32-bit x86 code natively. There is
**no Wine, no QEMU, no PC emulator and no Windows XP machine** available here, so
`seed.exe` was **not** run on Windows in this phase.

Instead, `tests/pe_loader` — a 10 064-byte **ELF32 i386** program written in i386
assembly (binutils `as`/`ld`, no libc, raw syscalls) — performs the Windows loader's
work: it validates `seed.exe`'s headers, maps `SizeOfImage` at `ImageBase`, copies
sections to their RVAs, resolves the `kernel32` imports through stdcall thunks
and jumps to `AddressOfEntryPoint`. Its `GetStdHandle` maps the three Win32
standard handles onto descriptors 0/1/2 and `WriteFile`/`ReadFile` use the handle
they are given, so a compiler's image on stdout and its JSON diagnostics on stderr
stay separable. The seed's own machine code then executes on the host CPU, byte for
byte as shipped.

That is **native execution of the real PE32 image**, not real Windows. It does not
prove Windows-specific loader behaviour. To confirm on the real target, run
`seed.exe` on XP SP3; `docs/SEED.md` §5 lists exactly what each environment does and
does not establish, and what the residual risk is. `docs/XP-CHECKLIST.md` gives the
exact XP SP3 procedure (including a negative control using the `debug.exe` that ships
with XP) and the table of what each outcome would mean.

The compiler's own outputs are executed the same way: every `.exe` stage 1 emits is
mapped and run by the same harness, and must pass the same container rules.

## Layout

```
seed.hex                 authoritative byte listing of the seed (96 rows × 16 bytes)
seed.exe                 the PE32 seed, produced from seed.hex
SHA256SUMS               checksums for the seed, the sources, the tests and the shipped compiler
DISASSEMBLY.md           seed file map + annotated disassembly + ABI notes
compiler/indus.s         stage-1 assembler (i386 assembly, no libc)
compiler/indus           stage-1 binary, ELF32 i386 static
compiler/pe_template.inc generated PE header + .idata blob taken from seed.exe
bootstrap/indus.exe      the compiler as one 14 848-byte i386 PE32 binary (the toolchain you deploy on Windows)
bootstrap/indus          the same compiler as a 24 576-byte static i386 ELF32 binary (the same toolchain on Linux)
stage2/compiler.indus   the whole compiler, written in Indus (Phase 3)
stage2/frontend.indus   the Phase 2 front end, written in Indus
stage3/lang.indus       the Indus-0 compiler, written in Indus (Phase 6)
examples/lang/*.lang    Indus-0 programs: hello, sum, fib, primes, collatz, squares,
                        strings (phase 9),
                        fibrec (recursion), sort (bubble sort through functions)
assets/indus-logo*.svg  the logo: transparent, one path, light and dark variants
assets/*.png            the same mark rasterised: 512, 128 and 64 px
BENCHMARKS.md           Indus-0 against C, Python and Node, and why the gap is 3-4x
bench/                  the benchmark programs (indus/, c/, python/, js/) and run.sh
examples/hello.indus     prints a line, exits 0
examples/sum.indus       loops 1..10, exits 55
examples/upper.indus     uppercases stdin through ReadFile
examples/decimal.indus   formats 1234 with div and byte stores
examples/bits.indus      builds 144 with shl/shr/not/neg/and/or and signed branches
examples/array.indus     fills and sums a dword array through [eax+ecx], prints 212
tools/gen-pe-template.sh regenerates pe_template.inc from seed.exe (od + awk)
docs/SEED.md             what the seed proves, what it cannot do, exact environment
docs/PHASE1.md           stage-1 language reference, encoding table, error codes
docs/ISA.md              the instruction set: 38 mnemonics, the encoder contract, how to add one
docs/PHASE3.md          the Indus compiler, the fixpoint, and what it exposed
docs/PHASE4.md          the deployed toolchain: one binary, self-regenerating, and its floor
docs/PHASE6.md          Indus-0: the language, how it compiles, and what is missing
docs/BRAND.md           the logo: files, usage rules, and how the SVG was traced
docs/BOOTSTRAP.md        Phase 0 → 1 → 2 → 3 self-hosting plan
docs/XP-CHECKLIST.md     how to confirm on a real XP SP3 machine
tests/phase0.sh          110-check seed/container suite
tests/phase1.sh          225-check compiler suite
tests/phase3.sh          163-check self-hosting suite (byte identity + fixpoint)
tests/phase4.sh          66-check deployment suite (shipped binary, no-binutils path)
tests/phase6.sh          216-check language suite (Indus-0 programs, run end to end)
tests/pe_rules.sh        shared Windows-loader conformance predicates
tests/pe_loader.s        PE loader harness source (i386 asm, test bench only)
tests/pe_loader          harness binary (ELF32 i386, static, no libc)
```
## Reproduce

```sh
./compiler/indus < examples/hello.indus > hello.exe     # compile Indus -> PE32
tests/pe_loader hello.exe                               # run it
./compiler/indus < stage2/compiler.indus > cc1.exe       # stage 2 (the compiler in Indus)
tests/pe_loader cc1.exe < stage2/compiler.indus > cc2.exe && cmp cc1.exe cc2.exe   # fixpoint
as --32 -o /tmp/indus.o compiler/indus.s && \
  ld -m elf_i386 -static -nostdlib -o compiler/indus /tmp/indus.o   # rebuild stage 1

sh tests/phase0.sh        # 110 checks: seed, container gate, mutation harness
sh tests/phase1.sh        # 225 checks: compiler, emitted binaries, error reports
sh tests/phase2.sh        # 103 checks: the Phase 2 front end, written in Indus
sh tests/phase3.sh        # 163 checks: the compiler in Indus, byte identity, fixpoint
sh tests/phase4.sh        # 66 checks: the shipped PE32 compiler, self-regeneration
sh tests/phase6.sh        # 216 checks: Indus-0, compiled and run end to end
sh bench/run.sh           # the benchmarks in BENCHMARKS.md, from scratch
sha256sum -c SHA256SUMS
```

Requires only `sh`, coreutils and binutils. Nothing is downloaded, no host-language
compiler is involved, `seed.exe` is derived from `seed.hex` on every test run, and
the compiler is assembled from `compiler/indus.s` by `as`/`ld`.

## Roadmap

* **Phase 0 (done)** — i386 PE32 seed, proven to execute.
* **Phase 1 (done)** — stage-1 assembler: Indus source → PE32 executable, with
  two-pass label resolution, structured errors, and every emitted binary gated by
  the same loader rules as the seed. Written in i386 assembly (no host language),
  built with binutils; `docs/PHASE1.md`.
* **Phase 2 (done)** — the Indus front end written **in Indus** and assembled by
  stage 1. `stage2/frontend.indus` (~900 lines) walks the grammar, keeps the label
  table, checks instruction arity and data statements, and answers with one line of
  JSON (`{"status":"ok","lines":N,"statements":M,"labels":K}` or a structured error
  object at the failing line); it verifies its own source and every example;
  `docs/PHASE2.md`.
* **Phase 3 (done)** — self-hosting fixpoint. `stage2/compiler.indus` is the whole
  toolchain in Indus, compiled by stage 1 into a 14 848-byte PE32 image that runs
  under the Phase 0 loader, reproduces stage 1 byte for byte (stdout *and* stderr),
  and rebuilds its own source into the identical image:
  `sha256(stage1) == sha256(stage2) == sha256(stage3)`. No host language is
  involved and no emulator is needed; `docs/PHASE3.md`.
* **Phase 4 (done)** — the deployed toolchain: `bootstrap/indus.exe`, 14 848 bytes
  of i386 PE32, the exact image the ladder produces, which rebuilds itself from
  `stage2/compiler.indus` and needs no assembler or linker (the suite proves that
  with `as`/`ld` stripped off `PATH`). `docs/PHASE4.md` also states, rather than
  glosses, the one step that still needs binutils in a from-scratch rebuild.
* **Phase 5 (done)** — the last rung removed. The bottom of the ladder is now
  shipped bytes: `bootstrap/seed2.hex` (14 336 bytes of PE32, 24 576 of ELF32),
  with `bootstrap/seed2.indus` as the source it reproduces and
  `DISASSEMBLY-seed2.md` as the exact bytes disassembled. seed2 is a **CORE-only**
  assembler — the 29 mnemonics, four memory operand kinds, five directives, two
  containers, 18 diagnostics, 512 labels and 1 536 fixups, which is what
  `stage1/compiler.indus` calls for and nothing more — and it assembles that
  program byte for byte, and itself. Above it, `stage1/compiler.indus` is the full
  assembler in the subset: it assembles `stage2/compiler.indus` into the shipped
  `bootstrap/indus.exe`/`indus`, and it answers the whole phase-1 corpus exactly
  as `compiler/indus` does. `tests/phase5.sh` (59 checks) walks that ladder in a
  copy of the tree with `PATH=/nonexistent` and no `compiler/` directory at all.
  The GAS floor `compiler/indus.s` stays, frozen and pinned, as **LEGACY** — it is
  what defines the phase-1 corpus, not what builds the toolchain. `docs/PHASE5.md`.
* **Phase 8 (started)** — the code generator again, with the assembler frozen:
  no new mnemonics, directives or operand forms, because seed2's CORE is fixed
  by what `stage1` calls for. Gate 8.1 is done and it is a measurement, not a
  plan: `tests/phase8.sh` puts sentinels in `eax ecx edx esi edi` and records
  what survives every call a generated program can make — both imports, both
  containers, and the four runtime routines read out of their own emitted
  source. Only `ebx`, `ebp` and `esp` survive all of them, which is why a
  register cache that outlives a call is a calling-convention decision
  (`docs/PHASE8.md` §1). All five gates are done: the cache across a call,
  array parameters, block scope with `break`/`continue` and `else if`, and
  `for` with runtime-sized arrays from a 16 KiB pool and string variables.
  Type annotations were dropped rather than deferred, and the reasoning is
  written down in `docs/PHASE8.md` §5 rather than implied. What strings could
  not do in phase 8.5 — concatenation, comparison, `len`, indexing — needs a
  length rather than a NUL scan, and that is phase 9 gate 1.
* **Phase 10 (current)** — the release phase. Gate 0 locked the baseline
  (77/77 hashes, 1 616 checks). Gate 1 closed what phase 9 gate 2 had measured
  and left open: a top-level `let a[n];` now takes its block from the pool with
  the length in the visible slot and the base in the hidden one, every block is
  zeroed, `len(a)` answers the element count for static and runtime arrays
  alike, the pool cursor is saved at each block entry and put back at its end —
  so a loop can allocate a runtime array per iteration, 100 000 times — and
  `E_DYNAMIC_GLOBAL` is retired (`docs/PHASE10.md` §1).
* **Phase 9** — the language and the backend again, one gate at a
  time. Gate 0 re-ran every suite and the benchmark set before a byte changed
  and made the low-level rebuild checks compare code bytes instead of whole
  object files, since binutils stamps an object name and a symbol table into
  everything it links (`docs/PHASE5.md` §6). Gate 1 turned a string into a
  **pointer and a length**: the lexer counts each literal's decoded bytes, a
  string variable keeps its length in a hidden companion slot, `print` writes
  that many bytes and never scans for a NUL, and `s + t`, `==`/`!=`/`<`/`<=`/
  `>`/`>=` (lexicographic over unsigned bytes), `len(s)` and `s[i]` (bounds
  checked, exit 3) exist. Strings are immutable and never convert implicitly;
  concatenation allocates from a 16 KiB string pool and an exhausted pool is
  exit 4. `tests/phase9.sh` pins all of it, byte-identically on both
  containers. Gates 2–5 — runtime-sized globals with pool discipline, value
  numbering and range analysis, integer kinds, and the XP run — are **not
  implemented**, and `docs/PHASE9.md` §2 says why with the measurement: the
  compiler is an Indus program inside the assembler it is built by, and after
  gate 1 it had 56 bytes of text left of its 20 480-byte ceiling, so gate A
  raised the ceiling the honest way — 32 768 text / 49 152 data in the seed,
  both stage compilers and the binutils floor, the ELF data page moved to
  0xa000, the whole ladder regenerated and re-proved byte for byte
  (`docs/PHASE9.md` §2), which leaves 12 344 bytes of text headroom. Top-level
  runtime arrays were then attempted against that headroom and stopped at a
  measured blocker — `arrlen`/`abase`/the store path would each have had to learn
  a dynamic-*global* case, and a half-wired one aliases its own length slot — so
  `E_DYNAMIC_GLOBAL` stays a refusal and `docs/PHASE9.md` §3 records the three
  changes and the observations that found them. Value numbering, range analysis,
  integer kinds and the floats note are designed in §4–§6.
  Suites: 1 616 checks across eleven files, 0 failed.
* **Phase 6 (started)** — the Indus language on the backend Phases 1–3 proved.
  **Indus-0 is done**: a compiler for integers, variables, expressions with
  precedence, comparisons as values, `&&`/`||`/`!`, `if`/`else`, `while`, signed
  `/` and `%`, bounds-checked arrays, string literals, **functions with
  parameters, locals, `return` and recursion**, `print` and `exit`, written in the subset
  (`stage3/lang.indus`) and verified by running nine example programs end to end
  (`docs/PHASE6.md`). Next in the language: string variables and dynamic arrays
  (`docs/PHASE6.md` §6 lists each gap and what it needs) — both landed in phase
  8 gate 8.5, and strings grew a length, concatenation, comparison, `len` and
  indexing in phase 9 gate 1. The backend work
  `BENCHMARKS.md` priced — a two-operand `imul` and a peephole — landed in
  phase 7 gate 4, along with exact frames, direct conditional jumps with
  short-circuit `&&`/`||` and one-instruction array access, then took the
  machine stack out of leaf operands, and then kept a loop's variables in
  registers for the length of the loop. Each was measured in its own session
  rather than added up across sessions: the leaf change was worth −22 % on
  `fib`, −51 % on `loop` and −43 % on `array`, the register loop −36 % on
  `loop` and −21 % on `array` and nothing on `fib`; then one unsigned bounds
  check and a comparison whose right side is a leaf and a literal cut `array` by
  a further 35 % on unchanged output. Indus-0 is 2–3.5× faster than `gcc -O0` on
  all three benchmarks and level with `gcc -O2` on two of them.
* **Phase 7 (started)** — the second container and everything that follows from
  it, in gates. Gate 1 added `int <imm>` and two-operand `imul` to all three
  implementations; gate 2 gave the assembler `target elf32` and a matching
  ELF32 backend, so `bootstrap/indus` (24 576 B) and `bootstrap/indus.exe`
  (14 848 B) are one source and each cross-builds the other; gate 3 gave
  **Indus-0** the same directive — `target linux;` as an optional first
  statement — and a verifier that settles names, kinds, arities and frames
  **before** a byte is emitted, answering in the same one-line JSON envelope as
  the assembler (`docs/PHASE6.md#error-codes`). All nine examples now compile
  for both containers and agree byte for byte when run
  (`docs/PHASE7.md` §3). Gates 4 and 5 then measured the backend — imul, exact
  frames, short-circuiting conditions, a peephole and the
  `[ebx+label+reg*scale]` operand that makes an array access one instruction
  (`docs/PHASE7.md` §4) and the leaf-operand change that removed the machine
  stack from `x + 1` and `x + y` (§4.2). Gate 5 stopped at the bootstrap floor
  (`docs/PHASE7.md` §5); phase 5 then finished it, and the floor is retired
  from the build path (`docs/PHASE5.md`).
  Suites: see the phase-9 bullet for the current count.

`BENCHMARKS.md` compares Indus-0 against C (`-O0` and `-O2`), Python and Node on
three integer programs, on the machine described there, with the method and the
caveats stated in the same place. It is the only performance claim in this
repository, and it is a measurement, not an estimate.
