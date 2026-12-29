#!/bin/sh
# Phase 0 acceptance harness for the Indus seed.
#
# This script BUILDS NOTHING. There is no compiler, assembler, or linker anywhere in
# this repository. The seed is a committed binary; this harness only:
#   1. checks that seed.bin is byte-identical to the hand-authored seed.hex,
#   2. checks the published checksums,
#   3. executes seed.bin (kernel + CPU only) and asserts stdout / exit codes,
#   4. materialises one hand-authored stage-1 test blob and asserts that the seed
#      really loads it, jumps into it, and passes the documented ABI registers.
#
# hex-to-bytes is a transcription loop (one printf per byte). It is byte copying,
# not code generation: the values come from hand-authored .hex files.
#
# Usage: sh tests/phase0.sh      (from the repository root)

set -u

cd "$(dirname "$0")/.." || exit 1
TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT INT TERM

pass=0
fail=0
ok()   { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
bad()  { fail=$((fail + 1)); printf 'FAIL %s\n' "$1"; }

# --- transcriptions (byte copying only) -------------------------------------
hex_to_bin() {
    while IFS= read -r line || [ -n "$line" ]; do
        for byte in $line; do
            value=$((0x$byte))
            printf "\\$(printf '%03o' "$value")"
        done
    done < "$1"
}

# --- 1. integrity -----------------------------------------------------------
if hex_to_bin seed.hex > "$TMP/seed.bin"; then
    if cmp -s "$TMP/seed.bin" seed.bin; then
        ok "seed.bin is byte-identical to seed.hex ($(wc -c < seed.bin) bytes)"
    else
        bad "seed.bin does not match seed.hex (committed binary was modified)"
    fi
else
    bad "could not transcribe seed.hex"
fi

if sha256sum -c SHA256SUMS > "$TMP/sha.out" 2>&1; then
    ok "SHA256SUMS verify"
else
    bad "SHA256SUMS do not verify: $(cat "$TMP/sha.out")"
fi

expected_size=471
actual_size=$(wc -c < seed.bin)
if [ "$actual_size" -eq "$expected_size" ]; then
    ok "seed.bin is $expected_size bytes as documented"
else
    bad "seed.bin is $actual_size bytes, expected $expected_size"
fi

# --- 2. the seed runs at all ------------------------------------------------
cp seed.bin "$TMP/seed.bin"
chmod +x "$TMP/seed.bin"

(
    cd "$TMP" || exit 1
    ./seed.bin > out.txt 2> err.txt
    echo $? > code.txt
)
code=$(cat "$TMP/code.txt")

if [ "$code" -eq 0 ]; then
    ok "seed exits 0 with no stage1.bin present (loader idle)"
else
    bad "seed exited $code, expected 0"
fi

printf 'indus seed v0.1\nno stage1.bin: seed ok, loader idle\n' > "$TMP/want.txt"
if cmp -s "$TMP/out.txt" "$TMP/want.txt"; then
    ok "seed prints exactly: 'indus seed v0.1' + 'no stage1.bin: seed ok, loader idle'"
else
    bad "unexpected stdout: $(cat "$TMP/out.txt")"
fi

if [ -s "$TMP/err.txt" ]; then
    bad "seed wrote to stderr: $(cat "$TMP/err.txt")"
else
    ok "seed writes nothing to stderr"
fi

# --- 3. the seed loads and enters stage 1 -----------------------------------
hex_to_bin tests/stage1-fixture.hex > "$TMP/stage1.bin"
(
    cd "$TMP" || exit 1
    ./seed.bin > out2.txt 2> err2.txt
    echo $? > code2.txt
)
code2=$(cat "$TMP/code2.txt")

if [ "$code2" -eq 42 ]; then
    ok "seed loaded stage1.bin and entered it (exit 42: ABI size check inside stage 1 passed)"
else
    bad "expected exit 42 from the loaded stage-1 blob, got $code2"
fi

printf 'indus seed v0.1\nstage1 loaded: jumping\nstage1: hello from machine code\n' \
    > "$TMP/want2.txt"
if cmp -s "$TMP/out2.txt" "$TMP/want2.txt"; then
    ok "loaded machine code printed its own message (control actually transferred)"
else
    bad "unexpected stdout when stage1 was present: $(cat "$TMP/out2.txt")"
fi

# stage 1 checks rsi (the byte count handed over by the seed) against its own size.
# If the seed passed the wrong ABI, stage 1 would exit 41 instead of 42.
if [ "$code2" -ne 41 ]; then
    ok "stage-1 ABI verified: rsi == loaded size (would be 41 otherwise)"
else
    bad "seed passed a wrong byte count to stage 1"
fi

# --- 4. an empty stage1.bin is rejected, not run ----------------------------
: > "$TMP/stage1.bin"
(
    cd "$TMP" || exit 1
    ./seed.bin > out3.txt 2> err3.txt
    echo $? > code3.txt
)
code3=$(cat "$TMP/code3.txt")
if [ "$code3" -eq 0 ] && grep -q 'loader idle' "$TMP/out3.txt"; then
    ok "an empty stage1.bin takes the idle path instead of jumping (no crash)"
else
    bad "empty stage1.bin handled incorrectly (exit $code3)"
fi

# --- 5. non-code bytes are rejected by the CPU, not silently accepted -------
# Honest documented behaviour: the seed validates nothing, so a text file loaded as
# stage 1 dies on an illegal/absent instruction instead of running.
printf 'this is not machine code\n' > "$TMP/stage1.bin"
(
    cd "$TMP" || exit 1
    ./seed.bin > out4.txt 2>&1
    echo $? > code4.txt
)
code4=$(cat "$TMP/code4.txt")
if [ "$code4" -ge 128 ]; then
    ok "non-code stage1.bin dies on a signal (exit $code4): the seed does not validate input"
else
    bad "non-code stage1.bin exited $code4; expected signal death (128+N)"
fi

# --- summary ----------------------------------------------------------------
printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
