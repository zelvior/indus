# `bootstrap/seed2` — complete disassembly and file layout

Everything in this file was produced from the committed bytes, not from memory.
Reproduce any line below with the command printed next to it.

| Artifact | Size | SHA-256 |
|---|---|---|
| `bootstrap/seed2.exe` (the PE32 rung) | 14336 bytes | `dadaeac3b6a283b9bb5a6c27a6cd07a65ca5825fdb47ed771c18b0a290f7b6c4` |
| `bootstrap/seed2` (the ELF32 rung) | 24576 bytes | `36744baf832d741ff6d8e4e8ad488916b1b2b98d26fafd331e5f3ea8e25ad7d4` |
| `bootstrap/seed2.hex` (the byte listing) | 43008 bytes | `f12963686b2e146cdb66508f1b269bdb74a354dde5630bf2655d1e9763e628a9` |
| `bootstrap/seed2.indus` (the source it reproduces) | 52720 bytes | `28e1f1dfd056418998177ec35b2939bd686f7b62944a4cf0015ed3d526966ddb` |

```
sha256sum bootstrap/seed2.exe bootstrap/seed2 bootstrap/seed2.hex bootstrap/seed2.indus
```

`bootstrap/seed2.indus` is 2658 lines. It ships because a byte listing that
nobody can read is a claim, not a source: the listing is what seed2 *is*, and the
.indus file is what it *means*. `tests/phase5.sh` checks both directions — that
the listing transcribes to the shipped `.exe` byte for byte, and that `seed2`
assembles its own source back to those same bytes.

---

## 1. File map

```
offset    size    content
0x000     0x40    DOS header (MZ stub, e_lfanew = 0x40)
0x040     0x04    "PE\0\0"
0x044     0x14    COFF file header (i386, 3 sections, 0xe0-byte optional header)
0x058     0xe0    optional header, PE32
0x138     0x78  section table: .text, .idata, .data
0x200     0x2800  .text   raw data (VirtualSize 0x26c3 used)
0x2a00     0x200  .idata  raw data (VirtualSize 0xa0 used)
0x2c00     0xc00  .data   raw data (VirtualSize 0xb96 used)
0x3800     --      end of file (14336 bytes)
```

Loaded image:

```
ImageBase 0x00400000
0x00410000  .text   RVA 0x10000, VirtualSize 0x26c3
0x00402000  .idata  RVA 0x2000, VirtualSize 0xa0
0x00403000  .data   RVA 0x3000, VirtualSize 0xb96
```

## 2. `.text` — 9923 bytes at `0x410000`

```
objdump -D -b binary -m i386 --adjust-vma=0x410000 bootstrap/seed2.exe   # then read .text only
```

| address | bytes | instruction |
|---|---|---|
| `0x410000` | `e8 00 00 00 00` | `call   0x410005` |
| `0x410005` | `5b` | `pop    %ebx` |
| `0x410006` | `81 eb 05 00 01 00` | `sub    $0x10005,%ebx` |
| `0x41000c` | `81 ec 00 95 03 00` | `sub    $0x39500,%esp` |
| `0x410012` | `89 e5` | `mov    %esp,%ebp` |
| `0x410014` | `89 e8` | `mov    %ebp,%eax` |
| `0x410016` | `81 c0 00 00 02 00` | `add    $0x20000,%eax` |
| `0x41001c` | `89 83 14 30 00 00` | `mov    %eax,0x3014(%ebx)` |
| `0x410022` | `81 c0 00 40 00 00` | `add    $0x4000,%eax` |
| `0x410028` | `89 83 18 30 00 00` | `mov    %eax,0x3018(%ebx)` |
| `0x41002e` | `81 c0 00 80 00 00` | `add    $0x8000,%eax` |
| `0x410034` | `89 83 1c 30 00 00` | `mov    %eax,0x301c(%ebx)` |
| `0x41003a` | `81 c0 00 02 00 00` | `add    $0x200,%eax` |
| `0x410040` | `89 83 20 30 00 00` | `mov    %eax,0x3020(%ebx)` |
| `0x410046` | `81 c0 00 28 00 00` | `add    $0x2800,%eax` |
| `0x41004c` | `89 83 24 30 00 00` | `mov    %eax,0x3024(%ebx)` |
| `0x410052` | `81 c0 00 a8 00 00` | `add    $0xa800,%eax` |
| `0x410058` | `89 83 28 30 00 00` | `mov    %eax,0x3028(%ebx)` |
| `0x41005e` | `81 c0 a0 00 00 00` | `add    $0xa0,%eax` |
| `0x410064` | `89 83 2c 30 00 00` | `mov    %eax,0x302c(%ebx)` |
| `0x41006a` | `6a f6` | `push   $0xfffffff6` |
| `0x41006c` | `ff 93 3c 20 00 00` | `call   *0x203c(%ebx)` |
| `0x410072` | `89 83 00 30 00 00` | `mov    %eax,0x3000(%ebx)` |
| `0x410078` | `6a f5` | `push   $0xfffffff5` |
| `0x41007a` | `ff 93 3c 20 00 00` | `call   *0x203c(%ebx)` |
| `0x410080` | `89 83 04 30 00 00` | `mov    %eax,0x3004(%ebx)` |
| `0x410086` | `89 83 cc 30 00 00` | `mov    %eax,0x30cc(%ebx)` |
| `0x41008c` | `6a f4` | `push   $0xfffffff4` |
| `0x41008e` | `ff 93 3c 20 00 00` | `call   *0x203c(%ebx)` |
| `0x410094` | `89 83 c8 30 00 00` | `mov    %eax,0x30c8(%ebx)` |
| `0x41009a` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x41009f` | `89 83 10 30 00 00` | `mov    %eax,0x3010(%ebx)` |
| `0x4100a5` | `6a 00` | `push   $0x0` |
| `0x4100a7` | `8d 8b 08 30 00 00` | `lea    0x3008(%ebx),%ecx` |
| `0x4100ad` | `51` | `push   %ecx` |
| `0x4100ae` | `b8 00 00 02 00` | `mov    $0x20000,%eax` |
| `0x4100b3` | `8b 93 0c 30 00 00` | `mov    0x300c(%ebx),%edx` |
| `0x4100b9` | `29 d0` | `sub    %edx,%eax` |
| `0x4100bb` | `50` | `push   %eax` |
| `0x4100bc` | `89 ef` | `mov    %ebp,%edi` |
| `0x4100be` | `01 d7` | `add    %edx,%edi` |
| `0x4100c0` | `57` | `push   %edi` |
| `0x4100c1` | `8b 83 00 30 00 00` | `mov    0x3000(%ebx),%eax` |
| `0x4100c7` | `50` | `push   %eax` |
| `0x4100c8` | `ff 93 48 20 00 00` | `call   *0x2048(%ebx)` |
| `0x4100ce` | `8b 83 08 30 00 00` | `mov    0x3008(%ebx),%eax` |
| `0x4100d4` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x4100da` | `0f 84 1a 00 00 00` | `je     0x4100fa` |
| `0x4100e0` | `8b 93 0c 30 00 00` | `mov    0x300c(%ebx),%edx` |
| `0x4100e6` | `01 c2` | `add    %eax,%edx` |
| `0x4100e8` | `89 93 0c 30 00 00` | `mov    %edx,0x300c(%ebx)` |
| `0x4100ee` | `81 fa 00 00 02 00` | `cmp    $0x20000,%edx` |
| `0x4100f4` | `0f 82 ab ff ff ff` | `jb     0x4100a5` |
| `0x4100fa` | `8b 93 0c 30 00 00` | `mov    0x300c(%ebx),%edx` |
| `0x410100` | `89 ef` | `mov    %ebp,%edi` |
| `0x410102` | `01 d7` | `add    %edx,%edi` |
| `0x410104` | `31 c0` | `xor    %eax,%eax` |
| `0x410106` | `88 07` | `mov    %al,(%edi)` |
| `0x410108` | `89 ee` | `mov    %ebp,%esi` |
| `0x41010a` | `e8 d5 08 00 00` | `call   0x4109e4` |
| `0x41010f` | `e8 3b 1e 00 00` | `call   0x411f4f` |
| `0x410114` | `6a 00` | `push   $0x0` |
| `0x410116` | `ff 93 44 20 00 00` | `call   *0x2044(%ebx)` |
| `0x41011c` | `8b 8b 30 30 00 00` | `mov    0x3030(%ebx),%ecx` |
| `0x410122` | `81 f9 00 40 00 00` | `cmp    $0x4000,%ecx` |
| `0x410128` | `0f 83 df 24 00 00` | `jae    0x41260d` |
| `0x41012e` | `8b bb 14 30 00 00` | `mov    0x3014(%ebx),%edi` |
| `0x410134` | `01 cf` | `add    %ecx,%edi` |
| `0x410136` | `88 07` | `mov    %al,(%edi)` |
| `0x410138` | `41` | `inc    %ecx` |
| `0x410139` | `89 8b 30 30 00 00` | `mov    %ecx,0x3030(%ebx)` |
| `0x41013f` | `c3` | `ret` |
| `0x410140` | `8b 8b 30 30 00 00` | `mov    0x3030(%ebx),%ecx` |
| `0x410146` | `81 f9 00 40 00 00` | `cmp    $0x4000,%ecx` |
| `0x41014c` | `0f 83 bb 24 00 00` | `jae    0x41260d` |
| `0x410152` | `8b bb 14 30 00 00` | `mov    0x3014(%ebx),%edi` |
| `0x410158` | `01 cf` | `add    %ecx,%edi` |
| `0x41015a` | `89 07` | `mov    %eax,(%edi)` |
| `0x41015c` | `81 c1 04 00 00 00` | `add    $0x4,%ecx` |
| `0x410162` | `89 8b 30 30 00 00` | `mov    %ecx,0x3030(%ebx)` |
| `0x410168` | `c3` | `ret` |
| `0x410169` | `8b 8b 34 30 00 00` | `mov    0x3034(%ebx),%ecx` |
| `0x41016f` | `81 f9 00 80 00 00` | `cmp    $0x8000,%ecx` |
| `0x410175` | `0f 83 a3 24 00 00` | `jae    0x41261e` |
| `0x41017b` | `8b bb 18 30 00 00` | `mov    0x3018(%ebx),%edi` |
| `0x410181` | `01 cf` | `add    %ecx,%edi` |
| `0x410183` | `88 07` | `mov    %al,(%edi)` |
| `0x410185` | `41` | `inc    %ecx` |
| `0x410186` | `89 8b 34 30 00 00` | `mov    %ecx,0x3034(%ebx)` |
| `0x41018c` | `c3` | `ret` |
| `0x41018d` | `8b 8b 34 30 00 00` | `mov    0x3034(%ebx),%ecx` |
| `0x410193` | `81 f9 fc 7f 00 00` | `cmp    $0x7ffc,%ecx` |
| `0x410199` | `0f 83 7f 24 00 00` | `jae    0x41261e` |
| `0x41019f` | `8b bb 18 30 00 00` | `mov    0x3018(%ebx),%edi` |
| `0x4101a5` | `01 cf` | `add    %ecx,%edi` |
| `0x4101a7` | `89 07` | `mov    %eax,(%edi)` |
| `0x4101a9` | `81 c1 04 00 00 00` | `add    $0x4,%ecx` |
| `0x4101af` | `89 8b 34 30 00 00` | `mov    %ecx,0x3034(%ebx)` |
| `0x4101b5` | `c3` | `ret` |
| `0x4101b6` | `6a 00` | `push   $0x0` |
| `0x4101b8` | `8d 83 08 30 00 00` | `lea    0x3008(%ebx),%eax` |
| `0x4101be` | `50` | `push   %eax` |
| `0x4101bf` | `52` | `push   %edx` |
| `0x4101c0` | `51` | `push   %ecx` |
| `0x4101c1` | `8b 83 cc 30 00 00` | `mov    0x30cc(%ebx),%eax` |
| `0x4101c7` | `50` | `push   %eax` |
| `0x4101c8` | `ff 93 40 20 00 00` | `call   *0x2040(%ebx)` |
| `0x4101ce` | `c3` | `ret` |
| `0x4101cf` | `89 cf` | `mov    %ecx,%edi` |
| `0x4101d1` | `31 d2` | `xor    %edx,%edx` |
| `0x4101d3` | `0f b6 07` | `movzbl (%edi),%eax` |
| `0x4101d6` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x4101dc` | `0f 84 07 00 00 00` | `je     0x4101e9` |
| `0x4101e2` | `47` | `inc    %edi` |
| `0x4101e3` | `42` | `inc    %edx` |
| `0x4101e4` | `e9 ea ff ff ff` | `jmp    0x4101d3` |
| `0x4101e9` | `81 fa 00 00 00 00` | `cmp    $0x0,%edx` |
| `0x4101ef` | `0f 84 05 00 00 00` | `je     0x4101fa` |
| `0x4101f5` | `e8 bc ff ff ff` | `call   0x4101b6` |
| `0x4101fa` | `c3` | `ret` |
| `0x4101fb` | `8d bb 34 31 00 00` | `lea    0x3134(%ebx),%edi` |
| `0x410201` | `81 c7 0c 00 00 00` | `add    $0xc,%edi` |
| `0x410207` | `b9 0a 00 00 00` | `mov    $0xa,%ecx` |
| `0x41020c` | `31 d2` | `xor    %edx,%edx` |
| `0x41020e` | `f7 f1` | `div    %ecx` |
| `0x410210` | `81 c2 30 00 00 00` | `add    $0x30,%edx` |
| `0x410216` | `4f` | `dec    %edi` |
| `0x410217` | `88 17` | `mov    %dl,(%edi)` |
| `0x410219` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x41021f` | `0f 85 e7 ff ff ff` | `jne    0x41020c` |
| `0x410225` | `8d 8b 34 31 00 00` | `lea    0x3134(%ebx),%ecx` |
| `0x41022b` | `81 c1 0c 00 00 00` | `add    $0xc,%ecx` |
| `0x410231` | `29 f9` | `sub    %edi,%ecx` |
| `0x410233` | `89 ca` | `mov    %ecx,%edx` |
| `0x410235` | `89 f9` | `mov    %edi,%ecx` |
| `0x410237` | `e8 7a ff ff ff` | `call   0x4101b6` |
| `0x41023c` | `c3` | `ret` |
| `0x41023d` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x410240` | `81 f8 20 00 00 00` | `cmp    $0x20,%eax` |
| `0x410246` | `0f 84 0d 00 00 00` | `je     0x410259` |
| `0x41024c` | `81 f8 09 00 00 00` | `cmp    $0x9,%eax` |
| `0x410252` | `0f 84 01 00 00 00` | `je     0x410259` |
| `0x410258` | `c3` | `ret` |
| `0x410259` | `46` | `inc    %esi` |
| `0x41025a` | `e9 de ff ff ff` | `jmp    0x41023d` |
| `0x41025f` | `e8 d9 ff ff ff` | `call   0x41023d` |
| `0x410264` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x410267` | `81 f8 2c 00 00 00` | `cmp    $0x2c,%eax` |
| `0x41026d` | `0f 85 06 00 00 00` | `jne    0x410279` |
| `0x410273` | `46` | `inc    %esi` |
| `0x410274` | `e8 c4 ff ff ff` | `call   0x41023d` |
| `0x410279` | `c3` | `ret` |
| `0x41027a` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x41027d` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410283` | `0f 84 1a 00 00 00` | `je     0x4102a3` |
| `0x410289` | `46` | `inc    %esi` |
| `0x41028a` | `81 f8 0a 00 00 00` | `cmp    $0xa,%eax` |
| `0x410290` | `0f 85 e4 ff ff ff` | `jne    0x41027a` |
| `0x410296` | `8b 83 10 30 00 00` | `mov    0x3010(%ebx),%eax` |
| `0x41029c` | `40` | `inc    %eax` |
| `0x41029d` | `89 83 10 30 00 00` | `mov    %eax,0x3010(%ebx)` |
| `0x4102a3` | `c3` | `ret` |
| `0x4102a4` | `e8 94 ff ff ff` | `call   0x41023d` |
| `0x4102a9` | `8d bb 00 31 00 00` | `lea    0x3100(%ebx),%edi` |
| `0x4102af` | `b9 14 00 00 00` | `mov    $0x14,%ecx` |
| `0x4102b4` | `31 c0` | `xor    %eax,%eax` |
| `0x4102b6` | `88 07` | `mov    %al,(%edi)` |
| `0x4102b8` | `47` | `inc    %edi` |
| `0x4102b9` | `49` | `dec    %ecx` |
| `0x4102ba` | `0f 85 f6 ff ff ff` | `jne    0x4102b6` |
| `0x4102c0` | `8d bb 00 31 00 00` | `lea    0x3100(%ebx),%edi` |
| `0x4102c6` | `31 d2` | `xor    %edx,%edx` |
| `0x4102c8` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x4102cb` | `81 f8 5f 00 00 00` | `cmp    $0x5f,%eax` |
| `0x4102d1` | `0f 84 54 00 00 00` | `je     0x41032b` |
| `0x4102d7` | `81 f8 2e 00 00 00` | `cmp    $0x2e,%eax` |
| `0x4102dd` | `0f 84 48 00 00 00` | `je     0x41032b` |
| `0x4102e3` | `81 f8 30 00 00 00` | `cmp    $0x30,%eax` |
| `0x4102e9` | `0f 82 52 00 00 00` | `jb     0x410341` |
| `0x4102ef` | `81 f8 39 00 00 00` | `cmp    $0x39,%eax` |
| `0x4102f5` | `0f 86 30 00 00 00` | `jbe    0x41032b` |
| `0x4102fb` | `81 f8 41 00 00 00` | `cmp    $0x41,%eax` |
| `0x410301` | `0f 82 3a 00 00 00` | `jb     0x410341` |
| `0x410307` | `81 f8 5a 00 00 00` | `cmp    $0x5a,%eax` |
| `0x41030d` | `0f 86 18 00 00 00` | `jbe    0x41032b` |
| `0x410313` | `81 f8 61 00 00 00` | `cmp    $0x61,%eax` |
| `0x410319` | `0f 82 22 00 00 00` | `jb     0x410341` |
| `0x41031f` | `81 f8 7a 00 00 00` | `cmp    $0x7a,%eax` |
| `0x410325` | `0f 87 16 00 00 00` | `ja     0x410341` |
| `0x41032b` | `81 fa 0f 00 00 00` | `cmp    $0xf,%edx` |
| `0x410331` | `0f 83 70 22 00 00` | `jae    0x4125a7` |
| `0x410337` | `88 07` | `mov    %al,(%edi)` |
| `0x410339` | `47` | `inc    %edi` |
| `0x41033a` | `42` | `inc    %edx` |
| `0x41033b` | `46` | `inc    %esi` |
| `0x41033c` | `e9 87 ff ff ff` | `jmp    0x4102c8` |
| `0x410341` | `89 d0` | `mov    %edx,%eax` |
| `0x410343` | `c3` | `ret` |
| `0x410344` | `e8 f4 fe ff ff` | `call   0x41023d` |
| `0x410349` | `31 d2` | `xor    %edx,%edx` |
| `0x41034b` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x41034e` | `81 f8 2d 00 00 00` | `cmp    $0x2d,%eax` |
| `0x410354` | `0f 85 06 00 00 00` | `jne    0x410360` |
| `0x41035a` | `ba 01 00 00 00` | `mov    $0x1,%edx` |
| `0x41035f` | `46` | `inc    %esi` |
| `0x410360` | `89 93 b4 30 00 00` | `mov    %edx,0x30b4(%ebx)` |
| `0x410366` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x410369` | `81 f8 30 00 00 00` | `cmp    $0x30,%eax` |
| `0x41036f` | `0f 85 1e 00 00 00` | `jne    0x410393` |
| `0x410375` | `89 f1` | `mov    %esi,%ecx` |
| `0x410377` | `41` | `inc    %ecx` |
| `0x410378` | `0f b6 01` | `movzbl (%ecx),%eax` |
| `0x41037b` | `81 f8 78 00 00 00` | `cmp    $0x78,%eax` |
| `0x410381` | `0f 84 51 00 00 00` | `je     0x4103d8` |
| `0x410387` | `81 f8 58 00 00 00` | `cmp    $0x58,%eax` |
| `0x41038d` | `0f 84 45 00 00 00` | `je     0x4103d8` |
| `0x410393` | `31 c0` | `xor    %eax,%eax` |
| `0x410395` | `31 c9` | `xor    %ecx,%ecx` |
| `0x410397` | `0f b6 3e` | `movzbl (%esi),%edi` |
| `0x41039a` | `81 ff 30 00 00 00` | `cmp    $0x30,%edi` |
| `0x4103a0` | `0f 82 21 00 00 00` | `jb     0x4103c7` |
| `0x4103a6` | `81 ff 39 00 00 00` | `cmp    $0x39,%edi` |
| `0x4103ac` | `0f 87 15 00 00 00` | `ja     0x4103c7` |
| `0x4103b2` | `69 c0 0a 00 00 00` | `imul   $0xa,%eax,%eax` |
| `0x4103b8` | `01 f8` | `add    %edi,%eax` |
| `0x4103ba` | `81 e8 30 00 00 00` | `sub    $0x30,%eax` |
| `0x4103c0` | `46` | `inc    %esi` |
| `0x4103c1` | `41` | `inc    %ecx` |
| `0x4103c2` | `e9 d0 ff ff ff` | `jmp    0x410397` |
| `0x4103c7` | `81 f9 00 00 00 00` | `cmp    $0x0,%ecx` |
| `0x4103cd` | `0f 84 3b 21 00 00` | `je     0x41250e` |
| `0x4103d3` | `e9 8c 00 00 00` | `jmp    0x410464` |
| `0x4103d8` | `81 c6 02 00 00 00` | `add    $0x2,%esi` |
| `0x4103de` | `31 c0` | `xor    %eax,%eax` |
| `0x4103e0` | `31 c9` | `xor    %ecx,%ecx` |
| `0x4103e2` | `0f b6 3e` | `movzbl (%esi),%edi` |
| `0x4103e5` | `81 ff 30 00 00 00` | `cmp    $0x30,%edi` |
| `0x4103eb` | `0f 82 67 00 00 00` | `jb     0x410458` |
| `0x4103f1` | `81 ff 39 00 00 00` | `cmp    $0x39,%edi` |
| `0x4103f7` | `0f 86 46 00 00 00` | `jbe    0x410443` |
| `0x4103fd` | `81 ff 41 00 00 00` | `cmp    $0x41,%edi` |
| `0x410403` | `0f 82 4f 00 00 00` | `jb     0x410458` |
| `0x410409` | `81 ff 46 00 00 00` | `cmp    $0x46,%edi` |
| `0x41040f` | `0f 86 23 00 00 00` | `jbe    0x410438` |
| `0x410415` | `81 ff 61 00 00 00` | `cmp    $0x61,%edi` |
| `0x41041b` | `0f 82 37 00 00 00` | `jb     0x410458` |
| `0x410421` | `81 ff 66 00 00 00` | `cmp    $0x66,%edi` |
| `0x410427` | `0f 87 2b 00 00 00` | `ja     0x410458` |
| `0x41042d` | `81 ef 57 00 00 00` | `sub    $0x57,%edi` |
| `0x410433` | `e9 11 00 00 00` | `jmp    0x410449` |
| `0x410438` | `81 ef 37 00 00 00` | `sub    $0x37,%edi` |
| `0x41043e` | `e9 06 00 00 00` | `jmp    0x410449` |
| `0x410443` | `81 ef 30 00 00 00` | `sub    $0x30,%edi` |
| `0x410449` | `69 c0 10 00 00 00` | `imul   $0x10,%eax,%eax` |
| `0x41044f` | `01 f8` | `add    %edi,%eax` |
| `0x410451` | `46` | `inc    %esi` |
| `0x410452` | `41` | `inc    %ecx` |
| `0x410453` | `e9 8a ff ff ff` | `jmp    0x4103e2` |
| `0x410458` | `81 f9 00 00 00 00` | `cmp    $0x0,%ecx` |
| `0x41045e` | `0f 84 aa 20 00 00` | `je     0x41250e` |
| `0x410464` | `8b 93 b4 30 00 00` | `mov    0x30b4(%ebx),%edx` |
| `0x41046a` | `81 fa 00 00 00 00` | `cmp    $0x0,%edx` |
| `0x410470` | `0f 84 06 00 00 00` | `je     0x41047c` |
| `0x410476` | `89 c1` | `mov    %eax,%ecx` |
| `0x410478` | `31 c0` | `xor    %eax,%eax` |
| `0x41047a` | `29 c8` | `sub    %ecx,%eax` |
| `0x41047c` | `c3` | `ret` |
| `0x41047d` | `89 b3 bc 30 00 00` | `mov    %esi,0x30bc(%ebx)` |
| `0x410483` | `e8 1c fe ff ff` | `call   0x4102a4` |
| `0x410488` | `8d bb 18 32 00 00` | `lea    0x3218(%ebx),%edi` |
| `0x41048e` | `8d 8b 00 31 00 00` | `lea    0x3100(%ebx),%ecx` |
| `0x410494` | `8b 11` | `mov    (%ecx),%edx` |
| `0x410496` | `31 c9` | `xor    %ecx,%ecx` |
| `0x410498` | `8b 07` | `mov    (%edi),%eax` |
| `0x41049a` | `39 d0` | `cmp    %edx,%eax` |
| `0x41049c` | `0f 84 1f 00 00 00` | `je     0x4104c1` |
| `0x4104a2` | `81 c7 04 00 00 00` | `add    $0x4,%edi` |
| `0x4104a8` | `41` | `inc    %ecx` |
| `0x4104a9` | `81 f9 08 00 00 00` | `cmp    $0x8,%ecx` |
| `0x4104af` | `0f 82 e3 ff ff ff` | `jb     0x410498` |
| `0x4104b5` | `8b b3 bc 30 00 00` | `mov    0x30bc(%ebx),%esi` |
| `0x4104bb` | `b8 ff ff ff ff` | `mov    $0xffffffff,%eax` |
| `0x4104c0` | `c3` | `ret` |
| `0x4104c1` | `89 c8` | `mov    %ecx,%eax` |
| `0x4104c3` | `c3` | `ret` |
| `0x4104c4` | `89 b3 bc 30 00 00` | `mov    %esi,0x30bc(%ebx)` |
| `0x4104ca` | `e8 d5 fd ff ff` | `call   0x4102a4` |
| `0x4104cf` | `8d bb 38 32 00 00` | `lea    0x3238(%ebx),%edi` |
| `0x4104d5` | `8d 8b 00 31 00 00` | `lea    0x3100(%ebx),%ecx` |
| `0x4104db` | `8b 11` | `mov    (%ecx),%edx` |
| `0x4104dd` | `31 c9` | `xor    %ecx,%ecx` |
| `0x4104df` | `8b 07` | `mov    (%edi),%eax` |
| `0x4104e1` | `39 d0` | `cmp    %edx,%eax` |
| `0x4104e3` | `0f 84 1f 00 00 00` | `je     0x410508` |
| `0x4104e9` | `81 c7 04 00 00 00` | `add    $0x4,%edi` |
| `0x4104ef` | `41` | `inc    %ecx` |
| `0x4104f0` | `81 f9 04 00 00 00` | `cmp    $0x4,%ecx` |
| `0x4104f6` | `0f 82 e3 ff ff ff` | `jb     0x4104df` |
| `0x4104fc` | `8b b3 bc 30 00 00` | `mov    0x30bc(%ebx),%esi` |
| `0x410502` | `b8 ff ff ff ff` | `mov    $0xffffffff,%eax` |
| `0x410507` | `c3` | `ret` |
| `0x410508` | `89 c8` | `mov    %ecx,%eax` |
| `0x41050a` | `c3` | `ret` |
| `0x41050b` | `8d 8b 00 31 00 00` | `lea    0x3100(%ebx),%ecx` |
| `0x410511` | `0f b6 07` | `movzbl (%edi),%eax` |
| `0x410514` | `89 83 a8 30 00 00` | `mov    %eax,0x30a8(%ebx)` |
| `0x41051a` | `0f b6 01` | `movzbl (%ecx),%eax` |
| `0x41051d` | `8b 93 a8 30 00 00` | `mov    0x30a8(%ebx),%edx` |
| `0x410523` | `39 d0` | `cmp    %edx,%eax` |
| `0x410525` | `0f 85 13 00 00 00` | `jne    0x41053e` |
| `0x41052b` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410531` | `0f 84 0a 00 00 00` | `je     0x410541` |
| `0x410537` | `41` | `inc    %ecx` |
| `0x410538` | `47` | `inc    %edi` |
| `0x410539` | `e9 d3 ff ff ff` | `jmp    0x410511` |
| `0x41053e` | `31 c0` | `xor    %eax,%eax` |
| `0x410540` | `c3` | `ret` |
| `0x410541` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x410546` | `c3` | `ret` |
| `0x410547` | `8d 8b 00 31 00 00` | `lea    0x3100(%ebx),%ecx` |
| `0x41054d` | `b8 10 00 00 00` | `mov    $0x10,%eax` |
| `0x410552` | `89 83 d0 30 00 00` | `mov    %eax,0x30d0(%ebx)` |
| `0x410558` | `0f b6 01` | `movzbl (%ecx),%eax` |
| `0x41055b` | `89 83 a8 30 00 00` | `mov    %eax,0x30a8(%ebx)` |
| `0x410561` | `0f b6 07` | `movzbl (%edi),%eax` |
| `0x410564` | `8b 93 a8 30 00 00` | `mov    0x30a8(%ebx),%edx` |
| `0x41056a` | `39 d0` | `cmp    %edx,%eax` |
| `0x41056c` | `0f 85 21 00 00 00` | `jne    0x410593` |
| `0x410572` | `41` | `inc    %ecx` |
| `0x410573` | `47` | `inc    %edi` |
| `0x410574` | `8b 83 d0 30 00 00` | `mov    0x30d0(%ebx),%eax` |
| `0x41057a` | `48` | `dec    %eax` |
| `0x41057b` | `89 83 d0 30 00 00` | `mov    %eax,0x30d0(%ebx)` |
| `0x410581` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410587` | `0f 85 cb ff ff ff` | `jne    0x410558` |
| `0x41058d` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x410592` | `c3` | `ret` |
| `0x410593` | `31 c0` | `xor    %eax,%eax` |
| `0x410595` | `c3` | `ret` |
| `0x410596` | `8d 8b 00 31 00 00` | `lea    0x3100(%ebx),%ecx` |
| `0x41059c` | `ba 10 00 00 00` | `mov    $0x10,%edx` |
| `0x4105a1` | `8a 01` | `mov    (%ecx),%al` |
| `0x4105a3` | `88 07` | `mov    %al,(%edi)` |
| `0x4105a5` | `41` | `inc    %ecx` |
| `0x4105a6` | `47` | `inc    %edi` |
| `0x4105a7` | `4a` | `dec    %edx` |
| `0x4105a8` | `0f 85 f3 ff ff ff` | `jne    0x4105a1` |
| `0x4105ae` | `c3` | `ret` |
| `0x4105af` | `8d bb 00 31 00 00` | `lea    0x3100(%ebx),%edi` |
| `0x4105b5` | `ba 10 00 00 00` | `mov    $0x10,%edx` |
| `0x4105ba` | `8a 01` | `mov    (%ecx),%al` |
| `0x4105bc` | `88 07` | `mov    %al,(%edi)` |
| `0x4105be` | `41` | `inc    %ecx` |
| `0x4105bf` | `47` | `inc    %edi` |
| `0x4105c0` | `4a` | `dec    %edx` |
| `0x4105c1` | `0f 85 f3 ff ff ff` | `jne    0x4105ba` |
| `0x4105c7` | `c3` | `ret` |
| `0x4105c8` | `e8 88 00 00 00` | `call   0x410655` |
| `0x4105cd` | `8b 83 ac 30 00 00` | `mov    0x30ac(%ebx),%eax` |
| `0x4105d3` | `81 f8 01 00 00 00` | `cmp    $0x1,%eax` |
| `0x4105d9` | `0f 84 b7 1f 00 00` | `je     0x412596` |
| `0x4105df` | `8b 93 38 30 00 00` | `mov    0x3038(%ebx),%edx` |
| `0x4105e5` | `81 fa 00 02 00 00` | `cmp    $0x200,%edx` |
| `0x4105eb` | `0f 83 3e 20 00 00` | `jae    0x41262f` |
| `0x4105f1` | `69 fa 14 00 00 00` | `imul   $0x14,%edx,%edi` |
| `0x4105f7` | `8b 8b 20 30 00 00` | `mov    0x3020(%ebx),%ecx` |
| `0x4105fd` | `01 cf` | `add    %ecx,%edi` |
| `0x4105ff` | `89 bb b4 30 00 00` | `mov    %edi,0x30b4(%ebx)` |
| `0x410605` | `e8 8c ff ff ff` | `call   0x410596` |
| `0x41060a` | `8b bb b4 30 00 00` | `mov    0x30b4(%ebx),%edi` |
| `0x410610` | `8b 83 40 30 00 00` | `mov    0x3040(%ebx),%eax` |
| `0x410616` | `81 f8 02 00 00 00` | `cmp    $0x2,%eax` |
| `0x41061c` | `0f 85 11 00 00 00` | `jne    0x410633` |
| `0x410622` | `8b 83 34 30 00 00` | `mov    0x3034(%ebx),%eax` |
| `0x410628` | `03 83 54 30 00 00` | `add    0x3054(%ebx),%eax` |
| `0x41062e` | `e9 0c 00 00 00` | `jmp    0x41063f` |
| `0x410633` | `8b 83 30 30 00 00` | `mov    0x3030(%ebx),%eax` |
| `0x410639` | `03 83 50 30 00 00` | `add    0x3050(%ebx),%eax` |
| `0x41063f` | `81 c7 10 00 00 00` | `add    $0x10,%edi` |
| `0x410645` | `89 07` | `mov    %eax,(%edi)` |
| `0x410647` | `8b 8b 38 30 00 00` | `mov    0x3038(%ebx),%ecx` |
| `0x41064d` | `41` | `inc    %ecx` |
| `0x41064e` | `89 8b 38 30 00 00` | `mov    %ecx,0x3038(%ebx)` |
| `0x410654` | `c3` | `ret` |
| `0x410655` | `31 c0` | `xor    %eax,%eax` |
| `0x410657` | `89 83 ac 30 00 00` | `mov    %eax,0x30ac(%ebx)` |
| `0x41065d` | `89 83 b0 30 00 00` | `mov    %eax,0x30b0(%ebx)` |
| `0x410663` | `8b 8b b0 30 00 00` | `mov    0x30b0(%ebx),%ecx` |
| `0x410669` | `8b 83 38 30 00 00` | `mov    0x3038(%ebx),%eax` |
| `0x41066f` | `39 c1` | `cmp    %eax,%ecx` |
| `0x410671` | `0f 83 42 00 00 00` | `jae    0x4106b9` |
| `0x410677` | `69 f9 14 00 00 00` | `imul   $0x14,%ecx,%edi` |
| `0x41067d` | `8b 83 20 30 00 00` | `mov    0x3020(%ebx),%eax` |
| `0x410683` | `01 c7` | `add    %eax,%edi` |
| `0x410685` | `89 bb b4 30 00 00` | `mov    %edi,0x30b4(%ebx)` |
| `0x41068b` | `e8 b7 fe ff ff` | `call   0x410547` |
| `0x410690` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410696` | `0f 85 12 00 00 00` | `jne    0x4106ae` |
| `0x41069c` | `8b 8b b0 30 00 00` | `mov    0x30b0(%ebx),%ecx` |
| `0x4106a2` | `41` | `inc    %ecx` |
| `0x4106a3` | `89 8b b0 30 00 00` | `mov    %ecx,0x30b0(%ebx)` |
| `0x4106a9` | `e9 b5 ff ff ff` | `jmp    0x410663` |
| `0x4106ae` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x4106b3` | `89 83 ac 30 00 00` | `mov    %eax,0x30ac(%ebx)` |
| `0x4106b9` | `c3` | `ret` |
| `0x4106ba` | `31 c0` | `xor    %eax,%eax` |
| `0x4106bc` | `89 83 ac 30 00 00` | `mov    %eax,0x30ac(%ebx)` |
| `0x4106c2` | `8b 8b ac 30 00 00` | `mov    0x30ac(%ebx),%ecx` |
| `0x4106c8` | `8b 83 38 30 00 00` | `mov    0x3038(%ebx),%eax` |
| `0x4106ce` | `39 c1` | `cmp    %eax,%ecx` |
| `0x4106d0` | `0f 83 46 00 00 00` | `jae    0x41071c` |
| `0x4106d6` | `69 f9 14 00 00 00` | `imul   $0x14,%ecx,%edi` |
| `0x4106dc` | `8b 83 20 30 00 00` | `mov    0x3020(%ebx),%eax` |
| `0x4106e2` | `01 c7` | `add    %eax,%edi` |
| `0x4106e4` | `89 bb b4 30 00 00` | `mov    %edi,0x30b4(%ebx)` |
| `0x4106ea` | `e8 58 fe ff ff` | `call   0x410547` |
| `0x4106ef` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x4106f5` | `0f 85 12 00 00 00` | `jne    0x41070d` |
| `0x4106fb` | `8b 8b ac 30 00 00` | `mov    0x30ac(%ebx),%ecx` |
| `0x410701` | `41` | `inc    %ecx` |
| `0x410702` | `89 8b ac 30 00 00` | `mov    %ecx,0x30ac(%ebx)` |
| `0x410708` | `e9 b5 ff ff ff` | `jmp    0x4106c2` |
| `0x41070d` | `8b bb b4 30 00 00` | `mov    0x30b4(%ebx),%edi` |
| `0x410713` | `81 c7 10 00 00 00` | `add    $0x10,%edi` |
| `0x410719` | `8b 07` | `mov    (%edi),%eax` |
| `0x41071b` | `c3` | `ret` |
| `0x41071c` | `b8 ff ff ff ff` | `mov    $0xffffffff,%eax` |
| `0x410721` | `c3` | `ret` |
| `0x410722` | `e9 a1 fe ff ff` | `jmp    0x4105c8` |
| `0x410727` | `8d bb 00 31 00 00` | `lea    0x3100(%ebx),%edi` |
| `0x41072d` | `0f b6 07` | `movzbl (%edi),%eax` |
| `0x410730` | `81 f8 30 00 00 00` | `cmp    $0x30,%eax` |
| `0x410736` | `0f 82 6e 00 00 00` | `jb     0x4107aa` |
| `0x41073c` | `81 f8 39 00 00 00` | `cmp    $0x39,%eax` |
| `0x410742` | `0f 87 62 00 00 00` | `ja     0x4107aa` |
| `0x410748` | `47` | `inc    %edi` |
| `0x410749` | `0f b6 17` | `movzbl (%edi),%edx` |
| `0x41074c` | `4f` | `dec    %edi` |
| `0x41074d` | `81 fa 66 00 00 00` | `cmp    $0x66,%edx` |
| `0x410753` | `0f 84 0d 00 00 00` | `je     0x410766` |
| `0x410759` | `81 fa 62 00 00 00` | `cmp    $0x62,%edx` |
| `0x41075f` | `0f 84 1e 00 00 00` | `je     0x410783` |
| `0x410765` | `c3` | `ret` |
| `0x410766` | `81 e8 30 00 00 00` | `sub    $0x30,%eax` |
| `0x41076c` | `69 d0 04 00 00 00` | `imul   $0x4,%eax,%edx` |
| `0x410772` | `8d 8b d8 30 00 00` | `lea    0x30d8(%ebx),%ecx` |
| `0x410778` | `01 d1` | `add    %edx,%ecx` |
| `0x41077a` | `8b 11` | `mov    (%ecx),%edx` |
| `0x41077c` | `42` | `inc    %edx` |
| `0x41077d` | `e8 8a 01 00 00` | `call   0x41090c` |
| `0x410782` | `c3` | `ret` |
| `0x410783` | `81 e8 30 00 00 00` | `sub    $0x30,%eax` |
| `0x410789` | `69 d0 04 00 00 00` | `imul   $0x4,%eax,%edx` |
| `0x41078f` | `8d 8b d8 30 00 00` | `lea    0x30d8(%ebx),%ecx` |
| `0x410795` | `01 d1` | `add    %edx,%ecx` |
| `0x410797` | `8b 11` | `mov    (%ecx),%edx` |
| `0x410799` | `81 fa 00 00 00 00` | `cmp    $0x0,%edx` |
| `0x41079f` | `0f 84 05 00 00 00` | `je     0x4107aa` |
| `0x4107a5` | `e8 62 01 00 00` | `call   0x41090c` |
| `0x4107aa` | `c3` | `ret` |
| `0x4107ab` | `89 83 ac 30 00 00` | `mov    %eax,0x30ac(%ebx)` |
| `0x4107b1` | `e8 71 ff ff ff` | `call   0x410727` |
| `0x4107b6` | `8b 93 3c 30 00 00` | `mov    0x303c(%ebx),%edx` |
| `0x4107bc` | `81 fa 00 06 00 00` | `cmp    $0x600,%edx` |
| `0x4107c2` | `0f 83 67 1e 00 00` | `jae    0x41262f` |
| `0x4107c8` | `69 fa 1c 00 00 00` | `imul   $0x1c,%edx,%edi` |
| `0x4107ce` | `8b 8b 24 30 00 00` | `mov    0x3024(%ebx),%ecx` |
| `0x4107d4` | `01 cf` | `add    %ecx,%edi` |
| `0x4107d6` | `89 bb b4 30 00 00` | `mov    %edi,0x30b4(%ebx)` |
| `0x4107dc` | `8b 83 30 30 00 00` | `mov    0x3030(%ebx),%eax` |
| `0x4107e2` | `89 07` | `mov    %eax,(%edi)` |
| `0x4107e4` | `8b 83 ac 30 00 00` | `mov    0x30ac(%ebx),%eax` |
| `0x4107ea` | `81 c7 04 00 00 00` | `add    $0x4,%edi` |
| `0x4107f0` | `89 07` | `mov    %eax,(%edi)` |
| `0x4107f2` | `8b 83 10 30 00 00` | `mov    0x3010(%ebx),%eax` |
| `0x4107f8` | `81 c7 14 00 00 00` | `add    $0x14,%edi` |
| `0x4107fe` | `89 07` | `mov    %eax,(%edi)` |
| `0x410800` | `8b bb b4 30 00 00` | `mov    0x30b4(%ebx),%edi` |
| `0x410806` | `81 c7 08 00 00 00` | `add    $0x8,%edi` |
| `0x41080c` | `e8 85 fd ff ff` | `call   0x410596` |
| `0x410811` | `8b 8b 3c 30 00 00` | `mov    0x303c(%ebx),%ecx` |
| `0x410817` | `41` | `inc    %ecx` |
| `0x410818` | `89 8b 3c 30 00 00` | `mov    %ecx,0x303c(%ebx)` |
| `0x41081e` | `c3` | `ret` |
| `0x41081f` | `31 c0` | `xor    %eax,%eax` |
| `0x410821` | `89 83 d4 30 00 00` | `mov    %eax,0x30d4(%ebx)` |
| `0x410827` | `8b 83 d4 30 00 00` | `mov    0x30d4(%ebx),%eax` |
| `0x41082d` | `8b 8b 3c 30 00 00` | `mov    0x303c(%ebx),%ecx` |
| `0x410833` | `39 c8` | `cmp    %ecx,%eax` |
| `0x410835` | `0f 83 b7 00 00 00` | `jae    0x4108f2` |
| `0x41083b` | `69 c0 1c 00 00 00` | `imul   $0x1c,%eax,%eax` |
| `0x410841` | `8b bb 24 30 00 00` | `mov    0x3024(%ebx),%edi` |
| `0x410847` | `01 c7` | `add    %eax,%edi` |
| `0x410849` | `89 bb b8 30 00 00` | `mov    %edi,0x30b8(%ebx)` |
| `0x41084f` | `81 c7 08 00 00 00` | `add    $0x8,%edi` |
| `0x410855` | `e8 99 00 00 00` | `call   0x4108f3` |
| `0x41085a` | `e8 5b fe ff ff` | `call   0x4106ba` |
| `0x41085f` | `8b bb b8 30 00 00` | `mov    0x30b8(%ebx),%edi` |
| `0x410865` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x41086b` | `0f 85 13 00 00 00` | `jne    0x410884` |
| `0x410871` | `81 c7 18 00 00 00` | `add    $0x18,%edi` |
| `0x410877` | `8b 07` | `mov    (%edi),%eax` |
| `0x410879` | `89 83 10 30 00 00` | `mov    %eax,0x3010(%ebx)` |
| `0x41087f` | `e9 f0 1c 00 00` | `jmp    0x412574` |
| `0x410884` | `8b 0f` | `mov    (%edi),%ecx` |
| `0x410886` | `81 c7 04 00 00 00` | `add    $0x4,%edi` |
| `0x41088c` | `8b 17` | `mov    (%edi),%edx` |
| `0x41088e` | `81 fa 00 00 00 00` | `cmp    $0x0,%edx` |
| `0x410894` | `0f 85 3c 00 00 00` | `jne    0x4108d6` |
| `0x41089a` | `89 c2` | `mov    %eax,%edx` |
| `0x41089c` | `2b 93 50 30 00 00` | `sub    0x3050(%ebx),%edx` |
| `0x4108a2` | `81 fa 00 40 00 00` | `cmp    $0x4000,%edx` |
| `0x4108a8` | `0f 83 0f 00 00 00` | `jae    0x4108bd` |
| `0x4108ae` | `89 d0` | `mov    %edx,%eax` |
| `0x4108b0` | `29 c8` | `sub    %ecx,%eax` |
| `0x4108b2` | `81 e8 04 00 00 00` | `sub    $0x4,%eax` |
| `0x4108b8` | `e9 19 00 00 00` | `jmp    0x4108d6` |
| `0x4108bd` | `8b bb b8 30 00 00` | `mov    0x30b8(%ebx),%edi` |
| `0x4108c3` | `81 c7 18 00 00 00` | `add    $0x18,%edi` |
| `0x4108c9` | `8b 07` | `mov    (%edi),%eax` |
| `0x4108cb` | `89 83 10 30 00 00` | `mov    %eax,0x3010(%ebx)` |
| `0x4108d1` | `e9 e2 1c 00 00` | `jmp    0x4125b8` |
| `0x4108d6` | `8b bb 14 30 00 00` | `mov    0x3014(%ebx),%edi` |
| `0x4108dc` | `01 cf` | `add    %ecx,%edi` |
| `0x4108de` | `89 07` | `mov    %eax,(%edi)` |
| `0x4108e0` | `8b 93 d4 30 00 00` | `mov    0x30d4(%ebx),%edx` |
| `0x4108e6` | `42` | `inc    %edx` |
| `0x4108e7` | `89 93 d4 30 00 00` | `mov    %edx,0x30d4(%ebx)` |
| `0x4108ed` | `e9 35 ff ff ff` | `jmp    0x410827` |
| `0x4108f2` | `c3` | `ret` |
| `0x4108f3` | `8d 8b 00 31 00 00` | `lea    0x3100(%ebx),%ecx` |
| `0x4108f9` | `ba 10 00 00 00` | `mov    $0x10,%edx` |
| `0x4108fe` | `8a 07` | `mov    (%edi),%al` |
| `0x410900` | `88 01` | `mov    %al,(%ecx)` |
| `0x410902` | `47` | `inc    %edi` |
| `0x410903` | `41` | `inc    %ecx` |
| `0x410904` | `4a` | `dec    %edx` |
| `0x410905` | `0f 85 f3 ff ff ff` | `jne    0x4108fe` |
| `0x41090b` | `c3` | `ret` |
| `0x41090c` | `89 93 a8 30 00 00` | `mov    %edx,0x30a8(%ebx)` |
| `0x410912` | `8d bb 00 31 00 00` | `lea    0x3100(%ebx),%edi` |
| `0x410918` | `b9 14 00 00 00` | `mov    $0x14,%ecx` |
| `0x41091d` | `31 d2` | `xor    %edx,%edx` |
| `0x41091f` | `88 17` | `mov    %dl,(%edi)` |
| `0x410921` | `47` | `inc    %edi` |
| `0x410922` | `49` | `dec    %ecx` |
| `0x410923` | `0f 85 f6 ff ff ff` | `jne    0x41091f` |
| `0x410929` | `8d bb 00 31 00 00` | `lea    0x3100(%ebx),%edi` |
| `0x41092f` | `b9 4c 00 00 00` | `mov    $0x4c,%ecx` |
| `0x410934` | `88 0f` | `mov    %cl,(%edi)` |
| `0x410936` | `81 c0 30 00 00 00` | `add    $0x30,%eax` |
| `0x41093c` | `47` | `inc    %edi` |
| `0x41093d` | `88 07` | `mov    %al,(%edi)` |
| `0x41093f` | `b9 5f 00 00 00` | `mov    $0x5f,%ecx` |
| `0x410944` | `47` | `inc    %edi` |
| `0x410945` | `88 0f` | `mov    %cl,(%edi)` |
| `0x410947` | `8d bb 34 31 00 00` | `lea    0x3134(%ebx),%edi` |
| `0x41094d` | `81 c7 0c 00 00 00` | `add    $0xc,%edi` |
| `0x410953` | `8b 83 a8 30 00 00` | `mov    0x30a8(%ebx),%eax` |
| `0x410959` | `b9 0a 00 00 00` | `mov    $0xa,%ecx` |
| `0x41095e` | `31 d2` | `xor    %edx,%edx` |
| `0x410960` | `f7 f1` | `div    %ecx` |
| `0x410962` | `81 c2 30 00 00 00` | `add    $0x30,%edx` |
| `0x410968` | `4f` | `dec    %edi` |
| `0x410969` | `88 17` | `mov    %dl,(%edi)` |
| `0x41096b` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410971` | `0f 85 e7 ff ff ff` | `jne    0x41095e` |
| `0x410977` | `8d 8b 00 31 00 00` | `lea    0x3100(%ebx),%ecx` |
| `0x41097d` | `81 c1 03 00 00 00` | `add    $0x3,%ecx` |
| `0x410983` | `8d 93 34 31 00 00` | `lea    0x3134(%ebx),%edx` |
| `0x410989` | `81 c2 0c 00 00 00` | `add    $0xc,%edx` |
| `0x41098f` | `39 d7` | `cmp    %edx,%edi` |
| `0x410991` | `0f 83 0b 00 00 00` | `jae    0x4109a2` |
| `0x410997` | `8a 07` | `mov    (%edi),%al` |
| `0x410999` | `88 01` | `mov    %al,(%ecx)` |
| `0x41099b` | `47` | `inc    %edi` |
| `0x41099c` | `41` | `inc    %ecx` |
| `0x41099d` | `e9 ed ff ff ff` | `jmp    0x41098f` |
| `0x4109a2` | `c3` | `ret` |
| `0x4109a3` | `e8 95 f8 ff ff` | `call   0x41023d` |
| `0x4109a8` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x4109ab` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x4109b1` | `0f 84 27 00 00 00` | `je     0x4109de` |
| `0x4109b7` | `81 f8 0a 00 00 00` | `cmp    $0xa,%eax` |
| `0x4109bd` | `0f 84 1b 00 00 00` | `je     0x4109de` |
| `0x4109c3` | `81 f8 0d 00 00 00` | `cmp    $0xd,%eax` |
| `0x4109c9` | `0f 84 0f 00 00 00` | `je     0x4109de` |
| `0x4109cf` | `81 f8 23 00 00 00` | `cmp    $0x23,%eax` |
| `0x4109d5` | `0f 84 03 00 00 00` | `je     0x4109de` |
| `0x4109db` | `31 c0` | `xor    %eax,%eax` |
| `0x4109dd` | `c3` | `ret` |
| `0x4109de` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x4109e3` | `c3` | `ret` |
| `0x4109e4` | `31 c0` | `xor    %eax,%eax` |
| `0x4109e6` | `89 83 30 30 00 00` | `mov    %eax,0x3030(%ebx)` |
| `0x4109ec` | `89 83 34 30 00 00` | `mov    %eax,0x3034(%ebx)` |
| `0x4109f2` | `89 83 38 30 00 00` | `mov    %eax,0x3038(%ebx)` |
| `0x4109f8` | `89 83 3c 30 00 00` | `mov    %eax,0x303c(%ebx)` |
| `0x4109fe` | `89 83 40 30 00 00` | `mov    %eax,0x3040(%ebx)` |
| `0x410a04` | `89 83 44 30 00 00` | `mov    %eax,0x3044(%ebx)` |
| `0x410a0a` | `89 83 58 30 00 00` | `mov    %eax,0x3058(%ebx)` |
| `0x410a10` | `89 83 5c 30 00 00` | `mov    %eax,0x305c(%ebx)` |
| `0x410a16` | `89 83 60 30 00 00` | `mov    %eax,0x3060(%ebx)` |
| `0x410a1c` | `b8 00 00 01 00` | `mov    $0x10000,%eax` |
| `0x410a21` | `89 83 50 30 00 00` | `mov    %eax,0x3050(%ebx)` |
| `0x410a27` | `b8 00 30 00 00` | `mov    $0x3000,%eax` |
| `0x410a2c` | `89 83 54 30 00 00` | `mov    %eax,0x3054(%ebx)` |
| `0x410a32` | `b8 e8 00 00 00` | `mov    $0xe8,%eax` |
| `0x410a37` | `e8 e0 f6 ff ff` | `call   0x41011c` |
| `0x410a3c` | `31 c0` | `xor    %eax,%eax` |
| `0x410a3e` | `e8 d9 f6 ff ff` | `call   0x41011c` |
| `0x410a43` | `e8 d4 f6 ff ff` | `call   0x41011c` |
| `0x410a48` | `e8 cf f6 ff ff` | `call   0x41011c` |
| `0x410a4d` | `e8 ca f6 ff ff` | `call   0x41011c` |
| `0x410a52` | `b8 5b 00 00 00` | `mov    $0x5b,%eax` |
| `0x410a57` | `e8 c0 f6 ff ff` | `call   0x41011c` |
| `0x410a5c` | `b8 81 00 00 00` | `mov    $0x81,%eax` |
| `0x410a61` | `e8 b6 f6 ff ff` | `call   0x41011c` |
| `0x410a66` | `b8 eb 00 00 00` | `mov    $0xeb,%eax` |
| `0x410a6b` | `e8 ac f6 ff ff` | `call   0x41011c` |
| `0x410a70` | `b8 05 00 00 00` | `mov    $0x5,%eax` |
| `0x410a75` | `e8 a2 f6 ff ff` | `call   0x41011c` |
| `0x410a7a` | `31 c0` | `xor    %eax,%eax` |
| `0x410a7c` | `e8 9b f6 ff ff` | `call   0x41011c` |
| `0x410a81` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x410a86` | `e8 91 f6 ff ff` | `call   0x41011c` |
| `0x410a8b` | `31 c0` | `xor    %eax,%eax` |
| `0x410a8d` | `e8 8a f6 ff ff` | `call   0x41011c` |
| `0x410a92` | `e8 0c ff ff ff` | `call   0x4109a3` |
| `0x410a97` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410a9d` | `0f 84 1a 00 00 00` | `je     0x410abd` |
| `0x410aa3` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x410aa6` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410aac` | `0f 84 0a 00 00 00` | `je     0x410abc` |
| `0x410ab2` | `e8 c3 f7 ff ff` | `call   0x41027a` |
| `0x410ab7` | `e9 d6 ff ff ff` | `jmp    0x410a92` |
| `0x410abc` | `c3` | `ret` |
| `0x410abd` | `8b 83 60 30 00 00` | `mov    0x3060(%ebx),%eax` |
| `0x410ac3` | `89 83 64 30 00 00` | `mov    %eax,0x3064(%ebx)` |
| `0x410ac9` | `31 c0` | `xor    %eax,%eax` |
| `0x410acb` | `89 83 60 30 00 00` | `mov    %eax,0x3060(%ebx)` |
| `0x410ad1` | `e8 ce f7 ff ff` | `call   0x4102a4` |
| `0x410ad6` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410adc` | `0f 84 5f 1a 00 00` | `je     0x412541` |
| `0x410ae2` | `e8 56 f7 ff ff` | `call   0x41023d` |
| `0x410ae7` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x410aea` | `81 f8 3a 00 00 00` | `cmp    $0x3a,%eax` |
| `0x410af0` | `0f 84 ad 00 00 00` | `je     0x410ba3` |
| `0x410af6` | `8d bb 44 31 00 00` | `lea    0x3144(%ebx),%edi` |
| `0x410afc` | `e8 0a fa ff ff` | `call   0x41050b` |
| `0x410b01` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410b07` | `0f 85 02 01 00 00` | `jne    0x410c0f` |
| `0x410b0d` | `8d bb 49 31 00 00` | `lea    0x3149(%ebx),%edi` |
| `0x410b13` | `e8 f3 f9 ff ff` | `call   0x41050b` |
| `0x410b18` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410b1e` | `0f 85 d0 01 00 00` | `jne    0x410cf4` |
| `0x410b24` | `8d bb 4f 31 00 00` | `lea    0x314f(%ebx),%edi` |
| `0x410b2a` | `e8 dc f9 ff ff` | `call   0x41050b` |
| `0x410b2f` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410b35` | `0f 85 f1 01 00 00` | `jne    0x410d2c` |
| `0x410b3b` | `8d bb 54 31 00 00` | `lea    0x3154(%ebx),%edi` |
| `0x410b41` | `e8 c5 f9 ff ff` | `call   0x41050b` |
| `0x410b46` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410b4c` | `0f 85 ea 01 00 00` | `jne    0x410d3c` |
| `0x410b52` | `8d bb 59 31 00 00` | `lea    0x3159(%ebx),%edi` |
| `0x410b58` | `e8 ae f9 ff ff` | `call   0x41050b` |
| `0x410b5d` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410b63` | `0f 85 e3 01 00 00` | `jne    0x410d4c` |
| `0x410b69` | `8d bb e2 31 00 00` | `lea    0x31e2(%ebx),%edi` |
| `0x410b6f` | `e8 97 f9 ff ff` | `call   0x41050b` |
| `0x410b74` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410b7a` | `0f 85 b0 00 00 00` | `jne    0x410c30` |
| `0x410b80` | `8b 83 40 30 00 00` | `mov    0x3040(%ebx),%eax` |
| `0x410b86` | `81 f8 01 00 00 00` | `cmp    $0x1,%eax` |
| `0x410b8c` | `0f 84 2d 03 00 00` | `je     0x410ebf` |
| `0x410b92` | `81 f8 02 00 00 00` | `cmp    $0x2,%eax` |
| `0x410b98` | `0f 84 d6 01 00 00` | `je     0x410d74` |
| `0x410b9e` | `e9 9e 19 00 00` | `jmp    0x412541` |
| `0x410ba3` | `8d bb 00 31 00 00` | `lea    0x3100(%ebx),%edi` |
| `0x410ba9` | `0f b6 07` | `movzbl (%edi),%eax` |
| `0x410bac` | `81 f8 30 00 00 00` | `cmp    $0x30,%eax` |
| `0x410bb2` | `0f 82 3b 00 00 00` | `jb     0x410bf3` |
| `0x410bb8` | `81 f8 39 00 00 00` | `cmp    $0x39,%eax` |
| `0x410bbe` | `0f 87 2f 00 00 00` | `ja     0x410bf3` |
| `0x410bc4` | `47` | `inc    %edi` |
| `0x410bc5` | `0f b6 17` | `movzbl (%edi),%edx` |
| `0x410bc8` | `4f` | `dec    %edi` |
| `0x410bc9` | `81 fa 00 00 00 00` | `cmp    $0x0,%edx` |
| `0x410bcf` | `0f 85 1e 00 00 00` | `jne    0x410bf3` |
| `0x410bd5` | `81 e8 30 00 00 00` | `sub    $0x30,%eax` |
| `0x410bdb` | `69 d0 04 00 00 00` | `imul   $0x4,%eax,%edx` |
| `0x410be1` | `8d 8b d8 30 00 00` | `lea    0x30d8(%ebx),%ecx` |
| `0x410be7` | `01 d1` | `add    %edx,%ecx` |
| `0x410be9` | `8b 11` | `mov    (%ecx),%edx` |
| `0x410beb` | `42` | `inc    %edx` |
| `0x410bec` | `89 11` | `mov    %edx,(%ecx)` |
| `0x410bee` | `e8 19 fd ff ff` | `call   0x41090c` |
| `0x410bf3` | `e8 d0 f9 ff ff` | `call   0x4105c8` |
| `0x410bf8` | `46` | `inc    %esi` |
| `0x410bf9` | `e8 a5 fd ff ff` | `call   0x4109a3` |
| `0x410bfe` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410c04` | `0f 84 b3 fe ff ff` | `je     0x410abd` |
| `0x410c0a` | `e9 4a 01 00 00` | `jmp    0x410d59` |
| `0x410c0f` | `e8 90 f6 ff ff` | `call   0x4102a4` |
| `0x410c14` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410c1a` | `0f 84 10 19 00 00` | `je     0x412530` |
| `0x410c20` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x410c25` | `89 83 60 30 00 00` | `mov    %eax,0x3060(%ebx)` |
| `0x410c2b` | `e9 29 01 00 00` | `jmp    0x410d59` |
| `0x410c30` | `8b 83 58 30 00 00` | `mov    0x3058(%ebx),%eax` |
| `0x410c36` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410c3c` | `0f 84 05 00 00 00` | `je     0x410c47` |
| `0x410c42` | `e9 82 19 00 00` | `jmp    0x4125c9` |
| `0x410c47` | `8b 83 64 30 00 00` | `mov    0x3064(%ebx),%eax` |
| `0x410c4d` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410c53` | `0f 85 05 00 00 00` | `jne    0x410c5e` |
| `0x410c59` | `e9 7c 19 00 00` | `jmp    0x4125da` |
| `0x410c5e` | `e8 da f5 ff ff` | `call   0x41023d` |
| `0x410c63` | `e8 3c f6 ff ff` | `call   0x4102a4` |
| `0x410c68` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410c6e` | `0f 84 77 19 00 00` | `je     0x4125eb` |
| `0x410c74` | `8d bb e9 31 00 00` | `lea    0x31e9(%ebx),%edi` |
| `0x410c7a` | `e8 8c f8 ff ff` | `call   0x41050b` |
| `0x410c7f` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410c85` | `0f 84 26 00 00 00` | `je     0x410cb1` |
| `0x410c8b` | `b8 00 00 01 00` | `mov    $0x10000,%eax` |
| `0x410c90` | `89 83 50 30 00 00` | `mov    %eax,0x3050(%ebx)` |
| `0x410c96` | `b8 00 30 00 00` | `mov    $0x3000,%eax` |
| `0x410c9b` | `89 83 54 30 00 00` | `mov    %eax,0x3054(%ebx)` |
| `0x410ca1` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x410ca6` | `89 83 58 30 00 00` | `mov    %eax,0x3058(%ebx)` |
| `0x410cac` | `e9 a8 00 00 00` | `jmp    0x410d59` |
| `0x410cb1` | `8d bb ee 31 00 00` | `lea    0x31ee(%ebx),%edi` |
| `0x410cb7` | `e8 4f f8 ff ff` | `call   0x41050b` |
| `0x410cbc` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410cc2` | `0f 84 23 19 00 00` | `je     0x4125eb` |
| `0x410cc8` | `b8 00 10 00 00` | `mov    $0x1000,%eax` |
| `0x410ccd` | `89 83 50 30 00 00` | `mov    %eax,0x3050(%ebx)` |
| `0x410cd3` | `b8 00 50 00 00` | `mov    $0x5000,%eax` |
| `0x410cd8` | `89 83 54 30 00 00` | `mov    %eax,0x3054(%ebx)` |
| `0x410cde` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x410ce3` | `89 83 58 30 00 00` | `mov    %eax,0x3058(%ebx)` |
| `0x410ce9` | `89 83 5c 30 00 00` | `mov    %eax,0x305c(%ebx)` |
| `0x410cef` | `e9 65 00 00 00` | `jmp    0x410d59` |
| `0x410cf4` | `e8 ab f5 ff ff` | `call   0x4102a4` |
| `0x410cf9` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410cff` | `0f 84 2b 18 00 00` | `je     0x412530` |
| `0x410d05` | `8d bb 24 31 00 00` | `lea    0x3124(%ebx),%edi` |
| `0x410d0b` | `e8 86 f8 ff ff` | `call   0x410596` |
| `0x410d10` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x410d15` | `89 83 44 30 00 00` | `mov    %eax,0x3044(%ebx)` |
| `0x410d1b` | `8b 83 10 30 00 00` | `mov    0x3010(%ebx),%eax` |
| `0x410d21` | `89 83 48 30 00 00` | `mov    %eax,0x3048(%ebx)` |
| `0x410d27` | `e9 2d 00 00 00` | `jmp    0x410d59` |
| `0x410d2c` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x410d31` | `89 83 40 30 00 00` | `mov    %eax,0x3040(%ebx)` |
| `0x410d37` | `e9 1d 00 00 00` | `jmp    0x410d59` |
| `0x410d3c` | `b8 02 00 00 00` | `mov    $0x2,%eax` |
| `0x410d41` | `89 83 40 30 00 00` | `mov    %eax,0x3040(%ebx)` |
| `0x410d47` | `e9 0d 00 00 00` | `jmp    0x410d59` |
| `0x410d4c` | `31 c0` | `xor    %eax,%eax` |
| `0x410d4e` | `89 83 40 30 00 00` | `mov    %eax,0x3040(%ebx)` |
| `0x410d54` | `e9 00 00 00 00` | `jmp    0x410d59` |
| `0x410d59` | `e8 45 fc ff ff` | `call   0x4109a3` |
| `0x410d5e` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410d64` | `0f 84 d7 17 00 00` | `je     0x412541` |
| `0x410d6a` | `e8 0b f5 ff ff` | `call   0x41027a` |
| `0x410d6f` | `e9 1e fd ff ff` | `jmp    0x410a92` |
| `0x410d74` | `8d bb 5d 31 00 00` | `lea    0x315d(%ebx),%edi` |
| `0x410d7a` | `e8 8c f7 ff ff` | `call   0x41050b` |
| `0x410d7f` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410d85` | `0f 85 82 00 00 00` | `jne    0x410e0d` |
| `0x410d8b` | `8d bb 63 31 00 00` | `lea    0x3163(%ebx),%edi` |
| `0x410d91` | `e8 75 f7 ff ff` | `call   0x41050b` |
| `0x410d96` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410d9c` | `0f 85 5c 00 00 00` | `jne    0x410dfe` |
| `0x410da2` | `8d bb dd 31 00 00` | `lea    0x31dd(%ebx),%edi` |
| `0x410da8` | `e8 5e f7 ff ff` | `call   0x41050b` |
| `0x410dad` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410db3` | `0f 85 05 00 00 00` | `jne    0x410dbe` |
| `0x410db9` | `e9 83 17 00 00` | `jmp    0x412541` |
| `0x410dbe` | `e8 81 f5 ff ff` | `call   0x410344` |
| `0x410dc3` | `89 83 a8 30 00 00` | `mov    %eax,0x30a8(%ebx)` |
| `0x410dc9` | `8b 8b a8 30 00 00` | `mov    0x30a8(%ebx),%ecx` |
| `0x410dcf` | `81 f9 00 00 00 00` | `cmp    $0x0,%ecx` |
| `0x410dd5` | `0f 84 1e 00 00 00` | `je     0x410df9` |
| `0x410ddb` | `31 c0` | `xor    %eax,%eax` |
| `0x410ddd` | `e8 87 f3 ff ff` | `call   0x410169` |
| `0x410de2` | `8b 8b a8 30 00 00` | `mov    0x30a8(%ebx),%ecx` |
| `0x410de8` | `81 e9 01 00 00 00` | `sub    $0x1,%ecx` |
| `0x410dee` | `89 8b a8 30 00 00` | `mov    %ecx,0x30a8(%ebx)` |
| `0x410df4` | `e9 d0 ff ff ff` | `jmp    0x410dc9` |
| `0x410df9` | `e9 5b ff ff ff` | `jmp    0x410d59` |
| `0x410dfe` | `e8 41 f5 ff ff` | `call   0x410344` |
| `0x410e03` | `e8 85 f3 ff ff` | `call   0x41018d` |
| `0x410e08` | `e9 4c ff ff ff` | `jmp    0x410d59` |
| `0x410e0d` | `e8 2b f4 ff ff` | `call   0x41023d` |
| `0x410e12` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x410e15` | `81 f8 22 00 00 00` | `cmp    $0x22,%eax` |
| `0x410e1b` | `0f 84 05 00 00 00` | `je     0x410e26` |
| `0x410e21` | `e9 e8 16 00 00` | `jmp    0x41250e` |
| `0x410e26` | `46` | `inc    %esi` |
| `0x410e27` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x410e2a` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410e30` | `0f 84 2d 17 00 00` | `je     0x412563` |
| `0x410e36` | `81 f8 0a 00 00 00` | `cmp    $0xa,%eax` |
| `0x410e3c` | `0f 84 21 17 00 00` | `je     0x412563` |
| `0x410e42` | `81 f8 22 00 00 00` | `cmp    $0x22,%eax` |
| `0x410e48` | `0f 84 6b 00 00 00` | `je     0x410eb9` |
| `0x410e4e` | `81 f8 5c 00 00 00` | `cmp    $0x5c,%eax` |
| `0x410e54` | `0f 85 54 00 00 00` | `jne    0x410eae` |
| `0x410e5a` | `46` | `inc    %esi` |
| `0x410e5b` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x410e5e` | `81 f8 6e 00 00 00` | `cmp    $0x6e,%eax` |
| `0x410e64` | `0f 85 0a 00 00 00` | `jne    0x410e74` |
| `0x410e6a` | `b8 0a 00 00 00` | `mov    $0xa,%eax` |
| `0x410e6f` | `e9 3a 00 00 00` | `jmp    0x410eae` |
| `0x410e74` | `81 f8 72 00 00 00` | `cmp    $0x72,%eax` |
| `0x410e7a` | `0f 85 0a 00 00 00` | `jne    0x410e8a` |
| `0x410e80` | `b8 0d 00 00 00` | `mov    $0xd,%eax` |
| `0x410e85` | `e9 24 00 00 00` | `jmp    0x410eae` |
| `0x410e8a` | `81 f8 74 00 00 00` | `cmp    $0x74,%eax` |
| `0x410e90` | `0f 85 0a 00 00 00` | `jne    0x410ea0` |
| `0x410e96` | `b8 09 00 00 00` | `mov    $0x9,%eax` |
| `0x410e9b` | `e9 0e 00 00 00` | `jmp    0x410eae` |
| `0x410ea0` | `81 f8 30 00 00 00` | `cmp    $0x30,%eax` |
| `0x410ea6` | `0f 85 02 00 00 00` | `jne    0x410eae` |
| `0x410eac` | `31 c0` | `xor    %eax,%eax` |
| `0x410eae` | `e8 b6 f2 ff ff` | `call   0x410169` |
| `0x410eb3` | `46` | `inc    %esi` |
| `0x410eb4` | `e9 6e ff ff ff` | `jmp    0x410e27` |
| `0x410eb9` | `46` | `inc    %esi` |
| `0x410eba` | `e9 9a fe ff ff` | `jmp    0x410d59` |
| `0x410ebf` | `8d bb 69 31 00 00` | `lea    0x3169(%ebx),%edi` |
| `0x410ec5` | `e8 41 f6 ff ff` | `call   0x41050b` |
| `0x410eca` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410ed0` | `0f 84 0a 00 00 00` | `je     0x410ee0` |
| `0x410ed6` | `e8 d6 07 00 00` | `call   0x4116b1` |
| `0x410edb` | `e9 79 fe ff ff` | `jmp    0x410d59` |
| `0x410ee0` | `8d bb 6e 31 00 00` | `lea    0x316e(%ebx),%edi` |
| `0x410ee6` | `e8 20 f6 ff ff` | `call   0x41050b` |
| `0x410eeb` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410ef1` | `0f 84 0a 00 00 00` | `je     0x410f01` |
| `0x410ef7` | `e8 1b 08 00 00` | `call   0x411717` |
| `0x410efc` | `e9 58 fe ff ff` | `jmp    0x410d59` |
| `0x410f01` | `8d bb 72 31 00 00` | `lea    0x3172(%ebx),%edi` |
| `0x410f07` | `e8 ff f5 ff ff` | `call   0x41050b` |
| `0x410f0c` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410f12` | `0f 84 0a 00 00 00` | `je     0x410f22` |
| `0x410f18` | `e8 17 08 00 00` | `call   0x411734` |
| `0x410f1d` | `e9 37 fe ff ff` | `jmp    0x410d59` |
| `0x410f22` | `8d bb 76 31 00 00` | `lea    0x3176(%ebx),%edi` |
| `0x410f28` | `e8 de f5 ff ff` | `call   0x41050b` |
| `0x410f2d` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410f33` | `0f 84 0a 00 00 00` | `je     0x410f43` |
| `0x410f39` | `e8 95 0d 00 00` | `call   0x411cd3` |
| `0x410f3e` | `e9 16 fe ff ff` | `jmp    0x410d59` |
| `0x410f43` | `8d bb 7a 31 00 00` | `lea    0x317a(%ebx),%edi` |
| `0x410f49` | `e8 bd f5 ff ff` | `call   0x41050b` |
| `0x410f4e` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410f54` | `0f 84 0a 00 00 00` | `je     0x410f64` |
| `0x410f5a` | `e8 1f 0e 00 00` | `call   0x411d7e` |
| `0x410f5f` | `e9 f5 fd ff ff` | `jmp    0x410d59` |
| `0x410f64` | `8d bb 7f 31 00 00` | `lea    0x317f(%ebx),%edi` |
| `0x410f6a` | `e8 9c f5 ff ff` | `call   0x41050b` |
| `0x410f6f` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410f75` | `0f 84 0f 00 00 00` | `je     0x410f8a` |
| `0x410f7b` | `b8 c3 00 00 00` | `mov    $0xc3,%eax` |
| `0x410f80` | `e8 97 f1 ff ff` | `call   0x41011c` |
| `0x410f85` | `e9 cf fd ff ff` | `jmp    0x410d59` |
| `0x410f8a` | `8d bb 83 31 00 00` | `lea    0x3183(%ebx),%edi` |
| `0x410f90` | `e8 76 f5 ff ff` | `call   0x41050b` |
| `0x410f95` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410f9b` | `0f 84 0a 00 00 00` | `je     0x410fab` |
| `0x410fa1` | `e8 65 04 00 00` | `call   0x41140b` |
| `0x410fa6` | `e9 ae fd ff ff` | `jmp    0x410d59` |
| `0x410fab` | `8d bb 87 31 00 00` | `lea    0x3187(%ebx),%edi` |
| `0x410fb1` | `e8 55 f5 ff ff` | `call   0x41050b` |
| `0x410fb6` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410fbc` | `0f 84 1d 00 00 00` | `je     0x410fdf` |
| `0x410fc2` | `31 c0` | `xor    %eax,%eax` |
| `0x410fc4` | `89 83 88 30 00 00` | `mov    %eax,0x3088(%ebx)` |
| `0x410fca` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x410fcf` | `89 83 8c 30 00 00` | `mov    %eax,0x308c(%ebx)` |
| `0x410fd5` | `e8 ee 04 00 00` | `call   0x4114c8` |
| `0x410fda` | `e9 7a fd ff ff` | `jmp    0x410d59` |
| `0x410fdf` | `8d bb 8b 31 00 00` | `lea    0x318b(%ebx),%edi` |
| `0x410fe5` | `e8 21 f5 ff ff` | `call   0x41050b` |
| `0x410fea` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x410ff0` | `0f 84 20 00 00 00` | `je     0x411016` |
| `0x410ff6` | `b8 05 00 00 00` | `mov    $0x5,%eax` |
| `0x410ffb` | `89 83 88 30 00 00` | `mov    %eax,0x3088(%ebx)` |
| `0x411001` | `b8 29 00 00 00` | `mov    $0x29,%eax` |
| `0x411006` | `89 83 8c 30 00 00` | `mov    %eax,0x308c(%ebx)` |
| `0x41100c` | `e8 b7 04 00 00` | `call   0x4114c8` |
| `0x411011` | `e9 43 fd ff ff` | `jmp    0x410d59` |
| `0x411016` | `8d bb 8f 31 00 00` | `lea    0x318f(%ebx),%edi` |
| `0x41101c` | `e8 ea f4 ff ff` | `call   0x41050b` |
| `0x411021` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411027` | `0f 84 20 00 00 00` | `je     0x41104d` |
| `0x41102d` | `b8 07 00 00 00` | `mov    $0x7,%eax` |
| `0x411032` | `89 83 88 30 00 00` | `mov    %eax,0x3088(%ebx)` |
| `0x411038` | `b8 39 00 00 00` | `mov    $0x39,%eax` |
| `0x41103d` | `89 83 8c 30 00 00` | `mov    %eax,0x308c(%ebx)` |
| `0x411043` | `e8 3a 05 00 00` | `call   0x411582` |
| `0x411048` | `e9 0c fd ff ff` | `jmp    0x410d59` |
| `0x41104d` | `8d bb 93 31 00 00` | `lea    0x3193(%ebx),%edi` |
| `0x411053` | `e8 b3 f4 ff ff` | `call   0x41050b` |
| `0x411058` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x41105e` | `0f 84 21 00 00 00` | `je     0x411085` |
| `0x411064` | `e8 14 f4 ff ff` | `call   0x41047d` |
| `0x411069` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x41106f` | `0f 84 99 14 00 00` | `je     0x41250e` |
| `0x411075` | `81 c0 40 00 00 00` | `add    $0x40,%eax` |
| `0x41107b` | `e8 9c f0 ff ff` | `call   0x41011c` |
| `0x411080` | `e9 d4 fc ff ff` | `jmp    0x410d59` |
| `0x411085` | `8d bb 97 31 00 00` | `lea    0x3197(%ebx),%edi` |
| `0x41108b` | `e8 7b f4 ff ff` | `call   0x41050b` |
| `0x411090` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411096` | `0f 84 0a 00 00 00` | `je     0x4110a6` |
| `0x41109c` | `e8 4c 05 00 00` | `call   0x4115ed` |
| `0x4110a1` | `e9 b3 fc ff ff` | `jmp    0x410d59` |
| `0x4110a6` | `8d bb 9c 31 00 00` | `lea    0x319c(%ebx),%edi` |
| `0x4110ac` | `e8 5a f4 ff ff` | `call   0x41050b` |
| `0x4110b1` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x4110b7` | `0f 84 2e 00 00 00` | `je     0x4110eb` |
| `0x4110bd` | `e8 e2 f1 ff ff` | `call   0x4102a4` |
| `0x4110c2` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x4110c8` | `0f 84 62 14 00 00` | `je     0x412530` |
| `0x4110ce` | `b8 e9 00 00 00` | `mov    $0xe9,%eax` |
| `0x4110d3` | `e8 44 f0 ff ff` | `call   0x41011c` |
| `0x4110d8` | `31 c0` | `xor    %eax,%eax` |
| `0x4110da` | `e8 cc f6 ff ff` | `call   0x4107ab` |
| `0x4110df` | `31 c0` | `xor    %eax,%eax` |
| `0x4110e1` | `e8 5a f0 ff ff` | `call   0x410140` |
| `0x4110e6` | `e9 6e fc ff ff` | `jmp    0x410d59` |
| `0x4110eb` | `8d bb a0 31 00 00` | `lea    0x31a0(%ebx),%edi` |
| `0x4110f1` | `e8 15 f4 ff ff` | `call   0x41050b` |
| `0x4110f6` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x4110fc` | `0f 84 0f 00 00 00` | `je     0x411111` |
| `0x411102` | `b8 85 00 00 00` | `mov    $0x85,%eax` |
| `0x411107` | `e8 6a 05 00 00` | `call   0x411676` |
| `0x41110c` | `e9 48 fc ff ff` | `jmp    0x410d59` |
| `0x411111` | `8d bb a4 31 00 00` | `lea    0x31a4(%ebx),%edi` |
| `0x411117` | `e8 ef f3 ff ff` | `call   0x41050b` |
| `0x41111c` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411122` | `0f 84 0f 00 00 00` | `je     0x411137` |
| `0x411128` | `b8 84 00 00 00` | `mov    $0x84,%eax` |
| `0x41112d` | `e8 44 05 00 00` | `call   0x411676` |
| `0x411132` | `e9 22 fc ff ff` | `jmp    0x410d59` |
| `0x411137` | `8d bb a7 31 00 00` | `lea    0x31a7(%ebx),%edi` |
| `0x41113d` | `e8 c9 f3 ff ff` | `call   0x41050b` |
| `0x411142` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411148` | `0f 84 0f 00 00 00` | `je     0x41115d` |
| `0x41114e` | `b8 82 00 00 00` | `mov    $0x82,%eax` |
| `0x411153` | `e8 1e 05 00 00` | `call   0x411676` |
| `0x411158` | `e9 fc fb ff ff` | `jmp    0x410d59` |
| `0x41115d` | `8d bb aa 31 00 00` | `lea    0x31aa(%ebx),%edi` |
| `0x411163` | `e8 a3 f3 ff ff` | `call   0x41050b` |
| `0x411168` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x41116e` | `0f 84 0f 00 00 00` | `je     0x411183` |
| `0x411174` | `b8 86 00 00 00` | `mov    $0x86,%eax` |
| `0x411179` | `e8 f8 04 00 00` | `call   0x411676` |
| `0x41117e` | `e9 d6 fb ff ff` | `jmp    0x410d59` |
| `0x411183` | `8d bb ae 31 00 00` | `lea    0x31ae(%ebx),%edi` |
| `0x411189` | `e8 7d f3 ff ff` | `call   0x41050b` |
| `0x41118e` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411194` | `0f 84 0f 00 00 00` | `je     0x4111a9` |
| `0x41119a` | `b8 87 00 00 00` | `mov    $0x87,%eax` |
| `0x41119f` | `e8 d2 04 00 00` | `call   0x411676` |
| `0x4111a4` | `e9 b0 fb ff ff` | `jmp    0x410d59` |
| `0x4111a9` | `8d bb b1 31 00 00` | `lea    0x31b1(%ebx),%edi` |
| `0x4111af` | `e8 57 f3 ff ff` | `call   0x41050b` |
| `0x4111b4` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x4111ba` | `0f 84 0f 00 00 00` | `je     0x4111cf` |
| `0x4111c0` | `b8 83 00 00 00` | `mov    $0x83,%eax` |
| `0x4111c5` | `e8 ac 04 00 00` | `call   0x411676` |
| `0x4111ca` | `e9 8a fb ff ff` | `jmp    0x410d59` |
| `0x4111cf` | `8d bb b5 31 00 00` | `lea    0x31b5(%ebx),%edi` |
| `0x4111d5` | `e8 31 f3 ff ff` | `call   0x41050b` |
| `0x4111da` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x4111e0` | `0f 84 37 00 00 00` | `je     0x41121d` |
| `0x4111e6` | `e8 92 f2 ff ff` | `call   0x41047d` |
| `0x4111eb` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x4111f1` | `0f 84 17 13 00 00` | `je     0x41250e` |
| `0x4111f7` | `89 83 7c 30 00 00` | `mov    %eax,0x307c(%ebx)` |
| `0x4111fd` | `b8 f7 00 00 00` | `mov    $0xf7,%eax` |
| `0x411202` | `e8 15 ef ff ff` | `call   0x41011c` |
| `0x411207` | `8b 83 7c 30 00 00` | `mov    0x307c(%ebx),%eax` |
| `0x41120d` | `81 c0 f0 00 00 00` | `add    $0xf0,%eax` |
| `0x411213` | `e8 04 ef ff ff` | `call   0x41011c` |
| `0x411218` | `e9 3c fb ff ff` | `jmp    0x410d59` |
| `0x41121d` | `8d bb b9 31 00 00` | `lea    0x31b9(%ebx),%edi` |
| `0x411223` | `e8 e3 f2 ff ff` | `call   0x41050b` |
| `0x411228` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x41122e` | `0f 84 3f 00 00 00` | `je     0x411273` |
| `0x411234` | `e8 44 f2 ff ff` | `call   0x41047d` |
| `0x411239` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x41123f` | `0f 84 c9 12 00 00` | `je     0x41250e` |
| `0x411245` | `89 83 7c 30 00 00` | `mov    %eax,0x307c(%ebx)` |
| `0x41124b` | `e8 0f f0 ff ff` | `call   0x41025f` |
| `0x411250` | `b8 0f 00 00 00` | `mov    $0xf,%eax` |
| `0x411255` | `e8 c2 ee ff ff` | `call   0x41011c` |
| `0x41125a` | `b8 b6 00 00 00` | `mov    $0xb6,%eax` |
| `0x41125f` | `e8 b8 ee ff ff` | `call   0x41011c` |
| `0x411264` | `e8 37 06 00 00` | `call   0x4118a0` |
| `0x411269` | `e8 86 08 00 00` | `call   0x411af4` |
| `0x41126e` | `e9 e6 fa ff ff` | `jmp    0x410d59` |
| `0x411273` | `8d bb bf 31 00 00` | `lea    0x31bf(%ebx),%edi` |
| `0x411279` | `e8 8d f2 ff ff` | `call   0x41050b` |
| `0x41127e` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411284` | `0f 84 21 00 00 00` | `je     0x4112ab` |
| `0x41128a` | `e8 ee f1 ff ff` | `call   0x41047d` |
| `0x41128f` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x411295` | `0f 84 73 12 00 00` | `je     0x41250e` |
| `0x41129b` | `81 c0 48 00 00 00` | `add    $0x48,%eax` |
| `0x4112a1` | `e8 76 ee ff ff` | `call   0x41011c` |
| `0x4112a6` | `e9 ae fa ff ff` | `jmp    0x410d59` |
| `0x4112ab` | `8d bb c3 31 00 00` | `lea    0x31c3(%ebx),%edi` |
| `0x4112b1` | `e8 55 f2 ff ff` | `call   0x41050b` |
| `0x4112b6` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x4112bc` | `0f 84 0f 00 00 00` | `je     0x4112d1` |
| `0x4112c2` | `b8 8c 00 00 00` | `mov    $0x8c,%eax` |
| `0x4112c7` | `e8 aa 03 00 00` | `call   0x411676` |
| `0x4112cc` | `e9 88 fa ff ff` | `jmp    0x410d59` |
| `0x4112d1` | `8d bb c6 31 00 00` | `lea    0x31c6(%ebx),%edi` |
| `0x4112d7` | `e8 2f f2 ff ff` | `call   0x41050b` |
| `0x4112dc` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x4112e2` | `0f 84 0f 00 00 00` | `je     0x4112f7` |
| `0x4112e8` | `b8 8d 00 00 00` | `mov    $0x8d,%eax` |
| `0x4112ed` | `e8 84 03 00 00` | `call   0x411676` |
| `0x4112f2` | `e9 62 fa ff ff` | `jmp    0x410d59` |
| `0x4112f7` | `8d bb ca 31 00 00` | `lea    0x31ca(%ebx),%edi` |
| `0x4112fd` | `e8 09 f2 ff ff` | `call   0x41050b` |
| `0x411302` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411308` | `0f 84 0f 00 00 00` | `je     0x41131d` |
| `0x41130e` | `b8 8e 00 00 00` | `mov    $0x8e,%eax` |
| `0x411313` | `e8 5e 03 00 00` | `call   0x411676` |
| `0x411318` | `e9 3c fa ff ff` | `jmp    0x410d59` |
| `0x41131d` | `8d bb ce 31 00 00` | `lea    0x31ce(%ebx),%edi` |
| `0x411323` | `e8 e3 f1 ff ff` | `call   0x41050b` |
| `0x411328` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x41132e` | `0f 84 20 00 00 00` | `je     0x411354` |
| `0x411334` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x411339` | `89 83 88 30 00 00` | `mov    %eax,0x3088(%ebx)` |
| `0x41133f` | `b8 09 00 00 00` | `mov    $0x9,%eax` |
| `0x411344` | `89 83 8c 30 00 00` | `mov    %eax,0x308c(%ebx)` |
| `0x41134a` | `e8 79 01 00 00` | `call   0x4114c8` |
| `0x41134f` | `e9 05 fa ff ff` | `jmp    0x410d59` |
| `0x411354` | `8d bb d1 31 00 00` | `lea    0x31d1(%ebx),%edi` |
| `0x41135a` | `e8 ac f1 ff ff` | `call   0x41050b` |
| `0x41135f` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411365` | `0f 84 0f 00 00 00` | `je     0x41137a` |
| `0x41136b` | `b8 03 00 00 00` | `mov    $0x3,%eax` |
| `0x411370` | `e8 b1 00 00 00` | `call   0x411426` |
| `0x411375` | `e9 df f9 ff ff` | `jmp    0x410d59` |
| `0x41137a` | `8d bb d5 31 00 00` | `lea    0x31d5(%ebx),%edi` |
| `0x411380` | `e8 86 f1 ff ff` | `call   0x41050b` |
| `0x411385` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x41138b` | `0f 84 0f 00 00 00` | `je     0x4113a0` |
| `0x411391` | `b8 04 00 00 00` | `mov    $0x4,%eax` |
| `0x411396` | `e8 b8 00 00 00` | `call   0x411453` |
| `0x41139b` | `e9 b9 f9 ff ff` | `jmp    0x410d59` |
| `0x4113a0` | `8d bb d9 31 00 00` | `lea    0x31d9(%ebx),%edi` |
| `0x4113a6` | `e8 60 f1 ff ff` | `call   0x41050b` |
| `0x4113ab` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x4113b1` | `0f 84 0f 00 00 00` | `je     0x4113c6` |
| `0x4113b7` | `b8 05 00 00 00` | `mov    $0x5,%eax` |
| `0x4113bc` | `e8 92 00 00 00` | `call   0x411453` |
| `0x4113c1` | `e9 93 f9 ff ff` | `jmp    0x410d59` |
| `0x4113c6` | `e9 87 11 00 00` | `jmp    0x412552` |
| `0x4113cb` | `8b 83 7c 30 00 00` | `mov    0x307c(%ebx),%eax` |
| `0x4113d1` | `69 c0 08 00 00 00` | `imul   $0x8,%eax,%eax` |
| `0x4113d7` | `8b 8b 80 30 00 00` | `mov    0x3080(%ebx),%ecx` |
| `0x4113dd` | `01 c8` | `add    %ecx,%eax` |
| `0x4113df` | `81 c0 c0 00 00 00` | `add    $0xc0,%eax` |
| `0x4113e5` | `e8 32 ed ff ff` | `call   0x41011c` |
| `0x4113ea` | `c3` | `ret` |
| `0x4113eb` | `8b 83 80 30 00 00` | `mov    0x3080(%ebx),%eax` |
| `0x4113f1` | `69 c0 08 00 00 00` | `imul   $0x8,%eax,%eax` |
| `0x4113f7` | `8b 8b 7c 30 00 00` | `mov    0x307c(%ebx),%ecx` |
| `0x4113fd` | `01 c8` | `add    %ecx,%eax` |
| `0x4113ff` | `81 c0 c0 00 00 00` | `add    $0xc0,%eax` |
| `0x411405` | `e8 12 ed ff ff` | `call   0x41011c` |
| `0x41140a` | `c3` | `ret` |
| `0x41140b` | `b8 06 00 00 00` | `mov    $0x6,%eax` |
| `0x411410` | `89 83 88 30 00 00` | `mov    %eax,0x3088(%ebx)` |
| `0x411416` | `b8 31 00 00 00` | `mov    $0x31,%eax` |
| `0x41141b` | `89 83 8c 30 00 00` | `mov    %eax,0x308c(%ebx)` |
| `0x411421` | `e9 a2 00 00 00` | `jmp    0x4114c8` |
| `0x411426` | `89 83 88 30 00 00` | `mov    %eax,0x3088(%ebx)` |
| `0x41142c` | `e8 4c f0 ff ff` | `call   0x41047d` |
| `0x411431` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x411437` | `0f 84 d1 10 00 00` | `je     0x41250e` |
| `0x41143d` | `89 83 7c 30 00 00` | `mov    %eax,0x307c(%ebx)` |
| `0x411443` | `b8 f7 00 00 00` | `mov    $0xf7,%eax` |
| `0x411448` | `e8 cf ec ff ff` | `call   0x41011c` |
| `0x41144d` | `e8 10 01 00 00` | `call   0x411562` |
| `0x411452` | `c3` | `ret` |
| `0x411453` | `89 83 88 30 00 00` | `mov    %eax,0x3088(%ebx)` |
| `0x411459` | `e8 1f f0 ff ff` | `call   0x41047d` |
| `0x41145e` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x411464` | `0f 84 a4 10 00 00` | `je     0x41250e` |
| `0x41146a` | `89 83 7c 30 00 00` | `mov    %eax,0x307c(%ebx)` |
| `0x411470` | `e8 ea ed ff ff` | `call   0x41025f` |
| `0x411475` | `e8 4a f0 ff ff` | `call   0x4104c4` |
| `0x41147a` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x411480` | `0f 84 1c 00 00 00` | `je     0x4114a2` |
| `0x411486` | `81 f8 01 00 00 00` | `cmp    $0x1,%eax` |
| `0x41148c` | `0f 85 7c 10 00 00` | `jne    0x41250e` |
| `0x411492` | `b8 d3 00 00 00` | `mov    $0xd3,%eax` |
| `0x411497` | `e8 80 ec ff ff` | `call   0x41011c` |
| `0x41149c` | `e8 c1 00 00 00` | `call   0x411562` |
| `0x4114a1` | `c3` | `ret` |
| `0x4114a2` | `e8 9d ee ff ff` | `call   0x410344` |
| `0x4114a7` | `89 83 84 30 00 00` | `mov    %eax,0x3084(%ebx)` |
| `0x4114ad` | `b8 c1 00 00 00` | `mov    $0xc1,%eax` |
| `0x4114b2` | `e8 65 ec ff ff` | `call   0x41011c` |
| `0x4114b7` | `e8 a6 00 00 00` | `call   0x411562` |
| `0x4114bc` | `8b 83 84 30 00 00` | `mov    0x3084(%ebx),%eax` |
| `0x4114c2` | `e8 55 ec ff ff` | `call   0x41011c` |
| `0x4114c7` | `c3` | `ret` |
| `0x4114c8` | `e8 b0 ef ff ff` | `call   0x41047d` |
| `0x4114cd` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x4114d3` | `0f 84 35 10 00 00` | `je     0x41250e` |
| `0x4114d9` | `89 83 7c 30 00 00` | `mov    %eax,0x307c(%ebx)` |
| `0x4114df` | `e8 7b ed ff ff` | `call   0x41025f` |
| `0x4114e4` | `e8 94 ef ff ff` | `call   0x41047d` |
| `0x4114e9` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x4114ef` | `0f 84 17 00 00 00` | `je     0x41150c` |
| `0x4114f5` | `89 83 80 30 00 00` | `mov    %eax,0x3080(%ebx)` |
| `0x4114fb` | `8b 83 8c 30 00 00` | `mov    0x308c(%ebx),%eax` |
| `0x411501` | `e8 16 ec ff ff` | `call   0x41011c` |
| `0x411506` | `e8 e0 fe ff ff` | `call   0x4113eb` |
| `0x41150b` | `c3` | `ret` |
| `0x41150c` | `e8 2c ed ff ff` | `call   0x41023d` |
| `0x411511` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x411514` | `81 f8 5b 00 00 00` | `cmp    $0x5b,%eax` |
| `0x41151a` | `0f 85 1c 00 00 00` | `jne    0x41153c` |
| `0x411520` | `e8 7b 03 00 00` | `call   0x4118a0` |
| `0x411525` | `8b 83 8c 30 00 00` | `mov    0x308c(%ebx),%eax` |
| `0x41152b` | `81 c0 02 00 00 00` | `add    $0x2,%eax` |
| `0x411531` | `e8 e6 eb ff ff` | `call   0x41011c` |
| `0x411536` | `e8 b9 05 00 00` | `call   0x411af4` |
| `0x41153b` | `c3` | `ret` |
| `0x41153c` | `e8 03 ee ff ff` | `call   0x410344` |
| `0x411541` | `89 83 84 30 00 00` | `mov    %eax,0x3084(%ebx)` |
| `0x411547` | `b8 81 00 00 00` | `mov    $0x81,%eax` |
| `0x41154c` | `e8 cb eb ff ff` | `call   0x41011c` |
| `0x411551` | `e8 0c 00 00 00` | `call   0x411562` |
| `0x411556` | `8b 83 84 30 00 00` | `mov    0x3084(%ebx),%eax` |
| `0x41155c` | `e8 df eb ff ff` | `call   0x410140` |
| `0x411561` | `c3` | `ret` |
| `0x411562` | `8b 83 88 30 00 00` | `mov    0x3088(%ebx),%eax` |
| `0x411568` | `69 c0 08 00 00 00` | `imul   $0x8,%eax,%eax` |
| `0x41156e` | `8b 8b 7c 30 00 00` | `mov    0x307c(%ebx),%ecx` |
| `0x411574` | `01 c8` | `add    %ecx,%eax` |
| `0x411576` | `81 c0 c0 00 00 00` | `add    $0xc0,%eax` |
| `0x41157c` | `e8 9b eb ff ff` | `call   0x41011c` |
| `0x411581` | `c3` | `ret` |
| `0x411582` | `e8 3d ef ff ff` | `call   0x4104c4` |
| `0x411587` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x41158d` | `0f 84 35 ff ff ff` | `je     0x4114c8` |
| `0x411593` | `89 83 7c 30 00 00` | `mov    %eax,0x307c(%ebx)` |
| `0x411599` | `e8 c1 ec ff ff` | `call   0x41025f` |
| `0x41159e` | `e8 9a ec ff ff` | `call   0x41023d` |
| `0x4115a3` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x4115a6` | `81 f8 5b 00 00 00` | `cmp    $0x5b,%eax` |
| `0x4115ac` | `0f 85 15 00 00 00` | `jne    0x4115c7` |
| `0x4115b2` | `b8 3a 00 00 00` | `mov    $0x3a,%eax` |
| `0x4115b7` | `e8 60 eb ff ff` | `call   0x41011c` |
| `0x4115bc` | `e8 df 02 00 00` | `call   0x4118a0` |
| `0x4115c1` | `e8 2e 05 00 00` | `call   0x411af4` |
| `0x4115c6` | `c3` | `ret` |
| `0x4115c7` | `e8 78 ed ff ff` | `call   0x410344` |
| `0x4115cc` | `89 83 84 30 00 00` | `mov    %eax,0x3084(%ebx)` |
| `0x4115d2` | `b8 80 00 00 00` | `mov    $0x80,%eax` |
| `0x4115d7` | `e8 40 eb ff ff` | `call   0x41011c` |
| `0x4115dc` | `e8 81 ff ff ff` | `call   0x411562` |
| `0x4115e1` | `8b 83 84 30 00 00` | `mov    0x3084(%ebx),%eax` |
| `0x4115e7` | `e8 30 eb ff ff` | `call   0x41011c` |
| `0x4115ec` | `c3` | `ret` |
| `0x4115ed` | `e8 8b ee ff ff` | `call   0x41047d` |
| `0x4115f2` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x4115f8` | `0f 84 10 0f 00 00` | `je     0x41250e` |
| `0x4115fe` | `89 83 7c 30 00 00` | `mov    %eax,0x307c(%ebx)` |
| `0x411604` | `e8 56 ec ff ff` | `call   0x41025f` |
| `0x411609` | `e8 6f ee ff ff` | `call   0x41047d` |
| `0x41160e` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x411614` | `0f 84 f4 0e 00 00` | `je     0x41250e` |
| `0x41161a` | `89 83 80 30 00 00` | `mov    %eax,0x3080(%ebx)` |
| `0x411620` | `e8 7e f3 ff ff` | `call   0x4109a3` |
| `0x411625` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x41162b` | `0f 84 1a 00 00 00` | `je     0x41164b` |
| `0x411631` | `b8 0f 00 00 00` | `mov    $0xf,%eax` |
| `0x411636` | `e8 e1 ea ff ff` | `call   0x41011c` |
| `0x41163b` | `b8 af 00 00 00` | `mov    $0xaf,%eax` |
| `0x411640` | `e8 d7 ea ff ff` | `call   0x41011c` |
| `0x411645` | `e8 81 fd ff ff` | `call   0x4113cb` |
| `0x41164a` | `c3` | `ret` |
| `0x41164b` | `e8 0f ec ff ff` | `call   0x41025f` |
| `0x411650` | `e8 ef ec ff ff` | `call   0x410344` |
| `0x411655` | `89 83 84 30 00 00` | `mov    %eax,0x3084(%ebx)` |
| `0x41165b` | `b8 69 00 00 00` | `mov    $0x69,%eax` |
| `0x411660` | `e8 b7 ea ff ff` | `call   0x41011c` |
| `0x411665` | `e8 61 fd ff ff` | `call   0x4113cb` |
| `0x41166a` | `8b 83 84 30 00 00` | `mov    0x3084(%ebx),%eax` |
| `0x411670` | `e8 cb ea ff ff` | `call   0x410140` |
| `0x411675` | `c3` | `ret` |
| `0x411676` | `89 83 88 30 00 00` | `mov    %eax,0x3088(%ebx)` |
| `0x41167c` | `e8 23 ec ff ff` | `call   0x4102a4` |
| `0x411681` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411687` | `0f 84 a3 0e 00 00` | `je     0x412530` |
| `0x41168d` | `b8 0f 00 00 00` | `mov    $0xf,%eax` |
| `0x411692` | `e8 85 ea ff ff` | `call   0x41011c` |
| `0x411697` | `8b 83 88 30 00 00` | `mov    0x3088(%ebx),%eax` |
| `0x41169d` | `e8 7a ea ff ff` | `call   0x41011c` |
| `0x4116a2` | `31 c0` | `xor    %eax,%eax` |
| `0x4116a4` | `e8 02 f1 ff ff` | `call   0x4107ab` |
| `0x4116a9` | `31 c0` | `xor    %eax,%eax` |
| `0x4116ab` | `e8 90 ea ff ff` | `call   0x410140` |
| `0x4116b0` | `c3` | `ret` |
| `0x4116b1` | `e8 c7 ed ff ff` | `call   0x41047d` |
| `0x4116b6` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x4116bc` | `0f 85 49 00 00 00` | `jne    0x41170b` |
| `0x4116c2` | `e8 7d ec ff ff` | `call   0x410344` |
| `0x4116c7` | `89 83 84 30 00 00` | `mov    %eax,0x3084(%ebx)` |
| `0x4116cd` | `81 c0 80 00 00 00` | `add    $0x80,%eax` |
| `0x4116d3` | `81 f8 ff 00 00 00` | `cmp    $0xff,%eax` |
| `0x4116d9` | `0f 86 16 00 00 00` | `jbe    0x4116f5` |
| `0x4116df` | `b8 68 00 00 00` | `mov    $0x68,%eax` |
| `0x4116e4` | `e8 33 ea ff ff` | `call   0x41011c` |
| `0x4116e9` | `8b 83 84 30 00 00` | `mov    0x3084(%ebx),%eax` |
| `0x4116ef` | `e8 4c ea ff ff` | `call   0x410140` |
| `0x4116f4` | `c3` | `ret` |
| `0x4116f5` | `b8 6a 00 00 00` | `mov    $0x6a,%eax` |
| `0x4116fa` | `e8 1d ea ff ff` | `call   0x41011c` |
| `0x4116ff` | `8b 83 84 30 00 00` | `mov    0x3084(%ebx),%eax` |
| `0x411705` | `e8 12 ea ff ff` | `call   0x41011c` |
| `0x41170a` | `c3` | `ret` |
| `0x41170b` | `81 c0 50 00 00 00` | `add    $0x50,%eax` |
| `0x411711` | `e8 06 ea ff ff` | `call   0x41011c` |
| `0x411716` | `c3` | `ret` |
| `0x411717` | `e8 61 ed ff ff` | `call   0x41047d` |
| `0x41171c` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x411722` | `0f 84 e6 0d 00 00` | `je     0x41250e` |
| `0x411728` | `81 c0 58 00 00 00` | `add    $0x58,%eax` |
| `0x41172e` | `e8 e9 e9 ff ff` | `call   0x41011c` |
| `0x411733` | `c3` | `ret` |
| `0x411734` | `e8 04 eb ff ff` | `call   0x41023d` |
| `0x411739` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x41173c` | `81 f8 5b 00 00 00` | `cmp    $0x5b,%eax` |
| `0x411742` | `0f 84 b4 00 00 00` | `je     0x4117fc` |
| `0x411748` | `e8 77 ed ff ff` | `call   0x4104c4` |
| `0x41174d` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x411753` | `0f 85 6e 00 00 00` | `jne    0x4117c7` |
| `0x411759` | `e8 1f ed ff ff` | `call   0x41047d` |
| `0x41175e` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x411764` | `0f 84 a4 0d 00 00` | `je     0x41250e` |
| `0x41176a` | `89 83 7c 30 00 00` | `mov    %eax,0x307c(%ebx)` |
| `0x411770` | `e8 ea ea ff ff` | `call   0x41025f` |
| `0x411775` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x411778` | `81 f8 5b 00 00 00` | `cmp    $0x5b,%eax` |
| `0x41177e` | `0f 84 63 00 00 00` | `je     0x4117e7` |
| `0x411784` | `e8 f4 ec ff ff` | `call   0x41047d` |
| `0x411789` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x41178f` | `0f 84 16 00 00 00` | `je     0x4117ab` |
| `0x411795` | `89 83 80 30 00 00` | `mov    %eax,0x3080(%ebx)` |
| `0x41179b` | `b8 89 00 00 00` | `mov    $0x89,%eax` |
| `0x4117a0` | `e8 77 e9 ff ff` | `call   0x41011c` |
| `0x4117a5` | `e8 41 fc ff ff` | `call   0x4113eb` |
| `0x4117aa` | `c3` | `ret` |
| `0x4117ab` | `8b 83 7c 30 00 00` | `mov    0x307c(%ebx),%eax` |
| `0x4117b1` | `81 c0 b8 00 00 00` | `add    $0xb8,%eax` |
| `0x4117b7` | `e8 60 e9 ff ff` | `call   0x41011c` |
| `0x4117bc` | `e8 83 eb ff ff` | `call   0x410344` |
| `0x4117c1` | `e8 7a e9 ff ff` | `call   0x410140` |
| `0x4117c6` | `c3` | `ret` |
| `0x4117c7` | `89 83 7c 30 00 00` | `mov    %eax,0x307c(%ebx)` |
| `0x4117cd` | `e8 8d ea ff ff` | `call   0x41025f` |
| `0x4117d2` | `b8 8a 00 00 00` | `mov    $0x8a,%eax` |
| `0x4117d7` | `e8 40 e9 ff ff` | `call   0x41011c` |
| `0x4117dc` | `e8 bf 00 00 00` | `call   0x4118a0` |
| `0x4117e1` | `e8 0e 03 00 00` | `call   0x411af4` |
| `0x4117e6` | `c3` | `ret` |
| `0x4117e7` | `b8 8b 00 00 00` | `mov    $0x8b,%eax` |
| `0x4117ec` | `e8 2b e9 ff ff` | `call   0x41011c` |
| `0x4117f1` | `e8 aa 00 00 00` | `call   0x4118a0` |
| `0x4117f6` | `e8 f9 02 00 00` | `call   0x411af4` |
| `0x4117fb` | `c3` | `ret` |
| `0x4117fc` | `e8 9f 00 00 00` | `call   0x4118a0` |
| `0x411801` | `8b 83 80 30 00 00` | `mov    0x3080(%ebx),%eax` |
| `0x411807` | `89 83 a0 30 00 00` | `mov    %eax,0x30a0(%ebx)` |
| `0x41180d` | `e8 4d ea ff ff` | `call   0x41025f` |
| `0x411812` | `e8 ad ec ff ff` | `call   0x4104c4` |
| `0x411817` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x41181d` | `0f 84 10 00 00 00` | `je     0x411833` |
| `0x411823` | `89 83 7c 30 00 00` | `mov    %eax,0x307c(%ebx)` |
| `0x411829` | `b8 88 00 00 00` | `mov    $0x88,%eax` |
| `0x41182e` | `e9 1c 00 00 00` | `jmp    0x41184f` |
| `0x411833` | `e8 45 ec ff ff` | `call   0x41047d` |
| `0x411838` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x41183e` | `0f 84 2e 00 00 00` | `je     0x411872` |
| `0x411844` | `89 83 7c 30 00 00` | `mov    %eax,0x307c(%ebx)` |
| `0x41184a` | `b8 89 00 00 00` | `mov    $0x89,%eax` |
| `0x41184f` | `89 83 a4 30 00 00` | `mov    %eax,0x30a4(%ebx)` |
| `0x411855` | `8b 83 a0 30 00 00` | `mov    0x30a0(%ebx),%eax` |
| `0x41185b` | `89 83 80 30 00 00` | `mov    %eax,0x3080(%ebx)` |
| `0x411861` | `8b 83 a4 30 00 00` | `mov    0x30a4(%ebx),%eax` |
| `0x411867` | `e8 b0 e8 ff ff` | `call   0x41011c` |
| `0x41186c` | `e8 83 02 00 00` | `call   0x411af4` |
| `0x411871` | `c3` | `ret` |
| `0x411872` | `e8 cd ea ff ff` | `call   0x410344` |
| `0x411877` | `89 83 84 30 00 00` | `mov    %eax,0x3084(%ebx)` |
| `0x41187d` | `31 c0` | `xor    %eax,%eax` |
| `0x41187f` | `89 83 7c 30 00 00` | `mov    %eax,0x307c(%ebx)` |
| `0x411885` | `b8 c7 00 00 00` | `mov    $0xc7,%eax` |
| `0x41188a` | `e8 8d e8 ff ff` | `call   0x41011c` |
| `0x41188f` | `e8 60 02 00 00` | `call   0x411af4` |
| `0x411894` | `8b 83 84 30 00 00` | `mov    0x3084(%ebx),%eax` |
| `0x41189a` | `e8 a1 e8 ff ff` | `call   0x410140` |
| `0x41189f` | `c3` | `ret` |
| `0x4118a0` | `e8 98 e9 ff ff` | `call   0x41023d` |
| `0x4118a5` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x4118a8` | `81 f8 5b 00 00 00` | `cmp    $0x5b,%eax` |
| `0x4118ae` | `0f 85 5a 0c 00 00` | `jne    0x41250e` |
| `0x4118b4` | `46` | `inc    %esi` |
| `0x4118b5` | `31 c0` | `xor    %eax,%eax` |
| `0x4118b7` | `89 83 90 30 00 00` | `mov    %eax,0x3090(%ebx)` |
| `0x4118bd` | `89 83 94 30 00 00` | `mov    %eax,0x3094(%ebx)` |
| `0x4118c3` | `89 83 98 30 00 00` | `mov    %eax,0x3098(%ebx)` |
| `0x4118c9` | `89 83 9c 30 00 00` | `mov    %eax,0x309c(%ebx)` |
| `0x4118cf` | `e8 a9 eb ff ff` | `call   0x41047d` |
| `0x4118d4` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x4118da` | `0f 84 2e 0c 00 00` | `je     0x41250e` |
| `0x4118e0` | `89 83 80 30 00 00` | `mov    %eax,0x3080(%ebx)` |
| `0x4118e6` | `e8 52 e9 ff ff` | `call   0x41023d` |
| `0x4118eb` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x4118ee` | `81 f8 2b 00 00 00` | `cmp    $0x2b,%eax` |
| `0x4118f4` | `0f 84 12 00 00 00` | `je     0x41190c` |
| `0x4118fa` | `81 f8 2d 00 00 00` | `cmp    $0x2d,%eax` |
| `0x411900` | `0f 84 33 00 00 00` | `je     0x411939` |
| `0x411906` | `e8 d3 01 00 00` | `call   0x411ade` |
| `0x41190b` | `c3` | `ret` |
| `0x41190c` | `46` | `inc    %esi` |
| `0x41190d` | `e8 2b e9 ff ff` | `call   0x41023d` |
| `0x411912` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x411915` | `81 f8 2d 00 00 00` | `cmp    $0x2d,%eax` |
| `0x41191b` | `0f 84 18 00 00 00` | `je     0x411939` |
| `0x411921` | `81 f8 30 00 00 00` | `cmp    $0x30,%eax` |
| `0x411927` | `0f 82 28 00 00 00` | `jb     0x411955` |
| `0x41192d` | `81 f8 39 00 00 00` | `cmp    $0x39,%eax` |
| `0x411933` | `0f 87 1c 00 00 00` | `ja     0x411955` |
| `0x411939` | `e8 06 ea ff ff` | `call   0x410344` |
| `0x41193e` | `89 83 98 30 00 00` | `mov    %eax,0x3098(%ebx)` |
| `0x411944` | `b8 02 00 00 00` | `mov    $0x2,%eax` |
| `0x411949` | `89 83 90 30 00 00` | `mov    %eax,0x3090(%ebx)` |
| `0x41194f` | `e8 8a 01 00 00` | `call   0x411ade` |
| `0x411954` | `c3` | `ret` |
| `0x411955` | `e8 23 eb ff ff` | `call   0x41047d` |
| `0x41195a` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x411960` | `0f 85 f1 00 00 00` | `jne    0x411a57` |
| `0x411966` | `8b 83 80 30 00 00` | `mov    0x3080(%ebx),%eax` |
| `0x41196c` | `81 f8 03 00 00 00` | `cmp    $0x3,%eax` |
| `0x411972` | `0f 85 b8 0b 00 00` | `jne    0x412530` |
| `0x411978` | `e8 27 e9 ff ff` | `call   0x4102a4` |
| `0x41197d` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411983` | `0f 84 a7 0b 00 00` | `je     0x412530` |
| `0x411989` | `8d bb 14 31 00 00` | `lea    0x3114(%ebx),%edi` |
| `0x41198f` | `e8 02 ec ff ff` | `call   0x410596` |
| `0x411994` | `e8 a4 e8 ff ff` | `call   0x41023d` |
| `0x411999` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x41199c` | `81 f8 2b 00 00 00` | `cmp    $0x2b,%eax` |
| `0x4119a2` | `0f 84 11 00 00 00` | `je     0x4119b9` |
| `0x4119a8` | `e8 31 01 00 00` | `call   0x411ade` |
| `0x4119ad` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x4119b2` | `89 83 90 30 00 00` | `mov    %eax,0x3090(%ebx)` |
| `0x4119b8` | `c3` | `ret` |
| `0x4119b9` | `46` | `inc    %esi` |
| `0x4119ba` | `e8 7e e8 ff ff` | `call   0x41023d` |
| `0x4119bf` | `e8 b9 ea ff ff` | `call   0x41047d` |
| `0x4119c4` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x4119ca` | `0f 84 3e 0b 00 00` | `je     0x41250e` |
| `0x4119d0` | `81 f8 04 00 00 00` | `cmp    $0x4,%eax` |
| `0x4119d6` | `0f 84 32 0b 00 00` | `je     0x41250e` |
| `0x4119dc` | `89 83 94 30 00 00` | `mov    %eax,0x3094(%ebx)` |
| `0x4119e2` | `e8 56 e8 ff ff` | `call   0x41023d` |
| `0x4119e7` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x4119ea` | `81 f8 2a 00 00 00` | `cmp    $0x2a,%eax` |
| `0x4119f0` | `0f 85 50 00 00 00` | `jne    0x411a46` |
| `0x4119f6` | `46` | `inc    %esi` |
| `0x4119f7` | `e8 48 e9 ff ff` | `call   0x410344` |
| `0x4119fc` | `b9 00 00 00 00` | `mov    $0x0,%ecx` |
| `0x411a01` | `81 f8 01 00 00 00` | `cmp    $0x1,%eax` |
| `0x411a07` | `0f 84 33 00 00 00` | `je     0x411a40` |
| `0x411a0d` | `b9 01 00 00 00` | `mov    $0x1,%ecx` |
| `0x411a12` | `81 f8 02 00 00 00` | `cmp    $0x2,%eax` |
| `0x411a18` | `0f 84 22 00 00 00` | `je     0x411a40` |
| `0x411a1e` | `b9 02 00 00 00` | `mov    $0x2,%ecx` |
| `0x411a23` | `81 f8 04 00 00 00` | `cmp    $0x4,%eax` |
| `0x411a29` | `0f 84 11 00 00 00` | `je     0x411a40` |
| `0x411a2f` | `b9 03 00 00 00` | `mov    $0x3,%ecx` |
| `0x411a34` | `81 f8 08 00 00 00` | `cmp    $0x8,%eax` |
| `0x411a3a` | `0f 85 ce 0a 00 00` | `jne    0x41250e` |
| `0x411a40` | `89 8b 9c 30 00 00` | `mov    %ecx,0x309c(%ebx)` |
| `0x411a46` | `e8 93 00 00 00` | `call   0x411ade` |
| `0x411a4b` | `b8 04 00 00 00` | `mov    $0x4,%eax` |
| `0x411a50` | `89 83 90 30 00 00` | `mov    %eax,0x3090(%ebx)` |
| `0x411a56` | `c3` | `ret` |
| `0x411a57` | `81 f8 04 00 00 00` | `cmp    $0x4,%eax` |
| `0x411a5d` | `0f 84 ab 0a 00 00` | `je     0x41250e` |
| `0x411a63` | `89 83 94 30 00 00` | `mov    %eax,0x3094(%ebx)` |
| `0x411a69` | `b8 03 00 00 00` | `mov    $0x3,%eax` |
| `0x411a6e` | `89 83 90 30 00 00` | `mov    %eax,0x3090(%ebx)` |
| `0x411a74` | `e8 c4 e7 ff ff` | `call   0x41023d` |
| `0x411a79` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x411a7c` | `81 f8 2a 00 00 00` | `cmp    $0x2a,%eax` |
| `0x411a82` | `0f 85 56 00 00 00` | `jne    0x411ade` |
| `0x411a88` | `46` | `inc    %esi` |
| `0x411a89` | `e8 b6 e8 ff ff` | `call   0x410344` |
| `0x411a8e` | `b9 00 00 00 00` | `mov    $0x0,%ecx` |
| `0x411a93` | `81 f8 01 00 00 00` | `cmp    $0x1,%eax` |
| `0x411a99` | `0f 84 33 00 00 00` | `je     0x411ad2` |
| `0x411a9f` | `b9 01 00 00 00` | `mov    $0x1,%ecx` |
| `0x411aa4` | `81 f8 02 00 00 00` | `cmp    $0x2,%eax` |
| `0x411aaa` | `0f 84 22 00 00 00` | `je     0x411ad2` |
| `0x411ab0` | `b9 02 00 00 00` | `mov    $0x2,%ecx` |
| `0x411ab5` | `81 f8 04 00 00 00` | `cmp    $0x4,%eax` |
| `0x411abb` | `0f 84 11 00 00 00` | `je     0x411ad2` |
| `0x411ac1` | `b9 03 00 00 00` | `mov    $0x3,%ecx` |
| `0x411ac6` | `81 f8 08 00 00 00` | `cmp    $0x8,%eax` |
| `0x411acc` | `0f 85 3c 0a 00 00` | `jne    0x41250e` |
| `0x411ad2` | `89 8b 9c 30 00 00` | `mov    %ecx,0x309c(%ebx)` |
| `0x411ad8` | `e8 01 00 00 00` | `call   0x411ade` |
| `0x411add` | `c3` | `ret` |
| `0x411ade` | `e8 5a e7 ff ff` | `call   0x41023d` |
| `0x411ae3` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x411ae6` | `81 f8 5d 00 00 00` | `cmp    $0x5d,%eax` |
| `0x411aec` | `0f 85 1c 0a 00 00` | `jne    0x41250e` |
| `0x411af2` | `46` | `inc    %esi` |
| `0x411af3` | `c3` | `ret` |
| `0x411af4` | `8b 83 90 30 00 00` | `mov    0x3090(%ebx),%eax` |
| `0x411afa` | `81 f8 01 00 00 00` | `cmp    $0x1,%eax` |
| `0x411b00` | `0f 84 86 01 00 00` | `je     0x411c8c` |
| `0x411b06` | `81 f8 02 00 00 00` | `cmp    $0x2,%eax` |
| `0x411b0c` | `0f 84 50 00 00 00` | `je     0x411b62` |
| `0x411b12` | `81 f8 03 00 00 00` | `cmp    $0x3,%eax` |
| `0x411b18` | `0f 84 95 00 00 00` | `je     0x411bb3` |
| `0x411b1e` | `81 f8 04 00 00 00` | `cmp    $0x4,%eax` |
| `0x411b24` | `0f 84 f9 00 00 00` | `je     0x411c23` |
| `0x411b2a` | `8b 83 80 30 00 00` | `mov    0x3080(%ebx),%eax` |
| `0x411b30` | `81 f8 04 00 00 00` | `cmp    $0x4,%eax` |
| `0x411b36` | `0f 84 d2 09 00 00` | `je     0x41250e` |
| `0x411b3c` | `81 f8 05 00 00 00` | `cmp    $0x5,%eax` |
| `0x411b42` | `0f 84 c6 09 00 00` | `je     0x41250e` |
| `0x411b48` | `8b 83 7c 30 00 00` | `mov    0x307c(%ebx),%eax` |
| `0x411b4e` | `69 c0 08 00 00 00` | `imul   $0x8,%eax,%eax` |
| `0x411b54` | `8b 8b 80 30 00 00` | `mov    0x3080(%ebx),%ecx` |
| `0x411b5a` | `01 c8` | `add    %ecx,%eax` |
| `0x411b5c` | `e8 bb e5 ff ff` | `call   0x41011c` |
| `0x411b61` | `c3` | `ret` |
| `0x411b62` | `8b 83 7c 30 00 00` | `mov    0x307c(%ebx),%eax` |
| `0x411b68` | `69 c0 08 00 00 00` | `imul   $0x8,%eax,%eax` |
| `0x411b6e` | `81 c0 80 00 00 00` | `add    $0x80,%eax` |
| `0x411b74` | `8b 8b 80 30 00 00` | `mov    0x3080(%ebx),%ecx` |
| `0x411b7a` | `81 f9 04 00 00 00` | `cmp    $0x4,%ecx` |
| `0x411b80` | `0f 84 0c 00 00 00` | `je     0x411b92` |
| `0x411b86` | `01 c8` | `add    %ecx,%eax` |
| `0x411b88` | `e8 8f e5 ff ff` | `call   0x41011c` |
| `0x411b8d` | `e9 15 00 00 00` | `jmp    0x411ba7` |
| `0x411b92` | `81 c0 04 00 00 00` | `add    $0x4,%eax` |
| `0x411b98` | `e8 7f e5 ff ff` | `call   0x41011c` |
| `0x411b9d` | `b8 24 00 00 00` | `mov    $0x24,%eax` |
| `0x411ba2` | `e8 75 e5 ff ff` | `call   0x41011c` |
| `0x411ba7` | `8b 83 98 30 00 00` | `mov    0x3098(%ebx),%eax` |
| `0x411bad` | `e8 8e e5 ff ff` | `call   0x410140` |
| `0x411bb2` | `c3` | `ret` |
| `0x411bb3` | `8b 83 7c 30 00 00` | `mov    0x307c(%ebx),%eax` |
| `0x411bb9` | `69 c0 08 00 00 00` | `imul   $0x8,%eax,%eax` |
| `0x411bbf` | `81 c0 04 00 00 00` | `add    $0x4,%eax` |
| `0x411bc5` | `8b 8b 80 30 00 00` | `mov    0x3080(%ebx),%ecx` |
| `0x411bcb` | `81 f9 05 00 00 00` | `cmp    $0x5,%ecx` |
| `0x411bd1` | `0f 85 06 00 00 00` | `jne    0x411bdd` |
| `0x411bd7` | `81 c0 80 00 00 00` | `add    $0x80,%eax` |
| `0x411bdd` | `e8 3a e5 ff ff` | `call   0x41011c` |
| `0x411be2` | `8b 83 94 30 00 00` | `mov    0x3094(%ebx),%eax` |
| `0x411be8` | `69 c0 08 00 00 00` | `imul   $0x8,%eax,%eax` |
| `0x411bee` | `8b 8b 80 30 00 00` | `mov    0x3080(%ebx),%ecx` |
| `0x411bf4` | `01 c8` | `add    %ecx,%eax` |
| `0x411bf6` | `8b 8b 9c 30 00 00` | `mov    0x309c(%ebx),%ecx` |
| `0x411bfc` | `69 c9 40 00 00 00` | `imul   $0x40,%ecx,%ecx` |
| `0x411c02` | `01 c8` | `add    %ecx,%eax` |
| `0x411c04` | `e8 13 e5 ff ff` | `call   0x41011c` |
| `0x411c09` | `8b 8b 80 30 00 00` | `mov    0x3080(%ebx),%ecx` |
| `0x411c0f` | `81 f9 05 00 00 00` | `cmp    $0x5,%ecx` |
| `0x411c15` | `0f 85 07 00 00 00` | `jne    0x411c22` |
| `0x411c1b` | `31 c0` | `xor    %eax,%eax` |
| `0x411c1d` | `e8 1e e5 ff ff` | `call   0x410140` |
| `0x411c22` | `c3` | `ret` |
| `0x411c23` | `8b 83 7c 30 00 00` | `mov    0x307c(%ebx),%eax` |
| `0x411c29` | `69 c0 08 00 00 00` | `imul   $0x8,%eax,%eax` |
| `0x411c2f` | `81 c0 84 00 00 00` | `add    $0x84,%eax` |
| `0x411c35` | `e8 e2 e4 ff ff` | `call   0x41011c` |
| `0x411c3a` | `8b 83 94 30 00 00` | `mov    0x3094(%ebx),%eax` |
| `0x411c40` | `69 c0 08 00 00 00` | `imul   $0x8,%eax,%eax` |
| `0x411c46` | `0b 83 80 30 00 00` | `or     0x3080(%ebx),%eax` |
| `0x411c4c` | `8b 8b 9c 30 00 00` | `mov    0x309c(%ebx),%ecx` |
| `0x411c52` | `c1 e1 06` | `shl    $0x6,%ecx` |
| `0x411c55` | `09 c8` | `or     %ecx,%eax` |
| `0x411c57` | `e8 c0 e4 ff ff` | `call   0x41011c` |
| `0x411c5c` | `8d bb 00 31 00 00` | `lea    0x3100(%ebx),%edi` |
| `0x411c62` | `8d 8b 14 31 00 00` | `lea    0x3114(%ebx),%ecx` |
| `0x411c68` | `ba 10 00 00 00` | `mov    $0x10,%edx` |
| `0x411c6d` | `8a 01` | `mov    (%ecx),%al` |
| `0x411c6f` | `88 07` | `mov    %al,(%edi)` |
| `0x411c71` | `41` | `inc    %ecx` |
| `0x411c72` | `47` | `inc    %edi` |
| `0x411c73` | `4a` | `dec    %edx` |
| `0x411c74` | `0f 85 f3 ff ff ff` | `jne    0x411c6d` |
| `0x411c7a` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x411c7f` | `e8 27 eb ff ff` | `call   0x4107ab` |
| `0x411c84` | `31 c0` | `xor    %eax,%eax` |
| `0x411c86` | `e8 b5 e4 ff ff` | `call   0x410140` |
| `0x411c8b` | `c3` | `ret` |
| `0x411c8c` | `8b 83 7c 30 00 00` | `mov    0x307c(%ebx),%eax` |
| `0x411c92` | `69 c0 08 00 00 00` | `imul   $0x8,%eax,%eax` |
| `0x411c98` | `81 c0 83 00 00 00` | `add    $0x83,%eax` |
| `0x411c9e` | `e8 79 e4 ff ff` | `call   0x41011c` |
| `0x411ca3` | `8d bb 00 31 00 00` | `lea    0x3100(%ebx),%edi` |
| `0x411ca9` | `8d 8b 14 31 00 00` | `lea    0x3114(%ebx),%ecx` |
| `0x411caf` | `ba 10 00 00 00` | `mov    $0x10,%edx` |
| `0x411cb4` | `8a 01` | `mov    (%ecx),%al` |
| `0x411cb6` | `88 07` | `mov    %al,(%edi)` |
| `0x411cb8` | `41` | `inc    %ecx` |
| `0x411cb9` | `47` | `inc    %edi` |
| `0x411cba` | `4a` | `dec    %edx` |
| `0x411cbb` | `0f 85 f3 ff ff ff` | `jne    0x411cb4` |
| `0x411cc1` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x411cc6` | `e8 e0 ea ff ff` | `call   0x4107ab` |
| `0x411ccb` | `31 c0` | `xor    %eax,%eax` |
| `0x411ccd` | `e8 6e e4 ff ff` | `call   0x410140` |
| `0x411cd2` | `c3` | `ret` |
| `0x411cd3` | `e8 a5 e7 ff ff` | `call   0x41047d` |
| `0x411cd8` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x411cde` | `0f 84 2a 08 00 00` | `je     0x41250e` |
| `0x411ce4` | `89 83 7c 30 00 00` | `mov    %eax,0x307c(%ebx)` |
| `0x411cea` | `e8 70 e5 ff ff` | `call   0x41025f` |
| `0x411cef` | `e8 49 e5 ff ff` | `call   0x41023d` |
| `0x411cf4` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x411cf7` | `81 f8 5b 00 00 00` | `cmp    $0x5b,%eax` |
| `0x411cfd` | `0f 85 0b 08 00 00` | `jne    0x41250e` |
| `0x411d03` | `46` | `inc    %esi` |
| `0x411d04` | `e8 9b e5 ff ff` | `call   0x4102a4` |
| `0x411d09` | `8d bb f4 31 00 00` | `lea    0x31f4(%ebx),%edi` |
| `0x411d0f` | `e8 f7 e7 ff ff` | `call   0x41050b` |
| `0x411d14` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411d1a` | `0f 84 ee 07 00 00` | `je     0x41250e` |
| `0x411d20` | `e8 18 e5 ff ff` | `call   0x41023d` |
| `0x411d25` | `0f b6 06` | `movzbl (%esi),%eax` |
| `0x411d28` | `81 f8 2b 00 00 00` | `cmp    $0x2b,%eax` |
| `0x411d2e` | `0f 85 da 07 00 00` | `jne    0x41250e` |
| `0x411d34` | `46` | `inc    %esi` |
| `0x411d35` | `e8 6a e5 ff ff` | `call   0x4102a4` |
| `0x411d3a` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411d40` | `0f 84 ea 07 00 00` | `je     0x412530` |
| `0x411d46` | `e8 93 fd ff ff` | `call   0x411ade` |
| `0x411d4b` | `b8 8d 00 00 00` | `mov    $0x8d,%eax` |
| `0x411d50` | `e8 c7 e3 ff ff` | `call   0x41011c` |
| `0x411d55` | `8b 83 7c 30 00 00` | `mov    0x307c(%ebx),%eax` |
| `0x411d5b` | `69 c0 08 00 00 00` | `imul   $0x8,%eax,%eax` |
| `0x411d61` | `81 c0 83 00 00 00` | `add    $0x83,%eax` |
| `0x411d67` | `e8 b0 e3 ff ff` | `call   0x41011c` |
| `0x411d6c` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x411d71` | `e8 35 ea ff ff` | `call   0x4107ab` |
| `0x411d76` | `31 c0` | `xor    %eax,%eax` |
| `0x411d78` | `e8 c3 e3 ff ff` | `call   0x410140` |
| `0x411d7d` | `c3` | `ret` |
| `0x411d7e` | `e8 21 e5 ff ff` | `call   0x4102a4` |
| `0x411d83` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411d89` | `0f 84 a1 07 00 00` | `je     0x412530` |
| `0x411d8f` | `8b 83 5c 30 00 00` | `mov    0x305c(%ebx),%eax` |
| `0x411d95` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411d9b` | `0f 85 5c 00 00 00` | `jne    0x411dfd` |
| `0x411da1` | `8d bb f8 31 00 00` | `lea    0x31f8(%ebx),%edi` |
| `0x411da7` | `e8 5f e7 ff ff` | `call   0x41050b` |
| `0x411dac` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411db2` | `0f 85 5e 00 00 00` | `jne    0x411e16` |
| `0x411db8` | `8d bb 00 32 00 00` | `lea    0x3200(%ebx),%edi` |
| `0x411dbe` | `e8 48 e7 ff ff` | `call   0x41050b` |
| `0x411dc3` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411dc9` | `0f 85 51 00 00 00` | `jne    0x411e20` |
| `0x411dcf` | `8d bb 08 32 00 00` | `lea    0x3208(%ebx),%edi` |
| `0x411dd5` | `e8 31 e7 ff ff` | `call   0x41050b` |
| `0x411dda` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411de0` | `0f 85 44 00 00 00` | `jne    0x411e2a` |
| `0x411de6` | `8d bb 10 32 00 00` | `lea    0x3210(%ebx),%edi` |
| `0x411dec` | `e8 1a e7 ff ff` | `call   0x41050b` |
| `0x411df1` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411df7` | `0f 85 37 00 00 00` | `jne    0x411e34` |
| `0x411dfd` | `b8 e8 00 00 00` | `mov    $0xe8,%eax` |
| `0x411e02` | `e8 15 e3 ff ff` | `call   0x41011c` |
| `0x411e07` | `31 c0` | `xor    %eax,%eax` |
| `0x411e09` | `e8 9d e9 ff ff` | `call   0x4107ab` |
| `0x411e0e` | `31 c0` | `xor    %eax,%eax` |
| `0x411e10` | `e8 2b e3 ff ff` | `call   0x410140` |
| `0x411e15` | `c3` | `ret` |
| `0x411e16` | `b8 3c 20 00 00` | `mov    $0x203c,%eax` |
| `0x411e1b` | `e9 19 00 00 00` | `jmp    0x411e39` |
| `0x411e20` | `b8 40 20 00 00` | `mov    $0x2040,%eax` |
| `0x411e25` | `e9 0f 00 00 00` | `jmp    0x411e39` |
| `0x411e2a` | `b8 44 20 00 00` | `mov    $0x2044,%eax` |
| `0x411e2f` | `e9 05 00 00 00` | `jmp    0x411e39` |
| `0x411e34` | `b8 48 20 00 00` | `mov    $0x2048,%eax` |
| `0x411e39` | `89 83 84 30 00 00` | `mov    %eax,0x3084(%ebx)` |
| `0x411e3f` | `b8 ff 00 00 00` | `mov    $0xff,%eax` |
| `0x411e44` | `e8 d3 e2 ff ff` | `call   0x41011c` |
| `0x411e49` | `b8 93 00 00 00` | `mov    $0x93,%eax` |
| `0x411e4e` | `e8 c9 e2 ff ff` | `call   0x41011c` |
| `0x411e53` | `8b 83 84 30 00 00` | `mov    0x3084(%ebx),%eax` |
| `0x411e59` | `e8 e2 e2 ff ff` | `call   0x410140` |
| `0x411e5e` | `c3` | `ret` |
| `0x411e5f` | `81 c0 ff 01 00 00` | `add    $0x1ff,%eax` |
| `0x411e65` | `31 d2` | `xor    %edx,%edx` |
| `0x411e67` | `b9 00 02 00 00` | `mov    $0x200,%ecx` |
| `0x411e6c` | `f7 f1` | `div    %ecx` |
| `0x411e6e` | `69 c0 00 02 00 00` | `imul   $0x200,%eax,%eax` |
| `0x411e74` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411e7a` | `0f 85 05 00 00 00` | `jne    0x411e85` |
| `0x411e80` | `b8 00 02 00 00` | `mov    $0x200,%eax` |
| `0x411e85` | `c3` | `ret` |
| `0x411e86` | `81 c0 ff 0f 00 00` | `add    $0xfff,%eax` |
| `0x411e8c` | `31 d2` | `xor    %edx,%edx` |
| `0x411e8e` | `b9 00 10 00 00` | `mov    $0x1000,%ecx` |
| `0x411e93` | `f7 f1` | `div    %ecx` |
| `0x411e95` | `69 c0 00 10 00 00` | `imul   $0x1000,%eax,%eax` |
| `0x411e9b` | `c3` | `ret` |
| `0x411e9c` | `8b bb 1c 30 00 00` | `mov    0x301c(%ebx),%edi` |
| `0x411ea2` | `01 d7` | `add    %edx,%edi` |
| `0x411ea4` | `89 07` | `mov    %eax,(%edi)` |
| `0x411ea6` | `c3` | `ret` |
| `0x411ea7` | `8b bb 1c 30 00 00` | `mov    0x301c(%ebx),%edi` |
| `0x411ead` | `01 d7` | `add    %edx,%edi` |
| `0x411eaf` | `88 07` | `mov    %al,(%edi)` |
| `0x411eb1` | `47` | `inc    %edi` |
| `0x411eb2` | `31 c9` | `xor    %ecx,%ecx` |
| `0x411eb4` | `88 0f` | `mov    %cl,(%edi)` |
| `0x411eb6` | `c3` | `ret` |
| `0x411eb7` | `81 f8 39 00 00 00` | `cmp    $0x39,%eax` |
| `0x411ebd` | `0f 87 07 00 00 00` | `ja     0x411eca` |
| `0x411ec3` | `81 e8 30 00 00 00` | `sub    $0x30,%eax` |
| `0x411ec9` | `c3` | `ret` |
| `0x411eca` | `81 f8 46 00 00 00` | `cmp    $0x46,%eax` |
| `0x411ed0` | `0f 87 07 00 00 00` | `ja     0x411edd` |
| `0x411ed6` | `81 e8 37 00 00 00` | `sub    $0x37,%eax` |
| `0x411edc` | `c3` | `ret` |
| `0x411edd` | `81 e8 57 00 00 00` | `sub    $0x57,%eax` |
| `0x411ee3` | `c3` | `ret` |
| `0x411ee4` | `89 93 ac 30 00 00` | `mov    %edx,0x30ac(%ebx)` |
| `0x411eea` | `89 8b b0 30 00 00` | `mov    %ecx,0x30b0(%ebx)` |
| `0x411ef0` | `8b 93 ac 30 00 00` | `mov    0x30ac(%ebx),%edx` |
| `0x411ef6` | `81 fa 00 00 00 00` | `cmp    $0x0,%edx` |
| `0x411efc` | `0f 84 4c 00 00 00` | `je     0x411f4e` |
| `0x411f02` | `8b 8b b0 30 00 00` | `mov    0x30b0(%ebx),%ecx` |
| `0x411f08` | `0f b6 01` | `movzbl (%ecx),%eax` |
| `0x411f0b` | `e8 a7 ff ff ff` | `call   0x411eb7` |
| `0x411f10` | `69 c0 10 00 00 00` | `imul   $0x10,%eax,%eax` |
| `0x411f16` | `89 83 a8 30 00 00` | `mov    %eax,0x30a8(%ebx)` |
| `0x411f1c` | `41` | `inc    %ecx` |
| `0x411f1d` | `0f b6 01` | `movzbl (%ecx),%eax` |
| `0x411f20` | `e8 92 ff ff ff` | `call   0x411eb7` |
| `0x411f25` | `8b 93 a8 30 00 00` | `mov    0x30a8(%ebx),%edx` |
| `0x411f2b` | `01 d0` | `add    %edx,%eax` |
| `0x411f2d` | `88 07` | `mov    %al,(%edi)` |
| `0x411f2f` | `47` | `inc    %edi` |
| `0x411f30` | `81 c1 01 00 00 00` | `add    $0x1,%ecx` |
| `0x411f36` | `89 8b b0 30 00 00` | `mov    %ecx,0x30b0(%ebx)` |
| `0x411f3c` | `8b 93 ac 30 00 00` | `mov    0x30ac(%ebx),%edx` |
| `0x411f42` | `4a` | `dec    %edx` |
| `0x411f43` | `89 93 ac 30 00 00` | `mov    %edx,0x30ac(%ebx)` |
| `0x411f49` | `e9 a2 ff ff ff` | `jmp    0x411ef0` |
| `0x411f4e` | `c3` | `ret` |
| `0x411f4f` | `8b bb 14 30 00 00` | `mov    0x3014(%ebx),%edi` |
| `0x411f55` | `81 c7 08 00 00 00` | `add    $0x8,%edi` |
| `0x411f5b` | `8b 83 50 30 00 00` | `mov    0x3050(%ebx),%eax` |
| `0x411f61` | `81 c0 05 00 00 00` | `add    $0x5,%eax` |
| `0x411f67` | `89 07` | `mov    %eax,(%edi)` |
| `0x411f69` | `8b 83 5c 30 00 00` | `mov    0x305c(%ebx),%eax` |
| `0x411f6f` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411f75` | `0f 84 05 00 00 00` | `je     0x411f80` |
| `0x411f7b` | `e8 be 02 00 00` | `call   0x41223e` |
| `0x411f80` | `e8 9a e8 ff ff` | `call   0x41081f` |
| `0x411f85` | `8b 83 5c 30 00 00` | `mov    0x305c(%ebx),%eax` |
| `0x411f8b` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x411f91` | `0f 85 ac 03 00 00` | `jne    0x412343` |
| `0x411f97` | `e9 48 00 00 00` | `jmp    0x411fe4` |
| `0x411f9c` | `8d 8b 24 31 00 00` | `lea    0x3124(%ebx),%ecx` |
| `0x411fa2` | `e8 08 e6 ff ff` | `call   0x4105af` |
| `0x411fa7` | `e8 0e e7 ff ff` | `call   0x4106ba` |
| `0x411fac` | `81 f8 ff ff ff ff` | `cmp    $0xffffffff,%eax` |
| `0x411fb2` | `0f 85 11 00 00 00` | `jne    0x411fc9` |
| `0x411fb8` | `8b 83 48 30 00 00` | `mov    0x3048(%ebx),%eax` |
| `0x411fbe` | `89 83 10 30 00 00` | `mov    %eax,0x3010(%ebx)` |
| `0x411fc4` | `e9 bc 05 00 00` | `jmp    0x412585` |
| `0x411fc9` | `89 c2` | `mov    %eax,%edx` |
| `0x411fcb` | `2b 93 50 30 00 00` | `sub    0x3050(%ebx),%edx` |
| `0x411fd1` | `81 fa 00 40 00 00` | `cmp    $0x4000,%edx` |
| `0x411fd7` | `0f 83 1f 06 00 00` | `jae    0x4125fc` |
| `0x411fdd` | `89 83 4c 30 00 00` | `mov    %eax,0x304c(%ebx)` |
| `0x411fe3` | `c3` | `ret` |
| `0x411fe4` | `e8 b3 ff ff ff` | `call   0x411f9c` |
| `0x411fe9` | `8b 83 30 30 00 00` | `mov    0x3030(%ebx),%eax` |
| `0x411fef` | `e8 6b fe ff ff` | `call   0x411e5f` |
| `0x411ff4` | `89 83 74 30 00 00` | `mov    %eax,0x3074(%ebx)` |
| `0x411ffa` | `31 c0` | `xor    %eax,%eax` |
| `0x411ffc` | `89 83 78 30 00 00` | `mov    %eax,0x3078(%ebx)` |
| `0x412002` | `8b 8b 34 30 00 00` | `mov    0x3034(%ebx),%ecx` |
| `0x412008` | `81 f9 00 00 00 00` | `cmp    $0x0,%ecx` |
| `0x41200e` | `0f 84 0d 00 00 00` | `je     0x412021` |
| `0x412014` | `89 c8` | `mov    %ecx,%eax` |
| `0x412016` | `e8 44 fe ff ff` | `call   0x411e5f` |
| `0x41201b` | `89 83 78 30 00 00` | `mov    %eax,0x3078(%ebx)` |
| `0x412021` | `8d 8b 56 36 00 00` | `lea    0x3656(%ebx),%ecx` |
| `0x412027` | `8b bb 1c 30 00 00` | `mov    0x301c(%ebx),%edi` |
| `0x41202d` | `ba 00 02 00 00` | `mov    $0x200,%edx` |
| `0x412032` | `e8 ad fe ff ff` | `call   0x411ee4` |
| `0x412037` | `8d 8b 56 3a 00 00` | `lea    0x3a56(%ebx),%ecx` |
| `0x41203d` | `8b bb 28 30 00 00` | `mov    0x3028(%ebx),%edi` |
| `0x412043` | `ba a0 00 00 00` | `mov    $0xa0,%edx` |
| `0x412048` | `e8 97 fe ff ff` | `call   0x411ee4` |
| `0x41204d` | `8b 83 50 30 00 00` | `mov    0x3050(%ebx),%eax` |
| `0x412053` | `ba 68 00 00 00` | `mov    $0x68,%edx` |
| `0x412058` | `e8 3f fe ff ff` | `call   0x411e9c` |
| `0x41205d` | `8b 83 30 30 00 00` | `mov    0x3030(%ebx),%eax` |
| `0x412063` | `ba 40 01 00 00` | `mov    $0x140,%edx` |
| `0x412068` | `e8 2f fe ff ff` | `call   0x411e9c` |
| `0x41206d` | `8b 83 50 30 00 00` | `mov    0x3050(%ebx),%eax` |
| `0x412073` | `ba 44 01 00 00` | `mov    $0x144,%edx` |
| `0x412078` | `e8 1f fe ff ff` | `call   0x411e9c` |
| `0x41207d` | `8b 83 74 30 00 00` | `mov    0x3074(%ebx),%eax` |
| `0x412083` | `ba 48 01 00 00` | `mov    $0x148,%edx` |
| `0x412088` | `e8 0f fe ff ff` | `call   0x411e9c` |
| `0x41208d` | `8b 83 74 30 00 00` | `mov    0x3074(%ebx),%eax` |
| `0x412093` | `ba 5c 00 00 00` | `mov    $0x5c,%edx` |
| `0x412098` | `e8 ff fd ff ff` | `call   0x411e9c` |
| `0x41209d` | `b8 a0 00 00 00` | `mov    $0xa0,%eax` |
| `0x4120a2` | `ba 68 01 00 00` | `mov    $0x168,%edx` |
| `0x4120a7` | `e8 f0 fd ff ff` | `call   0x411e9c` |
| `0x4120ac` | `b8 00 20 00 00` | `mov    $0x2000,%eax` |
| `0x4120b1` | `ba c0 00 00 00` | `mov    $0xc0,%edx` |
| `0x4120b6` | `e8 e1 fd ff ff` | `call   0x411e9c` |
| `0x4120bb` | `b8 a0 00 00 00` | `mov    $0xa0,%eax` |
| `0x4120c0` | `ba c4 00 00 00` | `mov    $0xc4,%edx` |
| `0x4120c5` | `e8 d2 fd ff ff` | `call   0x411e9c` |
| `0x4120ca` | `b8 3c 20 00 00` | `mov    $0x203c,%eax` |
| `0x4120cf` | `ba 18 01 00 00` | `mov    $0x118,%edx` |
| `0x4120d4` | `e8 c3 fd ff ff` | `call   0x411e9c` |
| `0x4120d9` | `b8 10 00 00 00` | `mov    $0x10,%eax` |
| `0x4120de` | `ba 1c 01 00 00` | `mov    $0x11c,%edx` |
| `0x4120e3` | `e8 b4 fd ff ff` | `call   0x411e9c` |
| `0x4120e8` | `8b 83 74 30 00 00` | `mov    0x3074(%ebx),%eax` |
| `0x4120ee` | `81 c0 00 02 00 00` | `add    $0x200,%eax` |
| `0x4120f4` | `ba 74 01 00 00` | `mov    $0x174,%edx` |
| `0x4120f9` | `e8 9e fd ff ff` | `call   0x411e9c` |
| `0x4120fe` | `8b 83 78 30 00 00` | `mov    0x3078(%ebx),%eax` |
| `0x412104` | `81 c0 00 02 00 00` | `add    $0x200,%eax` |
| `0x41210a` | `ba 60 00 00 00` | `mov    $0x60,%edx` |
| `0x41210f` | `e8 88 fd ff ff` | `call   0x411e9c` |
| `0x412114` | `8b 83 34 30 00 00` | `mov    0x3034(%ebx),%eax` |
| `0x41211a` | `ba 90 01 00 00` | `mov    $0x190,%edx` |
| `0x41211f` | `e8 78 fd ff ff` | `call   0x411e9c` |
| `0x412124` | `8b 83 78 30 00 00` | `mov    0x3078(%ebx),%eax` |
| `0x41212a` | `ba 98 01 00 00` | `mov    $0x198,%edx` |
| `0x41212f` | `e8 68 fd ff ff` | `call   0x411e9c` |
| `0x412134` | `8b 83 74 30 00 00` | `mov    0x3074(%ebx),%eax` |
| `0x41213a` | `81 c0 00 04 00 00` | `add    $0x400,%eax` |
| `0x412140` | `ba 9c 01 00 00` | `mov    $0x19c,%edx` |
| `0x412145` | `e8 52 fd ff ff` | `call   0x411e9c` |
| `0x41214a` | `b8 02 00 00 00` | `mov    $0x2,%eax` |
| `0x41214f` | `8b 8b 78 30 00 00` | `mov    0x3078(%ebx),%ecx` |
| `0x412155` | `81 f9 00 00 00 00` | `cmp    $0x0,%ecx` |
| `0x41215b` | `0f 84 05 00 00 00` | `je     0x412166` |
| `0x412161` | `b8 03 00 00 00` | `mov    $0x3,%eax` |
| `0x412166` | `ba 46 00 00 00` | `mov    $0x46,%edx` |
| `0x41216b` | `e8 37 fd ff ff` | `call   0x411ea7` |
| `0x412170` | `8b 83 30 30 00 00` | `mov    0x3030(%ebx),%eax` |
| `0x412176` | `03 83 50 30 00 00` | `add    0x3050(%ebx),%eax` |
| `0x41217c` | `e8 05 fd ff ff` | `call   0x411e86` |
| `0x412181` | `ba 90 00 00 00` | `mov    $0x90,%edx` |
| `0x412186` | `e8 11 fd ff ff` | `call   0x411e9c` |
| `0x41218b` | `8b 8b 1c 30 00 00` | `mov    0x301c(%ebx),%ecx` |
| `0x412191` | `ba 00 02 00 00` | `mov    $0x200,%edx` |
| `0x412196` | `e8 1b e0 ff ff` | `call   0x4101b6` |
| `0x41219b` | `8b 8b 14 30 00 00` | `mov    0x3014(%ebx),%ecx` |
| `0x4121a1` | `8b 93 30 30 00 00` | `mov    0x3030(%ebx),%edx` |
| `0x4121a7` | `e8 0a e0 ff ff` | `call   0x4101b6` |
| `0x4121ac` | `8b 83 74 30 00 00` | `mov    0x3074(%ebx),%eax` |
| `0x4121b2` | `8b 8b 30 30 00 00` | `mov    0x3030(%ebx),%ecx` |
| `0x4121b8` | `29 c8` | `sub    %ecx,%eax` |
| `0x4121ba` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x4121c0` | `0f 84 0d 00 00 00` | `je     0x4121d3` |
| `0x4121c6` | `89 c2` | `mov    %eax,%edx` |
| `0x4121c8` | `8b 8b 2c 30 00 00` | `mov    0x302c(%ebx),%ecx` |
| `0x4121ce` | `e8 e3 df ff ff` | `call   0x4101b6` |
| `0x4121d3` | `8b 8b 28 30 00 00` | `mov    0x3028(%ebx),%ecx` |
| `0x4121d9` | `ba a0 00 00 00` | `mov    $0xa0,%edx` |
| `0x4121de` | `e8 d3 df ff ff` | `call   0x4101b6` |
| `0x4121e3` | `8b 8b 2c 30 00 00` | `mov    0x302c(%ebx),%ecx` |
| `0x4121e9` | `ba 60 01 00 00` | `mov    $0x160,%edx` |
| `0x4121ee` | `e8 c3 df ff ff` | `call   0x4101b6` |
| `0x4121f3` | `8b 83 78 30 00 00` | `mov    0x3078(%ebx),%eax` |
| `0x4121f9` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x4121ff` | `0f 84 38 00 00 00` | `je     0x41223d` |
| `0x412205` | `8b 8b 18 30 00 00` | `mov    0x3018(%ebx),%ecx` |
| `0x41220b` | `8b 93 34 30 00 00` | `mov    0x3034(%ebx),%edx` |
| `0x412211` | `e8 a0 df ff ff` | `call   0x4101b6` |
| `0x412216` | `8b 83 78 30 00 00` | `mov    0x3078(%ebx),%eax` |
| `0x41221c` | `8b 8b 34 30 00 00` | `mov    0x3034(%ebx),%ecx` |
| `0x412222` | `29 c8` | `sub    %ecx,%eax` |
| `0x412224` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x41222a` | `0f 84 0d 00 00 00` | `je     0x41223d` |
| `0x412230` | `89 c2` | `mov    %eax,%edx` |
| `0x412232` | `8b 8b 2c 30 00 00` | `mov    0x302c(%ebx),%ecx` |
| `0x412238` | `e8 79 df ff ff` | `call   0x4101b6` |
| `0x41223d` | `c3` | `ret` |
| `0x41223e` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x412243` | `89 83 40 30 00 00` | `mov    %eax,0x3040(%ebx)` |
| `0x412249` | `31 c0` | `xor    %eax,%eax` |
| `0x41224b` | `89 83 68 30 00 00` | `mov    %eax,0x3068(%ebx)` |
| `0x412251` | `8b 83 68 30 00 00` | `mov    0x3068(%ebx),%eax` |
| `0x412257` | `69 c0 10 00 00 00` | `imul   $0x10,%eax,%eax` |
| `0x41225d` | `8d 8b 2d 35 00 00` | `lea    0x352d(%ebx),%ecx` |
| `0x412263` | `01 c1` | `add    %eax,%ecx` |
| `0x412265` | `e8 45 e3 ff ff` | `call   0x4105af` |
| `0x41226a` | `e8 59 e3 ff ff` | `call   0x4105c8` |
| `0x41226f` | `8b 83 68 30 00 00` | `mov    0x3068(%ebx),%eax` |
| `0x412275` | `69 c0 04 00 00 00` | `imul   $0x4,%eax,%eax` |
| `0x41227b` | `8d 8b 1d 35 00 00` | `lea    0x351d(%ebx),%ecx` |
| `0x412281` | `01 c1` | `add    %eax,%ecx` |
| `0x412283` | `8b 11` | `mov    (%ecx),%edx` |
| `0x412285` | `89 93 6c 30 00 00` | `mov    %edx,0x306c(%ebx)` |
| `0x41228b` | `8b 83 68 30 00 00` | `mov    0x3068(%ebx),%eax` |
| `0x412291` | `69 c0 04 00 00 00` | `imul   $0x4,%eax,%eax` |
| `0x412297` | `8d 8b 0d 35 00 00` | `lea    0x350d(%ebx),%ecx` |
| `0x41229d` | `01 c1` | `add    %eax,%ecx` |
| `0x41229f` | `8b 11` | `mov    (%ecx),%edx` |
| `0x4122a1` | `89 93 70 30 00 00` | `mov    %edx,0x3070(%ebx)` |
| `0x4122a7` | `8b 83 6c 30 00 00` | `mov    0x306c(%ebx),%eax` |
| `0x4122ad` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x4122b3` | `0f 84 3a 00 00 00` | `je     0x4122f3` |
| `0x4122b9` | `8b 83 70 30 00 00` | `mov    0x3070(%ebx),%eax` |
| `0x4122bf` | `69 c0 04 00 00 00` | `imul   $0x4,%eax,%eax` |
| `0x4122c5` | `8d 8b 75 34 00 00` | `lea    0x3475(%ebx),%ecx` |
| `0x4122cb` | `01 c1` | `add    %eax,%ecx` |
| `0x4122cd` | `8b 01` | `mov    (%ecx),%eax` |
| `0x4122cf` | `e8 6c de ff ff` | `call   0x410140` |
| `0x4122d4` | `8b 83 70 30 00 00` | `mov    0x3070(%ebx),%eax` |
| `0x4122da` | `40` | `inc    %eax` |
| `0x4122db` | `89 83 70 30 00 00` | `mov    %eax,0x3070(%ebx)` |
| `0x4122e1` | `8b 83 6c 30 00 00` | `mov    0x306c(%ebx),%eax` |
| `0x4122e7` | `48` | `dec    %eax` |
| `0x4122e8` | `89 83 6c 30 00 00` | `mov    %eax,0x306c(%ebx)` |
| `0x4122ee` | `e9 b4 ff ff ff` | `jmp    0x4122a7` |
| `0x4122f3` | `8b 83 68 30 00 00` | `mov    0x3068(%ebx),%eax` |
| `0x4122f9` | `40` | `inc    %eax` |
| `0x4122fa` | `89 83 68 30 00 00` | `mov    %eax,0x3068(%ebx)` |
| `0x412300` | `81 f8 04 00 00 00` | `cmp    $0x4,%eax` |
| `0x412306` | `0f 82 45 ff ff ff` | `jb     0x412251` |
| `0x41230c` | `c3` | `ret` |
| `0x41230d` | `81 fa 00 00 00 00` | `cmp    $0x0,%edx` |
| `0x412313` | `0f 8e 29 00 00 00` | `jle    0x412342` |
| `0x412319` | `52` | `push   %edx` |
| `0x41231a` | `81 fa 00 02 00 00` | `cmp    $0x200,%edx` |
| `0x412320` | `0f 86 05 00 00 00` | `jbe    0x41232b` |
| `0x412326` | `ba 00 02 00 00` | `mov    $0x200,%edx` |
| `0x41232b` | `8b 8b 2c 30 00 00` | `mov    0x302c(%ebx),%ecx` |
| `0x412331` | `e8 80 de ff ff` | `call   0x4101b6` |
| `0x412336` | `5a` | `pop    %edx` |
| `0x412337` | `81 ea 00 02 00 00` | `sub    $0x200,%edx` |
| `0x41233d` | `e9 cb ff ff ff` | `jmp    0x41230d` |
| `0x412342` | `c3` | `ret` |
| `0x412343` | `e8 54 fc ff ff` | `call   0x411f9c` |
| `0x412348` | `8b 83 30 30 00 00` | `mov    0x3030(%ebx),%eax` |
| `0x41234e` | `e8 33 fb ff ff` | `call   0x411e86` |
| `0x412353` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x412359` | `0f 85 05 00 00 00` | `jne    0x412364` |
| `0x41235f` | `b8 00 10 00 00` | `mov    $0x1000,%eax` |
| `0x412364` | `89 83 74 30 00 00` | `mov    %eax,0x3074(%ebx)` |
| `0x41236a` | `31 c0` | `xor    %eax,%eax` |
| `0x41236c` | `89 83 78 30 00 00` | `mov    %eax,0x3078(%ebx)` |
| `0x412372` | `8b 8b 34 30 00 00` | `mov    0x3034(%ebx),%ecx` |
| `0x412378` | `81 f9 00 00 00 00` | `cmp    $0x0,%ecx` |
| `0x41237e` | `0f 84 0d 00 00 00` | `je     0x412391` |
| `0x412384` | `89 c8` | `mov    %ecx,%eax` |
| `0x412386` | `e8 fb fa ff ff` | `call   0x411e86` |
| `0x41238b` | `89 83 78 30 00 00` | `mov    %eax,0x3078(%ebx)` |
| `0x412391` | `8d 8b 6d 35 00 00` | `lea    0x356d(%ebx),%ecx` |
| `0x412397` | `8b bb 1c 30 00 00` | `mov    0x301c(%ebx),%edi` |
| `0x41239d` | `ba 74 00 00 00` | `mov    $0x74,%edx` |
| `0x4123a2` | `e8 3d fb ff ff` | `call   0x411ee4` |
| `0x4123a7` | `8b 83 50 30 00 00` | `mov    0x3050(%ebx),%eax` |
| `0x4123ad` | `81 c0 00 80 04 08` | `add    $0x8048000,%eax` |
| `0x4123b3` | `ba 18 00 00 00` | `mov    $0x18,%edx` |
| `0x4123b8` | `e8 df fa ff ff` | `call   0x411e9c` |
| `0x4123bd` | `b8 01 00 00 00` | `mov    $0x1,%eax` |
| `0x4123c2` | `8b 8b 78 30 00 00` | `mov    0x3078(%ebx),%ecx` |
| `0x4123c8` | `81 f9 00 00 00 00` | `cmp    $0x0,%ecx` |
| `0x4123ce` | `0f 84 05 00 00 00` | `je     0x4123d9` |
| `0x4123d4` | `b8 02 00 00 00` | `mov    $0x2,%eax` |
| `0x4123d9` | `ba 2c 00 00 00` | `mov    $0x2c,%edx` |
| `0x4123de` | `e8 c4 fa ff ff` | `call   0x411ea7` |
| `0x4123e3` | `8b 83 74 30 00 00` | `mov    0x3074(%ebx),%eax` |
| `0x4123e9` | `81 c0 00 10 00 00` | `add    $0x1000,%eax` |
| `0x4123ef` | `ba 44 00 00 00` | `mov    $0x44,%edx` |
| `0x4123f4` | `e8 a3 fa ff ff` | `call   0x411e9c` |
| `0x4123f9` | `8b 83 74 30 00 00` | `mov    0x3074(%ebx),%eax` |
| `0x4123ff` | `81 c0 00 10 00 00` | `add    $0x1000,%eax` |
| `0x412405` | `ba 48 00 00 00` | `mov    $0x48,%edx` |
| `0x41240a` | `e8 8d fa ff ff` | `call   0x411e9c` |
| `0x41240f` | `8b 83 74 30 00 00` | `mov    0x3074(%ebx),%eax` |
| `0x412415` | `81 c0 00 10 00 00` | `add    $0x1000,%eax` |
| `0x41241b` | `ba 58 00 00 00` | `mov    $0x58,%edx` |
| `0x412420` | `e8 77 fa ff ff` | `call   0x411e9c` |
| `0x412425` | `8b 83 54 30 00 00` | `mov    0x3054(%ebx),%eax` |
| `0x41242b` | `81 c0 00 80 04 08` | `add    $0x8048000,%eax` |
| `0x412431` | `81 e8 00 10 00 00` | `sub    $0x1000,%eax` |
| `0x412437` | `ba 5c 00 00 00` | `mov    $0x5c,%edx` |
| `0x41243c` | `e8 5b fa ff ff` | `call   0x411e9c` |
| `0x412441` | `8b 83 54 30 00 00` | `mov    0x3054(%ebx),%eax` |
| `0x412447` | `81 c0 00 80 04 08` | `add    $0x8048000,%eax` |
| `0x41244d` | `81 e8 00 10 00 00` | `sub    $0x1000,%eax` |
| `0x412453` | `ba 60 00 00 00` | `mov    $0x60,%edx` |
| `0x412458` | `e8 3f fa ff ff` | `call   0x411e9c` |
| `0x41245d` | `8b 83 78 30 00 00` | `mov    0x3078(%ebx),%eax` |
| `0x412463` | `81 c0 00 10 00 00` | `add    $0x1000,%eax` |
| `0x412469` | `ba 64 00 00 00` | `mov    $0x64,%edx` |
| `0x41246e` | `e8 29 fa ff ff` | `call   0x411e9c` |
| `0x412473` | `8b 83 78 30 00 00` | `mov    0x3078(%ebx),%eax` |
| `0x412479` | `81 c0 00 10 00 00` | `add    $0x1000,%eax` |
| `0x41247f` | `ba 68 00 00 00` | `mov    $0x68,%edx` |
| `0x412484` | `e8 13 fa ff ff` | `call   0x411e9c` |
| `0x412489` | `8b 8b 1c 30 00 00` | `mov    0x301c(%ebx),%ecx` |
| `0x41248f` | `ba 74 00 00 00` | `mov    $0x74,%edx` |
| `0x412494` | `e8 1d dd ff ff` | `call   0x4101b6` |
| `0x412499` | `ba 00 10 00 00` | `mov    $0x1000,%edx` |
| `0x41249e` | `81 ea 74 00 00 00` | `sub    $0x74,%edx` |
| `0x4124a4` | `e8 64 fe ff ff` | `call   0x41230d` |
| `0x4124a9` | `8b 8b 14 30 00 00` | `mov    0x3014(%ebx),%ecx` |
| `0x4124af` | `8b 93 30 30 00 00` | `mov    0x3030(%ebx),%edx` |
| `0x4124b5` | `e8 fc dc ff ff` | `call   0x4101b6` |
| `0x4124ba` | `8b 83 74 30 00 00` | `mov    0x3074(%ebx),%eax` |
| `0x4124c0` | `2b 83 30 30 00 00` | `sub    0x3030(%ebx),%eax` |
| `0x4124c6` | `89 c2` | `mov    %eax,%edx` |
| `0x4124c8` | `e8 40 fe ff ff` | `call   0x41230d` |
| `0x4124cd` | `8b 83 78 30 00 00` | `mov    0x3078(%ebx),%eax` |
| `0x4124d3` | `81 f8 00 00 00 00` | `cmp    $0x0,%eax` |
| `0x4124d9` | `0f 84 2e 00 00 00` | `je     0x41250d` |
| `0x4124df` | `ba 00 10 00 00` | `mov    $0x1000,%edx` |
| `0x4124e4` | `e8 24 fe ff ff` | `call   0x41230d` |
| `0x4124e9` | `8b 8b 18 30 00 00` | `mov    0x3018(%ebx),%ecx` |
| `0x4124ef` | `8b 93 34 30 00 00` | `mov    0x3034(%ebx),%edx` |
| `0x4124f5` | `e8 bc dc ff ff` | `call   0x4101b6` |
| `0x4124fa` | `8b 83 78 30 00 00` | `mov    0x3078(%ebx),%eax` |
| `0x412500` | `2b 83 34 30 00 00` | `sub    0x3034(%ebx),%eax` |
| `0x412506` | `89 c2` | `mov    %eax,%edx` |
| `0x412508` | `e8 00 fe ff ff` | `call   0x41230d` |
| `0x41250d` | `c3` | `ret` |
| `0x41250e` | `8d 8b 50 32 00 00` | `lea    0x3250(%ebx),%ecx` |
| `0x412514` | `8d bb 53 33 00 00` | `lea    0x3353(%ebx),%edi` |
| `0x41251a` | `e9 21 01 00 00` | `jmp    0x412640` |
| `0x41251f` | `8d 8b 48 32 00 00` | `lea    0x3248(%ebx),%ecx` |
| `0x412525` | `8d bb 3c 33 00 00` | `lea    0x333c(%ebx),%edi` |
| `0x41252b` | `e9 10 01 00 00` | `jmp    0x412640` |
| `0x412530` | `8d 8b 50 32 00 00` | `lea    0x3250(%ebx),%ecx` |
| `0x412536` | `8d bb 69 33 00 00` | `lea    0x3369(%ebx),%edi` |
| `0x41253c` | `e9 ff 00 00 00` | `jmp    0x412640` |
| `0x412541` | `8d 8b 5a 32 00 00` | `lea    0x325a(%ebx),%ecx` |
| `0x412547` | `8d bb 6f 33 00 00` | `lea    0x336f(%ebx),%edi` |
| `0x41254d` | `e9 ee 00 00 00` | `jmp    0x412640` |
| `0x412552` | `8d 8b 6e 32 00 00` | `lea    0x326e(%ebx),%ecx` |
| `0x412558` | `8d bb 79 33 00 00` | `lea    0x3379(%ebx),%edi` |
| `0x41255e` | `e9 dd 00 00 00` | `jmp    0x412640` |
| `0x412563` | `8d 8b 84 32 00 00` | `lea    0x3284(%ebx),%ecx` |
| `0x412569` | `8d bb 85 33 00 00` | `lea    0x3385(%ebx),%edi` |
| `0x41256f` | `e9 cc 00 00 00` | `jmp    0x412640` |
| `0x412574` | `8d 8b 9a 32 00 00` | `lea    0x329a(%ebx),%ecx` |
| `0x41257a` | `8d bb 69 33 00 00` | `lea    0x3369(%ebx),%edi` |
| `0x412580` | `e9 bb 00 00 00` | `jmp    0x412640` |
| `0x412585` | `8d 8b ac 32 00 00` | `lea    0x32ac(%ebx),%ecx` |
| `0x41258b` | `8d bb 93 33 00 00` | `lea    0x3393(%ebx),%edi` |
| `0x412591` | `e9 aa 00 00 00` | `jmp    0x412640` |
| `0x412596` | `8d 8b e2 32 00 00` | `lea    0x32e2(%ebx),%ecx` |
| `0x41259c` | `8d bb dd 33 00 00` | `lea    0x33dd(%ebx),%edi` |
| `0x4125a2` | `e9 99 00 00 00` | `jmp    0x412640` |
| `0x4125a7` | `8d 8b 30 33 00 00` | `lea    0x3330(%ebx),%ecx` |
| `0x4125ad` | `8d bb ea 33 00 00` | `lea    0x33ea(%ebx),%edi` |
| `0x4125b3` | `e9 88 00 00 00` | `jmp    0x412640` |
| `0x4125b8` | `8d 8b ee 32 00 00` | `lea    0x32ee(%ebx),%ecx` |
| `0x4125be` | `8d bb fd 33 00 00` | `lea    0x33fd(%ebx),%edi` |
| `0x4125c4` | `e9 77 00 00 00` | `jmp    0x412640` |
| `0x4125c9` | `8d 8b b7 32 00 00` | `lea    0x32b7(%ebx),%ecx` |
| `0x4125cf` | `8d bb 9f 33 00 00` | `lea    0x339f(%ebx),%edi` |
| `0x4125d5` | `e9 66 00 00 00` | `jmp    0x412640` |
| `0x4125da` | `8d 8b c4 32 00 00` | `lea    0x32c4(%ebx),%ecx` |
| `0x4125e0` | `8d bb b4 33 00 00` | `lea    0x33b4(%ebx),%edi` |
| `0x4125e6` | `e9 55 00 00 00` | `jmp    0x412640` |
| `0x4125eb` | `8d 8b d1 32 00 00` | `lea    0x32d1(%ebx),%ecx` |
| `0x4125f1` | `8d bb cf 33 00 00` | `lea    0x33cf(%ebx),%edi` |
| `0x4125f7` | `e9 44 00 00 00` | `jmp    0x412640` |
| `0x4125fc` | `8d 8b fe 32 00 00` | `lea    0x32fe(%ebx),%ecx` |
| `0x412602` | `8d bb fd 33 00 00` | `lea    0x33fd(%ebx),%edi` |
| `0x412608` | `e9 33 00 00 00` | `jmp    0x412640` |
| `0x41260d` | `8d 8b 0b 33 00 00` | `lea    0x330b(%ebx),%ecx` |
| `0x412613` | `8d bb 08 34 00 00` | `lea    0x3408(%ebx),%edi` |
| `0x412619` | `e9 22 00 00 00` | `jmp    0x412640` |
| `0x41261e` | `8d 8b 17 33 00 00` | `lea    0x3317(%ebx),%ecx` |
| `0x412624` | `8d bb 11 34 00 00` | `lea    0x3411(%ebx),%edi` |
| `0x41262a` | `e9 11 00 00 00` | `jmp    0x412640` |
| `0x41262f` | `8d 8b 23 33 00 00` | `lea    0x3323(%ebx),%ecx` |
| `0x412635` | `8d bb 08 34 00 00` | `lea    0x3408(%ebx),%edi` |
| `0x41263b` | `e9 00 00 00 00` | `jmp    0x412640` |
| `0x412640` | `89 8b c0 30 00 00` | `mov    %ecx,0x30c0(%ebx)` |
| `0x412646` | `89 bb c4 30 00 00` | `mov    %edi,0x30c4(%ebx)` |
| `0x41264c` | `8b 83 c8 30 00 00` | `mov    0x30c8(%ebx),%eax` |
| `0x412652` | `89 83 cc 30 00 00` | `mov    %eax,0x30cc(%ebx)` |
| `0x412658` | `8d 8b 1f 34 00 00` | `lea    0x341f(%ebx),%ecx` |
| `0x41265e` | `e8 6c db ff ff` | `call   0x4101cf` |
| `0x412663` | `8b 8b c0 30 00 00` | `mov    0x30c0(%ebx),%ecx` |
| `0x412669` | `e8 61 db ff ff` | `call   0x4101cf` |
| `0x41266e` | `8d 8b 29 34 00 00` | `lea    0x3429(%ebx),%ecx` |
| `0x412674` | `e8 56 db ff ff` | `call   0x4101cf` |
| `0x412679` | `8b 83 10 30 00 00` | `mov    0x3010(%ebx),%eax` |
| `0x41267f` | `e8 77 db ff ff` | `call   0x4101fb` |
| `0x412684` | `8d 8b 33 34 00 00` | `lea    0x3433(%ebx),%ecx` |
| `0x41268a` | `e8 40 db ff ff` | `call   0x4101cf` |
| `0x41268f` | `8b 8b c4 30 00 00` | `mov    0x30c4(%ebx),%ecx` |
| `0x412695` | `e8 35 db ff ff` | `call   0x4101cf` |
| `0x41269a` | `8d 8b 41 34 00 00` | `lea    0x3441(%ebx),%ecx` |
| `0x4126a0` | `e8 2a db ff ff` | `call   0x4101cf` |
| `0x4126a5` | `8d 8b 00 31 00 00` | `lea    0x3100(%ebx),%ecx` |
| `0x4126ab` | `e8 1f db ff ff` | `call   0x4101cf` |
| `0x4126b0` | `8d 8b 4e 34 00 00` | `lea    0x344e(%ebx),%ecx` |
| `0x4126b6` | `e8 14 db ff ff` | `call   0x4101cf` |
| `0x4126bb` | `6a 02` | `push   $0x2` |
| `0x4126bd` | `ff 93 44 20 00 00` | `call   *0x2044(%ebx)` |

## 3. What is deliberately not here

`seed2` implements CORE: the 29 mnemonics, the four memory operand kinds and
the five directives that `stage1/compiler.indus` uses. Nine mnemonics the full
assembler carries are absent — `test`, `jg`, `and`, `not`, `movsx`, `idiv`,
`cdq`, `int`, `nop` — together with their encoders and their keyword strings.
Their keyword table entries do not appear in `.data`, and a program that names
one is rejected with `E_UNKNOWN_INSTRUCTION`, which `tests/phase5.sh` asserts.
