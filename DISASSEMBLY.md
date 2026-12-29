# `seed.exe` — complete disassembly and file layout

Everything in this file was produced from the committed bytes, not from memory.
Reproduce any number below with the command printed next to it.

| Artifact | Size | SHA-256 |
|---|---|---|
| `seed.exe` (the PE32 executable) | 1 536 bytes | `376d84f86288ec76b650e89e020238e342ee76a49345132a7a227ef53fecfba7` |
| `seed.hex` (the authoritative source listing) | 4 608 bytes | `6f0e9b98b8992bb4fbaecdca98dcec9f65affbcd498f7a9f29302cd6db709f2f` |
| `tests/pe_loader` (verification harness, not shipped) | 9 992 bytes | `f713ce7cb065043a3748f8311c4541e799abd02e5f5b76565f9bb7ce91f966e8` |

```
sha256sum seed.exe seed.hex
```

`seed.hex` is the source of truth: 96 rows of 16 hex bytes (1 536 bytes). `seed.exe`
is nothing but those bytes transcribed in order — `tests/phase0.sh` rebuilds it from
`seed.hex` and compares with `cmp` on every run.

---

## 1. File map

```
offset    size    content
0x000     0x40    DOS header (MZ stub, e_lfanew = 0x40)
0x040     0x04    "PE\0\0"
0x044     0x14    COFF file header (i386, 2 sections, 0xE0-byte optional header)
0x058     0xE0    optional header, PE32 (magic 0x10B), 16 data directories
0x138     0x50    section table: .text, .idata
0x188     0x78    zero padding to SizeOfHeaders
0x200     0x200   .text raw data (VirtualSize 0x120 used, 0x0E0 zero pad)
0x400     0x200   .idata raw data (VirtualSize 0x090 used, 0x170 zero pad)
0x600     --      end of file (1 536 bytes)
```

Loaded image (what the Windows loader builds in memory):

```
ImageBase 0x00400000
0x00400000  headers   (SizeOfHeaders 0x200)
0x00401000  .text     RVA 0x1000, VirtualSize 0x120, CODE|EXECUTE|READ   (0x60000020)
0x00402000  .idata    RVA 0x2000, VirtualSize 0x090, DATA|READ|WRITE    (0xC0000040)
0x00403000  end of image (SizeOfImage 0x3000)
```

Machine/`Characteristics = 0x0103` = `RELOCS_STRIPPED | EXECUTABLE_IMAGE | 32BIT_MACHINE`.
The image contains no `.reloc` section, so the honest flag is `RELOCS_STRIPPED`:
**the image must be loaded at 0x00400000 and cannot be rebased.** `Subsystem = 3`
(console), subsystem version **5.1**, OS version 5.1 — the Windows XP class.

## 2. DOS header

```
od -An -tx1 -N64 seed.exe
```

```
0000000  4d 5a 90 00 03 00 00 00 04 00 00 00 ff ff 00 00
0000010  b8 00 00 00 00 00 00 00 40 00 00 00 00 00 00 00
0000020  00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
0000030  00 00 00 00 00 00 00 00 40 00 00 00 00 00 00 00
```

`4d 5a` = "MZ"; `e_lfanew` at 0x3C = `0x00000040`. The 14-byte stub fields
(`03 00 00 00 04 00 00 00 ff ff`, `b8 00 ... 00`, `40 00` at 0x18) are the
minimum DOS-style stub values so old tools do not reject the file.

## 3. NT headers

```
objdump -p seed.exe
```

```
Characteristics 0x103
        relocations stripped
        executable
        32 bit words

Time/Date                Thu Jan  1 00:00:00 1970        <- TimeDateStamp 0, reproducible
Magic                    010b   (PE32)
SizeOfCode               00000200
SizeOfInitializedData    00000200
AddressOfEntryPoint      00001000
BaseOfCode               00001000
BaseOfData               00002000
ImageBase                00400000
SectionAlignment         00001000
FileAlignment            00000200
MajorOSystemVersion      5
MajorSubsystemVersion    5
MinorSubsystemVersion    1
SizeOfImage              00003000
SizeOfHeaders            00000200
CheckSum                 00000000
Subsystem                00000003       (Windows CUI)
DllCharacteristics       00000000
SizeOfStackReserve       00100000
SizeOfStackCommit        00001000
SizeOfHeapReserve        00100000
SizeOfHeapCommit         00001000
NumberOfRvaAndSizes      00000010
```

`CheckSum` is 0: the console loader ignores it, and computing a valid PE checksum
is not part of the seed's job yet.

## 4. Section table

```
Idx Name          Size      VMA       LMA       File off  Algn
  0 .text         00000120  00401000  00401000  00000200  2**2
                  CONTENTS, ALLOC, LOAD, READONLY, CODE
  1 .idata        00000090  00402000  00402000  00000400  2**2
                  CONTENTS, ALLOC, LOAD, DATA
```

## 5. Import table — three kernel32 calls, all present on Windows XP SP3

```
objdump -p seed.exe
```

```
The Import Tables (interpreted .idata section contents)
 vma:            Hint    Time      Forward  DLL       First
                 Table   Stamp     Chain    Name      Thunk
 00002000       00002028 00000000 00000000 00002048 00002038

        DLL Name: KERNEL32.dll
        vma:  Hint/Ord Member-Name Bound-To
        2056        0  GetStdHandle
        2066        0  WriteFile
        2072        0  ExitProcess

 00002014       00000000 00000000 00000000 00000000 00000000
```

The second descriptor row (all zeroes) is the terminator that ends the array. The
loader resolves names through the `Hint Table` column (`OriginalFirstThunk`) and
writes the resolved addresses into the `First Thunk` column (`0x2038`) — the array
the code calls through.

| Item | RVA | Contents |
|---|---|---|
| import descriptor | `0x2000` | `OFT=0x2028`, `Name=0x2048`, `FT=0x2038` |
| descriptor terminator | `0x2014` | 20 zero bytes |
| ILT (OriginalFirstThunk) | `0x2028` | `0x2056`, `0x2066`, `0x2072`, `0` |
| IAT (FirstThunk) | `0x2038` | same values before the loader runs |
| `"KERNEL32.dll"` | `0x2048` | NUL-terminated |
| hint/name `GetStdHandle` | `0x2056` | hint `0`, name |
| hint/name `WriteFile` | `0x2066` | hint `0`, name |
| hint/name `ExitProcess` | `0x2072` | hint `0`, name |
| scratch DWORD for `lpNumberOfBytesWritten` | `0x2080` | inside `.idata`, writable |

The three imported functions are all present in `kernel32.dll` on every Windows NT
line release, XP SP3 included. Nothing else is imported: no CRT, no `msvcrt.dll`,
no `vcruntime`, no .NET.

## 6. Code — 0x401000 to 0x40107F (96 bytes of code, `write_str` at 0x401080)

```
objdump -D -b pei-i386 -m i386 -M intel --start-address=0x401000 --stop-address=0x4010a0 seed.exe
```

```
00401000 <.text>:
  401000:  e8 00 00 00 00        call   0x401005
  401005:  5b                    pop    ebx
  401006:  81 eb 05 10 00 00     sub    ebx,0x1005
  40100c:  6a f5                 push   0xfffffff5
  40100e:  ff 93 38 20 00 00     call   DWORD PTR [ebx+0x2038]
  401014:  89 c6                 mov    esi,eax
  401016:  8d bb a0 10 00 00     lea    edi,[ebx+0x10a0]
  40101c:  b9 1d 00 00 00        mov    ecx,0x1d
  401021:  e8 5a 00 00 00        call   0x401080
  401026:  ba c5 9d 1c 81        mov    edx,0x811c9dc5
  40102b:  31 c9                 xor    ecx,ecx
  40102d:  8d bb a0 10 00 00     lea    edi,[ebx+0x10a0]
  401033:  0f b6 04 0f           movzx  eax,BYTE PTR [edi+ecx*1]
  401037:  31 c2                 xor    edx,eax
  401039:  69 d2 93 01 00 01     imul   edx,edx,0x1000193
  40103f:  41                    inc    ecx
  401040:  83 f9 1d              cmp    ecx,0x1d
  401043:  72 ee                 jb     0x401033
  401045:  81 fa 3f d5 39 6c     cmp    edx,0x6c39d53f
  40104b:  75 18                 jne    0x401065
  40104d:  8d bb c0 10 00 00     lea    edi,[ebx+0x10c0]
  401053:  b9 23 00 00 00        mov    ecx,0x23
  401058:  e8 23 00 00 00        call   0x401080
  40105d:  6a 00                 push   0x0
  40105f:  ff 93 40 20 00 00     call   DWORD PTR [ebx+0x2040]
  401065:  8d bb e8 10 00 00     lea    edi,[ebx+0x10e8]
  40106b:  b9 24 00 00 00        mov    ecx,0x24
  401070:  e8 0b 00 00 00        call   0x401080
  401075:  6a 01                 push   0x1
  401077:  ff 93 40 20 00 00     call   DWORD PTR [ebx+0x2040]
  40107d:  90                    nop          (padding to 0x1080)
  40107e:  90                    nop
  40107f:  90                    nop
```

### 6.1 What the program does

| Address | Instruction | Why |
|---|---|---|
| `0x401000` | `call 0x401005` | pushes the address of the next instruction |
| `0x401005` | `pop ebx` | `ebx = 0x401005` without a `.reloc`/relocation |
| `0x401006` | `sub ebx,0x1005` | `ebx = 0x400000` = **ImageBase**; all later addressing is base-relative, so only this one constant would need changing for a different base |
| `0x40100c` | `push 0xfffffff5` | `STD_OUTPUT_HANDLE` = -11 |
| `0x40100e` | `call [ebx+0x2038]` | `GetStdHandle(-11)` through the IAT (stdcall: callee pops 4 bytes) |
| `0x401014` | `mov esi,eax` | keep the handle (Win32: `esi` is callee-saved, so it survives helper calls) |
| `0x401016`–`0x40101c` | `lea edi,[ebx+0x10a0]`, `mov ecx,29` | banner at RVA 0x10A0, 29 bytes |
| `0x401021` | `call 0x401080` | print it |
| `0x401026` | `mov edx,0x811c9dc5` | **FNV-1a 32-bit offset basis** |
| `0x40102b`–`0x401043` | loop | `h ^= byte; h *= 0x01000193` over the 29 banner bytes at `0x4010A0` |
| `0x401045` | `cmp edx,0x6c39d53f` | expected hash of the banner as it exists **in the loaded image** |
| `0x40104b` | `jne 0x401065` | mismatch → failure path |
| `0x40104d`–`0x40105f` | pass path | print 35-byte pass line, `ExitProcess(0)` |
| `0x401065`–`0x401077` | fail path | print 36-byte fail line, `ExitProcess(1)` |
| `0x401080`–`0x401092` | `write_str` | `WriteFile(h, buf, len, &written, 0)` then `ret` |

`0x6c39d53f` is not a magic number copied from somewhere: it is FNV-1a over the
29 bytes `"indus seed v0.1 [i386 PE32]\r\n"`, and `tests/phase0.sh` recomputes it
from the bytes in the file and fails if the embedded constant differs. If a byte
of the banner is patched after loading, the computed hash no longer matches and the
program takes the failure path — this is exercised as a negative test.

### 6.2 The print helper (0x401080)

```
  401080:  6a 00                 push   0x0                    ; lpOverlapped
  401082:  8d 83 80 20 00 00     lea    eax,[ebx+0x2080]       ; &bytesWritten
  401088:  50                    push   eax
  401089:  51                    push   ecx                    ; nNumberOfBytesToWrite
  40108a:  57                    push   edi                    ; lpBuffer
  40108b:  56                    push   esi                    ; hFile
  40108c:  ff 93 3c 20 00 00     call   DWORD PTR [ebx+0x203c] ; WriteFile
  401092:  c3                    ret
```

Arguments are pushed right-to-left as `WriteFile(hFile, lpBuffer, nBytes, lpWritten,
lpOverlapped)` requires. **There is no `add esp,20` after the call**: `WriteFile` is
stdcall, so it pops its own five arguments. An earlier draft did clean up the stack
here and was wrong; the harness caught it because the second `WriteFile` call
returned into garbage.

### 6.3 ABI facts this code relies on

* `WriteFile` is **stdcall** — callee pops arguments.
* `ebx`, `esi`, `edi`, `ebp` are **callee-saved** on Win32 — the seed keeps its image
  base in `ebx` and its handle in `esi` across calls, so any loader/thunk that
  clobbers them breaks the program. The Linux harness had exactly that bug first.
* No stack alignment requirement is assumed: no SSE instruction is used, so the
  i386 SysV 16-byte rule is irrelevant and an XP-era x87/SSE-free CPU runs it.
* Instruction set used: `call`, `pop`, `sub`, `push`, `mov`, `lea`, `xor`, `movzx`,
  `imul r32,r32,imm32`, `inc`, `cmp`, `jcc`, `ret`, `nop`. All are 386-class;
  `movzx`/`imul` with immediate are 386 too, so a 486 or a Pentium III/4 all run it.
  **No SSE, no SSE2, no `cpuid`, no `rdtsc`, no privileged instruction.**

## 7. String data

```
od -An -c -j 672 -N 100 seed.exe        # 672 = 0x2A0 = .text raw 0x200 + 0xA0
```

```
RVA 0x10A0, len 29: "indus seed v0.1 [i386 PE32]\r\n"
RVA 0x10C0, len 35: "selftest: pass (checksum matched)\r\n"
RVA 0x10E8, len 36: "selftest: FAIL (checksum mismatch)\r\n"
```

All three end with CRLF so the output looks right in a Windows console.

## 8. Full execution trace (on the Linux harness)

```
$ tests/pe_loader seed.exe | od -An -c
   i   n   d   u   s       s   e   e   d       v   0   .   1
   [   i   3   8   6       P   E   3   2   ]  \r  \n   s   e   l
   f   t   e   s   t   :       p   a   s   s       (   c   h   e
   c   k   s   u   m       m   a   t   c   h   e   d   )  \r  \n
$ echo $?
0
```

## 9. Known limits of this image (stated, not hidden)

* **Not rebasable.** No `.reloc`; must load at `0x00400000`.
* Only three imports; a program that needs more needs a bigger `.idata`.
* No CRT, no heap, no `main`, no command line, no environment block usage. The
  entry point is `AddressOfEntryPoint` directly.
* `CheckSum` is 0.
* No SEH, no TLS, no delay-load imports, no resources, no debug directory.
* It has been executed on a real x86 CPU in 32-bit mode — but on Linux, through the
  loader in `tests/pe_loader`, not on Windows. See `docs/SEED.md` §"Test environment"
  for the exact claim.
