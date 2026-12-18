#!/usr/bin/env bash
# Builds af with the Rattle compiler, skipping proofs (rattle build --unproved).
#
#   tools/build.sh /path/to/rattle-checkout    # the directory bootstrap.sh ran in
#
# Needs the standard library built once in that checkout:
#   bazel build --output_groups=code //library/{core,os,access,heap,global,alloc,std}
set -euo pipefail
rattle=$(cd "${1:?usage: tools/build.sh RATTLE_CHECKOUT}" && pwd)
root=$(cd "$(dirname "$0")/.." && pwd)
libs=(core os access heap global alloc std)
mkdir -p "$root/build"
args=()
for c in "${libs[@]}"; do args+=("$c=$rattle/bazel-bin/library/$c/$c.rti"); done
"$rattle/build/rattle" build --unproved -O3 --crate-name af --output "$root/build/af" \
  --library-crates "$(IFS=,; echo "${libs[*]}")" \
  "${args[@]}" \
  "af=$root/af/src/main.rt,core,std"
echo "$root/build/af"
