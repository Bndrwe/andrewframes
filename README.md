# andrewframes

Motion graphics from a text file, rendered by one 493 KB program written entirely in [Rattle](https://github.com/anthropics/rattle) and compiled by Rattle's own optimizing compiler. It renders 1.8x faster than HyperFrames from an 830x smaller install. The full write-up, with method and every measurement, is the paper: [`docs/paper/paper.pdf`](docs/paper/paper.pdf).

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
af mp4 hello.af hello.mp4
# or: af render hello.af | sh -c "$(af ffmpeg hello.af hello.mp4)"
```

## Why

[HyperFrames](https://github.com/heygen-com/hyperframes) renders video by loading HTML and GSAP into headless Chrome, screenshotting every frame and piping them to ffmpeg. It carries a browser, Node and 75 npm packages to draw rectangles.

andrewframes draws the frames itself: a scanline rasterizer with exact area coverage, a TrueType parser, gradients, blur, masks, motion blur, grain, particles, speed lines and a sound synthesizer, in 3,813 lines of Rattle with no dependencies. It writes raw frames to a pipe and lets ffmpeg encode.

It is built for agents. A scene is a flat text file with one element per line, so an agent writes it in one pass and edits it with a line diff. Every command is a single call that returns JSON or a PNG to look at, and errors name the line. The whole format fits in [AGENTS.md](AGENTS.md).

## Numbers

Same 8 s 1080p30 scene in both (64 staggered tiles, a counter, a title, a rotating full-frame gradient): [`bench/hyperframes`](bench/hyperframes) and [`bench/andrewframes/bench.af`](bench/andrewframes/bench.af). Both encode with x264 `-preset faster -crf 16`. `bench/run.sh` runs it.

| | HyperFrames 0.10.49 | andrewframes |
|---|---|---|
| install | 114 MB of npm packages (75), plus Chrome (296 MB headless shell) | **493 KB**, one binary |
| runtime | Node, headless Chrome, GSAP | none |
| scene the agent writes | 3.1 KB HTML (+ 73 KB GSAP) | **1.0 KB** text |
| render to MP4, 240 frames | 12.5 s | **7.1 s** (1.77x faster) |
| frames alone, 240 | | 3.0 s |
| one preview frame (`snapshot` / `still`) | 2.0 s | **0.14 s** |
| check a scene (`lint` / `check`) | 0.46 s | **0.03 s** |
| contact sheet of 24 frames | | 0.50 s |
| peak memory of a full render | **629 MB** | 900 MB |
| peak memory of a preview frame | 276 MB | **128 MB** |

Best of 3 runs (6 for HyperFrames' render) on one idle 4 core cloud VM, all in one session, interleaved, by [`docs/paper/measure.sh`](docs/paper/measure.sh); raw numbers in [`results.tsv`](docs/paper/results.tsv). Medians are within 8% of the best. HyperFrames ran on its fastest path (chrome-headless-shell with `beginFrame`, set through `PRODUCER_HEADLESS_SHELL_PATH`). An earlier session measured 6.4 s against 12.1 s. Memory counts every process in the tree, ffmpeg and Chrome included; af's is higher because it renders 4 frames at once in float buffers while x264 encodes. andrewframes is `build/af-o3`, from `tools/build-o3.sh`.

### How it got there

The same source first came out of Rattle's stage0 compiler, the small verified backend that bootstraps Rattle. It keeps every local in memory and inlines nothing, by design: about eight memory moves for each operation. That build produced the benchmark's frames in 77.6 s.

The renderer was then written around per-pixel cost. Layers visit only the pixels they drew; a radial gradient fills in its own loop, taking one square root every 16 pixels and interpolating between; frames convert to bytes with one bit split a pixel and block-copy plain background rows; buffers are built and cleared with bulk copies; writing to ffmpeg overlaps rendering; and `sheet` renders its frames on every core. That took the stage0 build's frames from 77.6 s to 40.2 s; 0.06% of output bytes moved by one level, none by more.

Then Rattle's optimizing compiler was bootstrapped on this 4 core, 15 GB machine (stage0 to a full compiler in about five hours, resuming an earlier partial run), and `tools/build-o3.sh` compiled the library and af at O3 in under 2 minutes. Frames alone went from 40.2 s to 3.0 s, 13x, with output byte-identical to the stage0 build, and the binary shrank from 3.0 MB to 493 KB. Encoding is now most of the render time.

The frame at 3 s from each, HyperFrames on the left, andrewframes on the right:

![HyperFrames vs andrewframes](bench/compare.png)

## Editing

af also cuts footage. `clip` lines put video files on the timeline with trims, speed changes, crossfades and their own sound, and every af element is drawn on top: titles, lower thirds, counters. af renders the graphics with a transparent background and `af ffmpeg` writes the one ffmpeg command that composites and mixes it all.

```
clip a.mp4 at=0 from=1 to=4.5 fade=0.5
clip b.mp4 at=3 from=0 to=6 speed=2 fade=0.5 volume=0.5
```

[`examples/edit.af`](examples/edit.af) is a full edit. `examples/` also has a title card, a counter and a logo sting to start from. Details in [AGENTS.md](AGENTS.md#editing-footage).

## Harness

- [`AGENTS.md`](AGENTS.md): the whole format, for agents.
- [`skills/andrewframes/SKILL.md`](skills/andrewframes/SKILL.md): a skill an agent loads to make motion graphics or edit video with af.
- `tools/test.sh [af]`: end-to-end test of every command, including a real edit checked pixel by pixel.

## 100% Rattle

Every source file is plain Rattle (`.rt`, no Rust dialect). `tools/build-o3.sh` compiles it with Rattle's optimizing compiler, and `tools/build.sh` with Rattle's `reference/stage0/stage0.sh`, which needs only AnTT, Bash and the GNU tools. No rustc, no Cargo, no C in af.

stage0's backend compiles float add, subtract, multiply, divide and compare, and nothing else on floats. So `af/src/num.rt` builds the rest from those: integer and float conversion through the 2^52 bit trick, floor, square root by Newton's method, sin, cos, exp, ln and pow as series, and a decimal parser and printer. The build reports 0 uncompiled functions.

What is and isn't proved: both builds are `--unproved`. For the stage0 build, Rattle's backend theorem covers the MIR to x86 step; the O3 build comes from the bootstrapped compiler, which no theorem covers; but no contracts are proved for af itself, and the front end is trusted. Indexing and arithmetic are written so a proved build is possible (no `unsafe`, no foreign code, every float clamped before it becomes an index), but no proof obligations have been discharged.

## Layout

```
af/src/       the renderer, all Rattle
  main.rt     CLI: check, info, still, sheet, render, sound, ffmpeg
  scene.rt    .af parser and the per-frame scene graph
  paint.rt    paths, transforms, rasterizer, paints, layers, blur, grain, dither
  font.rt     TrueType outlines and layout
  arabic.rt   Arabic joining and right-to-left order
  ease.rt     easing curves and keyframes
  sound.rt    the sfx synthesizer and WAV writer
  num.rt      float math from + - * / alone
  png.rt      PNG writer
launch/       the launch film (launch.af) and its voiceover
bench/        the benchmark scene in both formats and run.sh
assets/fonts/ Inter Display (SIL OFL)
examples/     edit.af (two clips with graphics), title.af, counter.af, sting.af
skills/       the agent skill
tools/        build.sh (stage0), build-o3.sh (optimizing compiler), test.sh
```

## Building

```sh
tools/build-o3.sh /path/to/rattle /path/to/rattle/build/rattle   # writes build/af-o3, the fast one
tools/build.sh /path/to/rattle                                   # writes build/af, with stage0 alone
```

`/path/to/rattle` is a clone of github.com/anthropics/rattle with `antt` built (`cargo build --release` in `antt/`). The first build compiles Rattle's core and std too: about half an hour on 4 cores and 17 GB of memory (swap counts). Later builds keep that work in `build/stage0-work/` and redo only af's own steps, about 4 minutes.

`tools/build-o3.sh` needs a `rattle` compiler from Rattle's `bootstrap.sh` (stage 2 or later works). It compiles the library and af at O3 the way the bootstrap compiles the compiler, without Bazel, in under 2 minutes.

### On macOS, arm64 Linux, or without Rattle

Rattle targets x86-64 Linux only. On anything else, build the same sources with rustc:

```sh
tools/build-rustc.sh    # writes a stripped LTO build/af in a few seconds; needs only rustc
tools/test.sh           # all passed
```

`af/src` is not touched. Plain Rattle is Rust apart from three spellings (a `Drop` derive, Rattle's f32/f64 cast, and `main` returning a `u8`), so the script rewrites those in copies under `build/rustc/` and compiles them at O3 with overflow checks on. Floats are IEEE on both and rustc fuses no multiply-adds, so the frames are the Rattle builds' frames: the 11 figures in `docs/paper/figures` re-render pixel for pixel. On an M3 Pro the benchmark's 240 frames take 1.6 s.

## The launch film

[Watch it](docs/launch.mp4). `launch/launch.af` is the 30 second launch film, black and white, made entirely with af, sound effects included. The voiceover is [Caramel-2](https://cloudy.so/caramel), lines in `launch/voice/script.json`.

```sh
af render launch/launch.af | sh -c "$(af ffmpeg launch/launch.af launch.mp4)"
```

The film and the figures in `docs/figures` were made before editing support landed, when af was 2.8 MB and 3,235 lines; they quote those numbers. The current figures are in [`docs/paper/figures`](docs/paper/figures), generated from `results.tsv` by `make.py` and drawn by af.

## Fonts

Inter Display is under the SIL Open Font License, see `assets/fonts/OFL-Inter.txt`. Noto Naskh Arabic is under the SIL Open Font License, see `assets/fonts/OFL-NotoNaskhArabic.txt`. The Liberation fonts used by the figures are under their own license, see `docs/figures/fonts/LICENSE-Liberation.txt`.

## License

andrewframes is under the Apache License 2.0, see [`LICENSE`](LICENSE). The fonts keep their own licenses, listed above.
