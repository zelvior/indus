<img src="../assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

# Phase 3 — the compiler, written in Indus

**Status: done. The fixpoint holds.** `stage2/compiler.indus` — the whole toolchain
(reader, statement parser, encoder, fixup pass, PE32 emitter) written in Indus and
assembled by stage 1 — compiles Indus source into the *same bytes* stage 1 does, and
compiling its own source with itself reproduces its own image exactly:

```
$ ./compiler/indus < stage2/compiler.indus > cc1.exe          # stage 1 builds stage 2
$ tests/pe_loader cc1.exe < stage2/compiler.indus > cc2.exe   # stage 2 builds stage 3
$ cmp cc1.exe cc2.exe && echo fixpoint                        # 12 800 bytes, identical
fixpoint
$ sha256sum cc1.exe cc2.exe
d7087d98d4e3a3af71d0f6f58117ea4550b07abfe6bdb53ae8cedc76bf623fea  cc1.exe
d7087d98d4e3a3af71d0f6f58117ea4550b07abfe6bdb53ae8cedc76bf623fea  cc2.exe
```

| Item | Value |
|---|---|
| source | `stage2/compiler.indus` — 2230 lines, 39 411 B of Indus |
| built by | `compiler/indus` (stage 1) → 12 800-byte PE32 image |
| runs on | `tests/pe_loader` (the Phase 0 harness) — no Windows, no emulator |
| sections | `.text` RX at `0x10000` (0x1D2B), `.idata` RW at `0x2000` (0xA0), `.data` RW at `0x3000` (0x8D5) |
| entry | `0x10000` — the 12-byte prologue; user code follows at `0x1000C` |
| SizeOfImage | `0x13000` |
| memory | one 244 992-byte stack frame, no allocation, no libc, no CRT |
| suite | `sh tests/phase3.sh` → **163 passed, 0 failed** |

---

## 1. What it is

Stage 2 is the same compiler as stage 1, expressed in the language it compiles. It
is one Indus unit with no host-language component and no external dependency: the
only things it uses from the outside world are the four `KERNEL32` imports in the
Phase 0 `.idata` (`GetStdHandle`, `WriteFile`, `ExitProcess`, `ReadFile`).

A single `sub esp, 244992` at entry lays out the entire working set; every buffer is
a fixed offset from `ebp`, so there is no allocator and no failure path for memory:

| Region | Size | Purpose |
|---|---|---|
| source | 131 072 B | stdin slurped with `ReadFile`, NUL-terminated |
| code image | 16 384 B | `.text` under construction (`MAXTEXT`) |
| data image | 32 768 B | `.data` under construction (`MAXDATA`) |
| header | 512 B | the decoded `pe_template.inc` header |
| labels | 1 024 × 20 B | name (16 B) + final RVA |
| fixups | 2 048 × 28 B | field offset, kind, name (16 B), source line |
| idata | 160 B | the decoded import section |
| zero page | 512 B | a static block of zeros to pad with |

The passes mirror stage 1 exactly, which is what makes byte-identity achievable:

1. **Read** — one `ReadFile` loop into the source buffer, `lineno` starts at 1.
2. **Statements** — line-oriented: `unit`/`entry`/`text`/`data`/`end`, labels, then
   either a data directive (`bytes`, `byte`, `dword`) or an instruction. Every
   keyword is matched by comparing `namebuf` against a string in `.data`, then
   dispatched through a 15-way `je` chain to a handler for the instruction family.
3. **Fixups** — forward references are recorded with their line; after the last
   statement each is resolved (`rel32` for calls/jumps, absolute RVA for `lea`) and
   patched into the image. A `rel32` aimed at a `.data` label is
   `E_LABEL_SECTION`; an `entry` naming a `.data` label is `E_ENTRY_DATA`.
4. **Emit** — patch the header (sizes, RVAs, entry, `SizeOfImage`), then write
   header + `.text` + padding + `.idata` + `.data` with `WriteFile`.

## 2. What it proves

| Claim | Evidence |
|---|---|
| the toolchain exists in its own language | 2230 lines of Indus assemble and run as a compiler under the Phase 0 loader |
| stage 2 == stage 1, byte for byte | every example, every instruction form, and the compiler's own source: identical stdout |
| diagnostics are identical too | same exit code, same one-line JSON on stderr, same `code`/`line`/`expected`/`actual`/`fix` — `tests/phase3.sh` §3 diffs stderr, it does not pattern-match it |
| the bootstrap has converged | `stage1(src) == stage2(src)`, and `stage2(stage2(src)) == stage2(src)`, so every later stage is the same binary |
| the emitted programs are real | stage 3's `hello.exe` is bit-identical to stage 1's and prints `hello from indus on pe32` when run |
| the container is unchanged | every image either stage emits passes the same 15 loader rules Phase 0 applies to `seed.exe` |
| no host language, no emulator | tree scan for `.py/.rs/.c/.cpp/.go/.js` (outside `bench/`, the benchmark comparison set); no `wine`, no `qemu`; `as`/`ld` appear only in stage 1's own build |

`sh tests/phase3.sh` runs all of it: 163 checks over 6 examples, 80 instruction
forms, 14 diagnostic classes, the fixpoint, and an end-to-end self-hosted build.

## 3. The ladder, after this phase

```
seed.exe        1 536 B   hand-authored bytes (Phase 0)
   │  (docs/SEED.md)
   ▼
stage 1         21 896 B  compiler/indus — i386 ELF, assembled by binutils as/ld
   │  ./compiler/indus
   ▼
stage 2         12 800 B  PE32, compiled from stage2/compiler.indus by stage 1
   │  tests/pe_loader cc1.exe
   ▼
stage 3         12 800 B  PE32, compiled from stage2/compiler.indus by stage 2
   │                     — identical to stage 2, so the ladder stops here
   ▼
hello.exe        2 048 B  PE32, compiled by any of the three, all identical
```

What remains to be *fully* self-hosted is stage 1's own container: `compiler/indus`
is still an i386 ELF assembled by binutils, because something has to assemble the
first `.indus` source file. Phase 4's job is to make that bottom rung disappear —
either by hand-authoring a PE32-stage-1 bootstrap image (the way `seed.exe` was
hand-authored) or by making the seed itself an Indus assembler.

## 4. What reaching the fixpoint exposed

Byte-identity is a hard oracle: it does not care how a difference got there, only
that one exists. Everything below was found *because* two compilers had to produce
the same output, and several are bugs that would have shipped in stage 1 alone.

1. **The `.text`/`.idata` RVA collision.** Phase 1 put `.text` at RVA `0x1000` and
   `.idata` at `0x2000`, which is safe only while a program's code stays under
   4 KiB. Stage 2's code is 7 KiB, so the loader's `.idata` copy overwrote 160 bytes
   of live code at `0x2000` — and the symptom was a crash in exactly the instruction
   handlers that happened to live past that point (`ja`, `jae`, `div`, `test`,
   `dec`, `movzx`), which looked like six unrelated encoding bugs for a while. Fixed
   by moving `.text` to RVA `0x10000`, above the whole data area: `.idata` (`0x2000`)
   and `.data` (`0x3000`, up to the 32 KiB cap) stay put, and code may grow to
   16 KiB without touching either. `AddressOfEntryPoint` followed it.
2. **The prologue never ran.** `AddressOfEntryPoint` was the *entry label's* RVA —
   the first statement, i.e. the byte *after* the 12-byte prologue that establishes
   `ebx = ImageBase`. Every `[ebx+…]` reference therefore depended on whatever the
   loader happened to leave in `ebx`; the Phase 0 harness happens to leave
   `0x400000` there, so it worked and Windows would not have. The entry point is now
   the start of `.text`, the prologue is `sub ebx, 0x10005` (matching the new base),
   and `tests/phase3.sh` checks that `ebx` equals `0x400000` at the first user
   instruction.
3. **Scratch-slot aliasing.** Stage 2 keeps temporaries in fixed `.data` slots; two
   helpers that both used `tmpa` were enough to corrupt a saved cursor across a
   call (`rd_reg`/`mem_operand` saving `esi` while `name_is` used `tmpa` as a
   character temp), which surfaced as `examples/upper.indus` faulting. Fixed by
   giving each role its own slot (`svsi`, `eqi`, `fxi`) and adding a static audit
   over the source: for every function, every slot it writes, every call it makes
   in between, and every slot that callee writes transitively — the audit now
   reports zero aliases, and it is what keeps the class from coming back.
4. **Unterminated strings in the compiler's own `.data`.** `wr_str` prints until a
   NUL. The compiler's three JSON fragments were emitted without terminators, so
   every diagnostic wrote the rest of `.data` (including the hex template) to
   stderr, and one of them walked off the end of the section. The fix is two bytes
   per fragment; the lesson is that a diagnostic path is code and needs a test,
   which is why §3 of the suite now compares stderr byte for byte.
5. **`[reg]` emitted as a register operand.** `mov [edi], dl` produced `88 FA`
   (`mov %edi,%dl`) instead of `88 17`: the `[reg]` form went through the
   register-to-register modrm builder (`mod 11`) instead of the memory one
   (`mod 00`). Stage 1 had always been right, so byte-identity caught it immediately
   on `examples/decimal.indus`.
6. **Data directives fell through.** `dword` and `bytes` parsed their operand and
   then returned into the next statement's operand, producing one bogus extra
   statement per directive. Every example with data diverged until the handlers
   ended in `jmp stmt_done`.
7. **`imul reg, reg, imm` modrm** — the destination and source fields were swapped
   in stage 1's encoder, so the instruction wrote the wrong register. Found by
   disassembling stage 1's output for stage 2's own source.
8. **Cap sizing.** Stage 1's tables were sized for stage 1 (256 labels, 512 fixups);
   stage 2's source needs 400+ labels and 800+ fixups. Both stages now use 1 024
   labels and 2 048 fixups, with the `.space` sizes derived from the `MAX*` constants
   so they cannot drift apart again. This is what moved the compiler's address-space
   budget from 384 KiB to 512 KiB.

Two things made this tractable and are worth recording, because the environment has
no debugger (`gdb`, `strace`, `valgrind` are all absent): a guest-side signal
report on the loader side, and a single-step `ptrace` tracer written against
`PTRACE_GETREGSET` for i386 tracees, both used only as diagnostics and neither
shipped in the toolchain. The crash that started it all — `eip` inside `.idata`,
`ecx`/`edi` pointing at `.data` strings — is what pointed at fault (1).

## 5. How it is built and tested

```
# build stage 2 (and stage 3, and confirm the fixpoint)
./compiler/indus < stage2/compiler.indus > cc1.exe
tests/pe_loader cc1.exe < stage2/compiler.indus > cc2.exe
cmp cc1.exe cc2.exe

# use stage 2 as the compiler
tests/pe_loader cc1.exe < examples/hello.indus > hello.exe
tests/pe_loader hello.exe

# full suite
sh tests/phase3.sh
```

`tests/phase3.sh` sections:

1. **stage 1 assembles the Indus compiler** — exit 0, no diagnostics, 12 800 bytes,
   header fields (`.text` at `0x10000`, entry `0x10000`, `SizeOfImage 0x13000`,
   `.idata`/IAT RVAs), `objdump` parses it, all 15 loader rules pass, and its
   diagnostics on empty input are `E_NO_ENTRY` rather than a crash.
2. **stage 2 reproduces stage 1 byte for byte** — the six examples, one program per
   instruction/operand form (69 forms), and a program with local labels, a forward
   `call`, and all three data directives. Compared: exit code, stdout, stderr.
3. **diagnostics agree exactly** — 14 classes from `E_DUP_LABEL` to
   `E_TABLE_FULL`/`E_TEXT_FULL`/`E_NAME_LONG`, each requiring exit 2, empty stdout,
   identical stderr JSON, and the expected `code`.
4. **the fixpoint** — `stage1(src) == stage2(src)`, `stage3(src) == stage2(src)`
   (stability), and stages 1/3/4 agreeing on real programs.
5. **end to end** — stage 3 emits `hello.exe`, byte-identical to stage 1's; that
   binary runs under the loader, prints the banner and exits 0; and it passes the
   loader rules.
6. **purity and integrity** — `stage2/` holds only `.indus`, the compiler's source is
   in `SHA256SUMS`, and no emulator is required or used.

## 6. What Phase 3 does not do — plainly

* **Stage 1 is still binutils-built.** The Indus side of the ladder has converged;
  the ELF rung has not gone away. `as`/`ld` are still needed to produce
  `compiler/indus` from `compiler/indus.s`.
* **The language is still the assembly subset.** No types, no functions, no
  expressions, no verifier beyond what Phase 2 added. Phase 3 self-hosts the
  *assembler*, not a high-level language.
* **No optimisation.** Stage 2 emits the same bytes as stage 1, deliberately: one
  instruction per statement, no peephole pass. Byte-identity is the point; speed is
  Phase 5.
* **No new error codes.** Diagnostics are stage 1's, which is why the suite can
  compare stderr byte for byte.
* **One input, one output.** stdin → stdout, no files, no includes.
* **Not run on Windows.** The images are executed by `tests/pe_loader` on Linux;
  `docs/XP-CHECKLIST.md` still describes the XP SP3 confirmation and it has not been
  performed.

## 7. Next

* **Phase 4** (done) — the compiler you deploy: `bootstrap/indus.exe`, the ladder's
  own output committed and tested as the toolchain, regenerating itself with no
  assembler or linker in the loop. `docs/PHASE4.md`.
* **Phase 5** — retire the ELF rung: a hand-authored PE32 bootstrap (the `seed.exe`
  route) or an Indus-assembled stage 1, so that no binutils step remains between
  `seed.exe` and the compiler.
* **Phase 6** — the Indus language proper (types, functions, expressions) on top of
  the backend this phase proved, plus peephole work on the encoder.
