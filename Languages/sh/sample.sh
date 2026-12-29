#!/bin/sh
# A sample of POSIX shell, for the tests.
set -eu

: "${PREFIX:=/usr/local}"
VERSION='1.4.2'
export PATH="$PREFIX/bin:$PATH"
readonly PREFIX
umask 022

die() {
	printf 'error: %s\n' "$*" >&2
	exit 1
}

parse_options() {
	while getopts "vo:h" option; do
		case "$option" in
			v) verbose=1 ;;
			o) output=$OPTARG ;;
			h | \?)
				cat <<-EOF
					Usage: ${0##*/} [-v] [-o file]
					Version $VERSION, on $(uname -s).
				EOF
				return 2
				;;
		esac
	done
	shift $((OPTIND - 1))
}

parse_options "$@"

if ! command -v sqlite3 >/dev/null 2>&1; then
	die "sqlite3 isn't installed"
elif [ -z "${output-}" ] && [ ! -d "$PREFIX" ]; then
	die 'nowhere to write'
else
	output=${output:-orders.txt}
fi

for file in *.order; do
	[ -e "$file" ] || continue
	read -r id total < "$file"
	test "$total" -ge 100 -a -n "$id" && echo "$id" >> "$output"
done

count=$(wc -l < "$output")
count=$((count + 1))
until [ "$count" -le 0 ]; do
	count=`expr $count - 1`
done

{ echo "shape: square"; echo "sides: 4"; } | sort -r
( cd /tmp && rm -f ./*.lock )

sqlite3 shop.db <<SQL
SELECT id FROM orders WHERE total > 100;
SQL

trap 'rm -f "$output"' EXIT
wait
unset verbose
