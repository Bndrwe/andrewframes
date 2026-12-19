#set document(title: "andrewframes: Motion Graphics in Plain Rattle", author: "Bndrwe")
#set page(paper: "us-letter", margin: (x: 1in, y: 1in), numbering: "1")
#set text(font: "Liberation Serif", size: 10.5pt)
#set par(justify: true, leading: 0.58em)
#set heading(numbering: "1.1")
#show heading: set text(size: 11pt)
#show heading.where(level: 1): it => block(above: 1.4em, below: 0.8em, it)
#show figure.caption: set text(size: 9.5pt)
#show raw: set text(size: 9pt)

#align(center)[
  #text(size: 16pt, weight: "bold")[andrewframes: Motion Graphics in Plain Rattle]
  #v(0.4em)
  Bndrwe \
  #text(size: 9.5pt)[github.com/Bndrwe/andrewframes, branch `optimization`]
  #v(0.4em)
  #text(size: 9.5pt)[December 2026]
]

#v(0.8em)
#block(inset: (x: 2.5em))[
  #text(weight: "bold")[Abstract.]
  andrewframes (af) is a motion graphics renderer written entirely in Rattle, a young systems language whose bootstrap compiler does no optimization. It reads a line-oriented scene format designed for coding agents, rasterizes vector shapes and TrueType text on the CPU, synthesizes its own sound effects, composites footage, and pipes raw frames to FFmpeg. We compare it with HyperFrames, which renders HTML scenes in headless Chrome. On a benchmark scene ported one to one from HyperFrames' own example, af built with Rattle's optimizing compiler renders an 8 second 1080p film to MP4 in 7.1 s against 12.5 s for HyperFrames (1.77x faster), checks a scene 16x faster, and produces a preview frame 15x faster, from a 493 KB executable against 410 MB of npm packages and Chrome. It uses more memory than HyperFrames for a full render (900 MB against 629 MB). We describe the source-level work needed to make the program fast under a non-optimizing compiler (1.9x), the bootstrap of the optimizing compiler (13x more), and an ablation that separates the two. The optimized build's frames are byte-identical to the stage0 build's, and the source changes move 0.06% of output bytes by one level.
]

= Introduction

Coding agents now write video. The usual tools were built for people: HyperFrames describes a film as an HTML page animated with GSAP and captures it frame by frame in headless Chrome. That choice gives it the whole of CSS, at the cost of a browser per render, a Node install, and per-frame screenshot latency.

We asked how small and how fast a renderer can be if it is designed for agents from the start, and written in plain Rattle with no foreign code. Rattle's distribution ships stage0, a compiler written in a small assembly-like language that compiles Rattle without optimization. A program built with it is slow: every operation becomes several memory moves and every call is real. The full optimizing compiler must be bootstrapped from stage0, which takes hours.

This paper reports three things:

+ *A design* (Section 3): a scene format with one element per line and keyframe tracks indented underneath, a stateless command-line interface whose errors name the line, and a renderer, text engine, audio synthesizer and footage compositor in 3,813 lines of Rattle.
+ *Performance engineering under a non-optimizing compiler* (Section 4): a cost model for stage0 output and the changes it suggested, which halved frame time.
+ *An evaluation* (Section 6) against HyperFrames on its own benchmark scene, including an ablation separating source changes from the compiler, and a measurement of memory, where af is worse.

= Background

*HyperFrames* (version 0.10.49 in our tests) renders an HTML composition by loading it in headless Chrome, seeking a GSAP timeline to each frame time, capturing a screenshot, and encoding the frames with FFmpeg. It offers `lint` to validate a project, `snapshot` to capture single frames, and `render`.

*Rattle* is a systems language with Rust-like syntax and ownership, a standard library split into crates (`core`, `os`, `access`, `heap`, `global`, `alloc`, `std`), and a compiler that can attach proofs to its output. Its bootstrap has stages. stage0 compiles the stage1 compiler; stage1, which is itself slow, compiles stage2, the full compiler; stage2 compiles stage3, a development build fast enough for routine optimized builds. The optimizing compiler works in steps (`bodies`, `interface`, `codegen-interface`, `object -O3`, `link`). An optimized executable is linked with `--unproved`: it is not covered by a correctness theorem, unlike stage0 output.

= Design

== Scene format

A scene is a text file. The first line declares the video; each following line declares one element; lines indented under an element are keyframe tracks of the form `PROP t:v t:v ... EASE`. Times are absolute seconds.

```
video 1920x1080 fps=30 duration=8 gray motionblur=4
font bold=fonts/InterDisplay-Bold.ttf
sfx boom at=0.4
text "Big ideas." font=bold size=180 x=960 y=540
  opacity 0:0 0.4:1 snap
  y 0:580 0.6:540 snap
```

Elements are `text`, `rect`, `circle`, `ring`, `line`, `group`, and three generators: `repeat` (copies on a grid with a time offset), `burst` (seeded particles) and `rays` (speed lines). Every numeric property can be constant or animated. There are 23 named eases, including the GSAP families. Text supports per-letter staggered entrances, counters (`value` with `{}`), tracking and digit-aligned layout. `clip` lines place footage on the timeline with trim, speed and crossfades; the graphics are rendered over it with a transparent background and composited by FFmpeg.

The format is meant to be cheap for an agent to write and to repair. The HyperFrames benchmark composition is 46 lines (3.1 KB) of HTML, CSS and JavaScript, plus the GSAP library; its af port is 22 lines (1.0 KB).

== Interface

Each command is one process with no server, browser or saved state:

- `af check scene.af` parses and validates, printing JSON with a line number on error.
- `af still scene.af t frame.png` renders one moment.
- `af sheet scene.af sheet.png N` renders N moments as a contact sheet.
- `af render scene.af` writes raw frames to standard output; `af ffmpeg scene.af out.mp4` prints the matching FFmpeg command, including the audio mix.
- `af sound scene.af out.wav` writes the synthesized audio alone.

== Renderer

Frames are rendered on the CPU into a floating-point RGBA canvas. Shapes are filled by accumulating the exact signed area each edge covers in each pixel, so edges are anti-aliased without supersampling; text uses a TrueType parser and rasterizer written for af. Groups with opacity or blur render into a layer that is composited back. Motion blur averages subframes. Gradients, grain and vignette are applied per pixel. Sound effects (`boom`, `hit`, `tick`, `pluck`, `whoosh`, `rise`, `typing`, `bed`) are synthesized at 48 kHz. Rendering runs on all cores, one frame per thread.

== Plain Rattle

Everything is Rattle, including the floating-point helpers in `num.rt` (square root, trigonometry, exponentials, rounding), the PNG encoder with its own CRC and Adler checksums, and the WAV writer. The program depends only on Rattle's standard library and calls FFmpeg as an external process for encoding.

= Performance under a non-optimizing compiler

The first version of af, built with stage0, rendered the benchmark frames in 78 s, far behind HyperFrames. Until the optimizing compiler was available, the only lever was the source.

== Cost model

We timed small loops to learn what stage0 output costs. Indexing a slice costs about 8 ns; indexing a `Vec` about 90 ns, because each access goes through calls. Every function call is real, so small helpers are expensive in inner loops. Bulk operations (`copy_from_slice`, `extend_from_slice`) run at memory speed, but `extend_from_within` and `vec![x; n]` proceed element by element. Arithmetic is cheap relative to memory traffic.

== Changes

Each change was kept only if it made the benchmark faster and left the output visually unchanged: across the 240 benchmark frames, 0.06% of bytes differ from the original by one level out of 255, and none by more (PSNR 80 dB), from rounding in the packed byte conversion and the interpolated gradient.

- *Dirty boxes.* The canvas and each layer track the box that was actually drawn. Clearing, compositing a layer back and converting to bytes visit only that box; elsewhere the background is copied in bulk.
- *Clearing by copy.* The blank canvas is built once and restored with one `copy_from_slice` per frame. Spare layers are kept all zero, so taking one costs nothing; compositing zeroes the source as it goes.
- *Tighter fills.* Colors are hoisted out of loops, zero coverage skips the write, opaque fills take a fast path, and radial gradients run in their own loop that takes a square root every 16 pixels and interpolates between, exactly where the error would show.
- *Byte conversion.* Three 8-bit levels are packed into one float below $2^24$ and unpacked with integer shifts, replacing three conversions per pixel. Rows of plain background are copied from a template.
- *Pipelining.* Each batch of frames is written to FFmpeg while the next batch renders.
- *Previews.* Contact sheets render on every core with a per-thread thumbnail; PNG checksums iterate over slices.

Together these took the stage0 build from 77.6 s to 40.2 s for the frames (1.9x). That was still about three times slower than HyperFrames' full render.

== A negative result

Stepping gradient colors in fixed increments instead of computing each pixel made the benchmark 3% slower (9.24 s against 8.99 s at the time) and was reverted. Under stage0, an extra loop-carried value costs more memory traffic than the arithmetic it replaces.

= Bootstrapping the optimizing compiler

We built Rattle's compiler from stage0 on the evaluation machine (4 cores). stage1 took about 4 hours, stage2 41 minutes, and stage3 8 minutes, about 4.8 hours in all. A script (`tools/build-o3.sh`) then compiles the standard library crates and af with `object -O3` and links with `--unproved`. The build takes about 110 s with stage2 and 16 s with stage3; both produce the same 493,400-byte executable.

The O3 build passes the same 18 checks as the stage0 build (`tools/test.sh`), and its frames are byte-identical to the stage0 build's on the benchmark.

= Evaluation

== Setup

All measurements come from one session on one idle machine: a 4-core Intel Xeon at 2.1 GHz with 15 GB of memory, FFmpeg 6.1.1 with x264, HyperFrames 0.10.49 using Playwright's headless Chrome shell (its fastest configuration). The script `docs/paper/measure.sh` produces every number in this section into `results.tsv`. It interleaves systems, runs each measurement three times (six for HyperFrames' render), and samples the resident memory of the whole process tree, including Chrome and FFmpeg. We report the best time; medians are within 8% of it throughout.

The benchmark is HyperFrames' example composition ported line by line: 8 s at 1080p and 30 fps (240 frames), with text entrances, a radial-gradient background, animated shapes and counters. Both systems encode H.264 with x264 at CRF 16 and the `faster` preset; HyperFrames additionally uses its own deblocking and adaptive quantization settings. The outputs are 2.8 MB (af) and 2.6 MB (HyperFrames).

We compare four af builds: the source before and after Section 4, each compiled by stage0 and by stage3 at O3.

== Results

#figure(
  table(
    columns: 6,
    stroke: none,
    align: (left, right, right, right, right, right),
    table.hline(),
    [*System*], [*check*], [*still*], [*frames*], [*render*], [*sheet 24*],
    table.hline(stroke: 0.5pt),
    [HyperFrames], [0.456], [2.007], [n/a], [12.512], [n/a],
    [af, O3, after], [*0.029*], [*0.135*], [*2.998*], [*7.076*], [*0.503*],
    [af, O3, before], [0.029], [0.134], [4.485], [9.610], [1.768],
    [af, stage0, after], [0.028], [1.798], [40.185], [46.299], [7.943],
    [af, stage0, before], [0.029], [2.634], [77.593], [83.614], [40.162],
    table.hline(),
  ),
  caption: [Best wall time in seconds. _check_ is `af check` or `hyperframes lint`; _still_ is one frame to PNG (`af still` or `hyperframes snapshot`); _frames_ is raw frames to a pipe; _render_ is the finished MP4; _sheet_ is a 24-frame contact sheet.],
) <tab>

#figure(image("figures/fig1-bare.png", width: 92%), caption: [End-to-end render time of the benchmark to MP4, best of $n$. Both systems encode H.264 with x264 at CRF 16. Lower is better.]) <f1>

The optimized af renders the benchmark to MP4 1.77x faster than HyperFrames (@f1). Of af's 7.1 s, 3.0 s is producing frames; the rest is FFmpeg encoding, which the pipelined writer overlaps only partly on four cores. An earlier session on the same machine measured 6.4 s against 12.1 s (1.9x); we report the later, complete run.

#figure(image("figures/fig2-bare.png", width: 92%), caption: [Agent loop latency: validating a scene and rendering one frame, the calls an agent makes most. Log scale; lower is better.]) <f3>

The calls that dominate an agent's edit loop are much faster (@f3). Checking a scene takes 29 ms against 456 ms, and a preview frame 135 ms against 2.0 s. These are dominated by startup: af parses a text file, while HyperFrames starts Node and, for snapshots, Chrome. Neither depends on the compiler.

== Ablation

#figure(image("figures/fig3-bare.png", width: 92%), caption: [Ablation on the frames-only path: source before and after the changes of Section 4, each built by stage0 and at O3. Log scale; lower is better.]) <f2>

@f2 separates the two contributions on the frames-only path. The compiler gives 13x on the optimized source and 17x on the original. The source changes give 1.9x under stage0 and 1.5x under O3: part of their benefit was working around costs that the optimizer removes anyway, such as `Vec` indexing, but the algorithmic parts (dirty boxes, bulk clearing, the packed byte conversion) survive. Without the source changes the O3 build would render to MP4 in 9.6 s, still faster than HyperFrames; without the compiler, af would be nearly four times slower.

== Memory and footprint

#figure(image("figures/fig4-bare.png", width: 92%), caption: [Peak resident memory of the whole process tree, including Chrome and FFmpeg. Lower is better.]) <f4>

af uses less memory than HyperFrames for a preview (128 MB against 276 MB) but more for a full render (900 MB against 629 MB, @f4). Each render thread keeps a full-resolution float canvas with layers, and the pipelined writer holds a second batch of frames. The source changes raised render memory from 781 MB to 900 MB, mostly through pipelining and kept-zero layer buffers.

#figure(image("figures/fig5-bare.png", width: 92%), caption: [Installed size. Log scale; lower is better.]) <f5>

The af executable is 493 KB with no other files. HyperFrames installs 114 MB of npm packages and uses a 296 MB Chrome build (@f5).

== Fidelity

The stage0 and O3 builds of the same source produce byte-identical frames on the benchmark, so none of the compiler's speed comes from lowering quality. The source changes alter 0.06% of output bytes by exactly one level (maximum difference 1, PSNR 80 dB against the original). af and HyperFrames do not produce identical pixels: they use different rasterizers and text engines.

= Limitations

- *One benchmark, one machine.* The scene is HyperFrames' own example, but a single scene on four cores cannot show how either system scales with scene complexity or core count. Scenes dominated by large blurs or many layers may shift the comparison in either direction; we did not measure them.
- *Expressiveness.* HyperFrames offers the whole of HTML and CSS. af offers a fixed set of elements; anything outside it must be built from them.
- *Memory.* af's full render uses 43% more memory than HyperFrames.
- *Trust.* The O3 executable is linked with `--unproved`, so it does not carry the correctness theorem that stage0 output does. We rely on output that is byte-identical to the stage0 build and on the test suite instead.
- *Encoding.* More than half of af's render time is x264. Further renderer work has diminishing returns at this resolution and core count.
- *Cost of the compiler.* Reproducing the O3 build from scratch requires the multi-hour bootstrap.

= Related work

Remotion renders React components to video through a headless browser, like HyperFrames. Motion Canvas describes animations as TypeScript generator functions and renders in the browser. Manim, written in Python, renders mathematical animation with Cairo or OpenGL. GSAP is the animation library HyperFrames scenes use, and af borrows its ease families. font-rs showed that a TrueType rasterizer can be small and fast; af's is written independently in Rattle. FFmpeg and x264 do the encoding for every system here.

= Conclusion

A motion graphics renderer written in plain Rattle, built by Rattle's own optimizing compiler, renders HyperFrames' benchmark 1.77x faster than HyperFrames, answers an agent's check and preview calls 15 to 16 times faster, and installs as one 493 KB file. Most of the speed came from the compiler; source changes guided by a cost model of the non-optimizing compiler contributed a further 1.5x and were the difference between losing and winning while only stage0 was available. Memory use for full renders is the clearest thing left to improve.

= Reproduction

```
git clone https://github.com/Bndrwe/andrewframes && cd andrewframes
git checkout optimization
# Build Rattle's compiler (several hours; see Rattle's bootstrap.sh), then:
tools/build-o3.sh /path/to/rattle /path/to/rattle/build/stage3/rattle
tools/test.sh build/af-o3
docs/paper/measure.sh STAGE0_BEFORE STAGE0_AFTER O3_BEFORE O3_AFTER \
    HF_WORKDIR HEADLESS_SHELL
python3 docs/paper/figures/make.py
for f in docs/paper/figures/fig*.af; do build/af-o3 still $f 0 ${f%.af}.png; done
```

The _before_ builds use the source at commit `ea38db9`.
