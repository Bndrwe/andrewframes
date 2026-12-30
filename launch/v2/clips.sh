#!/usr/bin/env bash
# Builds the dithered footage launch.af puts on its timeline, into clips/.
#
#   launch/v2/clips.sh
#
# Art: Michelangelo, The Creation of Adam (Sistine Chapel, c. 1512), public
# domain, from Wikimedia Commons. Each picture is pushed in slowly, reduced to
# a few beige tones with an ordered (Bayer) dither at a third of the
# resolution, and scaled back up with hard pixel edges.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p clips art

get() { # COMMONS_FILE_NAME OUT
  [ -s "art/$2" ] && return
  local h; h=$(printf '%s' "$1" | md5sum | cut -c1-32)
  local enc; enc=$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1]))' "$1")
  curl -sfL -A "andrewframes-clips/1.0" -o "art/$2" \
    "https://upload.wikimedia.org/wikipedia/commons/${h:0:1}/${h:0:2}/$enc"
}
get "Creation_of_Adam_(Michelangelo)_Detail.jpg" hands.jpg
get "Michelangelo_-_Creation_of_Adam_(cropped).jpg" adam.jpg

palette() { # OUT COLOR...: a palette image of these tones
  local out=$1; shift
  python3 - "$out" "$@" <<'PY'
import sys
from PIL import Image
cs = sys.argv[2:]
im = Image.new('RGB', (16, 16))  # paletteuse wants 256 entries: repeat the tones
for i in range(256):
    c = cs[i % len(cs)]
    im.putpixel((i % 16, i // 16), tuple(int(c[j:j+2], 16) for j in (1, 3, 5)))
im.save(sys.argv[1])
PY
}
palette art/umber.png '#3a3029' '#8b7660' '#cdbba0' '#efe7da'
palette art/faint.png '#c9b89d' '#dccfba' '#e8dfd0' '#f1eadf'
palette art/paper.png '#e4d8c5' '#ebe2d4' '#f3ede3'

# dither IN SECONDS ZOOM_FILTER PALETTE OUT: push in, dither at 640x360, scale up 3x.
dither() {
  ffmpeg -v error -y -loop 1 -framerate 30 -t "$2" -i "$1" -i "art/$4" -filter_complex \
    "[0]$3,scale=640:360,format=rgb24[v];[v][1]paletteuse=dither=bayer:bayer_scale=2[d];[d]scale=1920:1080:flags=neighbor,format=yuv420p" \
    -c:v libx264 -preset veryfast -crf 20 -an "clips/$5"
}

# The hands: a 16:9 crop around the gap between the fingers, 3.6 s, 8% push in.
dither art/hands.jpg 3.6 \
  "crop=1400:788:0:50,scale=3840:2160,zoompan=z='1+0.08*on/108':x='iw*0.478-iw/zoom/2':y='ih*0.445-ih/zoom/2':d=1:s=1920x1080:fps=30" \
  umber.png hands.mp4

# The whole fresco, faint, behind the wordmark: 4.4 s, 6% push in.
dither art/adam.jpg 4.4 \
  "crop=2843:1599:340:0,eq=brightness=0.12:contrast=1.5:saturation=0.6,scale=3840:2160,zoompan=z='1.04+0.06*on/132':x='iw/2-iw/zoom/2':y='ih/2-ih/zoom/2':d=1:s=1920x1080:fps=30" \
  faint.png adam.mp4

# Paper: a soft radial gradient in three tones, dithered, under the whole film.
ffmpeg -v error -y -f lavfi -i "color=c=black:s=640x360:d=1" -i art/paper.png -filter_complex \
  "[0]geq=r='247-26*hypot(X-320,Y-180)/367':g='241-26*hypot(X-320,Y-180)/367':b='231-26*hypot(X-320,Y-180)/367',format=rgb24[g];[g][1]paletteuse=dither=bayer:bayer_scale=3[d];[d]scale=1920:1080:flags=neighbor,format=yuv420p,loop=-1:1:0,fps=30" \
  -t 31 -c:v libx264 -preset veryfast -crf 20 -tune stillimage -an clips/paper.mp4
ls -l clips
