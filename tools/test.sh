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
has() { # name, command, text the output must contain
  out=$(eval "$2" 2>&1)
  case $out in *"$3"*) ok "$1" ;; *) no "$1: $out" ;; esac
}
size() { # name, file, minimum bytes
  if [ -f "$2" ] && [ "$(wc -c < "$2")" -ge "$3" ]; then ok "$1"; else no "$1: $2 missing or small"; fi
}
probe() { ffprobe -v error -show_entries "$2" -of csv=p=0 "$1" 2>/dev/null | tr '\n' ' '; }

# Motion graphics: the launch film.
L=$root/launch/launch.af
has "check launch" "'$af' check '$L'" '"ok":true'
has "info launch" "'$af' info '$L'" '"frames":'
has "still" "'$af' still '$L' 3 '$t/still.png'" '"ok":true'
size "still png" "$t/still.png" 2000
has "sheet" "'$af' sheet '$L' '$t/sheet.png' 12" '"ok":true'
size "sheet png" "$t/sheet.png" 5000
has "sound" "'$af' sound '$L' '$t/s.wav'" '"ok":true'
size "sound wav" "$t/s.wav" 100000

# Errors name the line.
printf 'video 640x360 fps=30 duration=1\ncircle x=10 r=oops\n' > "$t/bad.af"
has "error names line" "'$af' check '$t/bad.af'" 'line 2'
printf 'video 640x360 fps=30 duration=1\nclip a.mp4 speed=900\n' > "$t/bad2.af"
has "clip speed checked" "'$af' check '$t/bad2.af'" 'line 2'

# Every example parses (check does not open clips).
for ex in "$root"/examples/*.af; do
  has "check examples/${ex##*/}" "'$af' check '$ex'" '"ok":true'
done

# Scene format details.
F=$root/assets/fonts/InterDisplay-Bold.ttf
printf 'circle x=10 y=10 r=4\n' > "$t/sub.af"
mkdir -p "$t/my parts" && cp "$t/sub.af" "$t/my parts/sub.af"
printf 'video 64x64 fps=1 duration=1\ninclude sub.af # a comment\ninclude "my parts/sub.af"\ninclude my parts/sub.af\n' > "$t/inc.af"
has "include: comment, quoted, unquoted with a space" "'$af' check '$t/inc.af'" '"elements":3'
printf 'video 640x360 fps=30 duration=1\nfont b=%s\ntext "{}" font=b align=right align=num value=42\n' "$F" > "$t/num.af"
has "align=num" "'$af' check '$t/num.af'" '"ok":true'
printf 'video 640x360 fps=30 duration=1\nfont b=%s\ntext "one\\ntwo" font=b size=60 x=320 y=180\n' "$F" > "$t/lines.af"
has "multi-line text" "'$af' still '$t/lines.af' 0.5 '$t/lines.png'" '"ok":true'
printf 'video 64x64 fps=29.97 duration=1\n' > "$t/fps.af"
has "fps must be whole" "'$af' check '$t/fps.af'" 'whole number'
printf 'group x=0\n  circle x=10 y=10 r=4\nvideo 640x360 fps=30 duration=1\n' > "$t/late.af"
has "group above video" "'$af' check '$t/late.af'" '"ok":true'
printf 'video 64x64 fps=1 duration=1\r\ncircle x=10 r=4\r\n' > "$t/crlf.af"
has "CRLF scene" "'$af' check '$t/crlf.af'" '"ok":true'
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
pix() { od -An -v -tu1 -j $((($2 * W + $1) * bpp)) -N "$bpp" "$t/f.raw" | tr -s ' ' ' '; }
rows() { # first..last row with any bright pixel, in the gray frame $t/f.raw
  od -An -v -tu1 -w"$W" "$t/f.raw" | awk '{ for (i = 1; i <= NF; i++) if ($i > 128) { print NR - 1; next } }' | tr '\n' ' '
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
silent() { tail -c +45 "$1" | tr -d '\000' | wc -c | tr -d ' '; }
typing() { # name, sfx options, "ticks" or "silent"
  printf 'video 64x64 fps=1 duration=1\nsfx typing %s\n' "$2" > "$t/type.af"
  rm -f "$t/type.wav"; "$af" sound "$t/type.af" "$t/type.wav" >/dev/null 2>&1
  if [ ! -f "$t/type.wav" ]; then no "$1: no wav"; return; fi
  n=$(silent "$t/type.wav")
  if [ "$3" = ticks ]; then [ "$n" -gt 0 ] && ok "$1" || no "$1"; else [ "$n" = 0 ] && ok "$1" || no "$1 ($n nonzero bytes)"; fi
}
typing "typing ticks between at and to" "at=0.2 to=0.6" ticks
typing "typing without to ticks to the end" "at=0.6" ticks
typing "typing with to before at is silent" "at=0.6 to=0.2" silent
typing "typing with to equal to at is silent" "at=0.6 to=0.6" silent
typing "typing with a negative to is silent" "at=0.6 to=-1" silent

# Round 2: warnings, decimals, poly, sheet ranges.
printf 'video 640x360 fps=30 duration=2\nfont b=%s\ncircle x=10 r=4 from=3\ntext "Wide enough to leave the frame" font=b size=200 x=320 y=180\n  opacity 0:0 5:1\n' "$F" > "$t/warn.af"
has "warns: never shown" "'$af' check '$t/warn.af'" 'line 3: never shown'
has "warns: text off frame" "'$af' check '$t/warn.af'" 'runs off the frame'
has "warns: keyframe after end" "'$af' check '$t/warn.af'" 'line 5: its last'
has "no warnings on launch" "'$af' check '$L'" '"warnings":[]'
printf 'video 640x360 fps=30 duration=2\nrect x=10 from=3 to=4\nsfx typing at=0.5 to=5\nsfx boom at=3\n' > "$t/warn2.af"
has "warns: starts after the end" "'$af' check '$t/warn2.af'" 'line 2: never shown: it starts at 3 s, after'
has "warns: sfx runs past the end" "'$af' check '$t/warn2.af'" 'line 3: sfx typing runs to 5 s'
has "warns: sfx starts after the end" "'$af' check '$t/warn2.af'" 'line 4: sfx boom at 3 s starts after'
# decimals renders exactly the text it stands for.
same() { # name, text with {} and options, the plain text it must equal
  printf 'video 160x64 fps=1 duration=1 gray\nfont b=%s\ntext "%s" font=b size=30 x=80 y=32 %s\n' "$F" "{}" "$2" > "$t/d1.af"
  printf 'video 160x64 fps=1 duration=1 gray\nfont b=%s\ntext "%s" font=b size=30 x=80 y=32\n' "$F" "$3" > "$t/d2.af"
  a=$("$af" render "$t/d1.af" --to 1 2>/dev/null | cksum); b=$("$af" render "$t/d2.af" --to 1 2>/dev/null | cksum)
  [ "$a" = "$b" ] && [ "${a%% *}" != "4294967295" ] && ok "$1" || no "$1 ($a vs $b)"
}
same "decimals=2 draws 1.77" "value=1.77 decimals=2" "1.77"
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
has "decimals and poly" "'$af' still '$t/r2.af' 0.5 '$t/r2.png'" '"ok":true'
printf 'video 64x64 fps=1 duration=1\npoly "0,0 10,0"\n' > "$t/badpoly.af"
has "poly needs 3 corners" "'$af' check '$t/badpoly.af'" 'line 2: poly needs'
has "sheet range" "'$af' sheet '$L' '$t/range.png' 6 1 2" '"from":1,"to":2'
has "sheet range checked" "'$af' sheet '$L' '$t/range.png' 6 2 1" 'FROM < TO'

# Render a short scene to MP4.
cat > "$t/short.af" <<AF
video 640x360 fps=30 duration=1 gray
font bold=$root/assets/fonts/InterDisplay-Bold.ttf
sfx boom at=0.1
text "Hi." font=bold size=120 x=320 y=180
  opacity 0:0 0.3:1 snap
AF
(cd "$t" && "$af" render short.af | sh -c "$("$af" ffmpeg short.af short.mp4)") 2>/dev/null
has "render mp4" "probe '$t/short.mp4' format=duration" '1.0'

# Editing: two clips with sound, crossfade, speed ramp, overlays.
if command -v ffmpeg >/dev/null; then
  ffmpeg -v error -y -f lavfi -i testsrc2=s=1280x720:r=30:d=8 -f lavfi -i sine=f=440:d=8 -shortest -c:v libx264 -c:a aac "$t/a.mp4"
  ffmpeg -v error -y -f lavfi -i color=c=white:s=1280x720:r=30:d=10 -f lavfi -i sine=f=660:d=10 -shortest -c:v libx264 -c:a aac "$t/b.mp4"
  sed "s#\.\./assets#$root/assets#" "$root/examples/edit.af" > "$t/edit.af"
  has "check edit" "'$af' check '$t/edit.af'" '"clips":2'
  has "info edit" "'$af' info '$t/edit.af'" '"pix_fmt":"rgba"'
  (cd "$t" && "$af" render edit.af | sh -c "$("$af" ffmpeg edit.af edit.mp4)") 2>/dev/null
  has "edit streams" "probe '$t/edit.mp4' stream=codec_type" 'video audio'
  has "edit length" "probe '$t/edit.mp4' format=duration" '6.0'
  # Pixel checks: footage under the graphics, the overlay on top, the second clip after the cut.
  px() { ffmpeg -v error -ss "$1" -i "$t/edit.mp4" -frames:v 1 -vf "crop=1:1:$2:$3,format=gray" -f rawvideo - | od -An -tu1 | tr -d ' '; }
  v=$(px 1 1800 100); [ "${v:-0}" -gt 100 ] && ok "footage shows ($v)" || no "footage shows ($v)"
  v=$(px 1 120 900); [ "${v:-255}" -lt 30 ] && ok "graphics over footage ($v)" || no "graphics over footage ($v)"
  v=$(px 5 1800 100); [ "${v:-0}" -gt 200 ] && ok "second clip ($v)" || no "second clip ($v)"
else
  echo "skip editing: no ffmpeg"
fi

[ "$fails" = 0 ] && echo "all passed" || echo "$fails failed"
exit "$fails"
