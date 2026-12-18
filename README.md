# andrewframes

Motion graphics from a text file, rendered by one small native program written in [Rattle](https://github.com/anthropics/rattle).

```
video 1920x1080 fps=30 duration=4 gray
font bold=assets/fonts/InterDisplay-Bold.ttf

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

[HyperFrames](https://github.com/heygen-com/hyperframes) renders video by loading HTML and GSAP into headless Chrome, screenshotting every frame and piping them to ffmpeg. It works, and it carries a browser, Node and 75 npm packages to draw rectangles.

andrewframes draws the frames itself: a scanline rasterizer with exact area coverage, a TrueType parser, gradients, blur, masks, blend modes, motion blur and grain, in about 2,700 lines with no dependencies. It writes raw frames to a pipe and lets ffmpeg do what ffmpeg is good at.

It is built for agents. A scene is a flat text file with one element per line, so an agent can write it in one pass and edit it with a line diff. Every command is a single call that returns JSON or a PNG to look at, and errors name the line. The full format fits in [AGENTS.md](AGENTS.md).

## Numbers

Same 8 s 1080p30 scene in both (64 staggered tiles, a counter, a title, a rotating gradient): [`bench/hyperframes`](bench/hyperframes) and [`bench/andrewframes/bench.af`](bench/andrewframes/bench.af). Both encode with x264 `-preset faster -crf 16`. Run it yourself with `bench/run.sh`.

| | HyperFrames 0.10.49 | andrewframes |
|---|---|---|
| render to MP4, 240 frames | 15.3 s | **10.2 s** |
| of which drawing frames | not separable | 4.7 s |
| install | 114 MB of npm packages (75), plus Chrome (296 MB headless shell) | **0.56 MB**, one binary |
| runtime | Node, headless Chrome, GSAP | none |
| scene source | 3.1 KB HTML (loops) + 73 KB GSAP | 16.7 KB text (each of the 64 tiles written out by `bench/make-bench-scene.py`) |

Best of 3 runs on a 4 core cloud VM, with one core taken by another job during both runs, so treat the ratio as the result rather than the absolute times. HyperFrames ran on its fastest path (chrome-headless-shell with `beginFrame`). With andrewframes, x264 is now the bottleneck: the renderer draws 240 frames in 4.7 s and ffmpeg spends the rest encoding.

The frame at 3 s from each, HyperFrames on the left, andrewframes on the right:

![HyperFrames vs andrewframes](bench/compare.png)

## What is and isn't proved

Rattle can prove memory safety and that a program's arithmetic doesn't overflow. andrewframes is written in Rattle's Rust dialect so it can be built that way, but:

- **The current binary is not built by Rattle.** Rattle has no prebuilt compiler; bootstrapping one takes four to six hours on 12 cores and 32 GiB. This was attempted on a 4 core, 15 GiB VM and did not finish (the VM restarted during stage 1, and the bootstrap starts over each time). The binary measured above comes from `tools/dev-build.sh`, which compiles the same `.rt` sources with rustc.
- `tools/build.sh` builds with `rattle build --unproved`, which checks types and borrows but no proofs. It has not been run yet.
- Nothing here has been proved. Indexing and arithmetic are written so that a proved build is possible (no `unsafe`, no foreign code, no allocator tricks), but no proof obligations have been discharged.

## Layout

```
af/src/       the renderer (.rt is Rattle)
  main.rt     CLI: check, info, still, sheet, render, ffmpeg
  scene.rt    .af parser and the per-frame scene graph
  canvas.rt   rasterizer, paints, blend modes, layers, blur, grain, dither
  geom.rt     paths, transforms, flattening
  font.rt     TrueType glyf outlines and layout
  ease.rt     easing curves and keyframes
  png.rt      PNG writer
launch/       the launch film (launch.af), its voiceover and generated fx layers
bench/        the benchmark scene in both formats and run.sh
assets/fonts/ Inter Display (SIL OFL)
tools/        build scripts
```

## Building

With a Rattle toolchain (see its README for the bootstrap):

```sh
tools/build.sh /path/to/rattle     # rattle build --unproved, writes build/af
```

While a Rattle compiler isn't available, `tools/dev-build.sh` compiles the same sources with rustc, since the Rust dialect is source compatible. That binary is a development stopgap, not the Rattle build, and none of Rattle's guarantees apply to it.

## The launch film

[Watch it](docs/launch.mp4). `launch/launch.af` is the 30 second launch film, black and white, made entirely with af. The voiceover is [Caramel-2](https://cloudy.so/caramel) running on CPU (`launch/voice/gen.py`, lines in `launch/voice/script.json`). The sound design is synthesized by `launch/sound/gen.py`. It renders, with 8x motion blur, in 2 min 19 s on 4 cores. Particles and speed lines come from `launch/fx/gen.py` and are pulled in with `include`.

```sh
af render launch/launch.af | sh -c "$(af ffmpeg launch/launch.af launch.mp4)"
```

## Fonts

Inter Display is under the SIL Open Font License, see `assets/fonts/OFL-Inter.txt`.
