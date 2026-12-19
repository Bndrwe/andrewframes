#!/bin/bash
# Every measurement in the paper, one session, one machine. Writes results.tsv:
#   system  metric  run  seconds  peak_mb
# Usage: measure.sh A_STAGE0_BEFORE B_STAGE0_AFTER C_O3_BEFORE D_O3_AFTER HF_WORKDIR HEADLESS_SHELL
set -u
here=$(cd "$(dirname "$0")" && pwd); root=$here/../..
declare -A bin=([stage0-before]=$1 [stage0-after]=$2 [o3-before]=$3 [o3-after]=$4)
hf=$5; export PRODUCER_HEADLESS_SHELL_PATH=$6 HYPERFRAMES_NO_TELEMETRY=1 DO_NOT_TRACK=1
B=$root/bench/andrewframes/bench.af
t=$(mktemp -d); out=$here/results.tsv; : > "$out"
# meas CMD: seconds and the peak resident memory of the whole process tree, in MB.
meas() {
  local s=$(date +%s.%N) pid peak=0 r
  setsid bash -c "$1" >/dev/null 2>&1 & pid=$!
  while kill -0 $pid 2>/dev/null; do
    r=$(ps -o rss= -s $pid 2>/dev/null | awk '{t+=$1} END{print t+0}'); [ "$r" -gt "$peak" ] && peak=$r; sleep 0.02
  done
  wait $pid; echo "$(echo "$(date +%s.%N) - $s" | bc) $((peak/1024))"
}
rec() { echo -e "$1\t$2\t$3\t$(meas "$4" | tr ' ' '\t')" | tee -a "$out"; }
for run in 1 2 3; do
  for sys in stage0-before stage0-after o3-before o3-after; do
    a=${bin[$sys]}
    rec $sys check $run "$a check $B"
    rec $sys still $run "$a still $B 4 $t/s.png"
    rec $sys frames $run "$a render $B > /dev/null"
    rec $sys render $run "$a render $B | sh -c \"\$($a ffmpeg $B $t/a.mp4)\""
    rec $sys sheet $run "$a sheet $B $t/sh.png 24"
  done
  rec hyperframes check $run "cd $hf && npx hyperframes lint bench"
  rec hyperframes still $run "cd $hf && npx hyperframes snapshot bench --at 4 --no-end -o $t/snap"
  rec hyperframes render $run "cd $hf && npx hyperframes render bench -o $t/hf.mp4 --quiet"
  rec hyperframes render $((run+3)) "cd $hf && npx hyperframes render bench -o $t/hf.mp4 --quiet"
done
cp $t/a.mp4 $here/af-bench.mp4 2>/dev/null; cp $t/hf.mp4 $here/hf-bench.mp4 2>/dev/null
rm -rf "$t"
