#!/usr/bin/env bash
# Renders the same 8 s 1080p30 scene with HyperFrames and andrewframes and
# prints wall time, output size and install size for each.
#
#   bench/run.sh [AF_BINARY] [RUNS]
#
# HyperFrames is installed into a temp dir with npm. Set
# PRODUCER_HEADLESS_SHELL_PATH to a chrome-headless-shell to give it its
# fastest path (HeadlessExperimental.beginFrame).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
af=${1:-$here/../build/af-o3}
[ -x "$af" ] || af=$here/../build/af
runs=${2:-3}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HYPERFRAMES_NO_TELEMETRY=1 DO_NOT_TRACK=1

echo "installing hyperframes@0.10.49 ..." >&2
(cd "$work" && npm init -y >/dev/null && npm i --silent hyperframes@0.10.49 >/dev/null)
mkdir -p "$work/bench" && cp "$here"/hyperframes/* "$work/bench/"

best() { sort -n | head -1; }
clock() { local s=$(date +%s.%N); "$@" >/dev/null 2>&1; echo "$(date +%s.%N) - $s" | bc; }

hf=$(for i in $(seq "$runs"); do clock bash -c "cd '$work' && npx hyperframes render bench -o '$work/hf.mp4' --quiet"; done | best)
afr=$(for i in $(seq "$runs"); do clock bash -c "'$af' render '$here/andrewframes/bench.af' | sh -c \"\$('$af' ffmpeg '$here/andrewframes/bench.af' '$work/af.mp4')\""; done | best)
raw=$(for i in $(seq "$runs"); do clock bash -c "'$af' render '$here/andrewframes/bench.af' > /dev/null"; done | best)

hfsize=$(du -sb "$work/node_modules" | cut -f1)
afsize=$(stat -c %s "$af")
printf '{"runs":%d,"hyperframes":{"seconds":%.2f,"install_bytes":%d},' "$runs" "$hf" "$hfsize"
printf '"andrewframes":{"seconds":%.2f,"frames_only_seconds":%.2f,"binary_bytes":%d}}\n' "$afr" "$raw" "$afsize"
