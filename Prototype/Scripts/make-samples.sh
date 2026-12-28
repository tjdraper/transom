#!/usr/bin/env bash
# Puts the files the prototype is measured with into build/samples/: two real PHP files, a 1 MB
# minified script joined into one line, and a 100 MB log.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/samples
cd build/samples

fetch() {
  [[ -f "$1" ]] && return
  curl -fsSL "$2" -o "$1.part"
  local actual
  actual="$( (sha256sum "$1.part" 2>/dev/null || shasum -a 256 "$1.part") | cut -d' ' -f1)"
  [[ "$actual" == "$3" ]] || { echo "$1: checksum $actual isn't $3" >&2; exit 1; }
  mv "$1.part" "$1"
}

fetch functions-9k.php https://raw.githubusercontent.com/WordPress/WordPress/6.8.1/wp-includes/functions.php \
  d3be93e049b28c8ce4552247d339480c4c5ddd5af1664416e0eddebbb579aec1
fetch tcpdf-25k.php https://raw.githubusercontent.com/tecnickcom/TCPDF/6.8.2/tcpdf.php \
  1d9bd29a7757d188a349993e37d84624c0c1d9486cbc6c41bb81e2a45cbd47db
fetch echarts.js https://cdn.jsdelivr.net/npm/echarts@5.6.0/dist/echarts.min.js \
  bf4a223524e40b77c304bec67e1222cf551f14880cf42c69dc046558e11c07b1
[[ -f minified-1mb.js ]] || tr '\n' ' ' < echarts.js > minified-1mb.js

if [[ ! -f log-100mb.log ]]; then
  awk 'BEGIN {
    srand(7)
    split("INFO DEBUG WARNING ERROR", levels, " ")
    split("app.request queue.worker cache.store db.query mail.send", channels, " ")
    while (bytes < 100 * 1024 * 1024) {
      line = sprintf("[2026-12-%02d %02d:%02d:%02d] %s.%s: Request %08x handled in %d ms", rand() * 28 + 1,
        rand() * 24, rand() * 60, rand() * 60, channels[int(rand() * 5) + 1], levels[int(rand() * 4) + 1],
        rand() * 2147483647, rand() * 900)
      if (rand() < 0.2) line = line " {\"user\":" int(rand() * 90000) ",\"path\":\"/api/v2/orders/" \
        int(rand() * 1000000) "/items\",\"memory\":\"" int(rand() * 128) " MB\",\"trace\":\"" int(rand() * 1e9) "\"}"
      print line
      bytes += length(line) + 1
    }
  }' > log-100mb.log.part
  mv log-100mb.log.part log-100mb.log
fi
