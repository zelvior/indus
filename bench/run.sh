#!/bin/sh
# bench/run.sh -- build and time the three benchmarks in every language that is
# installed, then print a markdown table.  Every program computes the same thing
# and prints one line; the script checks that all of them agree before timing
# anything, so the numbers compare equal work.
#
#   sh bench/run.sh            # full run (takes a couple of minutes)
#
# Indus-0 runs are timed through tests/pe_loader, the same harness the test
# suites use, so a fixed loader cost is included; `bench/run.sh overhead`
# measures that cost on its own.

set -u
cd "$(dirname "$0")/.." || exit 2
TMP=${TMPDIR:-/tmp}/indus-bench.$$
mkdir -p "$TMP" || exit 2
trap 'rm -rf "$TMP"' EXIT INT TERM

LOADER=tests/pe_loader
ASM=bootstrap/indus.exe
REPS=${REPS:-5}

fail=0
note() { printf '%s\n' "$*" >&2; }

# ---- build everything -------------------------------------------------------
note "building lang.exe from stage3/lang.indus"
$LOADER "$ASM" < stage3/lang.indus > "$TMP/lang.exe" || { note "cannot build the language compiler"; exit 2; }

build_indus() {   # <name>
    $LOADER "$TMP/lang.exe" < "bench/indus/$1.lang" > "$TMP/$1.indus" || return 1
    $LOADER "$ASM" < "$TMP/$1.indus" > "$TMP/$1.exe" || return 1
}
# The same program for the other container: the only difference is the first
# line, and the ELF image is produced by the shipped ELF assembler, so the
# timing below has no loader in it at all.
build_elf() {     # <name>
    { printf 'target linux;\n'; cat "bench/indus/$1.lang"; } > "$TMP/$1.elf.lang"
    $LOADER "$TMP/lang.exe" < "$TMP/$1.elf.lang" > "$TMP/$1.elf.indus" || return 1
    ./bootstrap/indus < "$TMP/$1.elf.indus" > "$TMP/$1.elf" || return 1
    chmod +x "$TMP/$1.elf"
}
build_c() {       # <name> <opt>
    cc -std=c99 "$2" -w -o "$TMP/$1.$3" "bench/c/$1.c" 2>"$TMP/cc.log" || {
        note "cc failed for $1 at $2:"; sed -n 1,5p "$TMP/cc.log" >&2; return 1; }
}

have_python=0; command -v python3 >/dev/null 2>&1 && have_python=1
have_node=0;   command -v node    >/dev/null 2>&1 && have_node=1

for b in fib loop array callloop; do
    build_indus "$b" || fail=1
    build_elf "$b" || fail=1
    build_c "$b" -O2 o2 || fail=1
    build_c "$b" -O0 o0 || fail=1
done
[ "$fail" = 0 ] || exit 2

run_indus() { $LOADER "$TMP/$1.exe"; }
run_elf()   { "$TMP/$1.elf"; }
run_c2()    { "$TMP/$1.o2"; }
run_c0()    { "$TMP/$1.o0"; }
run_py()    { python3 "bench/python/$1.py"; }
run_js()    { node "bench/js/$1.js"; }
run_true()  { /bin/true; }
compile_stage2() { $LOADER "$ASM" < stage2/compiler.indus > "$TMP/stage2.out"; }
compile_lang()   { $LOADER "$ASM" < stage3/lang.indus > "$TMP/lang.out"; }
compile_primes() { $LOADER "$TMP/lang.exe" < examples/lang/primes.lang > "$TMP/primes.indus"; }
assemble_primes(){ $LOADER "$ASM" < "$TMP/primes.indus" > "$TMP/primes.exe"; }

# ---- the two containers agree byte for byte ---------------------------------
note "checking that pe32 and elf32 agree before timing anything"
for b in fib loop array callloop; do
    pe=$(run_indus "$b" | od -An -tx1 -v | tr -d ' \n')
    el=$(run_elf   "$b" | od -An -tx1 -v | tr -d ' \n')
    if [ "$pe" != "$el" ] || [ -z "$pe" ]; then
        note "MISMATCH $b: pe32 and elf32 produce different output"
        exit 2
    fi
done

# ---- agreement --------------------------------------------------------------
note "checking that every implementation agrees"
for b in fib loop array callloop; do
    want=$(run_c2 "$b" | tr -d "\r")
    for impl in indus c0 py js; do
        case $impl in
            indus) got=$(run_indus "$b" | tr -d "\r") ;;
            c0)    got=$(run_c0 "$b" | tr -d "\r") ;;
            py)    [ "$have_python" = 1 ] && got=$(run_py "$b" | tr -d "\r") || continue ;;
            js)    [ "$have_node" = 1 ]   && got=$(run_js "$b" | tr -d "\r") || continue ;;
        esac
        if [ "$got" != "$want" ]; then
            note "MISMATCH $b: c -O2 said $want, $impl said $got"
            exit 2
        fi
    done
done

# ---- timing -----------------------------------------------------------------
now() { date +%s%N; }
# median of REPS runs, in microseconds
timeit() {
    i=0
    : > "$TMP/t"
    while [ "$i" -lt "$REPS" ]; do
        s=$(now); "$@" > /dev/null 2>&1; e=$(now)
        echo $(( (e - s) / 1000 )) >> "$TMP/t"
        i=$((i + 1))
    done
    sort -n "$TMP/t" | sed -n "$(( (REPS + 1) / 2 ))p"
}
ms() { awk -v us="$1" 'BEGIN { printf "%.2f", us / 1000 }'; }

measure() {   # <label> <run function> <bench>
    echo "$(ms "$(timeit "run_$2" "$1")")"
}

{
    printf '| benchmark | Indus-0 (pe32) | Indus-0 (elf32) | C -O2 | C -O0 | Python 3 | Node |\n'
    printf '| --- | ---: | ---: | ---: | ---: | ---: | ---: |\n'
} > "$TMP/table"

for b in fib loop array callloop; do
    ind=$(ms "$(timeit run_indus "$b")")
    elf=$(ms "$(timeit run_elf "$b")")
    o2=$(ms "$(timeit run_c2 "$b")")
    o0=$(ms "$(timeit run_c0 "$b")")
    py="-"; [ "$have_python" = 1 ] && py=$(ms "$(timeit run_py "$b")")
    js="-"; [ "$have_node" = 1 ] && js=$(ms "$(timeit run_js "$b")")
    printf '| `%s` | %s | %s | %s | %s | %s | %s |\n' "$b" "$ind" "$elf" "$o2" "$o0" "$py" "$js" >> "$TMP/table"
    note "measured $b"
done

cat "$TMP/table"

# ---- the toolchain itself, and the loader's fixed cost -----------------------
printf 'exit 0;\n' > "$TMP/exit0.lang"
$LOADER "$TMP/lang.exe" < "$TMP/exit0.lang" > "$TMP/exit0.indus" 2>/dev/null
$LOADER "$ASM" < "$TMP/exit0.indus" > "$TMP/exit0.exe" 2>/dev/null

LINES_STAGE2=$(wc -l < stage2/compiler.indus | tr -d ' ')
LINES_LANG=$(wc -l < stage3/lang.indus | tr -d ' ')
c_load=$(ms "$(timeit run_indus exit0)")
{ printf 'target linux;\n'; cat "$TMP/exit0.lang"; } > "$TMP/exit0.elf.lang"
$LOADER "$TMP/lang.exe" < "$TMP/exit0.elf.lang" > "$TMP/exit0.elf.indus" 2>/dev/null
./bootstrap/indus < "$TMP/exit0.elf.indus" > "$TMP/exit0.elf" 2>/dev/null
chmod +x "$TMP/exit0.elf"
run_exit0_elf() { "$TMP/exit0.elf"; }
c_load_elf=$(ms "$(timeit run_exit0_elf)")
c_true=$(ms "$(timeit run_true)")
c_stage2=$(ms "$(timeit compile_stage2)")
c_lang=$(ms "$(timeit compile_lang)")
c_prime=$(ms "$(timeit compile_primes)")
c_assemble=$(ms "$(timeit assemble_primes)")

cat <<TABLE

| toolchain step | ms |
| --- | ---: |
| \`/bin/true\` (process start, for reference) | $c_true |
| \`pe_loader exit0.exe\` (loader + an empty program) | $c_load |
| \`exit0.elf\` (an empty elf32 program, no loader) | $c_load_elf |
| \`indus.exe < stage2/compiler.indus > x.exe\` ($LINES_STAGE2 lines, whole compiler) | $c_stage2 |
| \`indus.exe < stage3/lang.indus > lang.exe\` ($LINES_LANG lines, the language) | $c_lang |
| \`lang.exe < examples/lang/primes.lang > primes.indus\` (compile) | $c_prime |
| \`indus.exe < primes.indus > primes.exe\` (assemble the result) | $c_assemble |
TABLE

note ""
note "times in ms, median of $REPS runs"
