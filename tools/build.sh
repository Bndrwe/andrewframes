#!/usr/bin/env bash
# Builds build/af from af/src with Rattle's own toolchain: stage0.sh, which
# needs only AnTT, Bash and the GNU tools (no Bazel, no rustc).
#
#   tools/build.sh RATTLE_CHECKOUT
#
# RATTLE_CHECKOUT is a clone of github.com/anthropics/rattle with antt built
# (cargo build --release in antt/, or stage 0 of its bootstrap.sh). The first
# build compiles Rattle's core and std too: hours, and about 17 GB of memory
# (swap counts). Later builds keep that work in build/stage0-work/ and redo
# only af's own steps: minutes, not hours. Delete that folder after changing
# the Rattle checkout.
set -euo pipefail
rattle=$(cd "${1:?usage: tools/build.sh RATTLE_CHECKOUT}" && pwd)/rattle
[ -d "$rattle/library" ] || rattle=$(dirname "$rattle")
root=$(cd "$(dirname "$0")/.." && pwd)
for antt in "$rattle/build/cargo/release/antt" "$(command -v antt || true)"; do
  [ -x "$antt" ] && break
done
[ -x "$antt" ] || { echo "no antt: build it in $rattle/antt first" >&2; exit 2; }
mkdir -p "$root/build"
lib=$rattle/library
cat > "$root/build/crates" <<END
core $lib/core/src/lib.rt
os $lib/os/src/lib.rt
access $lib/access/src/lib.rt os
heap $lib/heap/src/lib.rt os
global $lib/global/src/lib.rt
alloc $lib/alloc/src/lib.rt global
std $lib/std/src/lib.rt os access heap global alloc
af $root/af/src/main.rt std
END
work=${WORK:-$root/build/stage0-work}
# forget CRATE: deletes a crate's steps and every step that joins all crates.
# stage0.sh skips a step whose output exists, and the library's ids come first,
# so its syntax, names and MIR batches stay good.
forget() {
  [ -d "$work" ] || return 0
  (cd "$work"
   start=$( { head -c 200 "Crate_$1" 2>/dev/null || :; } | sed -En '1s/^[^=]*= \[\]; count = ([0-9]+).*/\1/p')
   for f in Mir*; do
     n=${f#Mir}; n=${n%.log}
     [[ $n =~ ^[0-9]+$ ]] && [ -n "$start" ] && ((n >= start)) && rm -f "$f" "src/$f.antt" "src/Step$f.antt"
   done
   rm -rf Syntax*_"$1"* src/*Syntax*_"$1".antt pieces/"$1".* Part*_"$1"* src/*Part*_"$1".antt \
     Crate_"$1"* src/*Crate_"$1".antt src/Seen_"$1".antt src/Every.antt Ends* src/StepEnds.antt \
     BuiltIn* Definers* Main* src/{,Step}{BuiltIn,Definers,Main,Whole}.antt statics skipped Uncompiled uncompiled)
}
forget af
PATH=$(dirname "$antt"):$PATH WORK=$work JOBS=${JOBS:-$(nproc)} \
  "$rattle/reference/stage0/stage0.sh" --unproved "$root/build/crates" "$root/build/af"
ls -l "$root/build/af"
