# tests/pe_imports.awk -- read the PE32 import directory out of the raw bytes.
#
#   od -An -tu1 -v prog.exe | awk -f tests/pe_imports.awk
#
# Prints one line per fact, in file order:
#
#   dll <name>            one line per import descriptor, in table order
#   sym <name>            one line per imported symbol, in ILT order
#                         (an import by ordinal prints as "#<n>")
#   error <reason>        the file is not a PE32 image this parser understands
#
# Why this exists: the import table is the one part of the container that a
# test can only check properly by reading the bytes.  Piping objdump's text
# through grep asserts something about objdump's formatting as much as about
# the binary, and silently passes when objdump is missing or changes its
# output.  This parser reads the data directories, the section table and the
# descriptor table directly, so the assertion is about the image.
#
# Written in awk on purpose: the tests may use sh, coreutils and binutils and
# nothing else (no Python, Rust, C, Go or JavaScript outside bench/).

{ for (i = 1; i <= NF; i++) b[n++] = $i + 0 }

function u16(o) { return b[o] + b[o+1] * 256 }
function u32(o) { return b[o] + b[o+1] * 256 + b[o+2] * 65536 + b[o+3] * 16777216 }
function u8(o)  { return b[o] }

function cstr(o,   s, c, k) {
    s = ""
    for (k = 0; k < 256; k++) {
        c = b[o + k]
        if (c == 0) break
        s = s sprintf("%c", c)
    }
    return s
}

function fail(msg) { print "error " msg; exit 1 }

function rva2off(rva,   i, s, va, vs, rs, rp) {
    if (rva == 0) return -1
    for (i = 0; i < nsec; i++) {
        s = sectab + i * 40
        vs = u32(s + 8)
        va = u32(s + 12)
        rs = u32(s + 16)
        rp = u32(s + 20)
        if (rva >= va && rva < va + (vs > rs ? vs : rs)) return rva - va + rp
    }
    return -1
}

END {
    if (n < 64) fail("shorter than a DOS header")

    lfanew = u32(60)
    if (lfanew + 24 > n) fail("e_lfanew points past the end")
    if (u8(lfanew) != 80 || u8(lfanew + 1) != 69 || u8(lfanew + 2) != 0 || u8(lfanew + 3) != 0)
        fail("no PE signature at e_lfanew")

    nsec  = u16(lfanew + 6)
    optsz = u16(lfanew + 20)
    opt   = lfanew + 24
    magic = u16(opt)
    # 0x10b, spelled in decimal: awk has no portable hex literals (mawk).
    if (magic != 267) fail("optional header magic is not PE32 (267 = 0x10b)")

    # DataDirectory[1] is the import directory; each entry is RVA + size.
    imp    = u32(opt + 96 + 8)
    impsz  = u32(opt + 96 + 12)
    sectab = opt + optsz

    if (imp == 0 || impsz == 0) exit 0            # nothing imported

    off = rva2off(imp)
    if (off < 0) fail("import directory RVA is not inside any section")

    # 20-byte descriptors, terminated by an all-zero one.
    for (d = 0; d < 64; d++) {
        o = off + d * 20
        oft  = u32(o)
        name = u32(o + 12)
        ft   = u32(o + 16)
        if (oft == 0 && name == 0 && ft == 0) break
        noff = rva2off(name)
        if (noff < 0) fail("import descriptor " d " names a DLL outside every section")
        print "dll " cstr(noff)

        # The ILT (OriginalFirstThunk) is authoritative; fall back to the IAT.
        thunk = (oft != 0) ? oft : ft
        toff  = rva2off(thunk)
        if (toff < 0) fail("import descriptor " d " has no readable thunk table")
        for (t = 0; t < 512; t++) {
            v = u32(toff + t * 4)
            if (v == 0) break
            if (v >= 2147483648) { print "sym #" (v - 2147483648); continue }
            hoff = rva2off(v)
            if (hoff < 0) fail("thunk names a symbol outside every section")
            print "sym " cstr(hoff + 2)          # skip the hint word
        }
    }
}
