"""Synthesizes the launch film's sound design: a low bed plus hits, whooshes,
ticks and risers placed on the film's cuts. Pure numpy, deterministic.

    python3 launch/sound/gen.py    # writes launch/sound/sfx.wav

Times match launch/launch.af. If you retime the film, retime EVENTS."""
import math, pathlib, wave
import numpy as np

SR = 48000
DUR = 30.0
here = pathlib.Path(__file__).parent
rng = np.random.default_rng(697)
out = np.zeros((int(SR * DUR), 2))


def t_axis(sec):
    return np.arange(int(SR * sec)) / SR


def put(at, sig, gain=1.0, pan=0.0):
    i = int(at * SR)
    if sig.ndim == 1:
        sig = np.stack([sig * (1 - max(pan, 0)), sig * (1 + min(pan, 0))], 1)
    j = min(len(out), i + len(sig))
    if j > i:
        out[i:j] += sig[: j - i] * gain


def lowpass(x, cut):
    a = math.exp(-2 * math.pi * cut / SR)
    y = np.empty_like(x)
    acc = 0.0
    for k in range(len(x)):
        acc = (1 - a) * x[k] + a * acc
        y[k] = acc
    return y


def boom(len_=1.6, f0=58, drop=26):
    t = t_axis(len_)
    f = drop + (f0 - drop) * np.exp(-t * 9)
    ph = 2 * np.pi * np.cumsum(f) / SR
    body = np.sin(ph) * np.exp(-t * 2.6)
    click = rng.standard_normal(len(t)) * np.exp(-t * 90) * 0.35
    return np.tanh((body + click) * 1.8) * 0.8


def hit(len_=0.35):
    t = t_axis(len_)
    n = rng.standard_normal(len(t))
    hp = n - lowpass(n, 2500)
    return hp * np.exp(-t * 22) * 0.9 + np.sin(2 * np.pi * 70 * t) * np.exp(-t * 14) * 0.7


def tick(len_=0.03):
    t = t_axis(len_)
    n = rng.standard_normal(len(t))
    return (n - lowpass(n, 4000)) * np.exp(-t * 260) * 0.5


def pluck(f=880, len_=0.9):
    t = t_axis(len_)
    s = np.sin(2 * np.pi * f * t) + 0.3 * np.sin(2 * np.pi * 2 * f * t)
    return s * np.exp(-t * 6) * 0.35


def whoosh(len_=0.6, rev=False):
    t = t_axis(len_)
    n = rng.standard_normal(len(t))
    env = np.sin(np.pi * np.clip(t / len_, 0, 1)) ** 2
    s = lowpass(n, 1800) * env * 1.4
    return s[::-1].copy() if rev else s


def riser(len_=1.2):
    t = t_axis(len_)
    f = 120 * (8 ** (t / len_))
    ph = 2 * np.pi * np.cumsum(f) / SR
    n = rng.standard_normal(len(t))
    s = 0.25 * np.sin(ph) + 0.6 * (n - lowpass(n, 1200)) * (t / len_) ** 2
    return s * (t / len_) ** 1.5


def typing(start, end, rate=0.055):
    t = start
    while t < end:
        put(t + rng.uniform(-0.01, 0.01), tick(), rng.uniform(0.5, 0.9), rng.uniform(-0.3, 0.3))
        t += rate


EVENTS = [
    (0.25, pluck(1046), 0.8),
    (0.9, whoosh(0.5), 0.35),
    (3.2, boom(1.2), 0.6),
    (5.0, whoosh(0.55, rev=True), 0.5),
    (5.55, hit(0.5), 0.9),
    (5.55, boom(1.4), 0.7),
    (5.9, boom(1.0, 64), 0.8),
    (6.6, hit(), 0.9),
    (6.78, hit(), 0.7),
    (6.95, hit(), 0.9),
    (7.12, hit(), 0.7),
    (7.3, boom(2.2, 52, 22), 1.0),
    (8.45, whoosh(0.4), 0.5),
    (9.05, whoosh(0.7, rev=True), 0.3),
    (11.95, pluck(784), 0.9),
    (11.95, boom(0.8, 70), 0.5),
    (14.45, whoosh(0.4, rev=True), 0.6),
    (14.6, boom(1.6, 60), 0.9),
    (14.6, hit(0.5), 0.6),
    (16.9, whoosh(0.8), 0.4),
    (17.6, pluck(659), 0.6),
    (19.2, boom(1.0, 66), 0.5),
    (22.0, boom(1.8, 50, 22), 1.0),
    (22.0, hit(0.4), 0.6),
    (22.9, riser(1.2), 0.7),
    (24.1, boom(2.4, 48, 20), 1.1),
    (24.1, hit(0.7), 0.8),
    (25.6, hit(0.4), 0.6),
    (26.8, pluck(1046, 1.6), 0.9),
    (26.8, pluck(1568, 1.6), 0.4),
]

for at, sig, g in EVENTS:
    put(at, sig, g)
typing(9.9, 11.4)
typing(19.5, 19.9)
typing(20.3, 20.8)
typing(20.9, 21.4)

# Bed: a low fifth that breathes, cut to silence under the strobe and the white-out.
t = t_axis(DUR)
bed = 0.06 * (np.sin(2 * np.pi * 55 * t) + 0.6 * np.sin(2 * np.pi * 82.4 * t)) * (0.7 + 0.3 * np.sin(2 * np.pi * 0.5 * t))
gate = np.ones_like(t)
for a, b in [(6.6, 7.3), (24.0, 25.6)]:
    gate[(t >= a) & (t < b)] = 0.15
gate = lowpass(gate, 8)
fade = np.clip(t / 1.5, 0, 1) * np.clip((DUR - t) / 2.0, 0, 1)
out += (bed * gate * fade)[:, None]

out *= 0.9 / max(1e-9, np.abs(out).max())
pcm = (np.clip(out, -1, 1) * 32767).astype("<i2")
with wave.open(str(here / "sfx.wav"), "wb") as w:
    w.setnchannels(2)
    w.setsampwidth(2)
    w.setframerate(SR)
    w.writeframes(pcm.tobytes())
print(here / "sfx.wav")
