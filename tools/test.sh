#!/bin/sh
# End-to-end test of every af command, on motion graphics and on an edit with
# real footage. Usage: tools/test.sh [path/to/af]   (default build/af)
# Prints one line per check and exits non-zero if any fails.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
af=${1:-}
if [ -z "$af" ]; then
  af=$root/build/af
  [ -x "$af" ] || af=$root/build/af-o3
fi
case $af in /*) ;; *) af=$(pwd)/$af ;; esac
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
fails=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1"; fails=$((fails + 1)); }
has() { # name, expected text, command and its arguments
  label=$1; expected=$2; shift 2
  out=$("$@" 2>&1)
  case $out in *"$expected"*) ok "$label" ;; *) no "$label: $out" ;; esac
}
size() { # name, file, minimum bytes
  if [ -f "$2" ] && [ "$(wc -c < "$2")" -ge "$3" ]; then ok "$1"; else no "$1: $2 missing or small"; fi
}
probe() { ffprobe -v error -show_entries "$2" -of csv=p=0 "$1" 2>/dev/null | tr '\n' ' '; }

# Motion graphics: the launch film.
L=$root/launch/launch.af
has "check launch" '"ok":true' "$af" check "$L"
has "info launch" '"frames":' "$af" info "$L"
has "still" '"ok":true' "$af" still "$L" 3 "$t/still.png"
size "still png" "$t/still.png" 2000
has "sheet" '"ok":true' "$af" sheet "$L" "$t/sheet.png" 12
size "sheet png" "$t/sheet.png" 5000
has "sound" '"ok":true' "$af" sound "$L" "$t/s.wav"
size "sound wav" "$t/s.wav" 100000

# Errors name the line.
printf 'video 640x360 fps=30 duration=1\ncircle x=10 r=oops\n' > "$t/bad.af"
has "error names line" 'line 2' "$af" check "$t/bad.af"
printf 'video 640x360 fps=30 duration=1\nclip a.mp4 speed=900\n' > "$t/bad2.af"
has "clip speed checked" 'line 2' "$af" check "$t/bad2.af"

# Every example parses (check does not open clips).
for ex in "$root"/examples/*.af; do
  has "check examples/${ex##*/}" '"ok":true' "$af" check "$ex"
done

# A filename is one argument even if it contains shell punctuation.
odd="$t/it's a scene; (draft).af"
printf 'video 64x64 fps=1 duration=1\n' > "$odd"
has "quoted scene path" '"ok":true' "$af" check "$odd"

# Scene format details.
F=$root/assets/fonts/InterDisplay-Bold.ttf
printf 'circle x=10 y=10 r=4\n' > "$t/sub.af"
mkdir -p "$t/my parts" && cp "$t/sub.af" "$t/my parts/sub.af"
printf 'video 64x64 fps=1 duration=1\ninclude sub.af # a comment\ninclude "my parts/sub.af"\ninclude my parts/sub.af\n' > "$t/inc.af"
has "include: comment, quoted, unquoted with a space" '"elements":3' "$af" check "$t/inc.af"

# `$(af ffmpeg ...)` runs whatever af prints. A failing scene used to print
# its error there, and the backticks around a bad token run as a shell command.
# The token is quoted so the whole `touch PWNED` is what those backticks wrap.
printf 'video 64x64 fps=1 duration=1\n"touch PWNED"\n' > "$t/evil.af"
ffmpeg_status=0
stdout=$("$af" ffmpeg "$t/evil.af" "$t/evil.mp4" 2>"$t/evil.err") || ffmpeg_status=$?
grep -q '"ok":false' "$t/evil.err" && [ "$ffmpeg_status" -ne 0 ] && [ "$stdout" = "exit 1" ] &&
  ok "ffmpeg error is exit 1 on stdout" || no "ffmpeg error is exit 1 on stdout (status $ffmpeg_status stdout <$stdout>)"
shell_status=0
(cd "$t" && sh -c "$("$af" ffmpeg evil.af evil.mp4)") >/dev/null 2>&1 || shell_status=$?
[ "$shell_status" -ne 0 ] && [ ! -e "$t/PWNED" ] && ok "ffmpeg error is not a shell command" || no "ffmpeg error is not a shell command (status $shell_status)"

# `af ffmpeg` with no scene used to print help and exit 0. The shell then ran
# `af check`, `af info` and `af still` from that text.
ffmpeg_status=0
stdout=$("$af" ffmpeg 2>"$t/ffnone.err") || ffmpeg_status=$?
grep -q '"ok":false' "$t/ffnone.err" && [ "$ffmpeg_status" -ne 0 ] && [ "$stdout" = "exit 1" ] &&
  ok "ffmpeg with no scene is exit 1" || no "ffmpeg with no scene is exit 1 (status $ffmpeg_status stdout <$stdout>)"
mkdir -p "$t/fakebin"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/help-ran"\n' "$t" > "$t/fakebin/af"
chmod +x "$t/fakebin/af"
shell_status=0
(PATH="$t/fakebin:$PATH"; sh -c "$("$af" ffmpeg)") >/dev/null 2>&1 || shell_status=$?
[ "$shell_status" -ne 0 ] && [ ! -e "$t/help-ran" ] &&
  ok "ffmpeg with no scene does not run help" || no "ffmpeg with no scene does not run help (status $shell_status)"
help_ok() {
  help_status=0
  help_out=$("$@") || help_status=$?
  [ "$help_status" = 0 ] && case $help_out in *'af check SCENE'*) return 0 ;; esac
  no "help unchanged ($*): status $help_status out <$help_out>"
  return 1
}
help_ok "$af" && help_ok "$af" help && help_ok "$af" --help && help_ok "$af" check &&
  ok "help unchanged for af, help, --help, and check"

# -map labels are single-quoted, so [v] and [out] are not globs when v, o, u, t exist.
mkdir -p "$t/glob"
touch "$t/glob/v" "$t/glob/o" "$t/glob/u" "$t/glob/t"
printf 'video 64x64 fps=1 duration=1\nclip a.mp4 volume=0\nsfx tick at=0.1\n' > "$t/glob/m.af"
cmd=$("$af" ffmpeg "$t/glob/m.af" "$t/glob/out.mp4" 2>"$t/glob.err")
printf '%s\n' "$cmd" | grep -F -q -- "-map '[v]'" && printf '%s\n' "$cmd" | grep -F -q -- "-map '[out]'" &&
  ! printf '%s\n' "$cmd" | grep -F -q -- "-map [v]" && ! printf '%s\n' "$cmd" | grep -F -q -- "-map [out]" &&
  ok "ffmpeg map labels are single-quoted" || no "ffmpeg map labels are single-quoted: $cmd"
words=$(cd "$t/glob" && printf '%s\n' "$cmd" | sh -c 'IFS= read -r line; eval "set -- $line"; for w in "$@"; do printf "%s\n" "$w"; done')
printf '%s\n' "$words" | grep -F -x -q '[v]' && printf '%s\n' "$words" | grep -F -x -q '[out]' &&
  ok "shell does not glob map labels" || no "shell does not glob map labels: $words"

# A bad line in an included file names the file and line, not the line's text.
marker=SECRET_MARKER_do_not_leak
printf '%s\n' "$marker" > "$t/secret.txt"
printf 'video 64x64 fps=1 duration=1\ninclude secret.txt\n' > "$t/leak.af"
out=$("$af" check "$t/leak.af" 2>&1)
case $out in
  *"$marker"*) no "include error hides the line: $out" ;;
  *'line 1'*secret.txt*) ok "include error names file and line" ;;
  *) no "include error names file and line: $out" ;;
esac

# A bad line in the scene itself still explains itself, on stdout.
out=$("$af" check "$t/bad.af" 2>/dev/null)
case $out in
  *'"ok":false'*'line 2'*oops*) ok "check error stays on stdout" ;;
  *) no "check error stays on stdout: $out" ;;
esac
printf 'video 640x360 fps=30 duration=1\nfont b=%s\ntext "{}" font=b align=right align=num value=42\n' "$F" > "$t/num.af"
has "align=num" '"ok":true' "$af" check "$t/num.af"
printf 'video 640x360 fps=30 duration=1\nfont b=%s\ntext "one\\ntwo" font=b size=60 x=320 y=180\n' "$F" > "$t/lines.af"
has "multi-line text" '"ok":true' "$af" still "$t/lines.af" 0.5 "$t/lines.png"
printf 'video 64x64 fps=29.97 duration=1\n' > "$t/fps.af"
has "fps must be whole" 'whole number' "$af" check "$t/fps.af"
# A group before the video header still rotates around the video center.
printf 'group rotate=180\n  circle x=16 y=32 r=6\n' > "$t/group"
printf 'video 64x64 fps=1 duration=1 gray\n' > "$t/header"
cat "$t/group" "$t/header" > "$t/late.af"
cat "$t/header" "$t/group" > "$t/early.af"
"$af" render "$t/early.af" > "$t/early.raw" 2>/dev/null &&
  "$af" render "$t/late.af" > "$t/late.raw" 2>/dev/null &&
  [ "$(wc -c < "$t/late.raw")" -eq 4096 ] &&
  [ "$(od -An -tu1 -j 2096 -N 1 "$t/late.raw")" -gt 160 ] &&
  cmp -s "$t/early.raw" "$t/late.raw" && ok "group pivot before video" || no "group pivot before video"

# A still at frame 2 must use the grain and dither seed of that frame.
printf 'video 64x64 fps=4 duration=1 grain=0.08 bg=#808080\n' > "$t/seed.af"
"$af" render "$t/seed.af" --from 0.5 --to 0.75 > "$t/seed.raw" 2>/dev/null &&
  "$af" still "$t/seed.af" 0.5 "$t/seed.png" >/dev/null &&
  ffmpeg -v error -i "$t/seed.png" -pix_fmt rgb24 -f rawvideo - > "$t/still.raw" &&
  [ "$(wc -c < "$t/seed.raw")" -eq 12288 ] &&
  cmp -s "$t/seed.raw" "$t/still.raw" && ok "still matches frame 2" || no "still differs from frame 2"
printf 'video 64x64 fps=1 duration=1\r\ncircle x=10 r=4\r\n' > "$t/crlf.af"
has "CRLF scene" '"ok":true' "$af" check "$t/crlf.af"
printf 'video 64x64 fps=1 duration=1\ncircle "a\tb"\n' > "$t/tab.af"
tab=$(printf '\t')
out=$("$af" check "$t/tab.af" 2>&1)
case $out in
  *"$tab"*) no "json escapes control chars: $out" ;;
  *'"ok":false'*) ok "json escapes control chars" ;;
  *) no "json escapes control chars: $out" ;;
esac

# Output checks: read pixels of the first rendered frame and samples of the sound.
frame() { # scene: writes its first frame to $t/f.raw and sets W and bpp
  W=$(sed -n '1s/^video \([0-9]*\)x.*/\1/p' "$1")
  H=$(sed -n '1s/^video [0-9]*x\([0-9]*\).*/\1/p' "$1")
  case $("$af" info "$1") in *'"pix_fmt":"gray"'*) bpp=1 ;; *'"pix_fmt":"rgba"'*) bpp=4 ;; *) bpp=3 ;; esac
  "$af" render "$1" --to 1 2>/dev/null | head -c $((W * H * bpp)) > "$t/f.raw"
}
# The bytes of a file, N to a line, as GNU `od -An -v -tu1 -wN` prints them.
# -w is GNU only, so BSD od (macOS) gets the same rows through awk.
octets() { od -An -v -tu1 "$2" | awk -v n="$1" '{ for (i = 1; i <= NF; i++) printf "%s%s", $i, (++k % n ? " " : "\n") }'; }
pix() { od -An -v -tu1 -j $((($2 * W + $1) * bpp)) -N "$bpp" "$t/f.raw" | tr -s ' ' ' '; }
rows() { # first..last row with any bright pixel, in the gray frame $t/f.raw
  octets "$W" "$t/f.raw" | awk '{ for (i = 1; i <= NF; i++) if ($i > 128) { print NR - 1; next } }' | tr '\n' ' '
}
printf 'video 64x64 fps=1 duration=1 gray\nfont b=%s\ntext "one\\ntwo" font=b size=20 x=32 y=32\n' "$F" > "$t/two.af"
frame "$t/two.af"
r=$(rows)
first=$(echo $r | awk '{print $1}'); last=$(echo $r | awk '{print $NF}')
gap=$(echo $r | awk '{ for (i = 1; i <= NF; i++) if ($i >= 30 && $i <= 34) n++; print n + 0 }')
[ -n "$first" ] && [ "$first" -lt 26 ] && [ "$last" -gt 38 ] && [ "$gap" = 0 ] && ok "two lines, one above the other, with a gap" || no "two lines, one above the other, with a gap (ink rows: $r)"
printf 'video 64x64 fps=1 duration=1\nline x=8 y=32 x2=56 y2=32 width=10 grad=linear,#ff0000,#0000ff,90\n' > "$t/gline.af"
frame "$t/gline.af"
set -- $(pix 12 32); a="$1 $3"; set -- $(pix 52 32); b="$1 $3"
set -- $a $b
[ "$1" -gt "$2" ] && [ "$4" -gt "$3" ] && ok "line gradient runs end to end (left r,b=$1,$2 right r,b=$3,$4)" || no "line gradient runs end to end (left r,b=$1,$2 right r,b=$3,$4)"
# The H on either side of a right-aligned counter must stay put as the digits change.
edges() {
  octets 1 "$t/f.raw" | awk -v w="$W" '
    BEGIN { lo=w; hi=-1 }
    $1>128 { x=(NR-1)%w; if(x<lo)lo=x; if(x>hi)hi=x }
    END { print lo,hi }'
}
for value in 111 888; do
  printf 'video 240x64 fps=1 duration=1 gray\nfont b=%s\ntext "H{}H" font=b size=34 x=174 y=32 align=right align=num value=%s\n' "$F" "$value" > "$t/digits.af"
  frame "$t/digits.af"
  edges > "$t/$value.edges"
done
read -r lo hi < "$t/111.edges"
[ "$lo" -lt 100 ] && [ "$hi" -gt 163 ] && [ "$hi" -le 174 ] && cmp -s "$t/111.edges" "$t/888.edges" &&
  ok "align=num keeps both ends in place" || no "align=num moved the text or lost right alignment"

# Both ends of a horizontal gradient must fall within the text, for either anchor.
for align in left right; do
  printf 'video 320x64 fps=1 duration=1\nfont b=%s\ntext "HHHH" font=b size=40 x=160 y=32 align=%s grad=linear,#ff0000,#0000ff,90\n' "$F" "$align" > "$t/gtext.af"
  frame "$t/gtext.af"
  octets "$bpp" "$t/f.raw" | awk -v w="$W" -v align="$align" '
    BEGIN { lo=w; hi=-1 }
    $1+$3>140 {
      x=(NR-1)%w
      if(x<lo) {lo=x; left=$1-$3}
      if(x>hi) {hi=x; right=$3-$1}
    }
    END { exit !(hi>lo && left>60 && right>60 && (align=="left" ? lo>=160 : hi<160)) }' &&
    ok "gradient on $align text" || no "gradient on $align text"
done

silent() { tail -c +45 "$1" | tr -d '\000' | wc -c | tr -d ' '; }
sound_check() { # name, sfx options, "ticks" or "silent", optional sound kind
  printf 'video 64x64 fps=1 duration=1\nsfx %s %s\n' "${4:-typing}" "$2" > "$t/type.af"
  rm -f "$t/type.wav"; "$af" sound "$t/type.af" "$t/type.wav" >/dev/null 2>&1
  if [ ! -f "$t/type.wav" ]; then no "$1: no wav"; return; fi
  n=$(silent "$t/type.wav")
  if [ "$3" = ticks ]; then [ "$n" -gt 0 ] && ok "$1" || no "$1"; else [ "$n" = 0 ] && ok "$1" || no "$1 ($n nonzero bytes)"; fi
}
sound_check "typing ticks between at and to" "at=0.2 to=0.6" ticks
sound_check "typing without to ticks to the end" "at=0.6" ticks
sound_check "typing with to before at is silent" "at=0.6 to=0.2" silent
sound_check "typing with to equal to at is silent" "at=0.6 to=0.6" silent
sound_check "typing with a negative to is silent" "at=0.6 to=-1" silent
sound_check "typing skips ticks before the film" "at=-6000" ticks
sound_check "typing keeps the phase of a negative start" "at=-0.25 len=0.5 to=0.2" silent
sound_check "typing skips a pre-roll tick at the excluded end" "at=-1.1 len=0.3 to=0.1" silent
sound_check "typing includes a pre-roll tick before the end" "at=-1.1 len=0.3 to=0.11" ticks
sound_check "distant decimal pre-roll excludes the endpoint" "at=-100.1 len=0.3 to=0.1" silent
sound_check "distant decimal pre-roll includes the next tick" "at=-100.1 len=0.3 to=0.11" ticks
sound_check "bed without to can start before the film" "at=-2" ticks bed
sound_check "bed ending before the film is silent" "at=-2 to=-1" silent bed
printf 'sfx typing\nvideo 64x64 fps=1 duration=6000\n' > "$t/limit.af"
has "typing limit with a late header" 'typing exceeds 100000 ticks' "$af" check "$t/limit.af"
printf 'video 64x64 fps=1 duration=1\nsfx typing len=0.000005\n' > "$t/limit.af"
has "typing limit on a short film" 'typing exceeds 100000 ticks' "$af" check "$t/limit.af"
printf 'video 64x64 fps=1 duration=13000\nsfx typing len=0.125 to=12500\n' > "$t/limit.af"
has "exactly 100000 ticks allowed" '"ok":true' "$af" check "$t/limit.af"
printf 'video 64x64 fps=1 duration=7\nsfx typing len=0.00007\n' > "$t/limit.af"
has "exactly 100000 decimal ticks allowed" '"ok":true' "$af" check "$t/limit.af"
printf 'video 64x64 fps=1 duration=7.00007\nsfx typing len=0.00007\n' > "$t/limit.af"
has "one extra decimal tick rejected" 'typing exceeds 100000 ticks' "$af" check "$t/limit.af"
printf 'video 64x64 fps=1 duration=9\nsfx typing at=8 to=8.05 len=0.0000005\n' > "$t/limit.af"
has "100000 decimal ticks from a nonzero start" '"ok":true' "$af" check "$t/limit.af"
printf 'video 64x64 fps=1 duration=9\nsfx typing at=8 to=8.0500005 len=0.0000005\n' > "$t/limit.af"
has "extra tick after a nonzero start" 'typing exceeds 100000 ticks' "$af" check "$t/limit.af"
for end in 8.04 8.05; do
  printf 'video 64x64 fps=1 duration=9\nsfx typing at=8 to=%s len=0.05\n' "$end" > "$t/type.af"
  "$af" sound "$t/type.af" "$t/end-$end.wav" >/dev/null
done
[ -s "$t/end-8.04.wav" ] && cmp -s "$t/end-8.04.wav" "$t/end-8.05.wav" && ok "typing excludes its decimal endpoint" || no "extra tick at decimal endpoint"
for start in 0 -0.07; do
  printf 'video 64x64 fps=1 duration=1\nsfx typing at=%s len=0.01\n' "$start" > "$t/type.af"
  "$af" sound "$t/type.af" "$t/start-$start.wav" >/dev/null
done
cmp -s "$t/start-0.wav" "$t/start--0.07.wav" && ok "decimal pre-roll keeps phase" || no "decimal pre-roll shifts ticks"
# Both renders could agree even if both lost the second tick. Compare with
# the exclusive endpoint too, allowing for jitter from -20 to +50 ms.
phase_wav() { # start, end, file
  printf 'video 64x64 fps=1 duration=2\nsfx typing at=%s len=1 to=%s\n' "$1" "$2" > "$t/type.af"
  "$af" sound "$t/type.af" "$3" >/dev/null && [ "$(wc -c < "$3")" -eq 192044 ]
}
tick_window() { # file, time in ms, expected activity (0 or 1)
  od -An -v -tu1 -j $((44 + ($2 - 20) * 96)) -N 6720 "$1" |
    awk -v want="$3" '{ n += NF; for (i=1; i<=NF; i++) if ($i) heard=1 } END { exit !(n == 6720 && heard+0 == want) }'
}
phase_pair() { # start, pre-roll start, exclusive end, inclusive case, tick in ms
  phase_wav "$1" "$4" "$t/full.wav" &&
    phase_wav "$2" "$4" "$t/early.wav" &&
    phase_wav "$1" "$3" "$t/short.wav" &&
    cmp -s "$t/full.wav" "$t/early.wav" &&
    tick_window "$t/full.wav" "$5" 1 &&
    tick_window "$t/short.wav" "$5" 0
}
phase_pair 0 -100000000000 1 1.00005 1000 && ok "whole-step pre-roll keeps the last tick" || no "whole-step pre-roll tick"
phase_pair 0.5 -100000000000.5 1.5 1.50005 1500 && ok "half-step pre-roll keeps the last tick" || no "half-step pre-roll tick"
phase_pair 0.5 -0.5 0.5 0.500000000000001 500 &&
  phase_wav -0.5 0.5 "$t/exact.wav" && cmp -s "$t/short.wav" "$t/exact.wav" &&
  ok "pre-roll preserves a positive interval at the first tick" || no "first tick near the excluded end"
phase_pair 0.5 -0.5 1.5 1.500000000000002 1500 && tick_window "$t/early.wav" 500 1 &&
  ok "pre-roll keeps both ticks just past the second boundary" || no "second tick near the excluded end"

# Round 2: warnings, decimals, poly, sheet ranges.
printf 'video 640x360 fps=30 duration=2\nfont b=%s\ncircle x=10 r=4 from=3\ntext "Wide enough to leave the frame" font=b size=200 x=320 y=180\n  opacity 0:0 5:1\n' "$F" > "$t/warn.af"
has "warns: never shown" 'line 3: never shown' "$af" check "$t/warn.af"
has "warns: text off frame" 'runs off the frame' "$af" check "$t/warn.af"
printf 'video 640x360 fps=30 duration=2\nfont b=%s\ntext "abc" font=b size=40 scale=-1 x=0 align=left\ntext "abc" font=b size=40 scale=-1 x=640 align=right\n' "$F" > "$t/mirror.af"
has "warns: mirrored text past left" 'line 3: the text runs off the frame' "$af" check "$t/mirror.af"
has "warns: mirrored text past right" 'line 4: the text runs off the frame' "$af" check "$t/mirror.af"
has "warns: keyframe after end" 'line 5: its last' "$af" check "$t/warn.af"
has "no warnings on launch" '"warnings":[]' "$af" check "$L"
printf 'video 640x360 fps=30 duration=2\nrect x=10 from=3 to=4\nsfx typing at=0.5 to=5\nsfx boom at=3\n' > "$t/warn2.af"
has "warns: starts after the end" 'line 2: never shown: it starts at 3 s, after' "$af" check "$t/warn2.af"
has "warns: sfx runs past the end" 'line 3: sfx typing runs to 5 s' "$af" check "$t/warn2.af"
has "warns: sfx starts after the end" 'line 4: sfx boom at 3 s starts after' "$af" check "$t/warn2.af"
printf 'video 640x360 fps=30 duration=1\nsfx boom at=0.9 len=0.5\nsfx boom at=0.1\n' > "$t/tails.af"
has "warns: explicit sound length" 'line 2: sfx boom runs to 1.4 s' "$af" check "$t/tails.af"
has "warns: default sound length" 'line 3: sfx boom runs to 1.7 s' "$af" check "$t/tails.af"
printf 'video 64x64 fps=1 duration=1\nrect from=-2 to=-1\nrect from=-1 to=0\n' > "$t/early.af"
has "warns: entirely before the video" 'line 2: never shown: it ends at -1 s' "$af" check "$t/early.af"
has "warns: end excludes frame zero" 'line 3: never shown: it ends at 0 s' "$af" check "$t/early.af"
printf 'video 64x64 fps=2 duration=2\ngroup from=0 to=1\n  group\n    rect from=1 to=2\n' > "$t/window.af"
has "warns: disjoint ancestor interval" 'line 4: never shown: outside the enclosing group' "$af" check "$t/window.af"
printf 'video 64x64 fps=2 duration=2\ngroup from=0 to=1\n  rect from=0.5 to=2\n' > "$t/window.af"
has "overlapping parent and child" '"warnings":[]' "$af" check "$t/window.af"
printf 'video 64x64 fps=1 duration=2\naudio voice.wav at=2\nclip a.mp4 at=2\nclip b.mp4 at=1 from=1 to=5 speed=2\n' > "$t/media.af"
has "audio starts at end" "line 2: audio $t/voice.wav at 2 s" "$af" check "$t/media.af"
has "clip starts at end" "line 3: clip $t/a.mp4 at 2 s" "$af" check "$t/media.af"
has "trimmed clip speed affects end" "line 4: clip $t/b.mp4 runs to 3 s" "$af" check "$t/media.af"
printf 'video 64x64 fps=1 duration=2\nclip b.mp4 at=1 from=1 to=3 speed=2\n' > "$t/media.af"
has "trimmed clip ends exactly at boundary" '"warnings":[]' "$af" check "$t/media.af"
# A number font need not contain digits the counter never uses.
if command -v pyftsubset >/dev/null 2>&1; then
  pyftsubset "$F" --text=1 --output-file="$t/one.ttf"
  printf 'video 640x360 fps=1 duration=1\nfont b=one.ttf\ntext "{}" font=b value=1 size=40 x=320 y=180\n' > "$t/one.af"
  has "static counter needs only the displayed digit" '"warnings":[]' "$af" check "$t/one.af"
  printf 'video 640x360 fps=1 duration=1\nfont b=one.ttf\ntext "{}" font=b value=-2 decimals=2 size=40 x=320 y=180\n  value 0:1 1:1\n  decimals 0:0 1:0\n' > "$t/one.af"
  has "constant tracks need only the displayed digit" '"warnings":[]' "$af" check "$t/one.af"
  pyftsubset "$F" --text=12 --output-file="$t/two.ttf"
  printf 'video 640x360 fps=2 duration=1\nfont b=two.ttf\ntext "{}" font=b size=40 x=320 y=180\n  value 0:1 1:2\n' > "$t/two.af"
  has "unused digits are only a possibility" 'may show boxes if it uses' "$af" check "$t/two.af"
  pyftsubset "$F" --text=0123456789 --output-file="$t/digits.ttf"
  printf 'video 640x360 fps=30 duration=1\nfont b=digits.ttf\ntext "{}" font=b size=40 x=320 y=180\n  value 0:0 1:100 inback\n' > "$t/back.af"
  has "inback can need a minus sign" 'font lacks -' "$af" check "$t/back.af"
  sed 's/ inback/ linear/' "$t/back.af" > "$t/linear.af"
  has "linear count needs no minus sign" '"warnings":[]' "$af" check "$t/linear.af"
fi
printf 'video 64x64 fps=1 duration=1\nfont b=%s\ntext "1234.00" font=b size=52 x=32 y=32\ntext "{}" font=b value=1234 decimals=2 size=52 x=32 y=32\n' "$F" > "$t/wide.af"
has "warns: wide literal" 'line 3: the text runs off the frame' "$af" check "$t/wide.af"
has "warns: wide static counter" 'line 4: the text runs off the frame' "$af" check "$t/wide.af"
printf 'video 64x64 fps=1 duration=1\nfont b=%s\ntext "1234.00" font=b size=52 x=32 y=32\n  reveal 0:0 1:0\n' "$F" > "$t/hidden.af"
has "hidden text does not overflow" '"warnings":[]' "$af" check "$t/hidden.af"
# decimals renders exactly the text it stands for.
same() { # name, text with {} and options, the plain text it must equal
  printf 'video 480x64 fps=1 duration=1 gray\nfont b=%s\ntext "%s" font=b size=30 x=240 y=32 %s\n' "$F" "{}" "$2" > "$t/d1.af"
  printf 'video 480x64 fps=1 duration=1 gray\nfont b=%s\ntext "%s" font=b size=30 x=240 y=32\n' "$F" "$3" > "$t/d2.af"
  a=$("$af" render "$t/d1.af" --to 1 2>/dev/null | cksum); b=$("$af" render "$t/d2.af" --to 1 2>/dev/null | cksum)
  [ "$a" = "$b" ] && [ "${a%% *}" != "4294967295" ] && ok "$1" || no "$1 ($a vs $b)"
}
same "decimals=2 draws 1.77" "value=1.77 decimals=2" "1.77"
same "decimals rounds a decimal tie up" "value=1.005 decimals=2" "1.01"
same "full midpoint avoids double rounding" "value=1.765 decimals=2" "1.77"
same "neighbor below the full midpoint" "value=1.764999999999999 decimals=2" "1.76"
same "decimals just below a tie" "value=1.004999 decimals=2" "1.00"
same "decimals rounds 0.45 up" "value=0.45 decimals=1" "0.5"
same "decimals below 0.45" "value=0.44999999999999996 decimals=1" "0.4"
same "multiplication creates a false tie" "value=6.449999999999999 decimals=1" "6.4"
same "negative decimal tie rounds up" "value=-0.45 decimals=1" "-0.4"
same "large integer with six places" "value=5000000000 decimals=6" "5000000000.000000"
same "large negative with six places" "value=-5000000000.25 decimals=6" "-5000000000.250000"
same "large decimal keeps the final digit" "value=274877906944.0001 decimals=4" "274877906944.0001"
same "large negative keeps the final digit" "value=-274877906944.0001 decimals=4" "-274877906944.0001"
same "large six-place tie rounds up" "value=3000000000.0000005 decimals=6" "3000000000.000001"
same "large negative six-place tie rounds up" "value=-3000000000.0000005 decimals=6" "-3000000000.000000"
same "decimals=1 pads 3 to 3.0" "value=3 decimals=1" "3.0"
same "decimals rounds 9.996 up to 10.00" "value=9.996 decimals=2" "10.00"
same "decimals drops the sign of -0.004" "value=-0.004 decimals=2" "0.00"
same "decimals=3 on -2.5" "value=-2.5 decimals=3" "-2.500"
# poly fills inside its corners and nowhere else.
printf 'video 64x64 fps=1 duration=1 gray\npoly "0,0 40,0 0,40" x=10 y=10 fill=1\n' > "$t/poly.af"
frame "$t/poly.af"
i=$(pix 18 18 | tr -d ' '); o=$(pix 45 45 | tr -d ' ')
[ "${i:-0}" -gt 200 ] && [ "${o:-255}" -lt 30 ] && ok "poly fills inside only (in $i, out $o)" || no "poly fills inside only (in $i, out $o)"
printf 'video 640x360 fps=30 duration=1\nfont b=%s\ntext "{}x" font=b value=1.77 decimals=2 size=80 x=320 y=180\npoly "0,0 120,0 60,90" x=300 y=60 fill=0.8\n' "$F" > "$t/r2.af"
has "decimals and poly" '"ok":true' "$af" still "$t/r2.af" 0.5 "$t/r2.png"
printf 'video 64x64 fps=1 duration=1\npoly "0,0 10,0"\n' > "$t/badpoly.af"
has "poly needs 3 corners" 'line 2: poly needs' "$af" check "$t/badpoly.af"
for corners in "0,0 40 0,40,20" "0,0 40,0 0,40,20,10" "0,0 40,0 ,40" "0,0 40,0 0,40,"; do
  printf 'video 64x64 fps=1 duration=1\npoly "%s"\n' "$corners" > "$t/badpoly.af"
  has "rejects malformed corners: $corners" 'line 2: poly needs' "$af" check "$t/badpoly.af"
done
has "sheet range" '"from":1,"to":2' "$af" sheet "$L" "$t/range.png" 6 1 2
has "sheet keeps sub-millisecond times" '"from":0.0001,"to":0.0004' "$af" sheet "$L" "$t/range.png" 2 0.0001 0.0004
has "sheet writes JSON numbers" '"from":0.5,"to":1.0e0' "$af" sheet "$L" "$t/range.png" 2 +.5 001.e0
has "sheet range checked" 'FROM < TO' "$af" sheet "$L" "$t/range.png" 6 2 1
# One tile per sheet. Only the second half contains the white rectangle.
printf 'video 64x64 fps=10 duration=2 gray bg=#000\nrect x=32 y=32 w=56 h=56 fill=1 from=1\n' > "$t/beat.af"
for start in 0 1; do
  "$af" sheet "$t/beat.af" "$t/beat-$start.png" 1 "$start" "$((start + 1))" || no "render beat $start"
done
beat_pixel() { ffmpeg -v error -i "$1" -vf 'crop=1:1:36:36,format=gray' -f rawvideo - | od -An -tu1 | tr -d ' '; }
dark=$(beat_pixel "$t/beat-0.png")
light=$(beat_pixel "$t/beat-1.png")
[ "${dark:-255}" -lt 30 ] && [ "${light:-0}" -gt 200 ] && ok "sheet samples the requested beat" || no "wrong beat ($dark, $light)"
# Tile 0 of 16 on a 30 fps, 8 s film samples 0.25 s, which is not a frame time.
# Unscoped sheet uses floor(0.25*30)=7 (t=7/30, rect still hidden). Rounding
# with +0.5 would pick frame 8 (t=8/30, rect shown). Ranged sheet must match.
printf 'video 64x64 fps=30 duration=8 gray bg=#000\nrect x=32 y=32 w=56 h=56 fill=1 from=0.25\n' > "$t/sheet-floor.af"
"$af" sheet "$t/sheet-floor.af" "$t/sheet-full.png" 16 || no "unscoped sheet for floor index"
"$af" sheet "$t/sheet-floor.af" "$t/sheet-ranged.png" 16 0 8 || no "ranged sheet for floor index"
full0=$(beat_pixel "$t/sheet-full.png")
range0=$(beat_pixel "$t/sheet-ranged.png")
cmp -s "$t/sheet-full.png" "$t/sheet-ranged.png" && [ "${full0:-255}" -lt 30 ] && [ "${range0:-255}" -lt 30 ] &&
  ok "ranged sheet uses the same floor frame as unscoped sheet" ||
  no "ranged sheet frame index ($full0 vs $range0)"

# Render a short scene to MP4.
cat > "$t/short.af" <<AF
video 640x360 fps=30 duration=1 gray
font bold=$root/assets/fonts/InterDisplay-Bold.ttf
sfx boom at=0.1
text "Hi." font=bold size=120 x=320 y=180
  opacity 0:0 0.3:1 snap
AF
(cd "$t" && "$af" render short.af | sh -c "$("$af" ffmpeg short.af short.mp4)") 2>/dev/null
has "render mp4" '1.0' probe "$t/short.mp4" format=duration

# Editing: two clips with sound, crossfade, speed ramp, overlays.
if command -v ffmpeg >/dev/null; then
  ffmpeg -v error -y -f lavfi -i testsrc2=s=1280x720:r=30:d=8 -f lavfi -i sine=f=440:d=8 -shortest -c:v libx264 -c:a aac "$t/a.mp4"
  ffmpeg -v error -y -f lavfi -i color=c=white:s=1280x720:r=30:d=10 -f lavfi -i sine=f=660:d=10 -shortest -c:v libx264 -c:a aac "$t/b.mp4"
  sed "s#\.\./assets#$root/assets#" "$root/examples/edit.af" > "$t/edit.af"
  has "check edit" '"clips":2' "$af" check "$t/edit.af"
  has "info edit" '"pix_fmt":"rgba"' "$af" info "$t/edit.af"
  (cd "$t" && "$af" render edit.af | sh -c "$("$af" ffmpeg edit.af edit.mp4)") 2>/dev/null
  has "edit streams" 'video audio' probe "$t/edit.mp4" stream=codec_type
  has "edit length" '6.0' probe "$t/edit.mp4" format=duration
  # Pixel checks: footage under the graphics, the overlay on top, the second clip after the cut.
  px() { ffmpeg -v error -ss "$1" -i "$t/edit.mp4" -frames:v 1 -vf "crop=1:1:$2:$3,format=gray" -f rawvideo - | od -An -tu1 | tr -d ' '; }
  v=$(px 1 1800 100); [ "${v:-0}" -gt 100 ] && ok "footage shows ($v)" || no "footage shows ($v)"
  v=$(px 1 120 900); [ "${v:-255}" -lt 30 ] && ok "graphics over footage ($v)" || no "graphics over footage ($v)"
  v=$(px 5 1800 100); [ "${v:-0}" -gt 200 ] && ok "second clip ($v)" || no "second clip ($v)"
else
  echo "skip editing: no ffmpeg"
fi

# Arabic frames must stay the same as main: outlining with the glyph transform,
# including composite components and implied TrueType midpoints.
"$af" render "$root/examples/arabic.af" --to 1 > "$t/arabic.raw" 2>/dev/null
set -- $(cksum "$t/arabic.raw")
[ "$1 $2" = "1056463977 186624000" ] && ok "arabic frames match main" || no "arabic frames match main ($1 $2)"

# PNG stills are compressed: smaller than the raw frame, and ffmpeg reads the same pixels.
printf 'video 64x64 fps=1 duration=1 gray\nrect x=32 y=32 w=40 h=40 fill=1\n' > "$t/png.af"
"$af" still "$t/png.af" 0 "$t/png.png" >/dev/null
ffmpeg -v error -i "$t/png.png" -f rawvideo -pix_fmt gray - > "$t/png.raw"
"$af" render "$t/png.af" --to 1 > "$t/png-frame.raw" 2>/dev/null
[ "$(wc -c < "$t/png.png")" -lt 4096 ] && cmp -s "$t/png.raw" "$t/png-frame.raw" &&
  ok "compressed png matches the frame" || no "compressed png matches the frame"

# Round caps are optional; default lines stay square.
printf 'video 64x64 fps=1 duration=1 gray\nline x=16 y=32 x2=48 y2=32 width=12 cap=1\n' > "$t/cap.af"
has "round caps parse" '"ok":true' "$af" check "$t/cap.af"
frame "$t/cap.af"
# A round cap extends past the endpoint; a square cap of the same line would not light x=10.
set -- $(pix 10 32)
[ "${1:-0}" -gt 40 ] && ok "round cap reaches past the end" || no "round cap reaches past the end ($1)"

# crf and preset reach the ffmpeg command; defaults stay faster / 16.
printf 'video 64x64 fps=1 duration=1 gray crf=28 preset=veryfast\n' > "$t/crf.af"
cmd=$("$af" ffmpeg "$t/crf.af" "$t/crf.mp4")
printf '%s\n' "$cmd" | grep -q -- '-preset veryfast' && printf '%s\n' "$cmd" | grep -q -- '-crf 28' &&
  ok "crf and preset reach ffmpeg" || no "crf and preset reach ffmpeg: $cmd"
cmd=$("$af" ffmpeg "$t/short.af" "$t/short.mp4")
printf '%s\n' "$cmd" | grep -q -- '-preset faster' && printf '%s\n' "$cmd" | grep -q -- '-crf 16' &&
  ok "default encode is preset faster crf 16" || no "default encode is preset faster crf 16: $cmd"

if command -v ffmpeg >/dev/null; then
  "$af" mp4 "$t/short.af" "$t/oneshot.mp4" >/dev/null 2>&1
  has "af mp4 writes a film" '1.0' probe "$t/oneshot.mp4" format=duration
fi

[ "$fails" = 0 ] && echo "all passed" || echo "$fails failed"
exit "$fails"
