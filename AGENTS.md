# Writing .af scenes

This file is for agents. It is the whole scene format. If something here and `af/src/scene.rt` disagree, the code wins: please fix this file.

## The loop

```sh
af check scene.af                 # {"ok":true,...,"warnings":[...]} or {"ok":false,"error":"line 12: ..."}
af still scene.af 3.5 frame.png   # look at one moment
af sheet scene.af sheet.png 24    # look at the whole film at once
af sheet scene.af beat.png 12 2 4 # or 12 frames from 2 s to 4 s, to look at one beat
af mp4 scene.af out.mp4           # render and encode in one call
af render scene.af | sh -c "$(af ffmpeg scene.af out.mp4)"
```

Write, `check`, look at a `sheet`, fix, repeat. `check` also lists `warnings`, each naming its line: an element that is never shown, a keyframe after the end, characters the font has no glyph for, text wider than the frame, and sounds or clips that start or run past the end. The scene still renders; read them anyway. `tools/test.sh` checks that af itself works. Each command is one call with no server, no browser and no state. Errors name the line.

## Shape of a file

One element per line. Keyframe tracks sit on the lines indented under it. Times are absolute seconds from the start of the video. `#` starts a comment.

```
video 1920x1080 fps=30 duration=8 gray motionblur=4 grain=0.03 vignette=0.25
font bold=fonts/InterDisplay-Bold.ttf
sfx boom at=0.4

text "Big ideas." font=bold size=180 x=960 y=540 from=0 to=4
  opacity 0:0 0.4:1 snap
  y 0:580 0.6:540 snap
circle x=960 y=700 r=13
  scale 0.5:0 1.0:1 outback
```

## Header lines

| line | meaning |
|---|---|
| `video WxH fps=30 duration=S` | required, first. `fps` is a whole number from 1 to 240. Options: `gray` (one channel, smaller pipe), `motionblur=N` (subframes per frame), `shutter=0.5`, `grain=0.03`, `vignette=0.25`, `bg=#000`, `crf=16` (x264 quality, 0..51, lower is larger and sharper), `preset=faster` (x264 preset from `ultrafast` to `veryslow`) |
| `font NAME=path.ttf` | TrueType font. Paths are relative to the scene file. The first font is the default |
| `audio path.wav at=S volume=1` | a sound file, mixed in by the command `af ffmpeg` prints |
| `sfx KIND at=S gain=1 f= len= to=` | a sound af makes itself (see Sound) |
| `clip path.mp4 at=S from= to= speed=1 volume=1 fade=0` | a piece of footage on the timeline (see Editing) |
| `include path.af` | splices another file here, indented to where the `include` sits. The path runs to the end of the line or to a ` #` comment; quoting it (`include "my parts/title.af"`) is optional. A bad line in an included file is reported as that file and its line number; the line's text is left out of the error |

## Elements

| element | drawn as | main properties |
|---|---|---|
| `text "..."` | glyphs, centered on (x, y), y is the cap-height middle. `\n` starts a new line | `size tracking align font= reveal stagger rise` |
| `rect` | box centered on (x, y) | `w h radius stroke reveal` |
| `circle` | disc at (x, y) | `r stroke` |
| `ring` | arc band, 0 deg is up, clockwise | `r width angle sweep` |
| `line` | from (x, y) to (x2, y2) | `width draw` (0..1, how much is drawn) `cap` (0 square ends, the default; 1 round caps) |
| `group` | its indented children, transformed together | `x y scale rotate opacity blur px py` |
| `repeat` | its children `n` times on a grid | `n cols dx dy dt` |
| `burst` | `n` particles thrown out from (x, y) at `from` | `n reach life r value` (seed) |
| `rays` | `n` speed lines around (x, y), out at `from`, gone by `to` | `n inner outer len width value` (seed) |
| `poly "0,0 120,0 60,90"` | a filled shape through these corners (x,y pairs relative to x, y): triangles, arrows, play buttons | `fill grad` (no `stroke`) |

Every element takes `from=` and `to=` (visible window, seconds). Children of a group use absolute coordinates: the group's `x`/`y` are offsets, and it scales and rotates around `px py` (default: the video center).

### repeat

```
repeat n=64 cols=8 dx=104 dy=104 dt=0.03
  rect x=596 y=176 w=84 h=84 radius=18
    scale 0.2:0 0.7:1 outback
```

Copy `k` sits at `(k % cols) * dx, (k / cols) * dy` from the first and runs its tracks `k * dt` seconds later. A track can set its own delay with `dt=` after its keys (`y 0:0 1:40 inout dt=0.02`). One `repeat` replaces a generated file of 64 elements.

## Properties

Any of these can be set once (`size=120`) or animated (a track line):

`x y x2 y2 w h r width size scale rotate opacity blur tracking radius sweep angle draw stagger rise ldur lstart reveal fill from to align stroke px py value n cols dx dy dt reach life inner outer len decimals cap`

Defaults: `w=h=100 r=50 width=4 size=100 scale=1 opacity=1 sweep=360 draw=1 reveal=1 fill=1 align=0.5 ldur=0.6 n=1 reach=300 life=0.8 inner=380 outer=700 len=900`, `to` is the video's end, `lstart` is `from`, everything else 0. `burst` defaults to `n=40 r=6`, `rays` to `n=72 r=6`, and a `group`'s `px py` to the video's center.

- `fill` is a gray level 0..1, or `fill=#rrggbb` for color (drop `gray` from `video` then).
- `grad=linear,#a,#b[,angle]` or `grad=radial,#a,#b,radius[,cx,cy]` paints a gradient.
- `align=left|center|right` or a number 0..1 (0 left, 1 right).
- `align=num` gives every digit the same width so counters don't jitter. It combines with the others: `align=right align=num` keeps a right-aligned counter steady.
- Text with `\n` in it stacks lines 1.2 sizes apart, each aligned on its own, the block centered on `y`.
- A linear `grad` spans the element's own box: a rect or circle, the text's lines, or the box around a line (set the angle along the line, e.g. `90` for a horizontal one, to run end to end). A radial `grad` is centered on the element's x, y plus its `cx, cy`.
- `stroke=W` outlines a rect or circle instead of filling it.
- `reveal` 0..1 wipes text or a rect in from the left.
- `blur` in pixels. It costs a layer, so animate it rather than leaving it on.
- `value` with `{}` in the text: `text "{} fps" value=0` and a track `value 0:0 2:120` counts up.
- `decimals=N` (0 to 6) shows `value` with N decimals: `text "{}x" value=1.77 decimals=2` reads `1.77x`. Halves round up.

## Tracks

```
PROP t:v t:v ... [EASE] [dt=S]
```

`scale 0:0 0.4:1.1 0.6:1 outback` holds the first value before the first key and the last after the last. One ease per track, applied to each segment.

Eases: `linear`, `in out inout` (quad), `incubic outcubic inoutcubic`, `inquart outquart inoutquart`, `inexpo outexpo inoutexpo`, `insine outsine inoutsine`, `inback outback inoutback`, `elastic`, `bounce`, `snap` (fast out, long settle: the Apple feel), `glide` (smooth in and out).

GSAP names map like this: `power1` is quad, `power2` is cubic, `power3` is quart, `power4` is expo-ish, `back.out(1.7)` is `outback`.

## Arabic and right to left

Arabic text works as written: letters join (initial, medial, final, isolated, and lam-alef), the line reads right to left, and numbers and Latin words inside it stay left to right. Use a font that has the Arabic presentation forms, such as `assets/fonts/NotoNaskhArabic-Bold.ttf`; letters the font lacks a joined form for are drawn unjoined. Vowel marks (harakat) are drawn centered over their letter. `stagger` brings letters in from the right, in reading order. `reveal` still wipes from the left. See `examples/arabic.af`.

## Per-letter entrances

On text, `stagger=0.03 rise=40` brings letters in one by one, each rising 40 px over `ldur` seconds, starting at `lstart` (default: `from`). `lease=EASE` sets their ease.

## Sound

`sfx` lines are synthesized by af at 48 kHz, so a film needs no sound files. `af sound scene.af out.wav` writes them alone; `af ffmpeg` writes them next to the video and mixes them with the `audio` lines.

| kind | sound | knobs (default) |
|---|---|---|
| `boom` | sub drop with a click | `f` start pitch (58), `len` (1.6) |
| `hit` | bright noise over a thump | `len` (0.35) |
| `tick` | tiny click | `len` (0.03) |
| `pluck` | decaying tone and its octave | `f` (880), `len` (0.9) |
| `whoosh` | swelling filtered noise; `f=-1` plays it backwards | `len` (0.6) |
| `rise` | sweep up three octaves under growing noise | `f` (120), `len` (1.2) |
| `typing` | ticks every `len` seconds from `at` to `to` (defaults to the end). A `to` at or before `at` gives no ticks. Each effect supports up to 100,000 ticks within the film. | `len` (0.055), `to` |
| `bed` | a low fifth from `at` to `to` (default: the end), fading in and out | `f` (55) |

`gain` scales each. The mix is only turned down if it would clip.

## Editing footage

`clip` lines put video files on the timeline. Every element in the file is drawn over them, so titles, lower thirds, counters and transitions are the same elements as in motion graphics.

```
video 1920x1080 fps=30 duration=6
clip a.mp4 at=0 from=1 to=4.5 fade=0.5
clip b.mp4 at=3 from=0 to=6 speed=2 fade=0.5 volume=0.5
text "Lower third" size=56 align=left x=110 y=930 from=0.6 to=5.5
```

| option | meaning | default |
|---|---|---|
| `at` | where the clip starts on the timeline, seconds | 0 |
| `from`, `to` | the part of the source file to use, seconds into it | 0, the file's end |
| `speed` | 0.5 to 100. `speed=2` plays twice as fast, its sound too | 1 |
| `volume` | the clip's own sound. Use `volume=0` for a file with no audio track | 1 |
| `fade` | fade in and out, seconds. Two clips that overlap by `fade` crossfade. The fade out needs `to=`: without it af doesn't know where the clip ends | 0 |

- Later `clip` lines sit on top of earlier ones. Where no clip is on screen you see `bg`.
- Footage is scaled to fill the frame and cropped to fit.
- With clips, af renders the graphics with a transparent background (`af info` shows `"pix_fmt":"rgba"`) and `af ffmpeg` composites everything. `grain`, `vignette` and `gray` apply only to films without clips.
- `af still` and `af sheet` show the graphics layer alone. To see a composited moment, render and grab it: `ffmpeg -ss 3.2 -i out.mp4 -frames:v 1 f.png`.
- Clip paths are relative to the scene file, like font paths.
- Use the clip's `to` (with `from` and `speed`) to know where it ends: the clip covers `at` to `at + (to - from) / speed`. `af info` lists each clip's `end`.

## Tips that save a render

- Use `af sheet` before `af render`. A 30 s film sheets in seconds.
- Motion blur multiplies render time by `motionblur`. Keep it at 1 while iterating.
- Big blurred layers are the slowest thing. Fade them out instead of leaving them at opacity 0.
- Reach for `repeat`, `burst` and `rays` before writing elements out by hand.
- For an edit, iterate on a low `fps` and a short `duration` first; footage decoding is ffmpeg's cost, not af's.
