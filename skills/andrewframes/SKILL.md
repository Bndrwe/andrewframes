---
name: andrewframes
description: Make motion graphics or edit video with af, the andrewframes renderer. Use to write, check, preview and render .af scenes; to cut footage with trims, speed ramps, crossfades and sound; and to put titles, lower thirds, counters and other graphics over video.
---

# andrewframes

af turns a text file (`.af`) into video. `AGENTS.md` at the repository root is the whole format: read it before writing a scene. This skill is the way of working.

## Setup

The binary is `build/af-o3` (`tools/build-o3.sh`, Rattle's optimizing compiler, the fast one) or `build/af` (`tools/build.sh`, Rattle's stage0 alone). On macOS, arm64 Linux or any machine without Rattle, `tools/build-rustc.sh` builds `build/af` from the same sources with rustc in seconds. ffmpeg must be on the PATH. Run `tools/test.sh` once: if it ends with `all passed`, af works here.

## Making motion graphics

1. Write the scene. Start with `video WxH fps=30 duration=S`, then fonts, then one element per line with keyframe tracks indented under it. Plan beats in seconds first: a title lands, holds, leaves.
2. `af check scene.af`. Fix the line it names until it says `"ok":true`, then read its `warnings` (never-shown elements, missing glyphs, text off the frame) and fix those too.
3. `af sheet scene.af sheet.png 24` and look at the PNG. It shows the film as a grid of moments. Check layout, timing and that nothing is off screen. To study one beat, give it a range: `af sheet scene.af beat.png 12 2 4`.
4. `af still scene.af T f.png` for any moment that needs a close look.
5. Repeat 1 to 4. Keep `motionblur` at 1 while iterating.
6. `af mp4 scene.af out.mp4` once it looks right. The pipe `af render scene.af | sh -c "$(af ffmpeg scene.af out.mp4)"` does the same thing.

## Editing video

1. Get each clip's length: `ffprobe -v error -show_entries format=duration -of csv=p=0 a.mp4`. Note which have an audio track (`-show_entries stream=codec_type`).
2. Lay out the cut with `clip` lines: `at` is where it starts in the film, `from`/`to` trim the source, `speed` retimes it, `fade` fades it and crossfades it with a clip that overlaps it by the same amount. Give clips without sound `volume=0`.
3. `af info scene.af` lists every clip with its `end` on the timeline. Check that the clips cover the film with no gaps you did not mean, and that `duration` matches the last `end`.
4. Add graphics as elements with `from`/`to` windows over the right clips. Check them with `af sheet` (graphics alone, on a transparent layer).
5. Render, then grab composited frames to check the cut: `ffmpeg -ss T -i out.mp4 -frames:v 1 f.png`, at each cut point and under each title. Listen for level jumps with `ffmpeg -i out.mp4 -af volumedetect -f null -`.
6. Clip, audio and font paths are relative to the scene file.

## Rules of thumb

- One idea on screen at a time. Let each title hold at least as long as it takes to read twice.
- Use `snap` or `outexpo` for entrances, `in` or `inexpo` for exits, and no ease on opacity fades shorter than 0.3 s.
- Match cuts to sound: put `sfx whoosh` about 0.3 s before a cut and `sfx hit` on it.
- A lower third is a `rect` with `reveal` plus a `text` with `align=left` that fades in 0.1 s after it.
- Black and white reads as premium: `video ... gray` for pure graphics. Use `fill=#rrggbb` only when color is the point.

## When something is wrong

- `check` fails: the error names the line and the property.
- A frame looks wrong: `af still` at that time, then read the elements whose `from`/`to` cover it.
- The MP4 is wrong but stills look right: print the command with `af ffmpeg scene.af out.mp4` and read it. Each clip is one `[N:v]` chain, graphics go on top last.
- af itself misbehaves: run `tools/test.sh` and report which check failed.
