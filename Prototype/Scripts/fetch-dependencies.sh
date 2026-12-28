#!/usr/bin/env bash
# Downloads Tree-sitter and its PHP grammar at pinned versions into ThirdParty/.
set -euo pipefail
cd "$(dirname "$0")/.."

fetch() {
  local name="$1" url="$2" checksum="$3"
  if [[ -f "ThirdParty/$name/.version" && "$(cat "ThirdParty/$name/.version")" == "$checksum" ]]; then
    return
  fi
  local archive
  archive="$(mktemp)"
  curl -fsSL "$url" -o "$archive"
  local actual
  actual="$( (sha256sum "$archive" 2>/dev/null || shasum -a 256 "$archive") | cut -d' ' -f1)"
  if [[ "$actual" != "$checksum" ]]; then
    echo "$name: expected checksum $checksum, got $actual" >&2
    exit 1
  fi
  rm -rf "ThirdParty/$name"
  mkdir -p "ThirdParty/$name"
  tar -xzf "$archive" -C "ThirdParty/$name" --strip-components 1
  echo "$checksum" > "ThirdParty/$name/.version"
  rm -f "$archive"
}

fetch tree-sitter https://codeload.github.com/tree-sitter/tree-sitter/tar.gz/refs/tags/v0.27.3 \
  4aa0c32f52ea3088a26e96caded6c663ff8f10069a0e11011f15f320c0e0e0d7
fetch tree-sitter-php https://codeload.github.com/tree-sitter/tree-sitter-php/tar.gz/refs/tags/v0.26.0 \
  f3693c50874f812db72597ad3706d78c779d65b9670bbd3fca888235492db598

{
  echo '#pragma once'
  echo '#include <string_view>'
  echo 'namespace transom {'
  echo 'inline constexpr std::string_view kPhpHighlightQuery = R"QUERY('
  cat ThirdParty/tree-sitter-php/queries/highlights.scm
  echo ')QUERY";'
  echo '} // namespace transom'
} > ThirdParty/PhpHighlightQuery.h
