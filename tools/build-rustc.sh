#!/bin/sh
# Builds build/af from af/src with rustc, for any machine rustc targets:
# macOS on Apple silicon or Intel, Linux on arm64, and x86-64 Linux without
# a Rattle checkout.
#
#   tools/build-rustc.sh [OUT]          (default build/af)
#
# Needs only rustc (https://rustup.rs). Takes about ten seconds.
#
# af/src is plain Rattle, and plain Rattle is Rust apart from three things.
# This script rewrites them in copies under build/rustc/ and leaves af/src
# untouched:
#   - `#[derive(Drop)]`: Rattle derives drop glue, Rust writes it itself, so
#     the derive is dropped.
#   - `core::num::casts::FloatCast`, the f32 <-> f64 conversion: a small trait
#     with the same name, made with `as`, which rounds the same way.
#   - `fn main() -> u8`: Rust's `main` returns an ExitCode, so the Rattle main
#     is renamed and a Rust main returns its code.
#
# Overflow checks stay on: af uses wrapping_mul where it means to wrap, so an
# overflow anywhere else is a bug, as it is in the Rattle build. Floats are
# IEEE on both and rustc fuses no multiply-adds, so frames come out the same
# as the Rattle builds': run tools/test.sh to see.
#
# RUSTFLAGS is passed on, e.g. RUSTFLAGS="-C target-cpu=native" for a build
# that runs only on this machine, a little faster.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
out=${1:-$root/build/af}
src=$root/build/rustc
command -v rustc >/dev/null 2>&1 || { echo "no rustc: install it from https://rustup.rs" >&2; exit 2; }
rm -rf "$src"
mkdir -p "$src" "$(dirname "$out")"

for f in "$root"/af/src/*.rt; do
  name=$(basename "$f" .rt)
  sed -e '/^[[:space:]]*#\[derive(/{
s/#\[derive(Drop)\]//
s/, *Drop//
s/Drop, *//
}' \
    -e 's/^use core::num::casts::FloatCast;$/use crate::rattle::FloatCast;/' \
    -e 's/^fn main() -> u8 {$/fn rattle_main() -> u8 {/' \
    "$f" > "$src/$name.rs"
done

grep -q '^fn rattle_main() -> u8 {$' "$src/main.rs" || { echo "af/src/main.rt: no \`fn main() -> u8 {\` to wrap" >&2; exit 1; }

cat >> "$src/main.rs" <<'END'

/// What Rattle's core gives af that Rust's spells differently.
mod rattle {
    pub trait FloatCast<T> {
        fn cast(self) -> T;
    }
    impl FloatCast<f64> for f32 {
        fn cast(self) -> f64 {
            self as f64
        }
    }
    impl FloatCast<f32> for f64 {
        fn cast(self) -> f32 {
            self as f32
        }
    }
}

fn main() -> std::process::ExitCode {
    std::process::ExitCode::from(rattle_main())
}
END

# Strip and LTO: the unstripped binary is ~4 MB of debug info; LTO is a few
# seconds more compile time and a smaller, often faster binary. Overflow checks
# stay on. RUSTFLAGS is appended so a caller can still pass target-cpu=native.
# shellcheck disable=SC2086
rustc --edition 2021 -C opt-level=3 -C codegen-units=1 -C overflow-checks=on \
  -C lto=fat -C strip=symbols \
  -A warnings ${RUSTFLAGS:-} "$src/main.rs" -o "$out"
ls -l "$out"
