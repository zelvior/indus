<img src="../assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

# XP results — what has actually run on Windows XP

**Nothing in this repository has run on Windows XP.**

No real XP SP3 machine or XP VM was available in the session that produced phase
9, so the target-run package in `docs/XP-CHECKLIST.md` is written, reviewed
against the artifacts it names, and **not executed**. This page exists so that
the gap is a fact in the repository rather than an omission, and so that filling
it in is a matter of pasting transcripts into the table below.

## What the harness does and does not prove

`tests/pe_loader` is a loader model: it parses the PE32 headers, maps the
sections at the addresses the headers ask for, refuses an image that breaks the
container rules Phase 0 lists, and executes the code. It is the same code path
the program will take on Windows, with `GetStdHandle`/`WriteFile`/`ExitProcess`
shimmed to `write`/`exit`.

That is strong evidence and it is **not** Windows XP. What it cannot prove:

* that the XP loader accepts the header where the harness is lenient;
* that the three imports resolve on a real `KERNEL32.dll` of 5.1.2600;
* that the console (`WriteFile` on a console handle, CRLF translation, the
  absence of anything popup-shaped) behaves as the harness assumes;
* anything about a machine without the host's CPU baseline.

So the phase-7 documentation's "runs on XP" is a claim about ABI conformance that
the harness checks, not a run. Phase 9 gate 5 does not upgrade it.

## Status table

| what | state |
|---|---|
| `seed.exe` on real XP | **pending** — procedure in `docs/XP-CHECKLIST.md` §3 |
| negative control on real XP (§4) | **pending** |
| `stage3/lang.indus` assembled on real XP (§10.2) | **pending** |
| nine `examples/lang` programs compiled and run on real XP (§10.3) | **pending** |
| out-of-range trap on real XP (§10.6) | **pending** |

## How to fill this in

1. Follow `docs/XP-CHECKLIST.md` §10 with a 1 024 MB XP SP3 VM or machine.
2. Record `ver`, the `systeminfo` memory line, and whether it was hardware or a VM
   (with product and version).
3. Paste the transcripts into the table above, replacing `pending`, and give each
   program's exit status and first line of output.
4. If an outcome does not match the table in §8 or §10.3, write down **verbatim**
   what appeared instead of summarising it, and treat the gate as failed until
   the difference is explained.

Until then the honest statement — the one the README, `docs/PHASE9.md` §7 and
this page all make — is: **the images are built and the loader model runs them
byte-identically on both containers; real-XP confirmation is pending.**
