#!/bin/sh
# Stopgap while the Rattle toolchain bootstraps: copy af/src/*.rt to .rs,
# drop the `#![dialect(Rust)]` line rustc doesn't know, and build with rustc.
# The real build is `rattle build` (see af/BUILD.bazel and README.md).
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
for f in "$root"/af/src/*.rt; do
  sed '/^#!\[dialect(Rust)\]/d' "$f" > "$tmp/$(basename "${f%.rt}").rs"
done
mkdir -p "$root/build"
rustc --edition 2021 -C opt-level=3 -C codegen-units=1 -C panic=abort -C target-cpu=x86-64-v3 -C strip=symbols \
  "$tmp/main.rs" -o "$root/build/af-dev"
rm -rf "$tmp"
echo "$root/build/af-dev"
