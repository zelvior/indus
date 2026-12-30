<img src="../assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

# Phase 2 — the front end, written in Indus

Phase 1 turned text into PE32 executables, but the compiler itself was still
assembly. Phase 2 starts the climb out of assembly: `stage2/frontend.indus` is a
verifier for the Indus language, written in Indus, assembled by stage 1, and run
as a PE32 executable. It is the first Indus program that belongs to the toolchain
rather than to the examples.

Nothing in this rung is written in a host language. The front end is Indus source;
the only thing that reads it is stage 1 (`compiler/indus`), which is i386 assembly
built with binutils; and the only thing that *runs* the result is
`tests/pe_loader`, the same harness Phase 0 uses. There is no Windows machine and
no emulator in this environment, so every "it runs" claim below means "it ran
under `tests/pe_loader` on the PE32 path".

## 1. What it is

`stage2/frontend.indus` is a **verifier**: it reads a whole Indus program on
stdin, walks it against the same grammar the stage-1 assembler accepts, and
answers with one line of JSON.

```
$ ./compiler/indus < stage2/frontend.indus > /tmp/frontend.exe      # build it
$ tests/pe_loader /tmp/frontend.exe < examples/hello.indus
{"status":"ok","lines":26,"statements":28,"labels":4}
$ echo $?
0
```

A rejected program answers with an error object and exit code 2:

```
$ printf 'unit a\ntext\ns:\n  ret\nend\nend\n' | tests/pe_loader /tmp/frontend.exe
{"code":"E_NO_ENTRY","line":6,"expected":"entry label defined","actual":"end","fix":"docs/PHASE2.md#error-codes"}
$ echo $?
2
```

Exactly one line goes to stdout in both cases — no partial output, no diagnostics
interleaved. `lines` is the number of source lines (a trailing newline does not
add one), `statements` counts every statement including label definitions, and
`labels` counts entries in the label table.

## 2. What it checks

| Area | Rule |
|---|---|
| block order | `unit` first, then `entry`, then `text`, then optional `data`, then `end` closing the section and `end` closing the unit |
| labels | 1–15 characters, defined once, numbered local labels (`1:` …) may repeat and are numbered per digit |
| numbered labels | `1f` refers to the next `1:`, `1b` to the most recent — the same rule stage 1 implements |
| statements inside `text` | a label, or a mnemonic from the table with its exact operand count |
| statements inside `data` | `bytes "…"` (any label length, `\0 \n \r \t \" \\` escapes) and `dword <number>` (decimal, `0x` hex, negative) |
| entry | must name a label that exists, and that label must be in `text` |
| comments | `#` to end of line, anywhere including inside `data` |
| input size | up to 131 072 bytes; over that is `E_SOURCE_FULL`, never a silent prefix |

The mnemonic table is the stage-1 table, with stage-1 arities: `push pop mov lea
call ret nop xor add sub cmp inc imul jmp jne je jb jbe ja jae div test dec movzx`
(`imul` takes three operands, `ret`/`nop` none, and so on).

## 3. What it deliberately does not do yet

Stated plainly, because a verifier that quietly checks less than the assembler is
worse than no verifier:

* **No code generation.** This rung establishes the front end and proves it runs;
  emitting PE32 from Indus is the next step.
* **No operand syntax checking.** Operand *count* is enforced, but a statement
  like `mov eax,` or `mov [esp], eax` passes the verifier and is only rejected by
  stage 1. Operand-level verification arrives with the parser that needs it.
* **No symbol resolution.** References are not followed; the verifier checks that
  the `entry` label exists, not that every `jmp` target does.
* **One pass, no diagnostics batching.** The first error ends the run — that is
  what the single-line JSON contract means.

Limits, all reported rather than silently ignored: 131 072 bytes of source, 256
labels, 15-character names. The stack buffer for the source lives on the
executable's own stack (`sub esp, 131136`), so no static `.data` is spent on it.

## 4. Error codes

Every error is one JSON object with `code`, `line`, `expected`, `actual` and a
`fix` pointer to this section, and exit code 2.

| Code | Meaning |
|---|---|
| `E_EXPECT_UNIT` | a section, statement or `end` appeared before `unit`, or there is no `unit` at all |
| `E_NO_ENTRY` | no `entry` statement, or it names a label that does not exist |
| `E_ENTRY_TEXT` | the `entry` label exists but is a `.data` label |
| `E_BLOCK` | the block structure is wrong: `data` before `text`, a section opened twice, `unit` twice, or the final `end` missing |
| `E_DUPLICATE_LABEL` | the same label name defined twice |
| `E_LABEL_TABLE` | more than 256 labels |
| `E_UNKNOWN_STATEMENT` | a word that is neither a section keyword, `bytes`/`dword` in data, nor an instruction |
| `E_TARGET_UNKNOWN` | `target` names something other than `pe32` or `elf32` |
| `E_TARGET_DUP` | a second `target` line |
| `E_TARGET_POS` | `target` anywhere but directly after `unit` |

The mnemonic table is a padded 8-byte name plus a packed descriptor: a
**bitmask of permitted operand counts** (so `imul` accepts two or three),
an immediate range in 0..255 for the one mnemonic that declares one, and a flag
saying whether that range applies. When a range is declared the verifier parses
the operand as a number -- decimal or `0x` hex, optionally negative -- and
refuses anything outside it, which is the `E_RANGE` row above. The table holds
exactly as many entries as the linear search scans; before Phase 7 it scanned
one entry past the end into `k_unit`, which no test could see because no
keyword is spelled like a mnemonic.
| `E_UNKNOWN_INSTRUCTION` | a mnemonic outside the 25-entry table |
| `E_OPERAND` | wrong operand count for the mnemonic, or a `dword` that is not a number |
| `E_RANGE` | an immediate outside the range the mnemonic declares (`int 256`, `int -1`) |
| `E_UNTERMINATED_STRING` | `bytes "` with no closing quote on the same line |
| `E_SOURCE_FULL` | more than 131 072 bytes of input |

`expected` names what the verifier wanted at that point in plain words
(`"unit before sections"`, `"known mnemonic"`, `"operand count"`,
`"final end after the data section"`), and `actual` is the offending word.

## 5. How it is built and tested

```
./compiler/indus < stage2/frontend.indus > /tmp/frontend.exe   # stage 1 builds it
tests/pe_loader /tmp/frontend.exe < examples/sum.indus         # run it
sh tests/phase2.sh                                             # 103 checks
```

`tests/phase2.sh` asserts, among other things:

* the image is a three-section PE32 and the build is deterministic;
* exact JSON for valid programs, including blank lines, comments, CRLF endings,
  a missing final newline, escaped quotes in `bytes`, negative `dword` values,
  unlabeled data statements and repeated numbered labels;
* every `examples/*.indus` is accepted by stage 1 **and** by the verifier;
* the verifier accepts its own source (923 lines, 988 statements, 187 labels);
* one named fixture per error code, each checked for exit code 2, the code, a
  non-zero line number and the full envelope;
* the size limits: `E_SOURCE_FULL` past 131 072 bytes, `E_LABEL_TABLE` at 257
  labels;
* `stage2/` contains nothing but `.indus` files.

## 6. What Phase 2 proves

| Claim | Evidence |
|---|---|
| Indus is expressive enough for a real program | the verifier is ~900 lines of Indus and does the whole job described above |
| the toolchain can build large Indus programs | stage 1 assembles it to a 9 728-byte PE32 with a 5 KiB `.data` section |
| the emitted image is valid, not merely parseable | it passes the same 15 loader-conformance rules as `seed.exe` and every example |
| the front end runs on target-class PE32 | every check above is an execution under `tests/pe_loader` |
| verification agrees with the assembler | the examples are accepted by both, and the error fixtures are rejected by both with matching codes |
| the verifier is not fragile at scale | it verifies its own 923-line source, and 250 numbered labels in one unit |
| no host language crept in | `tests/phase1.sh`'s tree scan (which skips `bench/`, the benchmark comparison set) and `tests/phase2.sh`'s `stage2/` scan both return nothing |

## 7. Notes carried forward

* The loader harness now reads the whole file (64 KiB buffer, looped `read`)
  instead of one 4 KiB `read`. Without that, any image whose `.data` sat past the
  first 4 KiB of the file ran with zeroed data — a harness limit that looked
  exactly like a compiler bug.
* The assembler grew two language rules in this rung because the front end needed
  them and hand-written programs want them: numbered local labels (`1:`/`1f`/`1b`)
  and 15-character names with `E_NAME_LONG`/`E_DUP_LABEL` instead of silent
  truncation and silent duplicate labels.
* `MAXDATA` is 32 768 bytes now, and `SizeOfImage` is computed from the real data
  length rather than being pinned at `0x4000`.

## 8. Next: Phase 3

Phase 3 is the fixpoint: write the compiler that *emits* PE32 in Indus, assemble
it with the Phase 2 (or Phase 1) compiler, and show that compiling the compiler
with itself reproduces the same bytes — `sha256(stage2) == sha256(stage2')` — with
binutils out of the picture. Phase 2 has to be complete and green before that
starts: it is not yet, because code generation is exactly the missing piece.
