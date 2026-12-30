#!/usr/bin/env bash
# Builds build/af-o3 from af/src with Rattle's optimizing compiler at O3.
#
#   tools/build-o3.sh RATTLE_CHECKOUT COMPILER
#
# COMPILER is a `rattle` from RATTLE_CHECKOUT's bootstrap.sh (build/rattle, or
# build/stage2/rattle or build/stage3/rattle part way). It compiles Rattle's
# library and af the way bootstrap.sh compiles the compiler: each crate's
# bodies and interfaces, then each object at O3 with the bodies of every crate
# below it, then an unproved link. No Bazel.
set -euo pipefail
rattle=$(cd "${1:?usage: tools/build-o3.sh RATTLE_CHECKOUT COMPILER}" && pwd)/rattle
[ -d "$rattle/library" ] || rattle=$(dirname "$rattle")
compiler=$(realpath "${2:?usage: tools/build-o3.sh RATTLE_CHECKOUT COMPILER}")
root=$(cd "$(dirname "$0")/.." && pwd)
out=${OUT:-$root/build/o3}
mkdir -p "$out"
lib=$rattle/library
libs=core,os,access,heap,global,alloc,std

# name root deps, in dependency order
crates=(
  "core $lib/core/src/lib.rt"
  "os $lib/os/src/lib.rt core"
  "access $lib/access/src/lib.rt core os"
  "heap $lib/heap/src/lib.rt core os"
  "global $lib/global/src/lib.rt core"
  "alloc $lib/alloc/src/lib.rt core global"
  "std $lib/std/src/lib.rt core os access heap global alloc"
  "af $root/af/src/main.rt core std"
)

step() { # NAME STEP ARGUMENT..
  "$compiler" "$2" --library-crates $libs --crate-name "$1" --output "$out/$1.$2" "${@:3}"
}

source_step() { # NAME ROOT STEP DEPS..
  local name=$1 file=$2 kind=$3 dep options=()
  shift 3
  for dep; do
    options+=(--interface "$out/$dep.interface" --codegen-interface "$out/$dep.codegen-interface")
  done
  step "$name" "$kind" "${options[@]}" "$file"
}

# The library crates are cached between builds; af is always rebuilt, since its
# source is what changes.
rm -f "$out"/af.*

echo "bodies and interfaces" >&2
for c in "${crates[@]}"; do
  set -- $c
  [ -f "$out/$1.bodies" ] && [ -f "$out/$1.interface" ] && [ -f "$out/$1.codegen-interface" ] && continue
  echo "  $1" >&2
  source_step "$1" "$2" bodies "${@:3}" &
  b=$!
  source_step "$1" "$2" interface "${@:3}" &
  i=$!
  source_step "$1" "$2" codegen-interface "${@:3}"
  wait $i
  wait $b
done

echo "objects at O3" >&2
below=()
for c in "${crates[@]}"; do
  set -- $c
  if [ ! -f "$out/$1.object" ]; then
    echo "  $1" >&2
    step "$1" object -O3 "$out/$1.bodies" "${below[@]}" 2>&1 | sed '/no theorem covers it/d' >&2
  fi
  below+=("$out/$1.bodies")
done

echo "link" >&2
step af link --unproved "$out"/*.object
mv -f "$out/af.link" "$root/build/af-o3"
chmod +x "$root/build/af-o3"
ls -l "$root/build/af-o3"
