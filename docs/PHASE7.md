<img src="../assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

# Phase 7 — the Linux ELF32 target, and what it took

Phase 6 ended with a language that compiles to PE32. This phase gives the same
toolchain a second container format, a second operating system's calling
contract, a verifier that runs *before* a single byte is emitted, and a
measurably faster backend — and then removes the last rung below it, so the
whole chain is built by itself.

Phases 0–6 stayed honest about what they were: a PE32 toolchain, tested through
a hand-written loader on Linux, with binutils at the bottom. Phase 7 changes
three of those things and states exactly which.

## 1. The instruction set grew first (gate 1)

Two additions, in all three implementations at once (`compiler/indus.s`,
`stage2/compiler.indus` for the encoders, `stage2/frontend.indus` for the
verifier), because everything later in this phase depends on them:

| form | encoding | why |
| --- | --- | --- |
| `int <imm>` | `CD ib`, immediate 0..255 | the ELF import shims are Indus assembly, so the subset has to be able to issue `int 0x80` |
| `imul <reg>, <reg>` | `0F AF /r` | the code generator wants a register multiply without the shift-and-add loop |

No existing encoding moved. `tests/phase1.sh` §6f asserts the old bytes for
`and/or/xor/not/neg/shl/shr/nop` and for `imul reg, reg, imm` *before* it
asserts the new ones, so a regression in an old form cannot hide behind a new
test.

The immediates introduced the set's first operand **range**, and that forced the
verifier's mnemonic table to stop being "name + one arity": it now carries a
set of permitted operand counts (`imul` takes two or three) and a range with a
flag (`int` takes 0..255). Out-of-range immediates are `E_RANGE` in all three
implementations. `docs/ISA.md` §3.2 and `docs/PHASE1.md` carry the tables.

The PE fixpoint was re-proven after the change: stage 1's image of
`stage2/compiler.indus` is byte-identical to that image's own image of it, and
`bootstrap/indus.exe` was regenerated from that fixpoint.

## 2. Status of the rest of this phase

Gates 2–5 (the ELF32 container, Indus-0 on Linux with a pre-emission verifier,
the measured backend pass, and the hand-authored bootstrap that retires
binutils) are described as they land, below. Nothing in this document claims a
result that a suite does not check.
