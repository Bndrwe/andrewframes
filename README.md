# andrewframes

Motion graphics from a text file, rendered by one 3.0 MB program written entirely in [Rattle](https://github.com/anthropics/rattle) and compiled by Rattle's own toolchain.

```
video 1920x1080 fps=30 duration=4 gray
font bold=assets/fonts/InterDisplay-Bold.ttf
sfx boom at=0.4

text "Big ideas." font=bold size=180 x=960 y=540
  opacity 0:0 0.4:1 snap
  y 0:580 0.6:540 snap
circle x=1290 y=579 r=13
  scale 0.5:0 0.9:1 outback
```

```sh
af check hello.af        # {"ok":true,"elements":2,...}
af still hello.af 1 f.png
af render hello.af | sh -c "$(af ffmpeg hello.af hello.mp4)"
```

## Why

[HyperFrames](https://github.com/heygen-com/hyperframes) renders video by loading HTML and GSAP into headless Chrome, screenshotting every frame and piping them to ffmpeg. It carries a browser, Node and 75 npm packages to draw rectangles.

andrewframes draws the frames itself: a scanline rasterizer with exact area coverage, a TrueType parser, gradients, blur, masks, motion blur, grain, particles, speed lines and a sound synthesizer, in 3,420 lines of Rattle with no dependencies. It writes raw frames to a pipe and lets ffmpeg encode.

It is built for agents. A scene is a flat text file with one element per line, so an agent writes it in one pass and edits it with a line diff. Every command is a single call that returns JSON or a PNG to look at, and errors name the line. The whole format fits in [AGENTS.md](AGENTS.md).

## Numbers

Same 8 s 1080p30 scene in both (64 staggered tiles, a counter, a title, a rotating full-frame gradient): [`bench/hyperframes`](bench/hyperframes) and [`bench/andrewframes/bench.af`](bench/andrewframes/bench.af). Both encode with x264 `-preset faster -crf 16`. `bench/run.sh` runs it.

| | HyperFrames 0.10.49 | andrewframes |
|---|---|---|
| install | 114 MB of npm packages (75), plus Chrome (296 MB headless shell) | **3.0 MB**, one binary |
| runtime | Node, headless Chrome, GSAP | none |
| scene the agent writes | 3.1 KB HTML (+ 73 KB GSAP) | **1.0 KB** text |
| render to MP4, 240 frames | **12.4 s** | 46.1 s (was 77.6 s) |
| check a scene | 0.45 s | **0.06 s** |
| one preview frame (`still` / `snapshot`) | 2.2 s | **1.9 s** |

Best of runs on an idle 4 core cloud VM. HyperFrames ran on its fastest path (chrome-headless-shell with `beginFrame`).

andrewframes still renders slower, and here is why. The binary comes from Rattle's stage0 compiler, the small verified backend that bootstraps Rattle. It keeps every local in memory and inlines nothing, by design, so each pixel costs about 300 ns where optimized code needs a few.

The renderer is written around that. Layers visit only the pixels they drew; a radial gradient fills in its own loop, taking one square root every 16 pixels and interpolating between; frames convert to bytes with one bit split a pixel and block-copy plain background rows; buffers are built and cleared with bulk copies; writing to ffmpeg overlaps rendering; and `sheet` renders its frames on every core (24 frames: 26.9 s to 9.6 s). Together that took the benchmark from 77.6 s to 46.1 s and a blank 1080p second from 6.6 s to 0.9 s, with output unchanged to within dither.

The rest needs Rattle's optimizing compiler. Its bootstrap (four to six hours on 12 cores and 32 GB) is running on this 4 core machine, now past the slowest step of its first stage; once it finishes, `tools/build-o3.sh` rebuilds af with it at O3 and this table is updated. Until then andrewframes renders the benchmark about 3.7x slower than HyperFrames, and wins on size, scene length, checking and preview frames.

The frame at 3 s from each, HyperFrames on the left, andrewframes on the right:

![HyperFrames vs andrewframes](bench/compare.png)

## Editing

af also cuts footage. `clip` lines put video files on the timeline with trims, speed changes, crossfades and their own sound, and every af element is drawn on top: titles, lower thirds, counters. af renders the graphics with a transparent background and `af ffmpeg` writes the one ffmpeg command that composites and mixes it all.

```
clip a.mp4 at=0 from=1 to=4.5 fade=0.5
clip b.mp4 at=3 from=0 to=6 speed=2 fade=0.5 volume=0.5
```

[`examples/edit.af`](examples/edit.af) is a full edit. Details in [AGENTS.md](AGENTS.md#editing-footage).

## Harness

- [`AGENTS.md`](AGENTS.md): the whole format, for agents.
- [`skills/andrewframes/SKILL.md`](skills/andrewframes/SKILL.md): a skill an agent loads to make motion graphics or edit video with af.
- `tools/test.sh [af]`: end-to-end test of every command, including a real edit checked pixel by pixel.

## 100% Rattle

Every source file is plain Rattle (`.rt`, no Rust dialect), and `tools/build.sh` compiles it with Rattle's `reference/stage0/stage0.sh`, which needs only AnTT, Bash and the GNU tools. No rustc, no Cargo, no C.

stage0's backend compiles float add, subtract, multiply, divide and compare, and nothing else on floats. So `af/src/num.rt` builds the rest from those: integer and float conversion through the 2^52 bit trick, floor, square root by Newton's method, sin, cos, exp, ln and pow as series, and a decimal parser and printer. The build reports 0 uncompiled functions.

What is and isn't proved: the build is `--unproved`. Rattle's backend theorem covers the MIR to x86 step, but no contracts are proved for af itself, and the front end is trusted. Indexing and arithmetic are written so a proved build is possible (no `unsafe`, no foreign code, every float clamped before it becomes an index), but no proof obligations have been discharged.

## Layout

```
af/src/       the renderer, all Rattle
  main.rt     CLI: check, info, still, sheet, render, sound, ffmpeg
  scene.rt    .af parser and the per-frame scene graph
  paint.rt    paths, transforms, rasterizer, paints, layers, blur, grain, dither
  font.rt     TrueType outlines and layout
  ease.rt     easing curves and keyframes
  sound.rt    the sfx synthesizer and WAV writer
  num.rt      float math from + - * / alone
  png.rt      PNG writer
launch/       the launch film (launch.af) and its voiceover
bench/        the benchmark scene in both formats and run.sh
assets/fonts/ Inter Display (SIL OFL)
examples/     edit.af, an edit of two clips with graphics
skills/       the agent skill
tools/        build.sh (stage0), build-o3.sh (optimizing compiler), test.sh
```

## Building

```sh
tools/build.sh /path/to/rattle     # writes build/af
```

`/path/to/rattle` is a clone of github.com/anthropics/rattle with `antt` built (`cargo build --release` in `antt/`). The first build compiles Rattle's core and std too: about half an hour on 4 cores and 17 GB of memory (swap counts). Later builds keep that work in `build/stage0-work/` and redo only af's own steps, about 4 minutes.

```sh
tools/build-o3.sh /path/to/rattle /path/to/rattle/build/rattle   # writes build/af-o3
```

With a `rattle` compiler from Rattle's `bootstrap.sh`, this compiles the library and af at O3 the way the bootstrap compiles the compiler, without Bazel.

## The launch film

[Watch it](docs/launch.mp4). `launch/launch.af` is the 30 second launch film, black and white, made entirely with af, sound effects included. The voiceover is [Caramel-2](https://cloudy.so/caramel), lines in `launch/voice/script.json`.

```sh
af render launch/launch.af | sh -c "$(af ffmpeg launch/launch.af launch.mp4)"
```

The film and the figures in `docs/figures` were made before editing support landed, when af was 2.8 MB and 3,235 lines; they quote those numbers.

## Fonts

Inter Display is under the SIL Open Font License, see `assets/fonts/OFL-Inter.txt`.
