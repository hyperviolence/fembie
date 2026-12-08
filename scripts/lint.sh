#!/bin/bash
set -euo pipefail

case "$#:$*" in
  0:) mode=lint ;;
  1:--update-baseline) mode=baseline ;;
  *) printf 'Usage: %s [--update-baseline]\n' "$0" >&2; exit 64 ;;
esac

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repository_root"

if [[ ! -r .swiftlint.yml || ( "$mode" == lint && ! -r .swiftlint-baseline.json ) ]]; then
  printf 'The committed SwiftLint configuration and baseline must be readable.\n' >&2
  exit 1
fi

version=0.65.1
checksum=c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0
tool_directory="$(mktemp -d "${TMPDIR:-/tmp}/fembie-swiftlint.XXXXXX")"
trap 'rm -rf "$tool_directory"' EXIT
archive="$tool_directory/portable_swiftlint.zip"

curl --proto '=https' --tlsv1.2 --fail --location --retry 3 --silent --show-error \
  "https://github.com/realm/SwiftLint/releases/download/$version/portable_swiftlint.zip" \
  --output "$archive"
printf '%s  %s\n' "$checksum" "$archive" | shasum --algorithm 256 --check --status
unzip -q "$archive" -d "$tool_directory"

swiftlint="$tool_directory/swiftlint"
if [[ "$("$swiftlint" version)" != "$version" ]]; then
  printf 'Expected SwiftLint %s. Refusing to lint with another version.\n' "$version" >&2
  exit 1
fi

printf 'Using SwiftLint %s\n' "$version"

if [[ "$mode" == baseline ]]; then
  # Deliberately do not read the old baseline: capture all current findings.
  "$swiftlint" lint --strict --no-cache --config "$repository_root/.swiftlint.yml" \
    --write-baseline "$repository_root/.swiftlint-baseline.json"
else
  "$swiftlint" lint --strict --no-cache --config "$repository_root/.swiftlint.yml" \
    --baseline "$repository_root/.swiftlint-baseline.json"
fi
