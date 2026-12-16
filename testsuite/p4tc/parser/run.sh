#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
#
# Check template-value parsing without a kernel.
#
# Builds a driver from this tree's tc/p4_types.c and feeds it the corpus: the
# accepted tokens with the bytes the parser must store, and the malformed forms
# it must refuse. Only userspace is exercised, so this runs on any host that can
# build the tree.
#
# Usage: run.sh [--tree DIR] [--cc CC] [--keep]

set -u

HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
TREE=$(CDPATH= cd -- "$HERE/../../.." && pwd -P)
CC=${CC:-cc}
KEEP=0

die() { echo "p4tc parser: $*" >&2; exit 2; }

usage() {
	cat <<'EOF'
Usage: run.sh [OPTIONS]

Options:
  --tree DIR  iproute2 tree to test (default: the tree this script is in)
  --cc CC     compiler to use (default $CC)
  --keep      keep the build directory for inspection
  -h, --help  this message

Exit status: 0 all cases match, 1 a case mismatched, 2 the tree cannot be used.
EOF
}

while [ $# -gt 0 ]; do
	case "$1" in
		--tree) shift; TREE=${1:-} ;;
		--cc) shift; CC=${1:-} ;;
		--keep) KEEP=1 ;;
		-h|--help) usage; exit 0 ;;
		*) die "unknown option: $1 (try --help)" ;;
	esac
	shift
done

[ -n "$TREE" ] || die "no tree given"
[ -f "$TREE/tc/p4_types.c" ] || die "$TREE/tc/p4_types.c not found"
[ -f "$TREE/lib/libutil.a" ] ||
	die "$TREE is not built: run make -C $TREE first"

WORK=$(mktemp -d "${TMPDIR:-/tmp}/p4tc-parser.XXXXXX") || die "no temp dir"
if [ "$KEEP" = 1 ]; then
	echo "build directory: $WORK"
else
	trap 'rm -rf "$WORK"' EXIT
fi

libs=(-L"$TREE/lib" -Wl,--start-group -lutil -lnetlink -Wl,--end-group)
have() { grep -q "^$1:=y" "$TREE/config.mk" 2>/dev/null; }

# libmnl and libcap are linked only when the tree was configured with them, and
# a host without the development symlink still has the versioned object.
shared() {
	local path
	path=$(ldconfig -p 2>/dev/null | awk -v n="$1" '$1 == n { print $NF; exit }')
	[ -n "$path" ] && printf '%s' "$path"
}

if have HAVE_MNL; then
	path=$(shared libmnl.so.0)
	if [ -n "$path" ]; then libs+=("$path"); else libs+=(-lmnl); fi
fi
if have HAVE_CAP; then
	path=$(shared libcap.so.2)
	if [ -n "$path" ]; then libs+=("$path"); else libs+=(-lcap); fi
fi

"$CC" -O1 -o "$WORK/driver" \
	"$HERE/p4type_parse.c" "$TREE/tc/p4_types.c" \
	-I"$TREE/include" -I"$TREE/tc" -I"$TREE/include/uapi" \
	"${libs[@]}" || die "the driver did not build"

# The corpus is a table so a case reads the same as it is edited: type, token,
# verdict, and for an accepted token the value and mask bytes.
awk -F'\t' '!/^#/ && NF >= 2 { printf "%s\t%s\n", $1, $2 }' \
	"$HERE/corpus.tsv" > "$WORK/input"
awk -F'\t' '!/^#/ && NF >= 3 { if ($3 == "accept") printf "accept\t%s\t%s\n", $4, $5; else print "reject" }' \
	"$HERE/corpus.tsv" > "$WORK/expected"

"$WORK/driver" < "$WORK/input" > "$WORK/actual" 2> "$WORK/parser.stderr"
driver_rc=$?
[ "$driver_rc" -eq 0 ] || die "the driver exited $driver_rc"

paste -d'@' "$WORK/input" "$WORK/expected" "$WORK/actual" > "$WORK/joined"

awk -F'@' '
{
	count++
	split($1, fields, "\t")
	expected = $2
	actual = $3
	if (expected != actual) {
		fail++
		gsub(/\t/, " ", expected)
		gsub(/\t/, " ", actual)
		printf "case %d: %s %s\n  expected: %s\n  actual:   %s\n",
			count, fields[1], fields[2], expected, actual
	}
}
END {
	printf "%d cases, %d mismatches\n", count, fail
	if (fail)
		printf "parser messages are in the build directory (--keep)\n"
	exit (fail ? 1 : 0)
}' "$WORK/joined"
