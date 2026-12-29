#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CACHE_DIR="$ROOT_DIR/.cache/downloads"
BIN_DIR="$ROOT_DIR/.cache/tools/bin"

fail() {
  echo "fetch-tools: $*" >&2
  exit 1
}

pin() {
  local value
  value="$(sed -n "s/^$1=//p" "$ROOT_DIR/Scripts/dev-tools.env")"
  [ -n "$value" ] || fail "$1 is missing from Scripts/dev-tools.env"
  printf '%s\n' "$value"
}

digest() {
  shasum -a 256 "$1" | awk '{print $1}'
}

fetch() {
  local url="$1" expected="$2" archive="$3"
  if [ -f "$archive" ] && [ "$(digest "$archive")" = "$expected" ]; then
    return 0
  fi
  echo "fetch-tools: downloading $url"
  mkdir -p "$(dirname "$archive")"
  curl --fail --silent --show-error --location --proto '=https' --output "$archive.part" "$url"
  [ "$(digest "$archive.part")" = "$expected" ] ||
    fail "checksum mismatch for $url (left at $archive.part for a look)"
  mv "$archive.part" "$archive"
}

install_tool() {
  local name="$1" url="$2" expected="$3" version="$4"
  local archive="$CACHE_DIR/$name-$version.zip"
  fetch "$url" "$expected" "$archive"
  mkdir -p "$BIN_DIR"
  unzip -p "$archive" "$name" >"$BIN_DIR/$name.part"
  chmod 755 "$BIN_DIR/$name.part"
  mv -f "$BIN_DIR/$name.part" "$BIN_DIR/$name"
}

install_tools() {
  local swiftformat_version swiftlint_version
  swiftformat_version="$(pin SWIFTFORMAT_VERSION)"
  swiftlint_version="$(pin SWIFTLINT_VERSION)"
  install_tool swiftformat \
    "https://github.com/nicklockwood/SwiftFormat/releases/download/$swiftformat_version/swiftformat.zip" \
    "$(pin OMNIWM_SWIFTFORMAT_ZIP_SHA256)" "$swiftformat_version"
  install_tool swiftlint \
    "https://github.com/realm/SwiftLint/releases/download/$swiftlint_version/portable_swiftlint.zip" \
    "$(pin OMNIWM_SWIFTLINT_ZIP_SHA256)" "$swiftlint_version"
  echo "fetch-tools: SwiftFormat $swiftformat_version and SwiftLint $swiftlint_version in $BIN_DIR"
}

case "${1:-all}" in
  all|tools) install_tools ;;
  *)
    echo "Usage: Scripts/fetch-tools.sh [all|tools]" >&2
    exit 64
    ;;
esac
