/*  pe_loader.s -- Indus Phase 0 verification harness (NOT part of the toolchain)
 *
 *  Purpose: execute the hand-authored PE32 seed (seed.exe) on a Linux/i386 host
 *  so the PE image can be proven to run without Windows, Wine or QEMU.
 *
 *  This program is an x86 PE loader written for the test bench only:
 *    1. read seed.exe into a buffer
 *    2. validate MZ / PE / COFF / PE32 optional headers
 *    3. map SizeOfImage bytes at ImageBase (MAP_FIXED)
 *    4. copy SizeOfHeaders, then every section's raw data to its RVA
 *    5. resolve the 3 kernel32 imports by name into the IAT,
 *       with stdcall-accurate thunks (callee pops the arguments)
 *    6. jump to ImageBase + AddressOfEntryPoint
 *
 *  Exit codes: 0 = PE exited 0, 1 = PE exited non-zero, 2 = usage,
 *              3 = malformed PE / loader fault, 4 = PE returned normally.
 *
 *  Built with: as --32 -o pe_loader.o pe_loader.s
 *              ld -m elf_i386 -static -nostdlib -o pe_loader pe_loader.o
 */

    .set SYS_exit,   1
    .set SYS_read,   3
    .set IMAGE_MAX, 65536
    .set SYS_write,  4
    .set SYS_open,   5
    .set SYS_mmap2,  192

    .set O_RDONLY,   0
    .set PROT_RWX,   7
    .set MAP_PRIV_FIXED_ANON, 0x32      /* PRIVATE|FIXED|ANONYMOUS */

    .set FI_MAGIC,   0x5A4D             /* 'MZ' */

    .text
    .globl _start
_start:
    movl    (%esp), %eax                /* argc */
    cmpl    $2, %eax
    jl      .Lusage
    movl    8(%esp), %eax               /* argv[1] */
    movl    %eax, r_path

    /* ---- open(path, O_RDONLY) ---- */
    movl    r_path, %ebx
    xorl    %ecx, %ecx
    xorl    %edx, %edx
    movl    $SYS_open, %eax
    int     $0x80
    testl   %eax, %eax
    js      .Lnoopen
    movl    %eax, r_fd

    /* ---- read the whole file into buf (up to IMAGE_MAX) ---- */
    xorl    %ebp, %ebp                  /* bytes read so far */
.Lrd_loop:
    movl    r_fd, %ebx
    movl    $buf, %ecx
    addl    %ebp, %ecx
    movl    $IMAGE_MAX, %edx
    subl    %ebp, %edx
    jz      .Lrd_done
    movl    $SYS_read, %eax
    int     $0x80
    testl   %eax, %eax
    jle     .Lrd_done
    addl    %eax, %ebp
    jmp     .Lrd_loop
.Lrd_done:
    testl   %ebp, %ebp
    jle     .Lbadpe
    movl    %ebp, r_flen

    /* ---- close ---- */
    movl    r_fd, %ebx
    movl    $6, %eax                    /* SYS_close */
    int     $0x80

    /* ================= header validation ================= */
    movl    $buf, %esi
    cmpl    $0x80, r_flen
    jb      .Lbadpe
    cmpw    $FI_MAGIC, (%esi)
    jne     .Lbadpe
    movl    0x3C(%esi), %edi            /* e_lfanew */
    cmpl    $0x400, %edi
    ja      .Lbadpe
    movl    %edi, r_lfanew
    cmpl    $0x00004550, (%esi,%edi)    /* 'PE\0\0' */
    jne     .Lbadpe
    cmpw    $0x014C, 4(%esi,%edi)       /* IMAGE_FILE_MACHINE_I386 */
    jne     .Lbadpe
    movzwl  6(%esi,%edi), %eax          /* NumberOfSections */
    testl   %eax, %eax
    jz      .Lbadpe
    movl    %eax, r_nsec
    movzwl  20(%esi,%edi), %eax         /* SizeOfOptionalHeader */
    movl    %eax, r_optsz

    leal    24(%edi), %ebx              /* optional header, file offset */
    movl    %ebx, r_opt
    cmpw    $0x010B, (%esi,%ebx)        /* PE32 magic */
    jne     .Lbadpe

    movl    16(%esi,%ebx), %eax         /* AddressOfEntryPoint */
    movl    %eax, r_entry
    movl    28(%esi,%ebx), %eax         /* ImageBase */
    movl    %eax, r_imagebase
    movl    56(%esi,%ebx), %eax         /* SizeOfImage */
    movl    %eax, r_sizeofimage
    movl    60(%esi,%ebx), %eax         /* SizeOfHeaders */
    movl    %eax, r_hdrsize

    /* ImageBase must be page aligned (MAP_FIXED requires it) */
    movl    r_imagebase, %eax
    testl   $0xFFF, %eax
    jnz     .Lbadpe
    cmpl    $0x10000, r_imagebase
    jb      .Lbadpe

    /* ================= map the image ================= */
    movl    r_imagebase, %ebx
    movl    r_sizeofimage, %ecx
    addl    $0xFFF, %ecx
    andl    $0xFFFFF000, %ecx
    movl    $PROT_RWX, %edx
    movl    $MAP_PRIV_FIXED_ANON, %esi
    movl    $-1, %edi
    xorl    %ebp, %ebp
    movl    $SYS_mmap2, %eax
    int     $0x80
    cmpl    $-4096, %eax
    ja      .Lmapfail
    cmpl    r_imagebase, %eax
    jne     .Lmapfail

    /* ---- copy headers ---- */
    movl    $buf, %esi
    movl    r_imagebase, %edi
    movl    r_hdrsize, %ecx
    cld
    rep     movsb

    /* ================= copy sections ================= */
    movl    r_lfanew, %eax
    addl    $24, %eax
    addl    r_optsz, %eax               /* first section header, file offset */
    movl    %eax, r_sec
    movl    r_nsec, %eax
    movl    %eax, r_secidx

.Lsec_loop:
    cmpl    $0, r_secidx
    je      .Lsec_done
    movl    r_sec, %edi
    movl    $buf, %esi

    movl    8(%esi,%edi), %ebp          /* VirtualSize */
    movl    16(%esi,%edi), %ecx         /* SizeOfRawData */
    cmpl    %ebp, %ecx
    jbe     1f
    movl    %ebp, %ecx                  /* copy min(vsize, rawsize) */
1:
    testl   %ecx, %ecx
    jz      2f
    movl    12(%esi,%edi), %eax         /* VirtualAddress */
    addl    r_imagebase, %eax
    movl    %eax, %edi                  /* dst = image + RVA */
    movl    r_sec, %eax
    addl    $20, %eax
    movl    (%esi,%eax), %eax           /* PointerToRawData */
    addl    $buf, %eax
    movl    %eax, %esi                  /* src = buf + raw offset */
    cld
    rep     movsb
2:
    addl    $40, r_sec
    decl    r_secidx
    jmp     .Lsec_loop
.Lsec_done:

    /* ================= resolve imports ================= */
    movl    $buf, %esi                  /* section loop left esi at raw data */
    movl    r_opt, %eax
    movl    104(%esi,%eax), %eax        /* DataDirectory[1].VirtualAddress */
    testl   %eax, %eax
    jz      .Lrun
    addl    r_imagebase, %eax
    movl    %eax, r_desc

.Ldesc_loop:
    movl    r_desc, %edi
    movl    12(%edi), %eax              /* Name RVA */
    testl   %eax, %eax
    jz      .Lrun                       /* null descriptor ends the table */

    movl    (%edi), %eax                /* OriginalFirstThunk */
    testl   %eax, %eax
    jnz     3f
    movl    16(%edi), %eax              /* fall back to FirstThunk */
3:  addl    r_imagebase, %eax
    movl    %eax, r_ilt
    movl    16(%edi), %eax              /* FirstThunk */
    addl    r_imagebase, %eax
    movl    %eax, r_iat

.Lthunk_loop:
    movl    r_ilt, %esi
    movl    (%esi), %eax
    testl   %eax, %eax
    jz      .Lnext_desc
    andl    $0x7FFFFFFF, %eax
    addl    r_imagebase, %eax
    addl    $2, %eax                    /* skip the 2-byte hint */
    movl    %eax, %esi

    movl    $syms, %edi
.Lsym_loop:
    movl    (%edi), %eax
    testl   %eax, %eax
    jz      .Lunresolved
    pushl   %edi
    pushl   %esi
    movl    %eax, %edi
    call    strcmp
    popl    %esi
    popl    %edi
    testl   %eax, %eax
    jz      .Lfound
    addl    $8, %edi
    jmp     .Lsym_loop
.Lfound:
    movl    4(%edi), %eax               /* thunk address */
    movl    r_iat, %edi
    movl    %eax, (%edi)
    addl    $4, r_ilt
    addl    $4, r_iat
    jmp     .Lthunk_loop

.Lnext_desc:
    addl    $20, r_desc
    jmp     .Ldesc_loop

    /* ================= run ================= */
.Lrun:
    movl    r_imagebase, %eax
    addl    r_entry, %eax
    call    *%eax
    movl    $4, %ebx                    /* PE returned instead of exiting */
    jmp     .Lexit

/* ---- strcmp: esi = PE string, edi = reference; eax = 0 when equal ---- */
strcmp:
1:  movb    (%esi), %al
    cmpb    %al, (%edi)
    jne     2f
    testb   %al, %al
    je      3f
    incl    %esi
    incl    %edi
    jmp     1b
2:  movl    $1, %eax
    ret
3:  xorl    %eax, %eax
    ret

/* ================= stdcall thunks ================= */
/* GetStdHandle(nStdHandle) -> the matching host fd (0/1/2); callee pops 4 bytes.
   STD_INPUT/-10 -> 0, STD_OUTPUT/-11 -> 1, STD_ERROR/-12 -> 2, anything else 1. */
thunk_getsd:
    movl    4(%esp), %eax
    cmpl    $-10, %eax
    jne     1f
    xorl    %eax, %eax
    ret     $4
1:  cmpl    $-11, %eax
    jne     2f
    movl    $1, %eax
    ret     $4
2:  cmpl    $-12, %eax
    jne     3f
    movl    $2, %eax
    ret     $4
3:  movl    $1, %eax
    ret     $4

/* WriteFile(h, buf, len, pwritten, ovl) -> write to fd h; callee pops 20 bytes
   Win32 requires ebx/esi/edi/ebp to survive a call, so preserve them. */
thunk_write:
    pushl   %ebx
    pushl   %esi
    pushl   %edi
    movl    20(%esp), %ecx              /* buf   (ret,h,buf -> 12+4+4) */
    movl    24(%esp), %edx              /* len */
    movl    16(%esp), %ebx              /* fd = h (see thunk_getsd) */
    movl    $SYS_write, %eax
    int     $0x80
    movl    28(%esp), %ecx              /* pwritten */
    testl   %ecx, %ecx
    jz      1f
    movl    %edx, (%ecx)
1:  movl    $1, %eax
    popl    %edi
    popl    %esi
    popl    %ebx
    ret     $20

/* ReadFile(h, buf, len, pread, ovl) -> read from fd h; callee pops 20 bytes */
thunk_read:
    pushl   %ebx
    pushl   %esi
    pushl   %edi
    movl    20(%esp), %ecx              /* buf */
    movl    24(%esp), %edx              /* len */
    movl    16(%esp), %ebx              /* fd = h */
    movl    $SYS_read, %eax
    int     $0x80
    testl   %eax, %eax
    js      1f
    movl    %eax, %esi                  /* bytes read */
    movl    28(%esp), %ecx              /* pread */
    testl   %ecx, %ecx
    jz      2f
    movl    %esi, (%ecx)
2:  movl    $1, %eax
    jmp     3f
1:  xorl    %eax, %eax
3:  popl    %edi
    popl    %esi
    popl    %ebx
    ret     $20

/* ExitProcess(uExitCode) -> exit(code) */
thunk_exit:
    movl    4(%esp), %ebx
    movl    %ebx, r_exitcode
    movl    $SYS_exit, %eax
    int     $0x80

/* ================= diagnostics ================= */
.Lbadpe:
    movl    $msg_badpe, %esi
    call    puts
    movl    $3, %ebx
    jmp     .Lexit
.Lmapfail:
    movl    $msg_mapfail, %esi
    call    puts
    movl    $3, %ebx
    jmp     .Lexit
.Lnoopen:
    movl    $msg_noopen, %esi
    call    puts
    movl    $3, %ebx
    jmp     .Lexit
.Lunresolved:
    movl    $msg_unresolved, %esi
    call    puts
    movl    $3, %ebx
    jmp     .Lexit
.Lusage:
    movl    $msg_usage, %esi
    call    puts
    movl    $2, %ebx
    jmp     .Lexit
.Lexit:
    movl    %ebx, %edi
    movl    $SYS_exit, %eax
    int     $0x80

/* puts: esi = NUL-terminated string -> stderr */
puts:
    movl    %esi, %ecx
    xorl    %edx, %edx
1:  cmpb    $0, (%ecx,%edx)
    je      2f
    incl    %edx
    jmp     1b
2:  movl    $2, %ebx
    movl    $SYS_write, %eax
    int     $0x80
    ret

    .data
syms:
    .long   name_getsd, thunk_getsd
    .long   name_write, thunk_write
    .long   name_read, thunk_read
    .long   name_exitp, thunk_exit
    .long   0

name_getsd:  .asciz "GetStdHandle"
name_write:  .asciz "WriteFile"
name_read:   .asciz "ReadFile"
name_exitp:  .asciz "ExitProcess"

msg_usage:      .asciz "pe_loader: usage: pe_loader <file.exe>\n"
msg_noopen:     .asciz "pe_loader: cannot open input\n"
msg_badpe:      .asciz "pe_loader: malformed PE32 image\n"
msg_mapfail:    .asciz "pe_loader: cannot map image at ImageBase\n"
msg_unresolved: .asciz "pe_loader: unresolved import\n"

r_path:        .long 0
r_fd:          .long 0
r_flen:        .long 0
r_lfanew:      .long 0
r_nsec:        .long 0
r_secidx:      .long 0
r_sec:         .long 0
r_optsz:       .long 0
r_opt:         .long 0
r_entry:       .long 0
r_imagebase:   .long 0
r_sizeofimage: .long 0
r_hdrsize:     .long 0
r_desc:        .long 0
r_ilt:         .long 0
r_iat:         .long 0
r_exitcode:    .long 0

    .bss
    .align 16
buf:    .space IMAGE_MAX
