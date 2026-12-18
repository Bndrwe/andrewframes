"""Generates the voiceover with Caramel-2 (https://cloudy.so/caramel), on CPU.

    python gen.py script.json OUT_DIR     # run inside a Caramel-2 checkout's venv

Each entry is [name, text, style]. Existing files are skipped. Takes 00 and 03
had their first 0.45 s and 0.5 s trimmed with ffmpeg (a breath artifact)."""
import sys, json
from pathlib import Path
from caramel import CaramelEngine

out = Path(sys.argv[2]).resolve()
e = CaramelEngine()
for name, text, style in json.load(open(sys.argv[1])):
    p = out / f"{name}.wav"
    if p.exists():
        continue
    _, dur, took = e.generate(text, voice="caramel-2-female", seed=697, steps=16, style=style, output=p, best_of=1)
    print(f"{name} {dur:.2f}s in {took:.0f}s: {text}", flush=True)
