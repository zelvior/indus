# DISASSEMBLY — Indus seed (Phase 0)

`seed.bin` is 471 bytes. It is **not produced by a compiler, assembler, or linker**.
Every byte below was authored by hand in [`seed.hex`](seed.hex), then transcribed
byte-for-byte into `seed.bin` (`tests/phase0.sh` proves the two are identical after
every checkout).

- SHA-256 (`seed.bin`): `ca55c2fcb933737917a20c357c03aa335090580406f53e81d54f44f6450815b5`
- SHA-256 (`seed.hex`): `024705d4056ea56699971a94c8f169af41e799bc706544548f3f050db9b20015`
- Size: `471` bytes = `0x1D7`
- Entry point: `0x400078`
- Architecture: x86-64 (AMD64), Linux, System V ABI, no libc, no dynamic linker

---

## 1. File map

| File offset      | Virtual address  | Size     | Contents |
|------------------|------------------|----------|----------|
| `0x000`–`0x03F`  | `0x400000`       | 64       | ELF64 header |
| `0x040`–`0x077`  | `0x400040`       | 56       | one PT_LOAD program header |
| `0x078`–`0x180`  | `0x400078`       | 265      | code (`_start`) |
| `0x181`–`0x1D6`  | `0x400181`       | 86       | data: 3 messages + stage path |

The whole file is mapped by a single RW→R|X upgrade-free read-only/executable mapping
(`p_flags = R|X`); the seed never writes to its own image.

## 2. ELF header (`0x000`–`0x03F`), field by field

| Offset | Bytes | Field | Value | Meaning |
|---|---|---|---|---|
| `0x00` | `7f 45 4c 46` | `e_ident[0..3]` | `\x7fELF` | magic |
| `0x04` | `02` | `e_ident[4]` | 2 | ELFCLASS64 |
| `0x05` | `01` | `e_ident[5]` | 1 | little endian |
| `0x06` | `01` | `e_ident[6]` | 1 | ELF version |
| `0x07` | `00` | `e_ident[7]` | 0 | System V ABI |
| `0x08` | `00 00 00 00 00 00 00 00` | `e_ident[8..15]` | 0 | padding |
| `0x10` | `02 00` | `e_type` | 2 | ET_EXEC (fixed load address) |
| `0x12` | `3e 00` | `e_machine` | 0x3E | EM_X86_64 |
| `0x14` | `01 00 00 00` | `e_version` | 1 | current |
| `0x18` | `78 00 40 00 00 00 00 00` | `e_entry` | `0x400078` | first instruction |
| `0x20` | `40 00 00 00 00 00 00 00` | `e_phoff` | 64 | program headers follow the header |
| `0x28` | `00…00` | `e_shoff` | 0 | no section headers |
| `0x30` | `00 00 00 00` | `e_flags` | 0 | |
| `0x34` | `40 00` | `e_ehsize` | 64 | |
| `0x36` | `38 00` | `e_phentsize` | 56 | |
| `0x38` | `01 00` | `e_phnum` | 1 | one segment |
| `0x3A` | `00 00` | `e_shentsize` | 0 | |
| `0x3C` | `00 00` | `e_shnum` | 0 | |
| `0x3E` | `00 00` | `e_shstrndx` | 0 | |

## 3. Program header (`0x040`–`0x077`)

| Offset | Bytes | Field | Value | Meaning |
|---|---|---|---|---|
| `0x40` | `01 00 00 00` | `p_type` | 1 | PT_LOAD |
| `0x44` | `05 00 00 00` | `p_flags` | 5 | PF_R \| PF_X (no write) |
| `0x48` | `00…00` | `p_offset` | 0 | map from file start |
| `0x50` | `00 00 40 00 00 00 00 00` | `p_vaddr` | `0x400000` | |
| `0x58` | `00 00 40 00 00 00 00 00` | `p_paddr` | `0x400000` | |
| `0x60` | `d7 01 00 00 00 00 00 00` | `p_filesz` | 471 | |
| `0x68` | `d7 01 00 00 00 00 00 00` | `p_memsz` | 471 | no BSS |
| `0x70` | `00 10 00 00 00 00 00 00` | `p_align` | 0x1000 | page aligned |

## 4. Code, `_start` (`0x078`–`0x180`)

Register roles used by the seed:

| Register | Holds |
|---|---|
| `r13` | base address of the stage-1 image (from `mmap`) |
| `r14` | number of bytes read from `stage1.bin` |
| `r12` | file descriptor for `stage1.bin` |

Hand-authored listing (this is the source of truth; the `objdump` cross-check follows):

```
file off  vaddr     bytes                    instruction
00000078  400078    b8 01 00 00 00           mov  $1, %eax             ; SYS_write
0000007d  40007d    bf 01 00 00 00           mov  $1, %edi             ; fd 1 = stdout
00000082  400082    48 8d 35 f8 00 00 00     lea  0xf8(%rip), %rsi     ; -> 0x400181 msg1
00000089  400089    ba 10 00 00 00           mov  $0x10, %edx          ; 16 bytes
0000008e  40008e    0f 05                    syscall
00000090  400090    b8 09 00 00 00           mov  $9, %eax             ; SYS_mmap
00000095  400095    31 ff                    xor  %edi, %edi           ; addr = NULL
00000097  400097    be 00 00 10 00           mov  $0x100000, %esi      ; 1 MiB
0000009c  40009c    ba 03 00 00 00           mov  $3, %edx             ; PROT_READ|WRITE
000000a1  4000a1    41 ba 22 00 00 00        mov  $0x22, %r10d         ; PRIVATE|ANON
000000a7  4000a7    49 c7 c0 ff ff ff ff     mov  $-1, %r8             ; fd = -1
000000ae  4000ae    45 31 c9                 xor  %r9d, %r9d           ; offset = 0
000000b1  4000b1    0f 05                    syscall
000000b3  4000b3    48 85 c0                 test %rax, %rax
000000b6  4000b6    0f 88 b9 00 00 00        js   0x400175             ; mmap failed -> .fail
000000bc  4000bc    49 89 c5                 mov  %rax, %r13           ; image base
000000bf  4000bf    b8 02 00 00 00           mov  $2, %eax             ; SYS_open
000000c4  4000c4    48 8d 3d 01 01 00 00     lea  0x101(%rip), %rdi    ; -> 0x4001cc "stage1.bin"
000000cb  4000cb    31 f6                    xor  %esi, %esi           ; O_RDONLY
000000cd  4000cd    31 d2                    xor  %edx, %edx           ; mode 0
000000cf  4000cf    0f 05                    syscall
000000d1  4000d1    48 85 c0                 test %rax, %rax
000000d4  4000d4    0f 88 77 00 00 00        js   0x400151             ; no file -> .nostage
000000da  4000da    49 89 c4                 mov  %rax, %r12           ; fd
000000dd  4000dd    31 c0                    xor  %eax, %eax           ; SYS_read
000000df  4000df    4c 89 e7                 mov  %r12, %rdi
000000e2  4000e2    4c 89 ee                 mov  %r13, %rsi           ; into image
000000e5  4000e5    ba 00 00 10 00           mov  $0x100000, %edx
000000ea  4000ea    0f 05                    syscall
000000ec  4000ec    48 85 c0                 test %rax, %rax
000000ef  4000ef    0f 8e 5c 00 00 00        jle  0x400151             ; empty/err -> .nostage
000000f5  4000f5    49 89 c6                 mov  %rax, %r14           ; bytes read
000000f8  4000f8    b8 03 00 00 00           mov  $3, %eax             ; SYS_close
000000fd  4000fd    4c 89 e7                 mov  %r12, %rdi
00000100  400100    0f 05                    syscall
00000102  400102    b8 0a 00 00 00           mov  $0xa, %eax           ; SYS_mprotect
00000107  400107    4c 89 ef                 mov  %r13, %rdi
0000010a  40010a    be 00 00 10 00           mov  $0x100000, %esi
0000010f  40010f    ba 05 00 00 00           mov  $5, %edx             ; PROT_READ|EXEC
00000114  400114    0f 05                    syscall
00000116  400116    48 85 c0                 test %rax, %rax
00000119  400119    0f 88 56 00 00 00        js   0x400175             ; -> .fail
0000011f  40011f    b8 01 00 00 00           mov  $1, %eax             ; SYS_write
00000124  400124    bf 01 00 00 00           mov  $1, %edi
00000129  400129    48 8d 35 61 00 00 00     lea  0x61(%rip), %rsi     ; -> 0x400191 msg2
00000130  400130    ba 17 00 00 00           mov  $0x17, %edx          ; 23 bytes
00000135  400135    0f 05                    syscall
00000137  400137    4c 89 ef                 mov  %r13, %rdi           ; ABI: image base
0000013a  40013a    4c 89 f6                 mov  %r14, %rsi           ; ABI: image size
0000013d  40013d    ba 01 00 00 00           mov  $1, %edx             ; ABI: version 1
00000142  400142    41 ff d5                 call *%r13                ; enter stage 1
00000145  400145    bf 02 00 00 00           mov  $2, %edi             ; stage 1 returned
0000014a  40014a    b8 3c 00 00 00           mov  $0x3c, %eax          ; SYS_exit
0000014f  40014f    0f 05                    syscall
00000151  400151    b8 01 00 00 00           mov  $1, %eax             ; .nostage:
00000156  400156    bf 01 00 00 00           mov  $1, %edi
0000015b  40015b    48 8d 35 46 00 00 00     lea  0x46(%rip), %rsi     ; -> 0x4001a8 msg3
00000162  400162    ba 24 00 00 00           mov  $0x24, %edx          ; 36 bytes
00000167  400167    0f 05                    syscall
00000169  400169    bf 00 00 00 00           mov  $0, %edi             ; exit 0
0000016e  40016e    b8 3c 00 00 00           mov  $0x3c, %eax
00000173  400173    0f 05                    syscall
00000175  400175    bf 03 00 00 00           mov  $3, %edi             ; .fail: exit 3
0000017a  40017a    b8 3c 00 00 00           mov  $0x3c, %eax
0000017f  40017f    0f 05                    syscall
```

265 bytes of code, 65 instructions, 11 `syscall` instructions covering 7 distinct system
calls (`write`, `mmap`, `open`, `read`, `close`, `mprotect`, `exit`). The address column
in the hand listing and the stage-1 fixture listing in `tests/` were diffed against
`objdump` output as an independent check; the instruction address streams match exactly.

## 5. Data (`0x181`–`0x1D6`)

```
vaddr     len  contents (ASCII)                     meaning
400181     16  "indus seed v0.1\n"                   banner
400191     23  "stage1 loaded: jumping\n"             printed only before the jump
4001a8     36  "no stage1.bin: seed ok, loader idle\n" idle path
4001cc     11  "stage1.bin\0"                        NUL-terminated path for open(2)
```

All four strings are addressed RIP-relative, so the seed contains **zero absolute
addresses** in its own code and could be relocated as a whole if needed.

## 6. Independent cross-check (objdump)

The listing above was authored by hand from the design, not generated. This is the
independent disassembler output for the same code region, produced with
`objdump -D -b binary -m i386:x86-64 -M att --adjust-vma=0x400000 seed.bin`:

```
0000000000400078 <.data+0x78>:
  400078:	b8 01 00 00 00      	mov    $0x1,%eax
  40007d:	bf 01 00 00 00      	mov    $0x1,%edi
  400082:	48 8d 35 f8 00 00 00 	lea    0xf8(%rip),%rsi        # 0x400181
  400089:	ba 10 00 00 00      	mov    $0x10,%edx
  40008e:	0f 05               	syscall
  400090:	b8 09 00 00 00      	mov    $0x9,%eax
  400095:	31 ff               	xor    %edi,%edi
  400097:	be 00 00 10 00      	mov    $0x100000,%esi
  40009c:	ba 03 00 00 00      	mov    $0x3,%edx
  4000a1:	41 ba 22 00 00 00   	mov    $0x22,%r10d
  4000a7:	49 c7 c0 ff ff ff ff 	mov    $0xffffffffffffffff,%r8
  4000ae:	45 31 c9            	xor    %r9d,%r9d
  4000b1:	0f 05               	syscall
  4000b3:	48 85 c0            	test   %rax,%rax
  4000b6:	0f 88 b9 00 00 00   	js     0x400175
  4000bc:	49 89 c5            	mov    %rax,%r13
  4000bf:	b8 02 00 00 00      	mov    $0x2,%eax
  4000c4:	48 8d 3d 01 01 00 00 	lea    0x101(%rip),%rdi        # 0x4001cc
  4000cb:	31 f6               	xor    %esi,%esi
  4000cd:	31 d2               	xor    %edx,%edx
  4000cf:	0f 05               	syscall
  4000d1:	48 85 c0            	test   %rax,%rax
  4000d4:	0f 88 77 00 00 00   	js     0x400151
  4000da:	49 89 c4            	mov    %rax,%r12
  4000dd:	31 c0               	xor    %eax,%eax
  4000df:	4c 89 e7            	mov    %r12,%rdi
  4000e2:	4c 89 ee            	mov    %r13,%rsi
  4000e5:	ba 00 00 10 00      	mov    $0x100000,%edx
  4000ea:	0f 05               	syscall
  4000ec:	48 85 c0            	test   %rax,%rax
  4000ef:	0f 8e 5c 00 00 00   	jle    0x400151
  4000f5:	49 89 c6            	mov    %rax,%r14
  4000f8:	b8 03 00 00 00      	mov    $0x3,%eax
  4000fd:	4c 89 e7            	mov    %r12,%rdi
  400100:	0f 05               	syscall
  400102:	b8 0a 00 00 00      	mov    $0xa,%eax
  400107:	4c 89 ef            	mov    %r13,%rdi
  40010a:	be 00 00 10 00      	mov    $0x100000,%esi
  40010f:	ba 05 00 00 00      	mov    $0x5,%edx
  400114:	0f 05               	syscall
  400116:	48 85 c0            	test   %rax,%rax
  400119:	0f 88 56 00 00 00   	js     0x400175
  40011f:	b8 01 00 00 00      	mov    $0x1,%eax
  400124:	bf 01 00 00 00      	mov    $0x1,%edi
  400129:	48 8d 35 61 00 00 00 	lea    0x61(%rip),%rsi        # 0x400191
  400130:	ba 17 00 00 00      	mov    $0x17,%edx
  400135:	0f 05               	syscall
  400137:	4c 89 ef            	mov    %r13,%rdi
  40013a:	4c 89 f6            	mov    %r14,%rsi
  40013d:	ba 01 00 00 00      	mov    $0x1,%edx
  400142:	41 ff d5            	call   *%r13
  400145:	bf 02 00 00 00      	mov    $0x2,%edi
  40014a:	b8 3c 00 00 00      	mov    $0x3c,%eax
  40014f:	0f 05               	syscall
  400151:	b8 01 00 00 00      	mov    $0x1,%eax
  400156:	bf 01 00 00 00      	mov    $0x1,%edi
  40015b:	48 8d 35 46 00 00 00 	lea    0x46(%rip),%rsi        # 0x4001a8
  400162:	ba 24 00 00 00      	mov    $0x24,%edx
  400167:	0f 05               	syscall
  400169:	bf 00 00 00 00      	mov    $0x0,%edi
  40016e:	b8 3c 00 00 00      	mov    $0x3c,%eax
  400173:	0f 05               	syscall
  400175:	bf 03 00 00 00      	mov    $0x3,%edi
  40017a:	b8 3c 00 00 00      	mov    $0x3c,%eax
  40017f:	0f 05               	syscall
```

After `0x400181` objdump decodes the ASCII data as instructions; those lines are
meaningless and are omitted.

## 7. How to verify this yourself

```sh
# 1. the committed binary is the hand-authored hex, byte for byte
sh tests/phase0.sh

# 2. read the header yourself
readelf -h -l seed.bin

# 3. disassemble it yourself and diff against section 6
objdump -D -b binary -m i386:x86-64 -M att --adjust-vma=0x400000 seed.bin

# 4. run it (no arguments, no files needed)
./seed.bin ; echo "exit=$?"

# 5. see every system call it makes
strace -f ./seed.bin 2>&1 | head -20      # if strace is installed
```

If step 1 ever fails, the binary and the hex have diverged and the repository is
wrong — `tests/phase0.sh` treats that as a hard failure.
