# Writing .af scenes

This file is for agents. It is the whole scene format. If something here and `af/src/scene.rt` disagree, the code wins: please fix this file.

## The loop

```sh
af check scene.af                 # {"ok":true,...} or {"ok":false,"error":"line 12: ..."}
af still scene.af 3.5 frame.png   # look at one moment
af sheet scene.af sheet.png 24    # look at the whole film at once
af render scene.af | sh -c "$(af ffmpeg scene.af out.mp4)"
```

Write, `check`, look at a `sheet`, fix, repeat. Each command is one call with no server, no browser and no state. Errors name the line.

## Shape of a file

One element per line. Keyframe tracks sit on the lines indented under it. Times are absolute seconds from the start of the video. `#` starts a comment.

```
video 1920x1080 fps=30 duration=8 gray motionblur=4 grain=0.03 vignette=0.25
font bold=fonts/InterDisplay-Bold.ttf

text "Big ideas." font=bold size=180 x=960 y=540 from=0 to=4
  opacity 0:0 0.4:1 snap
  y 0:580 0.6:540 snap
circle x=960 y=700 r=13
  scale 0.5:0 1.0:1 outback
```

## Header lines

| line | meaning |
|---|---|
| `video WxH fps=30 duration=S` | required, first. Options: `gray` (one channel, smaller pipe), `motionblur=N` (subframes per frame), `shutter=0.5`, `grain=0.03`, `vignette=0.25`, `bg=#000` |
| `font NAME=path.ttf` | TrueType font. Paths are relative to the scene file. The first font is the default |
| `audio path.wav at=S volume=1` | mixed in by the command `af ffmpeg` prints |
| `include path.af` | splices another file here, indented to where the `include` sits. Use it for generated layers (particles, grids) |

## Elements

| element | drawn as | main properties |
|---|---|---|
| `text "..."` | glyphs, centered on (x, y), y is the cap-height middle | `size tracking align font= reveal stagger rise` |
| `rect` | box centered on (x, y) | `w h radius stroke reveal` |
| `circle` | disc at (x, y) | `r stroke` |
| `ring` | arc band, 0 deg is up, clockwise | `r width angle sweep` |
| `line` | from (x, y) to (x2, y2) | `width draw` (0..1, how much is drawn) |
| `group` | its indented children, transformed together | `x y scale rotate opacity blur px py blend=` |

Every element takes `from=` and `to=` (visible window, seconds). Children of a group use absolute coordinates: the group's `x`/`y` are offsets, and it scales and rotates around `px py` (default: the video center).

## Properties

Any of these can be set once (`size=120`) or animated (a track line):

`x y x2 y2 w h r width size scale sx sy rotate opacity blur tracking radius sweep angle draw stagger rise ldur lstart reveal fill from to align stroke px py value`

Defaults: `w=h=100 r=50 width=4 size=100 scale=sx=sy=1 opacity=1 sweep=360 draw=1 reveal=1 fill=1 align=0.5 ldur=0.6`, everything else 0.

- `fill` is a gray level 0..1, or `fill=#rrggbb` for color (drop `gray` from `video` then).
- `grad=linear,#a,#b[,angle]` or `grad=radial,#a,#b,radius[,cx,cy]` paints a gradient.
- `blend=normal|add|multiply|difference`.
- `align=left|center|right|num` (num aligns digits so counters don't jitter).
- `stroke=W` outlines a rect or circle instead of filling it.
- `reveal` 0..1 wipes text or a rect in from the left.
- `blur` in pixels. It costs a layer, so animate it rather than leaving it on.
- `value` with `{}` in the text: `text "{} fps" value=0` and a track `value 0:0 2:120` counts up.

## Tracks

```
PROP t:v t:v ... [EASE]
```

`scale 0:0 0.4:1.1 0.6:1 outback` holds the first value before the first key and the last after the last. One ease per track, applied to each segment.

Eases: `linear`, `in out inout` (quad), `incubic outcubic inoutcubic`, `inquart outquart inoutquart`, `inexpo outexpo inoutexpo`, `insine outsine inoutsine`, `inback outback inoutback`, `elastic`, `bounce`, `snap` (fast out, long settle: the Apple feel), `glide` (smooth in and out).

GSAP names map like this: `power1` is quad, `power2` is cubic, `power3` is quart, `power4` is expo-ish, `back.out(1.7)` is `outback`.

## Per-letter entrances

On text, `stagger=0.03 rise=40` brings letters in one by one, each rising 40 px over `ldur` seconds, starting at `lstart` (default: `from`). `lease=EASE` sets their ease.

## Tips that save a render

- Use `af sheet` before `af render`. A 30 s film sheets in seconds.
- Motion blur multiplies render time by `motionblur`. Keep it at 1 while iterating.
- Big blurred layers are the slowest thing. Fade them out instead of leaving them at opacity 0.
- Generate repetitive layers with a script and `include` them. See `launch/fx/gen.py`.
