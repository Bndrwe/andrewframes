#!/bin/sh
# End-to-end test of every af command, on motion graphics and on an edit with
# real footage. Usage: tools/test.sh [path/to/af]   (default build/af)
# Prints one line per check and exits non-zero if any fails.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
af=${1:-$root/build/af}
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
