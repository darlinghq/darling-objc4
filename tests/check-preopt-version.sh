#!/usr/bin/env bash
# objc-sel-table.S (in runtime/ and legacy/) is a hand-maintained copy of objc_opt_t from dyld's
# objc-shared-cache.h, and preopt_init() aborts the process when the two disagree.
# Checks the version word and that the field list matches the header's layout.
# Usage: bash tests/check-preopt-version.sh
#   SEL_TABLE=<file>    check only this table, e.g. a mutated copy
#   DYLD_HEADER=<file>  where objc-shared-cache.h is (default ../../dyld/...)
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
if [[ -z ${SEL_TABLE:-} ]]; then
	for dir in runtime legacy; do SEL_TABLE=$here/../$dir/objc-sel-table.S bash "${BASH_SOURCE[0]}"; done
	exit
fi
table=$SEL_TABLE
header=${DYLD_HEADER:-$here/../../dyld/include/objc-shared-cache.h}
fail() { echo "FAIL: $*" >&2; exit 1; }
[[ -f $table ]] || fail "no such file: $table"
[[ -f $header ]] || fail "no such file: $header (set DYLD_HEADER)"

block=$(awk '/^__objc_opt_data:/ {p = 1} p {print} p && /\.space/ {exit}' "$table")
[[ -n $block ]] || fail "__objc_opt_data not found in $table"

hversion=$(grep -oE 'enum \{ VERSION = [0-9]+ \}' "$header" | grep -oE '[0-9]+' || true)
[[ -n $hversion ]] || fail "objc_opt::VERSION not found in $header"
# libobjc reads the version from the first word of the table, whatever the comments say.
first=$(awk '$1 == ".long" {print; exit}' <<<"$block")
[[ $first == *"table.version"* ]] || fail "table.version must be the first field, found: $first"
tversion=$(awk '{print $2; exit}' <<<"$first")

fields=$(awk '/^struct alignas.*objc_opt_t \{/ {p = 1; next} p && /^\};/ {exit} p' "$header" \
	| grep -E '^[[:space:]]*(u?int(8|16|32|64)_t|unsigned|int)[[:space:]]+[A-Za-z_]+;' || true)
[[ -n $fields ]] || fail "objc_opt_t fields not found in $header"
wantlongs=$(grep -cE '\b(u?int32_t)\b' <<<"$fields" || true)
wantquads=$(grep -cE '\b(u?int64_t)\b' <<<"$fields" || true)
wantfields=$(grep -c . <<<"$fields" || true)
[[ $((wantlongs + wantquads)) -eq $wantfields ]] || fail "unhandled field width in objc_opt_t"

longs=$(grep -cE '^[[:space:]]*\.long[[:space:]]' <<<"$block" || true)
quads=$(grep -cE '^[[:space:]]*\.quad[[:space:]]' <<<"$block" || true)
# The trailing .space pads the table to one page; it must leave room for exactly the fields above.
padded=$(awk '/\.space/ {print; exit}' <<<"$block")
padbytes=$(sed -E 's/.*PAGE_MAX_SIZE[[:space:]]*-[[:space:]]*([0-9]+).*/\1/' <<<"$padded")
[[ $padbytes =~ ^[0-9]+$ ]] || fail "no PAGE_MAX_SIZE-<n> pad in $table"
want=$((4 * longs + 8 * quads))

[[ $tversion == "$hversion" ]] || fail "table.version $tversion, header VERSION $hversion"
[[ $longs -eq $wantlongs && $quads -eq $wantquads ]] || fail "table has $longs longs + $quads quads, objc_opt_t has $wantlongs + $wantquads"
[[ $padbytes -eq $want ]] || fail "pad leaves $padbytes bytes for $want bytes of fields"
# Field order, not only counts: the sequence of widths in the table must equal the header's.
wantseq=$(sed -E 's/^[[:space:]]*u?int32_t.*/L/; s/^[[:space:]]*u?int64_t.*/Q/' <<<"$fields" | tr -d '\n')
seq=$(grep -E '^[[:space:]]*\.(long|quad)[[:space:]]' <<<"$block" | sed -E 's/^[[:space:]]*\.long.*/L/; s/^[[:space:]]*\.quad.*/Q/' | tr -d '\n')
[[ $seq == "$wantseq" ]] || fail "table field order $seq, objc_opt_t order $wantseq"
echo "PASS preopt table version $tversion and layout match objc_opt_t in $header"
