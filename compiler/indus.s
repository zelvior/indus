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
 *     81 eb 05 00 01 00 sub  ebx, 0x10005     ; ebx = 0x00400000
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

    .set MAXTEXT,   0x4000
    .set MAXLABELS, 1024
    .set MAXFIXUPS, 2048
    .set MAXDATA,   0x8000
    .set MAXSRC,    0x20000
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

/* src_read: slurp stdin into srcbuf, NUL-terminate, set srclen (MAXSRC-8) */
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
    /* the buffer must hold the whole program: a truncated source would
       compile into a silently wrong binary, so refuse it instead */
    mov     eax, MAXSRC - 8
    cmp     [srclen], eax
    jb      3f
    mov     eax, SYS_read
    xor     ebx, ebx
    mov     ecx, OFFSET probe
    mov     edx, 1
    int     0x80
    test    eax, eax
    jg      err_srcfull
3:  ret

/* err_srcfull: the source did not fit; report the first line that did not */
err_srcfull:
    mov     esi, OFFSET srcbuf
    mov     ecx, [srclen]
    xor     eax, eax
1:  test    ecx, ecx
    jz      2f
    cmp     byte ptr [esi], 10
    jne     3f
    inc     eax
3:  inc     esi
    dec     ecx
    jmp     1b
2:  inc     eax
    mov     [lineno], eax
    mov     esi, OFFSET msg_srcfull
    mov     edi, OFFSET namebuf
4:  mov     al, [esi]
    test    al, al
    jz      5f
    mov     [edi], al
    inc     esi
    inc     edi
    jmp     4b
5:  mov     byte ptr [edi], 0
    mov     esi, OFFSET e_srcfull
    mov     edi, OFFSET x_srcmax
    jmp     perr

/* =============================== scanning ================================= */

/* skip_blanks: advance cursor over spaces and tabs */
/* fmt_dec: write eax as decimal at [edi], NUL-terminated; all regs preserved */
fmt_dec:
    pushad
    mov     esi, OFFSET numscratch+8
    mov     byte ptr [esi], 0
    mov     ebx, 10
1:  xor     edx, edx
    div     ebx
    add     dl, 48
    dec     esi
    mov     [esi], dl
    test    eax, eax
    jnz     1b
2:  mov     al, [esi]
    mov     [edi], al
    inc     edi
    inc     esi
    test    al, al
    jnz     2b
    popad
    ret

/* fmt_local: namebuf <- ".L<digit>_<k>"  (eax = 0..9 digit, edi = k) */
fmt_local:
    pushad
    mov     esi, OFFSET namebuf
    mov     byte ptr [esi], 46
    mov     byte ptr [esi+1], 76
    add     al, 48
    mov     [esi+2], al
    mov     byte ptr [esi+3], 95
    mov     eax, edi
    lea     edi, [esi+4]
    call    fmt_dec
    popad
    ret

/* local_fix: numbered labels. "1:" .. "9:" are numbered per digit in source
 * order, so their real name is .L<digit>_<k>. A reference "1f" means the next
 * definition of 1, "1b" the most recent one. Anything else is left alone. */
local_fix:
    mov     esi, OFFSET namebuf
    movzx   eax, byte ptr [esi]
    cmp     al, 48
    jb      9f
    cmp     al, 57
    ja      9f
    movzx   edx, byte ptr [esi+1]
    cmp     dl, 102
    je      1f
    cmp     dl, 98
    je      2f
    jmp     9f
1:  sub     eax, 48
    mov     edi, [localcnt+eax*4]
    inc     edi
    call    fmt_local
    ret
2:  sub     eax, 48
    mov     edi, [localcnt+eax*4]
    test    edi, edi
    jz      9f
    call    fmt_local
9:  ret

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
5:  jmp     err_longname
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
    /* a numeric operand must start with '-' or a digit: a bare word where a
     * number belongs is a mistake, never a silent zero */
    mov     al, [esi]
    cmp     al, 45
    je      9f
    cmp     al, 48
    jb      err_operand
    cmp     al, 57
    ja      err_operand
9:  xor     ebx, ebx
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

/* db: al = byte to append to databuf */
db:
    mov     edi, [datalen]
    cmp     edi, MAXDATA
    jae     err_datafull
    add     edi, OFFSET databuf
    mov     [edi], al
    inc     dword ptr [datalen]
    ret

/* dd: eax = dword to append to databuf */
dd:
    mov     edi, [datalen]
    cmp     edi, MAXDATA - 4
    ja      err_datafull
    add     edi, OFFSET databuf
    mov     [edi], eax
    add     dword ptr [datalen], 4
    ret

/* copy16: esi = source, edi = destination */
copy16:
    mov     ecx, 16
    cld
    rep     movsb
    ret

/* lab_add: define namebuf at the current position of the open section.
 * Table entry: name[16] + RVA(4) = 20 bytes. The stored RVA is final
 * (0x1000 + textlen in .text, 0x3000 + datalen in .data), so `lea` fixups and
 * jump targets need no per-section arithmetic. */
lab_add:
    /* a label may only be defined once */
    pushad
    xor     ebx, ebx
1:  cmp     ebx, [nlabels]
    jae     2f
    imul    esi, ebx, 20
    add     esi, OFFSET labels
    call    streq
    test    eax, eax
    jnz     3f
    inc     ebx
    jmp     1b
3:  popad
    jmp     err_dup
2:  popad
    mov     eax, [nlabels]
    cmp     eax, MAXLABELS
    jae     err_many
    imul    edi, eax, 20
    add     edi, OFFSET labels
    mov     esi, OFFSET namebuf
    call    copy16
    mov     eax, [nlabels]
    imul    eax, eax, 20
    cmp     dword ptr [sec], 2
    jne     1f
    mov     edx, [datalen]
    add     edx, 0x3000
    jmp     2f
1:  mov     edx, [textlen]
    add     edx, 0x10000
2:  mov     [labels+eax+16], edx
    inc     dword ptr [nlabels]
    ret

/* lab_find: namebuf -> eax = the label's RVA, or -1 */
lab_find:
    xor     ebx, ebx
1:  cmp     ebx, [nlabels]
    jae     2f
    imul    esi, ebx, 20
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
3:  imul    esi, ebx, 20
    mov     eax, [labels+esi+16]
    ret

/* fix_add: ebx = kind (0 rel32, 1 absolute RVA), ecx = field offset, namebuf.
 * Records the current line too, so a reference that never resolves can be
 * reported at the line that made it rather than at the end of the file. */
fix_add:
    call    local_fix
    mov     eax, [nfixups]
    cmp     eax, MAXFIXUPS
    jae     err_many
    imul    edi, eax, 28
    add     edi, OFFSET fixups
    mov     [edi], ecx
    mov     [edi+4], ebx
    mov     ecx, [lineno]
    mov     [edi+24], ecx
    push    edi
    add     edi, 8
    mov     ecx, 16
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
    imul    edi, ebp, 28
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
    jnz     5f
    /* rel32: the target must be code, not data (data lives below 0x10000) */
    cmp     eax, 0x10000
    jb      6f
    sub     eax, 0x10000
    sub     eax, ecx
    sub     eax, 4
    jmp     4f
5:  /* absolute RVA (lea): the label's stored RVA is already final */
4:  mov     edi, OFFSET textbuf
    add     edi, ecx
    mov     [edi], eax
    inc     ebp
    jmp     1b
6:  mov     eax, [edi+24]
    mov     [lineno], eax
    jmp     err_labsec
2:  mov     eax, [edi+24]
    mov     [lineno], eax
    jmp     err_undef
9:  ret
/* ============================== assembling ================================ */

assemble:
    mov     dword ptr [cursor], OFFSET srcbuf
    mov     dword ptr [lineno], 1
    mov     dword ptr [sec], 0
    mov     dword ptr [textlen], 0
    mov     dword ptr [datalen], 0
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
    xor     eax, eax
    call    eb
    mov     al, 1
    call    eb
    xor     eax, eax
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
    jnz     do_unit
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
    /* a single digit defines a numbered local label: .L<digit>_<k> */
    mov     esi, OFFSET namebuf
    cmp     byte ptr [esi+1], 0
    jne     1f
    movzx   eax, byte ptr [esi]
    cmp     al, 48
    jb      1f
    cmp     al, 57
    ja      1f
    sub     eax, 48
    inc     dword ptr [localcnt+eax*4]
    mov     edi, [localcnt+eax*4]
    call    fmt_local
1:  call    lab_add
    mov     esi, [cursor]
    inc     esi
    mov     [cursor], esi
    call    at_eol
    test    eax, eax
    jnz     stmt_done
    jmp     stmt
do_unit:
    /* the unit name is required and ignored by the container */
    call    rd_ident
    cmp     eax, 0
    je      err_label
    jmp     stmt_done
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
    /* a statement ends at the newline: anything left over (an extra operand,
     * a stray word) is a mistake, not silently ignored */
    call    at_eol
    test    eax, eax
    jz      err_stmt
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
    mov     esi, OFFSET i_pop
    call    streq
    test    eax, eax
    jnz     ins_pop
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
    mov     esi, OFFSET i_div
    call    streq
    test    eax, eax
    jnz     ins_div
    mov     esi, OFFSET i_test
    call    streq
    test    eax, eax
    jnz     ins_test
    mov     esi, OFFSET i_dec
    call    streq
    test    eax, eax
    jnz     ins_dec
    mov     esi, OFFSET i_movzx
    call    streq
    test    eax, eax
    jnz     ins_movzx
    mov     esi, OFFSET i_jl
    call    streq
    test    eax, eax
    jnz     ins_jl
    mov     esi, OFFSET i_jge
    call    streq
    test    eax, eax
    jnz     ins_jge
    mov     esi, OFFSET i_jle
    call    streq
    test    eax, eax
    jnz     ins_jle
    mov     esi, OFFSET i_jg
    call    streq
    test    eax, eax
    jnz     ins_jg
    mov     esi, OFFSET i_and
    call    streq
    test    eax, eax
    jnz     ins_and
    mov     esi, OFFSET i_or
    call    streq
    test    eax, eax
    jnz     ins_or
    mov     esi, OFFSET i_not
    call    streq
    test    eax, eax
    jnz     ins_not
    mov     esi, OFFSET i_neg
    call    streq
    test    eax, eax
    jnz     ins_neg
    mov     esi, OFFSET i_shl
    call    streq
    test    eax, eax
    jnz     ins_shl
    mov     esi, OFFSET i_shr
    call    streq
    test    eax, eax
    jnz     ins_shr
    mov     esi, OFFSET i_movsx
    call    streq
    test    eax, eax
    jnz     ins_movsx
    mov     esi, OFFSET i_idiv
    call    streq
    test    eax, eax
    jnz     ins_idiv
    mov     esi, OFFSET i_cdq
    call    streq
    test    eax, eax
    jnz     ins_cdq
    mov     esi, OFFSET i_int
    call    streq
    test    eax, eax
    jnz     ins_int
    jmp     err_unknown

ins_pop:
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    add     eax, 0x58
    call    eb
    jmp     stmt_done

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

/* rd_reg8: eax = 8-bit register index (al=0, cl=1, dl=2, bl=3) or -1 */
rd_reg8:
    mov     eax, [cursor]
    mov     [savcur], eax
    call    rd_ident
    mov     esi, OFFSET regnames8
    xor     ebx, ebx
1:  push    esi
    call    streq
    pop     esi
    test    eax, eax
    jnz     2f
    add     esi, 4
    inc     ebx
    cmp     ebx, 4
    jb      1b
    mov     eax, [savcur]
    mov     [cursor], eax
    mov     eax, -1
    ret
2:  mov     eax, ebx
    ret

ins_mov:
    /* store form: mov [reg], reg | mov [reg], reg8 */
    call    skip_blanks
    mov     esi, [cursor]
    cmp     byte ptr [esi], 91
    je      mov_store

    /* byte-register destination: mov al, [reg] */
    call    rd_reg8
    cmp     eax, -1
    jne     mov_ld8
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_dst], eax
    call    skip_sep
    mov     esi, [cursor]
    cmp     byte ptr [esi], 91
    je      mov_load

    /* mov reg, reg */
    call    rd_reg
    cmp     eax, -1
    je      mov_imm
    mov     [r_src], eax
    mov     al, 0x89
    call    eb
    mov     eax, [r_src]
    shl     eax, 3
    or      eax, [r_dst]
    or      eax, 0xc0
    call    eb
    jmp     stmt_done

mov_imm:
    mov     eax, [r_dst]
    add     eax, 0xb8
    call    eb
    call    rd_num
    call    ed
    jmp     stmt_done

mov_ld8:
    mov     [r_dst], eax
    call    skip_sep
    mov     al, 0x8a
    call    eb
    call    mem_operand
    call    modrm00
    jmp     stmt_done

mov_load:
    mov     al, 0x8b
    call    eb
    call    mem_operand
    call    modrm00
    jmp     stmt_done

mov_store:
    call    mem_operand
    mov     eax, [r_src]
    mov     [mem_base], eax
    call    skip_sep
    call    rd_reg8
    cmp     eax, -1
    je      1f
    mov     [r_dst], eax
    mov     al, 0x88
    jmp     2f
1:  call    rd_reg
    cmp     eax, -1
    je      mov_store_imm
    mov     [r_dst], eax
    mov     al, 0x89
2:  mov     [mem_op], al
    mov     eax, [mem_base]
    mov     [r_src], eax
    mov     al, [mem_op]
    call    eb
    call    modrm00
    jmp     stmt_done

/* mov_store_imm: mov [<mem>], <imm32> -> C7 /0 id */
mov_store_imm:
    call    rd_num
    mov     [r_imm], eax
    mov     dword ptr [r_dst], 0
    mov     al, 0xc7
    call    eb
    call    modrm00
    mov     eax, [r_imm]
    call    ed
    jmp     stmt_done

/* mem_operand: parse a memory operand into the slots; modrm00 encodes it.
 *   [<reg>]         kind 0, r_src = base
 *   [ebx+<label>]   kind 1, disp32 fixup, label kept in dispname
 *   [<reg>+<imm>]   kind 2, r_src = base, mem_value = disp32
 *   [<reg>+<reg>]   kind 3, r_src = base, mem_index = index */
mem_operand:
    call    skip_blanks
    mov     esi, [cursor]
    cmp     byte ptr [esi], 91
    jne     err_operand
    inc     esi
    mov     [cursor], esi
    mov     dword ptr [mem_disp], 0
    mov     dword ptr [mem_index], 0
    mov     dword ptr [mem_value], 0
    mov     dword ptr [mem_scale], 0
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_src], eax
    call    skip_blanks
    mov     esi, [cursor]
    mov     al, [esi]
    cmp     al, 43              /* '+' introduces the second term */
    je      mop_plus
    cmp     al, 45              /* '-' belongs to the number: [ebp-4] */
    je      mop_num
    call    close_bracket
    ret
mop_plus:
    inc     esi
    mov     [cursor], esi
    call    skip_blanks
    mov     esi, [cursor]
    mov     al, [esi]
    cmp     al, 45
    je      mop_num
    cmp     al, 48
    jb      mop_second
    cmp     al, 57
    ja      mop_second
mop_num:
    call    rd_num
    mov     [mem_value], eax
    mov     dword ptr [mem_disp], 2
    call    close_bracket
    ret
mop_second:
    call    rd_reg
    cmp     eax, -1
    jne     mop_index
    /* neither a number nor a register: only ebx+<label> can be encoded */
    cmp     dword ptr [r_src], 3
    jne     err_label
    call    rd_ident
    cmp     eax, 0
    je      err_label
    call    close_bracket
    mov     esi, OFFSET namebuf
    mov     edi, OFFSET dispname
    call    copy16
    mov     dword ptr [mem_disp], 1
    ret
mop_index:
    cmp     eax, 4              /* esp cannot be an index register */
    je      err_operand
    mov     [mem_index], eax
    mov     dword ptr [mem_disp], 3
    /* optional "<reg>*<1|2|4|8>" scale, encoded in SIB bits 6-7 */
    call    skip_blanks
    mov     esi, [cursor]
    cmp     byte ptr [esi], 42
    jne     close_bracket
    inc     esi
    mov     [cursor], esi
    call    rd_num
    mov     ecx, 0
    cmp     eax, 1
    je      1f
    mov     ecx, 1
    cmp     eax, 2
    je      1f
    mov     ecx, 2
    cmp     eax, 4
    je      1f
    mov     ecx, 3
    cmp     eax, 8
    jne     err_operand
1:  mov     [mem_scale], ecx
    call    close_bracket
    ret

close_bracket:
    call    skip_blanks
    mov     esi, [cursor]
    cmp     byte ptr [esi], 93
    jne     err_operand
    inc     esi
    mov     [cursor], esi
    ret

/* modrm00: encode the operand mem_operand just parsed; reg field = [r_dst] */
modrm00:
    mov     eax, [mem_disp]
    cmp     eax, 1
    je      modrm_label
    cmp     eax, 2
    je      modrm_disp
    cmp     eax, 3
    je      modrm_index
    /* [reg], mod 00: esp and ebp have no encoding without a displacement */
    mov     eax, [r_src]
    cmp     eax, 4
    je      err_operand
    cmp     eax, 5
    je      err_operand
    mov     eax, [r_dst]
    shl     eax, 3
    or      eax, [r_src]
    call    eb
    ret
/* [<reg>+<imm>], mod 10 disp32; esp needs a SIB byte whose base is esp */
modrm_disp:
    mov     eax, [r_dst]
    shl     eax, 3
    or      eax, 0x80
    mov     ecx, [r_src]
    cmp     ecx, 4
    je      1f
    or      eax, ecx
    call    eb
    jmp     2f
1:  or      eax, 4
    call    eb
    mov     al, 0x24
    call    eb
2:  mov     eax, [mem_value]
    call    ed
    ret
/* [<reg>+<reg>(*scale)], rm = 100 with SIB = scale<<6 | index<<3 | base.
 * ebp as a base is only encodable with a displacement, so that shape gets
 * mod 10 and a zero disp32 (the encoder never emits disp8). */
modrm_index:
    mov     eax, [r_dst]
    shl     eax, 3
    or      eax, 4
    cmp     dword ptr [r_src], 5
    jne     1f
    or      eax, 0x80
1:  call    eb
    mov     eax, [mem_index]
    shl     eax, 3
    or      eax, [r_src]
    mov     ecx, [mem_scale]
    shl     ecx, 6
    or      eax, ecx
    call    eb
    cmp     dword ptr [r_src], 5
    jne     2f
    xor     eax, eax
    call    ed
2:  ret
/* [ebx+<label>], mod 10 disp32 with a fixup */
modrm_label:
    mov     eax, [r_dst]
    shl     eax, 3
    or      eax, 0x83
    call    eb
    mov     esi, OFFSET dispname
    mov     edi, OFFSET namebuf
    call    copy16
    mov     ecx, [textlen]
    mov     ebx, 1
    call    fix_add
    xor     eax, eax
    call    ed
    ret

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
    call    close_bracket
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
    mov     esi, OFFSET n_import3
    call    streq
    test    eax, eax
    jnz     5f
    mov     al, 0xe8
    call    eb
    mov     ecx, [textlen]
    xor     ebx, ebx
    call    fix_add
    xor     eax, eax
    call    ed
    jmp     stmt_done
1:  mov     eax, 0x203c
    jmp     4f
2:  mov     eax, 0x2040
    jmp     4f
3:  mov     eax, 0x2044
    jmp     4f
5:  mov     eax, 0x2048
4:  mov     [r_imm], eax
    mov     al, 0xff
    call    eb
    mov     al, 0x93
    call    eb
    mov     eax, [r_imm]
    call    ed
    jmp     stmt_done

ins_xor:
    mov     dword ptr [r_op], 6
    mov     dword ptr [r_op2], 0x31
    jmp     ins_alu
ins_and:
    mov     dword ptr [r_op], 4
    mov     dword ptr [r_op2], 0x21
    jmp     ins_alu
ins_or:
    mov     dword ptr [r_op], 1
    mov     dword ptr [r_op2], 0x09
    jmp     ins_alu

/* not / neg: F7 /2 and F7 /3, mod=11, one register operand */
ins_not:
    mov     dword ptr [r_op], 2
    jmp     ins_unary
ins_neg:
    mov     dword ptr [r_op], 3
ins_unary:
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_dst], eax
    mov     al, 0xf7
    call    eb
    mov     eax, [r_op]
    shl     eax, 3
    or      eax, [r_dst]
    or      eax, 0xc0
    call    eb
    jmp     stmt_done

/* shl / shr by an immediate count: C1 /4 ib and C1 /5 ib */
ins_shl:
    mov     dword ptr [r_op], 4
    jmp     ins_shift
ins_shr:
    mov     dword ptr [r_op], 5
ins_shift:
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_dst], eax
    call    skip_sep
    call    rd_reg8
    cmp     eax, -1
    je      1f
    /* variable count: only cl carries it -> D3 /digit */
    cmp     eax, 1
    jne     err_operand
    mov     al, 0xd3
    call    eb
    mov     eax, [r_op]
    shl     eax, 3
    or      eax, [r_dst]
    or      eax, 0xc0
    call    eb
    jmp     stmt_done
1:  call    rd_num
    mov     [r_imm], eax
    mov     al, 0xc1
    call    eb
    mov     eax, [r_op]
    shl     eax, 3
    or      eax, [r_dst]
    or      eax, 0xc0
    call    eb
    mov     eax, [r_imm]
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
    call    rd_reg8
    cmp     eax, -1
    je      ins_alu
    /* byte compare: cmp al, [mem] -> 3A /r, or cmp al, imm8 -> 80 /7 ib */
    mov     [r_dst], eax
    call    skip_sep
    call    skip_blanks
    mov     esi, [cursor]
    cmp     byte ptr [esi], 91
    jne     2f
    mov     al, 0x3a
    call    eb
    call    mem_operand
    call    modrm00
    jmp     stmt_done
2:  call    rd_num
    mov     [r_imm], eax
    mov     al, 0x80
    call    eb
    mov     eax, [r_op]
    shl     eax, 3
    or      eax, [r_dst]
    or      eax, 0xc0
    call    eb
    mov     eax, [r_imm]
    call    eb
    jmp     stmt_done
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
1:  /* reg, [mem] form: 03/0B/23/2B/33/3B /r, i.e. r_op2 + 2 */
    call    skip_blanks
    mov     esi, [cursor]
    cmp     byte ptr [esi], 91
    jne     3f
    call    mem_operand
    mov     eax, [r_op2]
    add     eax, 2
    call    eb
    call    modrm00
    jmp     stmt_done
3:  /* reg, imm32 form: 81 /digit id */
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

/* imul has two forms.  Both start <reg>, <reg>; the statement ending after the
 * second operand selects the two-operand form (0F AF /r, r_dst = r_dst*r_src),
 * and a third operand selects 69 /r id.  The comma is the only thing that
 * decides, so the grammar stays canonical: a register is never a number. */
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
    call    at_eol
    test    eax, eax
    jnz     ins_imul2
    call    skip_sep
    call    rd_num
    mov     [r_imm], eax
    mov     al, 0x69
    call    eb
    mov     eax, [r_dst]
    shl     eax, 3
    or      eax, [r_src]
    or      eax, 0xc0
    call    eb
    mov     eax, [r_imm]
    call    ed
    jmp     stmt_done

/* imul <reg>, <reg> -- 0F AF /r, the register form the code generators want */
ins_imul2:
    mov     al, 0x0f
    call    eb
    mov     al, 0xaf
    call    eb
    mov     eax, [r_dst]
    shl     eax, 3
    or      eax, [r_src]
    or      eax, 0xc0
    call    eb
    jmp     stmt_done

/* int <imm> -- CD ib.  The immediate is one byte, so it is range checked:
 * 128 is int 0x80, the Linux system call gate the ELF target needs. */
ins_int:
    call    rd_num
    mov     [r_imm], eax
    cmp     eax, 0
    jl      err_range
    cmp     eax, 255
    jg      err_range
    mov     al, 0xcd
    call    eb
    mov     eax, [r_imm]
    call    eb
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
    jmp     ins_jcc
ins_jl:
    mov     dword ptr [r_op], 0x8c
    jmp     ins_jcc
ins_jge:
    mov     dword ptr [r_op], 0x8d
    jmp     ins_jcc
ins_jle:
    mov     dword ptr [r_op], 0x8e
    jmp     ins_jcc
ins_jg:
    mov     dword ptr [r_op], 0x8f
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

ins_div:
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_dst], eax
    mov     al, 0xf7
    call    eb
    mov     eax, [r_dst]
    or      eax, 0xf0
    call    eb
    jmp     stmt_done

ins_test:
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_dst], eax
    call    skip_sep
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_src], eax
    mov     al, 0x85
    call    eb
    mov     eax, [r_src]
    shl     eax, 3
    or      eax, [r_dst]
    or      eax, 0xc0
    call    eb
    jmp     stmt_done

ins_movsx:
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_dst], eax
    call    skip_sep
    mov     al, 0x0f
    call    eb
    mov     al, 0xbe
    call    eb
    call    mem_operand
    call    modrm00
    jmp     stmt_done

ins_cdq:
    mov     al, 0x99
    call    eb
    jmp     stmt_done

ins_idiv:
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_dst], eax
    mov     al, 0xf7
    call    eb
    mov     eax, [r_dst]
    or      eax, 0xf8
    call    eb
    jmp     stmt_done

ins_dec:
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    add     eax, 0x48
    call    eb
    jmp     stmt_done

ins_movzx:
    call    rd_reg
    cmp     eax, -1
    je      err_operand
    mov     [r_dst], eax
    call    skip_sep
    mov     al, 0x0f
    call    eb
    mov     al, 0xb6
    call    eb
    call    mem_operand
    call    modrm00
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
    mov     esi, OFFSET k_zero
    call    streq
    test    eax, eax
    jnz     do_zero
    jmp     err_stmt

/* zero <n>: append n zero bytes (datbuf capacity is checked per byte) */
do_zero:
    call    rd_num
    mov     ecx, eax
1:  cmp     ecx, 0
    je      2f
    xor     al, al
    call    db
    sub     ecx, 1
    jmp     1b
2:  jmp     stmt_done

do_dword:
    call    rd_num
    call    dd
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
    call    db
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
1:  /* the entry label must live in .text, which starts at 0x10000 */
    cmp     eax, 0x10000
    jb      err_entrytext
    mov     [entryrva], eax

    /* .text raw size: textlen rounded up to the 0x200 file alignment */
    mov     eax, [textlen]
    add     eax, 0x1ff
    and     eax, 0xfffffe00
    jnz     2f
    mov     eax, 0x200
2:  mov     [textraw], eax

    /* .data raw size: same rounding, zero when the program has no data */
    mov     eax, [datalen]
    test    eax, eax
    jz      4f
    add     eax, 0x1ff
    and     eax, 0xfffffe00
    jmp     5f
4:  xor     eax, eax
5:  mov     [dataraw], eax

    mov     esi, OFFSET pe_header
    mov     edi, OFFSET outbuf
    mov     ecx, 512
    cld
    rep     movsb

    /* ---- patch the header for this program ---- */
    /* AddressOfEntryPoint is the start of .text, *not* the entry label's own
       RVA: the 12-byte prologue is the first thing that must execute, because
       every data reference is relative to the ebx it establishes. Windows
       leaves the registers undefined at process entry, so a binary that
       skipped the prologue would only work on a loader that happens to leave
       ImageBase in ebx. The entry label itself is checked above. */
    mov     dword ptr [outbuf+0x68], 0x10000
    mov     eax, [textlen]
    mov     [outbuf+0x140], eax         /* .text VirtualSize */
    mov     dword ptr [outbuf+0x144], 0x10000 /* .text VirtualAddress */
    mov     eax, [textraw]
    mov     [outbuf+0x148], eax         /* .text SizeOfRawData */
    mov     [outbuf+0x5c], eax          /* SizeOfCode */
    mov     dword ptr [outbuf+0x168], 0xa0   /* .idata VirtualSize */
    mov     dword ptr [outbuf+0xc0], 0x2000  /* import directory RVA */
    mov     dword ptr [outbuf+0xc4], 0xa0    /* import directory size */
    mov     dword ptr [outbuf+0x118], 0x203c /* IAT RVA */
    mov     dword ptr [outbuf+0x11c], 0x10   /* IAT size: 4 slots */
    mov     eax, [textraw]
    add     eax, 0x200
    mov     [outbuf+0x174], eax         /* .idata PointerToRawData */
    mov     ecx, [dataraw]
    add     ecx, 0x200
    mov     [outbuf+0x60], ecx          /* SizeOfInitializedData */
    mov     ecx, [datalen]
    mov     [outbuf+0x190], ecx         /* .data VirtualSize */
    mov     ecx, [dataraw]
    mov     [outbuf+0x198], ecx         /* .data SizeOfRawData */
    mov     ecx, [textraw]
    add     ecx, 0x400
    mov     [outbuf+0x19c], ecx         /* .data PointerToRawData */
    cmp     dword ptr [dataraw], 0
    je      6f
    mov     word ptr [outbuf+0x46], 3   # NumberOfSections
    jmp     7f
6:  mov     word ptr [outbuf+0x46], 2
    /* SizeOfImage: .text starts at 0x10000 and the data area (0x3000..0xB000
       at the MAXDATA cap) always ends below it, so the image ends with .text. */
7:  mov     eax, [textlen]
    add     eax, 0x10000
    add     eax, 0xfff
    and     eax, 0xfffff000
    mov     [outbuf+0x90], eax          # SizeOfImage
    /* ---- header ---- */
    mov     ecx, OFFSET outbuf
    mov     edx, 512
    mov     ebx, 1
    call    wr

    /* ---- .text ---- */
    mov     ecx, OFFSET textbuf
    mov     edx, [textlen]
    mov     ebx, 1
    call    wr
    call    pad_text

    /* ---- .idata (0xA0 used, padded to the 0x200 raw unit) ---- */
    mov     ecx, OFFSET pe_idata
    mov     edx, 0xa0
    mov     ebx, 1
    call    wr
    mov     ecx, OFFSET zerobuf
    mov     edx, 0x160
    mov     ebx, 1
    call    wr

    /* ---- .data (only when the program has any) ---- */
    cmp     dword ptr [dataraw], 0
    je      8f
    mov     ecx, OFFSET databuf
    mov     edx, [datalen]
    mov     ebx, 1
    call    wr
    mov     eax, [dataraw]
    sub     eax, [datalen]
    jz      8f
    mov     edx, eax
    mov     ecx, OFFSET zerobuf
    mov     ebx, 1
    call    wr
8:  ret

/* pad_text: emit (textraw - textlen) zero bytes, at most 511 */
pad_text:
    mov     eax, [textraw]
    sub     eax, [textlen]
    jz      1f
    mov     edx, eax
    mov     ecx, OFFSET zerobuf
    mov     ebx, 1
    call    wr
1:  ret

/* =============================== errors =================================== */

err_dup:
    mov     esi, OFFSET e_dup
    mov     edi, OFFSET x_dup
    jmp     perr
err_longname:
    mov     esi, OFFSET e_longname
    mov     edi, OFFSET x_15
    jmp     perr
err_datafull:
    mov     esi, OFFSET e_datafull
    mov     edi, OFFSET x_datacap
    jmp     perr
err_labsec:
    mov     esi, OFFSET e_labsec
    mov     edi, OFFSET x_textlab
    jmp     perr
err_entrytext:
    mov     esi, OFFSET e_entrydata
    mov     edi, OFFSET x_textlab
    jmp     perr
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
err_range:
    mov     esi, OFFSET e_range
    mov     edi, OFFSET x_range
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
k_zero:     .asciz "zero"
k_byte:     .asciz "byte"

i_push:     .asciz "push"
i_mov:      .asciz "mov"
i_lea:      .asciz "lea"
i_call:     .asciz "call"
i_ret:      .asciz "ret"
i_pop:      .asciz "pop"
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
i_div:      .asciz "div"
i_test:     .asciz "test"
i_movzx:    .asciz "movzx"
i_dec:      .asciz "dec"
i_jl:       .asciz "jl"
i_jge:      .asciz "jge"
i_jle:      .asciz "jle"
i_jg:       .asciz "jg"
i_and:      .asciz "and"
i_or:       .asciz "or"
i_not:      .asciz "not"
i_neg:      .asciz "neg"
i_shl:      .asciz "shl"
i_shr:      .asciz "shr"
i_movsx:    .asciz "movsx"
i_idiv:     .asciz "idiv"
i_cdq:      .asciz "cdq"
i_int:      .asciz "int"
i_zero:     .asciz "zero"

n_import0:  .asciz "import0"
n_import1:  .asciz "import1"
n_import2:  .asciz "import2"
n_ebx:      .asciz "ebx"
n_import3:  .asciz "import3"

regnames:   .ascii "eax\0ecx\0edx\0ebx\0esp\0ebp\0esi\0edi\0"
regnames8:  .ascii "al\0\0cl\0\0dl\0\0bl\0\0"

e_full:     .asciz "E_TEXT_FULL"
e_datafull: .asciz "E_DATA_FULL"
e_longname: .asciz "E_NAME_LONG"
e_dup:      .asciz "E_DUP_LABEL"
e_labsec:   .asciz "E_LABEL_SECTION"
e_entrydata:.asciz "E_ENTRY_DATA"
x_datacap:  .asciz "data capacity"
x_15:       .asciz "name of 1-15 chars"
x_dup:      .asciz "unique label"
x_textlab:  .asciz "code label"
e_srcfull:  .asciz "E_SOURCE_FULL"
e_many:     .asciz "E_TABLE_FULL"
e_range:    .asciz "E_RANGE"
e_operand:  .asciz "E_OPERAND"
e_stmt:     .asciz "E_UNKNOWN_STATEMENT"
e_unknown:  .asciz "E_UNKNOWN_INSTRUCTION"
e_quote:    .asciz "E_UNTERMINATED_STRING"
e_undef:    .asciz "E_UNDEFINED_LABEL"
e_noentry:  .asciz "E_NO_ENTRY"

x_range:    .asciz "an immediate in 0..255"
x_operand:  .asciz "register or immediate"
x_label:    .asciz "label"
x_stmt:     .asciz "statement"
x_instr:    .asciz "instruction"
x_quote:    .asciz "closing quote"
x_srcmax:   .asciz "source <= 131064 bytes"
x_cap:      .asciz "capacity"
msg_srcfull: .asciz "input over 131064 bytes"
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
textraw:    .space 4
idataraw:   .space 4
datalen:    .space 4
dataraw:    .space 4
entryline:  .space 4
savcur:     .space 4
errcode:    .space 4
errexp:     .space 4
tmpch:      .space 4
r_dst:      .space 4
r_src:      .space 4
mem_base:   .space 4
mem_op:     .space 4
localcnt:   .space 40
numscratch: .space 16
mem_disp:   .space 4
mem_index:  .space 4
mem_value:  .space 4
mem_scale:  .space 4
dispname:   .space 16
r_imm:      .space 4
r_op:       .space 4
r_op2:      .space 4
namebuf:    .space 32
entryname:  .space 16
numbuf:     .space 16
labels:     .space MAXLABELS*20
fixups:     .space MAXFIXUPS*28
textbuf:    .space 16384
databuf:    .space 32768
outbuf:     .space 2048
srcbuf:     .space 131072
probe:      .space 4
zerobuf:    .space 512
