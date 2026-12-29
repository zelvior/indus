/* compiler/indus.s -- Indus stage-1 assembler (bootstrap rung 1)
 *
 * Reads an Indus *assembly subset* program on stdin and writes a complete i386
 * PE32 executable on stdout. No libc, no CRT, no host-language runtime: the only
 * outside contract is three Linux syscalls (read/write/exit), which is why this
 * rung is i386 ELF while everything it *produces* is Windows PE32.
 *
 * Why assembly for rung 1: Indus has no front end yet, so the first tool cannot
 * be written in Indus. This is the classic bootstrap ladder -- hand bytes (the
 * Phase 0 seed) -> stage 1 (this assembler) -> stage 2 written in Indus and
 * assembled by stage 1 -> ... -> Phase 3 fixpoint, at which point neither
 * binutils nor this file is needed to rebuild the toolchain.
 *
 * Input language (canonical subset; see docs/PHASE1.md):
 *
 *     unit hello
 *     entry start
 *     text
 *     start:
 *       push -11
 *       call import0
 *       mov esi, eax
 *       lea edi, [ebx+msg]
 *       mov ecx, 26
 *       call puts
 *       push 0
 *       call import2
 *     puts:
 *       push 0
 *       lea eax, [ebx+written]
 *       push eax
 *       push ecx
 *       push edi
 *       push esi
 *       call import1
 *       ret
 *     data
 *     msg: bytes "hello from indus on pe32\n"
 *     written: dword 0
 *     end
 *     end
 *
 * Stage 1 emits a 12-byte prologue before user code, so programs can address
 * data with ebx = ImageBase (0x00400000), exactly like the Phase 0 seed:
 *
 *     e8 00 00 00 00    call $+5
 *     5b                pop  ebx
 *     81 eb 05 10 00 00 sub  ebx, 0x1005      ; ebx = 0x00400000
 *
 * The output container is Phase 0's proven one: seed.exe's 512-byte header and
 * 512-byte .idata blob are baked in (compiler/pe_template.inc), and only two
 * fields are patched -- AddressOfEntryPoint and .text VirtualSize. Emitted files
 * are therefore 1536 bytes and structurally identical to seed.exe.
 *
 * Imports available to user code: import0 = GetStdHandle (IAT 0x2038),
 * import1 = WriteFile (0x203C), import2 = ExitProcess (0x2040).
 *
 * Exit codes: 0 = wrote an executable, 2 = source rejected (JSON on stderr).
 */

    .intel_syntax noprefix

    .set SYS_exit,  1
    .set SYS_read,  3
    .set SYS_write, 4

    .set MAXTEXT,   0x200
    .set MAXLABELS, 64
    .set MAXFIXUPS, 128
    .set MAXSRC,    16384
    .set OUTSIZE,   1536

    .section .text
    .globl _start
_start:
    cld
    call    src_read
    call    assemble
    call    emit_pe
    xor     ebx, ebx
do_exit:
    mov     eax, SYS_exit
    int     0x80

/* ============================ process exit / io ============================ */

/* wr: ebx = fd, ecx = buffer, edx = length */
wr:
    test    edx, edx
    jz      2f
1:  mov     eax, SYS_write
    int     0x80
    cmp     eax, 0
    jle     2f
    add     ecx, eax
    sub     edx, eax
    jnz     1b
2:  ret

/* strlen: ecx = string -> eax = length */
strlen:
    xor     eax, eax
1:  cmp     byte ptr [ecx+eax], 0
    je      2f
    inc     eax
    jmp     1b
2:  ret

/* wr_str: ecx = NUL-terminated string -> stderr */
wr_str:
    push    ecx
    call    strlen
    pop     ecx
    mov     edx, eax
    mov     ebx, 2
    jmp     wr

/* wr_num: eax = unsigned value -> stderr as decimal */
wr_num:
    push    ebx
    push    edx
    push    esi
    mov     esi, OFFSET numbuf
    add     esi, 12
    mov     ebx, 10
1:  xor     edx, edx
    div     ebx
    add     dl, 48
    dec     esi
    mov     [esi], dl
    test    eax, eax
    jnz     1b
    mov     ecx, esi
    mov     edx, OFFSET numbuf
    add     edx, 12
    sub     edx, ecx
    mov     ebx, 2
    call    wr
    pop     esi
    pop     edx
    pop     ebx
    ret

/* perr: esi = error code string, edi = expected string -> JSON on stderr, exit 2 */
perr:
    mov     [errcode], esi
    mov     [errexp], edi
    mov     ecx, OFFSET json_a
    call    wr_str
    mov     ecx, [errcode]
    call    wr_str
    mov     ecx, OFFSET json_b
    call    wr_str
    mov     eax, [lineno]
    call    wr_num
    mov     ecx, OFFSET json_c
    call    wr_str
    mov     ecx, [errexp]
    call    wr_str
    mov     ecx, OFFSET json_d
    call    wr_str
    mov     ecx, OFFSET namebuf
    call    wr_str
    mov     ecx, OFFSET json_e
    call    wr_str
    mov     ebx, 2
    jmp     do_exit

/* ================================ input =================================== */

/* src_read: slurp stdin into srcbuf, NUL-terminate, set srclen */
src_read:
    mov     dword ptr [srclen], 0
1:  mov     edx, MAXSRC - 8
    sub     edx, [srclen]
    jbe     2f
    mov     ecx, OFFSET srcbuf
    add     ecx, [srclen]
    xor     ebx, ebx
    mov     eax, SYS_read
    int     0x80
    test    eax, eax
    jle     2f
    add     [srclen], eax
    jmp     1b
2:  mov     ecx, OFFSET srcbuf
    add     ecx, [srclen]
    mov     byte ptr [ecx], 0
    ret

/* =============================== scanning ================================= */

/* skip_blanks: advance cursor over spaces and tabs */
skip_blanks:
    mov     esi, [cursor]
1:  mov     al, [esi]
    cmp     al, 32
    je      2f
    cmp     al, 9
    je      2f
    mov     [cursor], esi
    ret
2:  inc     esi
    jmp     1b

/* skip_sep: skip blanks, an optional comma, then blanks */
skip_sep:
    call    skip_blanks
    mov     esi, [cursor]
    cmp     byte ptr [esi], 44
    jne     1f
    inc     esi
    mov     [cursor], esi
1:  call    skip_blanks
    ret

/* at_eol -> eax = 1 at end of line, comment or end of input */
at_eol:
    call    skip_blanks
    mov     esi, [cursor]
    mov     al, [esi]
    test    al, al
    je      1f
    cmp     al, 10
    je      1f
    cmp     al, 13
    je      1f
    cmp     al, 35
    je      1f
    xor     eax, eax
    ret
1:  mov     eax, 1
    ret

/* skip_to_next_line: advance past the newline (or to end of input) */
skip_to_next_line:
    mov     esi, [cursor]
1:  mov     al, [esi]
    test    al, al
    je      2f
    inc     esi
    cmp     al, 10
    jne     1b
    mov     [cursor], esi
    inc     dword ptr [lineno]
    ret
2:  mov     [cursor], esi
    ret

/* streq: esi = literal -> eax = 1 if it equals namebuf */
streq:
    mov     edi, OFFSET namebuf
1:  mov     al, [esi]
    cmp     al, [edi]
    jne     2f
    test    al, al
    je      3f
    inc     esi
    inc     edi
    jmp     1b
2:  xor     eax, eax
    ret
3:  mov     eax, 1
    ret

/* rd_ident: read [A-Za-z0-9_.]+ into namebuf (zero padded), eax = length */
rd_ident:
    push    edi
    push    ecx
    mov     edi, OFFSET namebuf
    mov     ecx, 16
    xor     eax, eax
    rep     stosb
    pop     ecx
    pop     edi
    call    skip_blanks
    mov     esi, [cursor]
    mov     edi, OFFSET namebuf
    xor     ebx, ebx
1:  mov     al, [esi]
    cmp     al, 65
    jb      2f
    cmp     al, 90
    jbe     3f
    cmp     al, 97
    jb      2f
    cmp     al, 122
    jbe     3f
2:  cmp     al, 95
    je      3f
    cmp     al, 46
    je      3f
    cmp     al, 48
    jb      4f
    cmp     al, 57
    jbe     3f
    jmp     4f
3:  cmp     ebx, 15
    jae     5f
    mov     [edi+ebx], al
    inc     ebx
    inc     esi
    jmp     1b
4:  mov     byte ptr [edi+ebx], 0
    mov     [cursor], esi
    mov     eax, ebx
    ret
5:  inc     esi
    jmp     1b

/* rd_reg: eax = register index 0..7, or -1 (cursor restored when not a register) */
rd_reg:
    mov     eax, [cursor]
    mov     [savcur], eax
    call    rd_ident
    mov     esi, OFFSET regnames
    xor     ebx, ebx
1:  push    esi
    call    streq
    pop     esi
    test    eax, eax
    jnz     2f
    add     esi, 4
    inc     ebx
    cmp     ebx, 8
    jb      1b
    mov     eax, [savcur]
    mov     [cursor], eax
    mov     eax, -1
    ret
2:  mov     eax, ebx
    ret

/* rd_num: eax = value of decimal / 0x hex literal, optional leading '-' */
rd_num:
    call    skip_blanks
    mov     esi, [cursor]
    xor     ebx, ebx
    cmp     byte ptr [esi], 45
    jne     1f
    mov     ebx, 1
    inc     esi
1:  mov     al, [esi]
    cmp     al, 48
    jne     2f
    cmp     byte ptr [esi+1], 120
    je      5f
    cmp     byte ptr [esi+1], 88
    je      5f
2:  xor     ecx, ecx
3:  mov     al, [esi]
    cmp     al, 48
    jb      4f
    cmp     al, 57
    ja      4f
    imul    ecx, ecx, 10
    mov     edx, 0
    mov     dl, al
    sub     edx, 48
    add     ecx, edx
    inc     esi
    jmp     3b
4:  mov     [cursor], esi
    mov     eax, ecx
    test    ebx, ebx
    jz      6f
    neg     eax
6:  ret
5:  add     esi, 2
    xor     ecx, ecx
7:  mov     al, [esi]
    cmp     al, 48
    jb      8f
    cmp     al, 57
    jbe     10f
8:  cmp     al, 97
    jb      9f
    cmp     al, 102
    jbe     11f
9:  cmp     al, 65
    jb      12f
    cmp     al, 70
    ja      12f
    mov     edx, 0
    mov     dl, al
    sub     edx, 55
    jmp     13f
11: mov     edx, 0
    mov     dl, al
    sub     edx, 87
    jmp     13f
10: mov     edx, 0
    mov     dl, al
    sub     edx, 48
13: shl     ecx, 4
    add     ecx, edx
    inc     esi
    jmp     7b
12: mov     [cursor], esi
    mov     eax, ecx
    test    ebx, ebx
    jz      14f
    neg     eax
14: ret

/* =============================== emitting ================================= */

/* eb: al = byte to append to textbuf */
eb:
    mov     edi, [textlen]
    cmp     edi, MAXTEXT
    jae     err_full
    add     edi, OFFSET textbuf
    mov     [edi], al
    inc     dword ptr [textlen]
    ret

/* ed: eax = dword to append to textbuf */
ed:
    mov     edi, [textlen]
    cmp     edi, MAXTEXT - 4
    ja      err_full
    add     edi, OFFSET textbuf
    mov     [edi], eax
    add     dword ptr [textlen], 4
    ret

/* copy16: esi = source, edi = destination */
copy16:
    mov     ecx, 16
    cld
    rep     movsb
    ret

/* lab_add: define namebuf at current textlen */
lab_add:
    mov     eax, [nlabels]
    cmp     eax, MAXLABELS
    jae     err_many
    imul    edi, eax, 16
    add     edi, OFFSET labels
    mov     esi, OFFSET namebuf
    call    copy16
    mov     eax, [nlabels]
    imul    eax, eax, 16
    mov     edx, [textlen]
    mov     [labels+eax+12], edx
    inc     dword ptr [nlabels]
    ret

/* lab_find: namebuf -> eax = offset, or -1 */
lab_find:
    xor     ebx, ebx
1:  cmp     ebx, [nlabels]
    jae     2f
    imul    esi, ebx, 16
    add     esi, OFFSET labels
    push    esi
    call    streq
    pop     esi
    test    eax, eax
    jnz     3f
    inc     ebx
    jmp     1b
2:  mov     eax, -1
    ret
3:  imul    esi, ebx, 16
    mov     eax, [labels+esi+12]
    ret

/* fix_add: ebx = kind (0 rel32, 1 absolute RVA), ecx = field offset, namebuf.
 * Records the current line too, so a reference that never resolves can be
 * reported at the line that made it rather than at the end of the file. */
fix_add:
    mov     eax, [nfixups]
    cmp     eax, MAXFIXUPS
    jae     err_many
    imul    edi, eax, 24
    add     edi, OFFSET fixups
    mov     [edi], ecx
    mov     [edi+4], ebx
    mov     ecx, [lineno]
    mov     [edi+20], ecx
    push    edi
    add     edi, 8
    mov     ecx, 12
    mov     esi, OFFSET namebuf
    cld
    rep     movsb
    pop     edi
    inc     dword ptr [nfixups]
    ret

/* fix_apply: patch every recorded reference now that all labels are known */
fix_apply:
    xor     ebp, ebp
1:  cmp     ebp, [nfixups]
    jae     9f
    imul    edi, ebp, 24
    add     edi, OFFSET fixups
    push    edi
    lea     esi, [edi+8]
    mov     edi, OFFSET namebuf
    call    copy16
    call    lab_find
    pop     edi
    cmp     eax, -1
    je      2f
    mov     ecx, [edi]
    mov     ebx, [edi+4]
    test    ebx, ebx
    jnz     3f
    sub     eax, ecx
    sub     eax, 4
    jmp     4f
3:  add     eax, 0x1000
4:  mov     edi, OFFSET textbuf
    add     edi, ecx
    mov     [edi], eax
    inc     ebp
    jmp     1b
2:  mov     eax, [edi+20]
    mov     [lineno], eax
    jmp     err_undef
9:  ret

/* ============================== assembling ================================ */

assemble:
    mov     dword ptr [cursor], OFFSET srcbuf
    mov     dword ptr [lineno], 1
    mov     dword ptr [sec], 0
    mov     dword ptr [textlen], 0
    mov     dword ptr [nlabels], 0
    mov     dword ptr [nfixups], 0
    mov     dword ptr [entryset], 0

    /* fixed prologue: establish ebx = ImageBase */
    mov     al, 0xe8
    call    eb
    xor     eax, eax
    call    eb
    call    eb
    call    eb
    call    eb
    mov     al, 0x5b
    call    eb
    mov     al, 0x81
    call    eb
    mov     al, 0xeb
    call    eb
    mov     al, 0x05
    call    eb
    mov     al, 0x10
    call    eb
    xor     eax, eax
    call    eb
    call    eb

line_loop:
    call    at_eol
    test    eax, eax
    jz      stmt
    mov     esi, [cursor]
    cmp     byte ptr [esi], 0
    je     1f
    call    skip_to_next_line
    jmp     line_loop
1:  ret

stmt:
    call    rd_ident
    cmp     eax, 0
    je      err_stmt
    call    skip_blanks
    mov     esi, [cursor]
    cmp     byte ptr [esi], 58
    je      do_label

    mov     esi, OFFSET k_unit
    call    streq
    test    eax, eax
    jnz     stmt_done
    mov     esi, OFFSET k_entry
    call    streq
    test    eax, eax
    jnz     do_entry
    mov     esi, OFFSET k_text
    call    streq
    test    eax, eax
    jnz     do_text
    mov     esi, OFFSET k_data
    call    streq
    test    eax, eax
    jnz     do_data
    mov     esi, OFFSET k_end
    call    streq
    test    eax, eax
    jnz     do_end

    cmp     dword ptr [sec], 1
    je      instr
    cmp     dword ptr [sec], 2
    je      data_stmt
    jmp     err_stmt

do_label:
    call    lab_add
    mov     esi, [cursor]
    inc     esi
    mov     [cursor], esi
    call    at_eol
    test    eax, eax
    jnz     stmt_done
    jmp     stmt

do_entry:
    call    rd_ident
    cmp     eax, 0
    je      err_label
    mov     esi, OFFSET namebuf
    mov     edi, OFFSET entryname
    call    copy16
    mov     dword ptr [entryset], 1
    mov     eax, [lineno]
    mov     [entryline], eax
    jmp     stmt_done

do_text:
    mov     dword ptr [sec], 1
    jmp     stmt_done

do_data:
    mov     dword ptr [sec], 2
    jmp     stmt_done

do_end:
    mov     dword ptr [sec], 0
    jmp     stmt_done

stmt_done:
    call    skip_to_next_line
    jmp     line_loop

/* ------------------------------ instructions ------------------------------ */

instr:
    mov     esi, OFFSET i_push
    call    streq
    test    eax, eax
    jnz     ins_push
    mov     esi, OFFSET i_mov
    call    streq
    test    eax, eax
    jnz     ins_mov
    mov     esi, OFFSET i_lea
    call    streq
    test    eax, eax
    jnz     ins_lea
    mov     esi, OFFSET i_call
    call    streq
    test    eax, eax
    jnz     ins_call
    mov     esi, OFFSET i_ret
    call    streq
    test    eax, eax
    jnz     ins_ret
    mov     esi, OFFSET i_nop
    call    streq
    test    eax, eax
    jnz     ins_nop
    mov     esi, OFFSET i_xor
    call    streq
    test    eax, eax
    jnz     ins_xor
    mov     esi, OFFSET i_add
    call    streq
    test    eax, eax
    jnz     ins_add
    mov     esi, OFFSET i_sub
    call    streq
    test    eax, eax
    jnz     ins_sub
    mov     esi, OFFSET i_cmp
    call    streq
    test    eax, eax
    jnz     ins_cmp
    mov     esi, OFFSET i_inc
    call    streq
    test    eax, eax
    jnz     ins_inc
    mov     esi, OFFSET i_imul
    call    streq
    test    eax, eax
    jnz     ins_imul
    mov     esi, OFFSET i_jmp
    call    streq
    test    eax, eax
    jnz     ins_jmp
    mov     esi, OFFSET i_jne
    call    streq
    test    eax, eax
    jnz     ins_jne
    mov     esi, OFFSET i_je
    call    streq
    test    eax, eax
    jnz     ins_je
    mov     esi, OFFSET i_jb
    call    streq
    test    eax, eax
    jnz     ins_jb
    mov     esi, OFFSET i_jbe
    call    streq
    test    eax, eax
    jnz     ins_jbe
    mov     esi, OFFSET i_ja
    call    streq
    test    eax, eax
    jnz     ins_ja
    mov     esi, OFFSET i_jae
    call    streq
    test    eax, eax
    jnz     ins_jae
    jmp     err_unknown

ins_ret:
    mov     al, 0xc3
    call    eb
    jmp     stmt_done

ins_nop:
    mov     al, 0x90
    call    eb
    jmp     stmt_done

/* Every handler keeps its operands in memory (r_dst / r_src / r_imm / r_op):
 * rd_ident, rd_reg and the emitters all use ebx, esi, edi and ecx as scratch,
 * so registers can never carry a value across a helper call. */

ins_push:
    call    rd_reg
    cmp     eax, -1
    jne     1f
    call    rd_num
    mov     [r_imm], eax
    cmp     eax, -128
    jl      2f
    cmp     eax, 127
    jg      2f
    mov     al, 0x6a
    call    eb
    mov     eax, [r_imm]
    call    eb
    jmp     stmt_done
2:  mov     al, 0x68
    call    eb
    mov     eax, [r_imm]
    call    ed
    jmp     stmt_done
1:  mov     [r_dst], eax
    add     eax, 0x50
    call    eb
    jmp     stmt_done

ins_mov:
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_dst], eax
    call    skip_sep
    call    rd_reg
    cmp     eax, -1
    je      1f
    mov     [r_src], eax
    mov     al, 0x89
    call    eb
    mov     eax, [r_src]
    shl     eax, 3
    or      eax, [r_dst]
    or      eax, 0xc0
    call    eb
    jmp     stmt_done
1:  mov     eax, [r_dst]
    add     eax, 0xb8
    call    eb
    call    rd_num
    call    ed
    jmp     stmt_done

ins_lea:
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_dst], eax
    call    skip_sep
    call    skip_blanks
    mov     esi, [cursor]
    cmp     byte ptr [esi], 91
    jne     err_operand
    inc     esi
    mov     [cursor], esi
    call    rd_ident
    mov     esi, OFFSET n_ebx
    call    streq
    test    eax, eax
    jz      err_operand
    call    skip_blanks
    mov     esi, [cursor]
    cmp     byte ptr [esi], 43
    jne     err_operand
    inc     esi
    mov     [cursor], esi
    call    rd_ident
    cmp     eax, 0
    je      err_label
    mov     al, 0x8d
    call    eb
    mov     eax, [r_dst]
    shl     eax, 3
    or      eax, 0x83
    call    eb
    mov     ecx, [textlen]
    mov     ebx, 1
    call    fix_add
    xor     eax, eax
    call    ed
    jmp     stmt_done

ins_call:
    call    rd_ident
    cmp     eax, 0
    je      err_label
    mov     esi, OFFSET n_import0
    call    streq
    test    eax, eax
    jnz     1f
    mov     esi, OFFSET n_import1
    call    streq
    test    eax, eax
    jnz     2f
    mov     esi, OFFSET n_import2
    call    streq
    test    eax, eax
    jnz     3f
    mov     al, 0xe8
    call    eb
    mov     ecx, [textlen]
    xor     ebx, ebx
    call    fix_add
    xor     eax, eax
    call    ed
    jmp     stmt_done
1:  mov     eax, 0x2038
    jmp     4f
2:  mov     eax, 0x203c
    jmp     4f
3:  mov     eax, 0x2040
4:  mov     [r_imm], eax
    mov     al, 0xff
    call    eb
    mov     al, 0x93
    call    eb
    mov     eax, [r_imm]
    call    ed
    jmp     stmt_done

ins_xor:
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_dst], eax
    call    skip_sep
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_src], eax
    mov     al, 0x31
    call    eb
    mov     eax, [r_src]
    shl     eax, 3
    or      eax, [r_dst]
    or      eax, 0xc0
    call    eb
    jmp     stmt_done

ins_add:
    mov     dword ptr [r_op], 0
    mov     dword ptr [r_op2], 0x01
    jmp     ins_alu
ins_sub:
    mov     dword ptr [r_op], 5
    mov     dword ptr [r_op2], 0x29
    jmp     ins_alu
ins_cmp:
    mov     dword ptr [r_op], 7
    mov     dword ptr [r_op2], 0x39
ins_alu:
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_dst], eax
    call    skip_sep
    call    rd_reg
    cmp     eax, -1
    je      1f
    /* reg, reg form: 01/29/39 /r */
    mov     [r_src], eax
    mov     eax, [r_op2]
    call    eb
    mov     eax, [r_src]
    shl     eax, 3
    or      eax, [r_dst]
    or      eax, 0xc0
    call    eb
    jmp     stmt_done
1:  /* reg, imm32 form: 81 /digit id */
    call    rd_num
    mov     [r_imm], eax
    mov     al, 0x81
    call    eb
    mov     eax, [r_op]
    shl     eax, 3
    or      eax, [r_dst]
    or      eax, 0xc0
    call    eb
    mov     eax, [r_imm]
    call    ed
    jmp     stmt_done

ins_inc:
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    add     eax, 0x40
    call    eb
    jmp     stmt_done

ins_imul:
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_dst], eax
    call    skip_sep
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_src], eax
    call    skip_sep
    call    rd_num
    mov     [r_imm], eax
    mov     al, 0x69
    call    eb
    mov     eax, [r_src]
    shl     eax, 3
    or      eax, [r_dst]
    or      eax, 0xc0
    call    eb
    mov     eax, [r_imm]
    call    ed
    jmp     stmt_done

ins_jmp:
    call    rd_ident
    cmp     eax, 0
    je      err_label
    mov     al, 0xe9
    call    eb
    mov     ecx, [textlen]
    xor     ebx, ebx
    call    fix_add
    xor     eax, eax
    call    ed
    jmp     stmt_done

ins_jne:
    mov     dword ptr [r_op], 0x85
    jmp     ins_jcc
ins_je:
    mov     dword ptr [r_op], 0x84
    jmp     ins_jcc
ins_jb:
    mov     dword ptr [r_op], 0x82
    jmp     ins_jcc
ins_jbe:
    mov     dword ptr [r_op], 0x86
    jmp     ins_jcc
ins_ja:
    mov     dword ptr [r_op], 0x87
    jmp     ins_jcc
ins_jae:
    mov     dword ptr [r_op], 0x83
ins_jcc:
    call    rd_ident
    cmp     eax, 0
    je      err_label
    mov     al, 0x0f
    call    eb
    mov     eax, [r_op]
    call    eb
    mov     ecx, [textlen]
    xor     ebx, ebx
    call    fix_add
    xor     eax, eax
    call    ed
    jmp     stmt_done

/* -------------------------------- data ------------------------------------ */

data_stmt:
    mov     esi, OFFSET k_bytes
    call    streq
    test    eax, eax
    jnz     do_bytes
    mov     esi, OFFSET k_dword
    call    streq
    test    eax, eax
    jnz     do_dword
    jmp     err_stmt

do_dword:
    call    rd_num
    call    ed
    jmp     stmt_done

do_bytes:
    call    skip_blanks
    mov     esi, [cursor]
    cmp     byte ptr [esi], 34
    je      1f
    jmp     err_operand
1:  inc     esi
2:  mov     al, [esi]
    cmp     al, 0
    je      err_quote
    cmp     al, 10
    je      err_quote
    cmp     al, 34
    je      6f
    cmp     al, 92
    jne     5f
    inc     esi
    mov     al, [esi]
    cmp     al, 110
    jne     3f
    mov     al, 10
    jmp     5f
3:  cmp     al, 114
    jne     4f
    mov     al, 13
    jmp     5f
4:  cmp     al, 116
    jne     7f
    mov     al, 9
    jmp     5f
7:  cmp     al, 48
    jne     8f
    xor     al, al
    jmp     5f
8:  /* literal character after backslash */
5:  mov     [tmpch], al
    call    eb
    mov     al, [tmpch]
    inc     esi
    jmp     2b
6:  inc     esi
    mov     [cursor], esi
    jmp     stmt_done

/* ============================== output ==================================== */

emit_pe:
    call    fix_apply

    mov     esi, OFFSET entryname
    mov     edi, OFFSET namebuf
    call    copy16
    call    lab_find
    cmp     eax, -1
    jne     1f
    /* report the 'entry' statement's line, not the end of the file */
    mov     eax, [entryline]
    mov     [lineno], eax
    jmp     err_noentry
1:  add     eax, 0x1000
    mov     [entryrva], eax

    mov     esi, OFFSET pe_header
    mov     edi, OFFSET outbuf
    mov     ecx, 512
    cld
    rep     movsb

    mov     esi, OFFSET textbuf
    mov     edi, OFFSET outbuf
    add     edi, 512
    mov     ecx, [textlen]
    rep     movsb

    mov     ecx, 512
    sub     ecx, [textlen]
    xor     al, al
    rep     stosb

    mov     esi, OFFSET pe_idata
    mov     edi, OFFSET outbuf
    add     edi, 1024
    mov     ecx, 512
    rep     movsb

    mov     eax, [entryrva]
    mov     [outbuf+0x68], eax
    mov     eax, [textlen]
    mov     [outbuf+0x140], eax

    mov     ecx, OFFSET outbuf
    mov     edx, OUTSIZE
    mov     ebx, 1
    call    wr
    ret

/* =============================== errors =================================== */

err_full:
    mov     esi, OFFSET e_full
    mov     edi, OFFSET x_cap
    jmp     perr
err_many:
    mov     esi, OFFSET e_many
    mov     edi, OFFSET x_cap
    jmp     perr
err_operand:
    mov     esi, OFFSET e_operand
    mov     edi, OFFSET x_operand
    jmp     perr
err_label:
    mov     esi, OFFSET e_operand
    mov     edi, OFFSET x_label
    jmp     perr
err_stmt:
    mov     esi, OFFSET e_stmt
    mov     edi, OFFSET x_stmt
    jmp     perr
err_unknown:
    mov     esi, OFFSET e_unknown
    mov     edi, OFFSET x_instr
    jmp     perr
err_quote:
    mov     esi, OFFSET e_quote
    mov     edi, OFFSET x_quote
    jmp     perr
err_undef:
    mov     esi, OFFSET e_undef
    mov     edi, OFFSET x_label
    jmp     perr
err_noentry:
    mov     esi, OFFSET e_noentry
    mov     edi, OFFSET x_entry
    jmp     perr

/* ============================== data ====================================== */

    .section .rodata
k_unit:     .asciz "unit"
k_entry:    .asciz "entry"
k_text:     .asciz "text"
k_data:     .asciz "data"
k_end:      .asciz "end"
k_bytes:    .asciz "bytes"
k_dword:    .asciz "dword"

i_push:     .asciz "push"
i_mov:      .asciz "mov"
i_lea:      .asciz "lea"
i_call:     .asciz "call"
i_ret:      .asciz "ret"
i_nop:      .asciz "nop"
i_xor:      .asciz "xor"
i_add:      .asciz "add"
i_sub:      .asciz "sub"
i_cmp:      .asciz "cmp"
i_inc:      .asciz "inc"
i_imul:     .asciz "imul"
i_jmp:      .asciz "jmp"
i_jne:      .asciz "jne"
i_je:       .asciz "je"
i_jb:       .asciz "jb"
i_jbe:      .asciz "jbe"
i_ja:       .asciz "ja"
i_jae:      .asciz "jae"

n_import0:  .asciz "import0"
n_import1:  .asciz "import1"
n_import2:  .asciz "import2"
n_ebx:      .asciz "ebx"

regnames:   .ascii "eax\0ecx\0edx\0ebx\0esp\0ebp\0esi\0edi\0"

e_full:     .asciz "E_TEXT_FULL"
e_many:     .asciz "E_TABLE_FULL"
e_operand:  .asciz "E_OPERAND"
e_stmt:     .asciz "E_UNKNOWN_STATEMENT"
e_unknown:  .asciz "E_UNKNOWN_INSTRUCTION"
e_quote:    .asciz "E_UNTERMINATED_STRING"
e_undef:    .asciz "E_UNDEFINED_LABEL"
e_noentry:  .asciz "E_NO_ENTRY"

x_operand:  .asciz "register or immediate"
x_label:    .asciz "label"
x_stmt:     .asciz "statement"
x_instr:    .asciz "instruction"
x_quote:    .asciz "closing quote"
x_cap:      .asciz "capacity"
x_entry:    .asciz "entry label"

json_a:     .asciz "{\"code\":\""
json_b:     .asciz "\",\"line\":"
json_c:     .asciz ",\"expected\":\""
json_d:     .asciz "\",\"actual\":\""
json_e:     .asciz "\",\"fix\":\"docs/PHASE1.md#error-codes\"}\n"

    .include "compiler/pe_template.inc"

    .section .bss
    .align 4
cursor:     .space 4
lineno:     .space 4
sec:        .space 4
srclen:     .space 4
textlen:    .space 4
nlabels:    .space 4
nfixups:    .space 4
entryset:   .space 4
entryrva:   .space 4
entryline:  .space 4
savcur:     .space 4
errcode:    .space 4
errexp:     .space 4
tmpch:      .space 4
r_dst:      .space 4
r_src:      .space 4
r_imm:      .space 4
r_op:       .space 4
r_op2:      .space 4
namebuf:    .space 32
entryname:  .space 16
numbuf:     .space 16
labels:     .space 1024
fixups:     .space 3072
textbuf:    .space 1024
outbuf:     .space 2048
srcbuf:     .space 16384
