<img src="../assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

# Closing the last gap: running `seed.exe` on real Windows XP

Phase 0 was verified on a Linux x86 host with a hand-written PE loader — native
execution of the real PE32 image, but **not** Windows. This page is the exact
procedure to confirm the same binary on an XP SP3 machine (or an XP VM capped at
1 GB), and what result counts as proof.

Nothing here needs internet access on the XP box. Everything fits on a floppy-sized
folder.

---

## 1. What to copy

Put these on the XP machine (USB stick, network share, floppy — any way):

```
seed.exe        1536 bytes
SHA256SUMS      text, for checking on another machine
docs\XP-CHECKLIST.md   (this file, for reference)
```

Copy them into a short path such as `C:\indus\` — avoid long paths and avoid
`Desktop` (paths with spaces are fine, but short paths make the transcript cleaner).

## 2. Record the environment first

```bat
C:\indus> ver
Microsoft Windows XP [Version 5.1.2600]

C:\indus> systeminfo | findstr /C:"OS Name" /C:"OS Version" /C:"System Type" /C:"Total Physical Memory"
```

`System Type: X86-based PC` and `Total Physical Memory` around 1 024 MB are the
target profile. Paste these lines into the report — they are what makes the claim
checkable.

## 3. Run the seed

```bat
C:\indus> seed.exe
indus seed v0.1 [i386 PE32]
selftest: pass (checksum matched)

C:\indus> echo %ERRORLEVEL%
0
```

**Expected, exactly:** two lines on stdout, both ending CRLF, and `ERRORLEVEL` 0.
No popup, no DLL error, no "not a valid Win32 application", no missing-import
dialog. A missing import on XP would produce
`The procedure entry point ... could not be located in the dynamic link library KERNEL32.dll`
— that string appearing means the import set is wrong for XP and Phase 0 fails.

Silence plus a return to the prompt with no output means the image loaded but the
entry logic did not run to completion; note it and stop.

## 4. Negative control on the machine (optional but convincing)

XP ships `debug.exe`, which can patch one byte of the banner in place:

```bat
C:\indus> copy seed.exe seed-fail.exe
C:\indus> debug seed-fail.exe
-d 2a0 l 1              ; shows 69  ('i')
-e 2a0 68               ; change it to 68 ('h')
-w
-q

C:\indus> seed-fail.exe
hndus seed v0.1 [i386 PE32]
selftest: FAIL (checksum mismatch)

C:\indus> echo %ERRORLEVEL%
1
```

This proves on the real target what the Linux harness proves in `tests/phase0.sh`:
the self-test reads the bytes as loaded, so corrupting one byte flips the result and
the exit code.

## 5. Checksum note

XP SP3 has no built-in SHA-256 tool (`certutil -hashfile` arrives with later
versions; PowerShell is not installed by default). So verify integrity **on the
machine that wrote the USB**:

```sh
sha256sum -c SHA256SUMS     # Linux/host side
# seed.exe: OK
# seed.hex: OK
# tests/pe_loader.s: OK
```

and on the XP side verify the size only:

```bat
C:\indus> dir seed.exe
... 1,536 seed.exe
```

If the host-side hash matches and XP runs the file, the bytes that ran are the bytes
that were audited.

## 6. If you use a VM instead of hardware

Any of VirtualBox / VMware / QEMU with XP SP3, **RAM set to 1024 MB**, VT-x off is
fine (the CPU baseline is i686, no SSE2 requirement). This also exercises the
"1 GB machine" constraint, which is what the primary mission is about.

State in the report that it was a VM, with the product and version. A VM is a real
Windows kernel running the real loader — that is a legitimate result, unlike Wine or
a PE-loader harness, and must be labelled as a VM rather than as hardware.

## 7. What the report should contain

1. `ver` output and `systeminfo` memory line
2. hardware or VM, with product + version if virtualised
3. the exact console transcript of `seed.exe`, including `%ERRORLEVEL%`
4. the negative-control transcript (`seed-fail.exe` → FAIL, `%ERRORLEVEL%` 1)
5. `dir seed.exe` showing 1 536 bytes
6. anything unexpected — verbatim, not summarised

## 8. What each outcome means

| Outcome | Meaning |
|---|---|
| banner + pass, `ERRORLEVEL` 0 | Phase 0 confirmed on the real target; the PE32 path is proven end to end |
| `not a valid Win32 application` | container defect the Linux harness does not model — capture `dumpbin`-equivalent info and reopen the headers |
| missing entry point in `KERNEL32.dll` | import set is wrong for XP SP3 — the three names must exist on every XP SP3 install |
| output garbled / partial | code or string layout issue, or `WriteFile` argument order — capture exactly what appeared |
| hangs | would mean the entry logic never reached `ExitProcess`; note the last bytes printed |

Phase 1 does not begin until this table has a "confirmed" row or an explained
failure. That is the point of the gate: no compiler is built on an unproven
execution path.

---

## 9. Phase 1 binaries on XP (compiler output, not just the seed)

`seed.exe` proves the container. A stage-1-compiled program proves the *compiler*.
Stage 1 itself is a Linux ELF32 for now (see `docs/PHASE1.md` §1), so compile on any
Linux/macOS box and carry the `.exe` across:

```sh
./compiler/indus < examples/hello.indus > hello.exe     # 1536 bytes
./compiler/indus < examples/sum.indus   > sum.exe
cp hello.exe sum.exe /media/usb/
```

On the XP machine:

```bat
C:\indus> hello.exe
hello from indus on pe32

C:\indus> echo %ERRORLEVEL%
0

C:\indus> sum.exe
C:\indus> echo %ERRORLEVEL%
55
```

`sum.exe` prints nothing and exits **55** (1+2+…+10): it proves arithmetic, a
backward branch, and label fixups survive the round trip through the compiler onto
real Windows. `hello.exe` proves `GetStdHandle`/`WriteFile`/`ExitProcess` resolve and
that the emitted header is accepted by the Windows loader.

Report those two exit codes alongside the `seed.exe` transcript; together they cover
the container, the compiler, and the emitted image.

---

## 10. The complete phase-9 package: the language compiler on XP

Sections 1–9 close the *seed*. This section is the full package for the Indus
language chain, and it is what a phase-9 reviewer should run end to end. It needs
no internet and no toolchain on the XP box: every program here is a PE32 image
that was built on the host.

### 10.1 What to copy

```
seed.exe               1536 bytes   the seed (section 3)
bootstrap\indus.exe   14848 bytes   the assembler, PE32 — stage 2
bootstrap\indus       24576 bytes   the same assembler as ELF32, for cross-checking
compiler\indus        21896 bytes   the stage-1 assembler, ELF32 (host side only)
stage3\lang.indus                    the language compiler's source (Indus)
examples\lang\*.lang                 nine programs, below
SHA256SUMS                           the host-side checks
```

Verify the copy on the host (`sha256sum -c SHA256SUMS`) and, on XP, check sizes
with `dir` — XP SP3 has no SHA-256 tool (§5).

### 10.2 Build the language compiler on the machine

`stage3/lang.indus` is an ordinary Indus program: it is *assembled*, not compiled.
Two commands, both of which are the same two commands the repository's own suites
run:

```bat
C:\indus> bootstrap\indus.exe < stage3\lang.indus > lang.exe
C:\indus> dir lang.exe
... 53,760 lang.exe
```

That `lang.exe` **is** the Indus-0 compiler: PE32, no imports beyond
`GetStdHandle`/`WriteFile`/`ExitProcess`, and it runs on the same machine that
assembled it. `bootstrap\indus < stage3\lang.indus > lang-elf` produces the
identical compiler for ELF32 from the same source — the two containers differ
only in the header and the three import thunks (`docs/PHASE7.md`).

### 10.3 Compile and run every example

The pipeline for one program is three commands — *compile* to Indus assembly,
*assemble* to PE32, *run*:

```bat
C:\indus> lang.exe   < examples\lang\hello.lang > hello.indus
C:\indus> indus.exe  < hello.indus               > hello.exe
C:\indus> hello.exe
```

Expected stdout and exit status for all nine, byte for byte (CRLF line ends; the
spaces in `fibrec`/`sort`/`squares` are the example's own separators, not a
typo). `bytes` is the length of stdout and `sha256` its first 16 hex digits, so a
transcript can be checked without transcribing it:

| program | exit | bytes | sha256 (16) | what it shows |
|---|---|---|---|---|
| `collatz.lang` | 0 | 5 | `fb502fe687665f48` | `111` + CRLF — a `while` with a parity test and integer division |
| `fib.lang` | 0 | 41 | `58410b8fe3f141cb` | `0 1 1 2 … 89`, one per line — a loop and two variables |
| `fibrec.lang` | 0 | 146 | `1b96864574bf55f5` | recursive `fib` twice, with `" "` separators and a `"\r\n"` |
| `hello.lang` | 0 | 105 | `8d8a48d61b73e4e6` | three lines of text: three `print "<literal>";` |
| `primes.lang` | 0 | 56 | `cf8792b832033b7a` | the primes below 50, `while` inside `while` inside `while` |
| `sort.lang` | 0 | 48 | `e460ceb657974045` | an array parameter: the caller's array is sorted by the callee |
| `squares.lang` | 0 | 103 | `33f5e610c8bd7f78` | `for i in 9 to 0` counting down, `print` of an expression |
| `strings.lang` | 0 | 52 | `78926ff2a030ba08` | **new in phase 9** — see 10.4 |
| `sum.lang` | 0 | 22 | `3e395884e39e561b` | `5050`, `338350`, `50`, `50` — arithmetic and comparisons |

### 10.4 `strings.lang`, the phase-9 example

```
# strings.lang -- a string is a pointer and a length (phase 9).
let greeting = "hello";
let target = " world";
let line = greeting + target;
print line;
print "\r\n";
print len(line);
print 10;
...
```

Its output, in full (the `\0` in the last block is a real NUL byte — the point of
the example is that printing is by length, so a NUL inside a string is printed
and not treated as the end):

```
hello world\r\n11\r\n10\r\n2\r\n101\r\n10\r\n0\r\n10\r\na<NUL>b\r\n3\r\n10\r\n
```

Read it as: concatenation and `print` of a variable (`hello world`), `len` of a
concatenation (11), a comparison that is false (`2`), `line[1]` (`101` = `e`),
`len("")` (0), and `"a\0b"` printed as **three** bytes followed by `len` = 3.
Exit 0. If a build of the compiler that still scanned for NULs were used here,
the last line would read `a\r\n1` — which is why this example is in the package.

Add a `.lang` of your own to the list by running the three commands of 10.3 and
recording the same three facts: exit status, stdout byte count, and its hash.

### 10.5 The 1 GB VM profile

Any of VirtualBox / VMware / QEMU with XP SP3 at **1024 MB** RAM (§6). The whole
package is under 130 KB, so the floppy-sized folder still fits and nothing needs a
network. Run 10.2 and 10.3 in one session and paste the transcripts.

### 10.6 The negative controls

Two, both on the machine:

1. section 4's `seed-fail.exe` — one patched banner byte must turn
   `selftest: pass` into `selftest: FAIL` and exit 1;
2. an out-of-range array or string index must trap, not corrupt: add
   `let s = "ab"; let b = s[5]; print b;` to a copy of `strings.lang`, rebuild,
   and the program must print `indus: array index out of bounds` and exit **3**.

### 10.7 What to record

`ver`, the `systeminfo` memory line, hardware or VM with version, and for each of
the nine programs its exit status and the first line of output. `docs/XP-RESULTS.md`
is the file that holds the result; it currently says the run is **pending**.
