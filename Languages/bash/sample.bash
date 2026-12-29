#!/usr/bin/env bash
# A sample of Bash, for the tests.
# shellcheck disable=SC2034
set -euo pipefail

readonly MAX_ORDERS=50
declare -a shapes=("circle" 'square' triangle)
declare -A prices=([circle]=12 [square]=9)
export REPORT_DIR="${HOME:-/tmp}/reports"
count=0
total+=1
unset total
source "$REPORT_DIR/settings.sh" 2>/dev/null || true

usage() {
  cat <<EOF
Usage: ${0##*/} [-v] <file>
Today is $(date +%F), with ${#shapes[@]} shapes and ${count} counted.
EOF
}

function load_orders {
  local file=$1 line
  local -r label=$'tab\there\n'
  while IFS=, read -r id name amount; do
    [[ -z $id || $id == \#* ]] && continue
    if [[ $amount =~ ^[0-9]+(\.[0-9]{2})?$ && $name != *test* ]]; then
      (( count++, total += ${amount%.*} ))
    elif [ -f "$file" -a "$amount" -gt 100 ]; then
      echo "large: \"$name\" costs \$$amount" >&2
    else
      printf '%s\t%5.2f\n' "$id" "$amount" >>"$REPORT_DIR/skipped.csv"
      return 1
    fi
  done < "$file"
}

for shape in "${shapes[@]}" {1..3}; do
  case $shape in
    circle | oval) echo "round: ${shape^^}" ;;
    sq*)
      echo "${shape/sq/SQ} ${shape:0:2} ${prices[$shape]:?missing}"
      ;&
    *) : ;;
  esac
done

for ((i = 0; i < MAX_ORDERS; i += 5)); do
  total=$(( i > 10 ? i * 2 : i % 3 ))
done

until ! pgrep -x "report" >/dev/null; do sleep 0.5; done

diff <(sort a.txt) <(sort b.txt) | tee -a "$REPORT_DIR/diff.log" &
(cd "$REPORT_DIR" && ls -la *.csv | wc -l)
latest=`ls -t "$REPORT_DIR" | head -n 1`
grep -q "open" <<<"$latest" && echo $"ready: $? $# $@ ${!prefix*}"

mysql shop <<-SQL
	SELECT id, total FROM orders WHERE total > 100; -- not over $MAX_ORDERS
	SQL

cat <<'JSON' > shape.json
{ "name": "$not_expanded", "sides": 4 }
JSON

trap 'rm -f "$tmp"' EXIT INT
load_orders "${1:-orders.csv}" "$@"
exit $?
