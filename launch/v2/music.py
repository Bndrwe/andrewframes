#!/usr/bin/env python3
"""Writes music.wav: an original lo-fi bed for launch.af, 31 s at 48 kHz.

75 BPM, so one bar is 3.2 s and the film's cuts fall on bar lines: keys and
crackle alone for three bars, the beat drops with "NOT ANYMORE." at 9.6 s,
a kalimba line joins at the tunnel (16.0 s), the drums stop at 28.8 s and the
last chord rings out. Everything is synthesized here: no samples.

  python3 music.py
"""
import os, wave
import numpy as np
from scipy import signal

SR, DUR = 48000, 31.0
BEAT = 60 / 75
BAR = 4 * BEAT
N = int(SR * DUR)
rng = np.random.default_rng(3)
here = os.path.dirname(os.path.abspath(__file__))

def hz(m):
    return 440.0 * 2 ** ((m - 69) / 12)

def env(n, a, tau):
    t = np.arange(n) / SR
    return np.minimum(t / a, 1) * np.exp(-t / tau)

def put(bus, t0, x, gain=1.0, pan=0.0):
    i = int(t0 * SR)
    if i >= N:
        return
    x = x[: N - i] * gain
    bus[0, i:i + len(x)] += x * np.sqrt(0.5 * (1 - pan))
    bus[1, i:i + len(x)] += x * np.sqrt(0.5 * (1 + pan))

def lp(x, f, order=2):
    return signal.sosfilt(signal.butter(order, f, 'low', fs=SR, output='sos'), x, axis=-1)

def hp(x, f, order=2):
    return signal.sosfilt(signal.butter(order, f, 'high', fs=SR, output='sos'), x, axis=-1)

def bp(x, lo, hi):
    return signal.sosfilt(signal.butter(2, [lo, hi], 'band', fs=SR, output='sos'), x, axis=-1)

def swing(t16):
    """Time of the t16-th sixteenth, with the off-beat eighths pushed late."""
    eighth, rest = divmod(t16, 2)
    t = eighth * BEAT / 2 + (eighth % 2) * BEAT * 0.07
    return t + rest * BEAT / 4

# ------------------------------------------------------------ instruments
def ep_note(m, dur, vel):
    """Electric piano: a sine whose FM index fades, so it starts like a bell."""
    n = int(SR * (dur + 1.2))
    t = np.arange(n) / SR
    f = hz(m)
    idx = 1.4 * np.exp(-t / 0.18) + 0.25
    x = np.sin(2 * np.pi * f * t + idx * np.sin(2 * np.pi * f * t))
    x += 0.18 * np.sin(2 * np.pi * 2 * f * t) * np.exp(-t / 0.4)
    e = env(n, 0.006, 1.9)
    e *= np.clip(1 - (t - dur) / 1.2, 0, 1) ** 2  # release after dur
    return x * e * vel * (1 + 0.12 * np.sin(2 * np.pi * 4.6 * t))

def bass_note(m, dur, vel):
    n = int(SR * (dur + 0.15))
    t = np.arange(n) / SR
    f = hz(m)
    x = np.sin(2 * np.pi * f * t) + 0.25 * np.sin(2 * np.pi * 2 * f * t)
    x = np.tanh(1.6 * x)
    e = np.minimum(t / 0.01, 1) * np.exp(-t / 1.4) * np.clip(1 - (t - dur) / 0.15, 0, 1)
    return lp(x * e * vel, 900)

def kalimba(m, vel):
    n = int(SR * 1.6)
    t = np.arange(n) / SR
    f = hz(m)
    x = np.sin(2 * np.pi * f * t) * np.exp(-t / 0.55)
    x += 0.35 * np.sin(2 * np.pi * 5.4 * f * t) * np.exp(-t / 0.05)
    return x * np.minimum(t / 0.002, 1) * vel

def kick(vel):
    n = int(SR * 0.45)
    t = np.arange(n) / SR
    f = 46 + 70 * np.exp(-t / 0.035)
    x = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.22)
    x += 0.3 * rng.standard_normal(n) * np.exp(-t / 0.004)
    return lp(np.tanh(1.3 * x), 3000) * vel

def snare(vel):
    n = int(SR * 0.35)
    t = np.arange(n) / SR
    body = np.sin(2 * np.pi * 185 * t) * np.exp(-t / 0.06)
    noise = bp(rng.standard_normal(n), 900, 5200) * np.exp(-t / 0.13)
    return lp(0.6 * body + 0.9 * noise, 6000) * vel

def hat(vel, open_=False):
    n = int(SR * (0.25 if open_ else 0.06))
    t = np.arange(n) / SR
    x = hp(rng.standard_normal(n), 7000) * np.exp(-t / (0.09 if open_ else 0.022))
    return x * vel

def reverb(x, wet=0.25):
    """A small Schroeder room: four combs, two all-passes."""
    out = np.zeros_like(x)
    for d, g in ((1557, 0.80), (1617, 0.79), (1491, 0.78), (1422, 0.77)):
        a = np.zeros(d + 1); a[0] = 1; a[d] = -g
        out += signal.lfilter([1.0], a, x, axis=-1)
    for d, g in ((225, 0.7), (556, 0.7)):
        b = np.zeros(d + 1); b[0] = -g; b[d] = 1
        a = np.zeros(d + 1); a[0] = 1; a[d] = -g
        out = signal.lfilter(b, a, out, axis=-1)
    return x + wet * lp(out, 4500) / 4

# ------------------------------------------------------------ the part
CHORDS = [  # rootless voicings over a bass note
    ([57, 64, 67, 72], 41),  # Fmaj9
    ([55, 62, 64, 71], 40),  # Em7
    ([53, 60, 64, 69], 38),  # Dm9
    ([52, 59, 62, 67], 36),  # Cmaj9
]
keys = np.zeros((2, N)); bass = np.zeros((2, N)); drums = np.zeros((2, N)); mel = np.zeros((2, N))

bars = int(np.ceil(DUR / BAR))
for b in range(bars):
    t0 = b * BAR
    notes, root = CHORDS[b % 4]
    last = t0 >= 28.8 - 0.01
    # keys: the chord on one, strummed; a softer push on the and of two
    for k, m in enumerate(notes):
        put(keys, t0 + 0.012 * k, ep_note(m, BAR * (0.9 if not last else 0.7), 0.2), pan=(-0.35 + 0.23 * k))
    if not last:
        for k, m in enumerate(notes[1:]):
            put(keys, t0 + swing(6) + 0.01 * k, ep_note(m, 0.5, 0.1), pan=(0.3 - 0.2 * k))
    # bass from the drop, round and late on the push
    if 9.6 - 0.01 <= t0 < 28.8 - 0.01:
        put(bass, t0, bass_note(root, BEAT * 1.6, 0.24))
        put(bass, t0 + swing(6), bass_note(root, 0.3, 0.16))
        put(bass, t0 + swing(11), bass_note(root + 7, 0.25, 0.14))
        put(bass, t0 + swing(14), bass_note(root + 12, 0.2, 0.11))
    # drums
    if 9.6 - 0.01 <= t0 < 28.8 - 0.01:
        for s in (0, 7, 10):
            put(drums, t0 + swing(s), kick(0.5 if s == 0 else 0.34))
        for s in (4, 12):
            put(drums, t0 + swing(s), snare(0.36), pan=0.05)
        put(drums, t0 + swing(15), snare(0.08), pan=0.05)  # ghost note
    if 3.2 - 0.01 <= t0 < 28.8 - 0.01:
        early = t0 < 9.6 - 0.01
        for s in range(0, 16, 2):
            v = (0.16 if s % 4 == 0 else 0.1) * (0.6 if early else 1) * rng.uniform(0.8, 1.1)
            put(drums, t0 + swing(s), hat(v, open_=(s == 14 and b % 2 == 1)), pan=0.3)

# kalimba from the tunnel to the end card, a lazy phrase over four bars
PHRASE = [(0, 79), (3, 76), (6, 74), (10, 72), (16, 76), (19, 79), (22, 81), (28, 79),
          (32, 77), (35, 76), (38, 72), (44, 74), (48, 72), (52, 74), (54, 76), (60, 67)]
for rep in range(3):
    t0 = 16.0 + rep * 4 * BAR
    for s, m in PHRASE:
        t = t0 + swing(s % 16) + (s // 16) * BAR
        if t < 28.8:
            put(mel, t, kalimba(m, 0.17 * rng.uniform(0.8, 1.0)), pan=rng.uniform(-0.4, 0.4))

# ------------------------------------------------------------ mix
t = np.arange(N) / SR
# keys: filtered shut at the start, opening over the first three bars
k = keys.copy()
dark, bright = lp(keys, 700), lp(keys, 5000)
w = np.clip((t - 1.0) / 8.6, 0, 1)
w = np.where(t > 28.8, np.clip(1 - (t - 28.8) / 2.0, 0.15, 1), w)
keys = dark * (1 - w) + bright * w
# duck keys and bass under each kick
duck = np.ones(N)
for b in range(bars):
    t0 = b * BAR
    if 9.6 - 0.01 <= t0 < 28.8 - 0.01:
        for s in (0, 7, 10):
            i = int((t0 + swing(s)) * SR)
            n = min(int(0.3 * SR), N - i)
            duck[i:i + n] = np.minimum(duck[i:i + n], 1 - 0.35 * np.exp(-np.arange(n) / SR / 0.09))
music = reverb(keys, 0.35) * duck + bass * duck + reverb(drums, 0.15) + reverb(mel, 0.45)

# vinyl: crackle and a little hiss
crackle = np.zeros(N)
pops = rng.random(N) < 28 / SR
crackle[pops] = rng.standard_normal(pops.sum()) * rng.uniform(0.02, 0.12, pops.sum())
crackle = hp(lp(crackle, 6000), 1200)
hiss = lp(hp(rng.standard_normal(N), 2000), 9000) * 0.004
music += np.stack([crackle + hiss, np.roll(crackle, 37) + hiss])

# tape: a slow wobble in pitch, then the lo-fi top end
wob = 0.0016 * np.sin(2 * np.pi * 0.45 * t) + 0.0005 * np.sin(2 * np.pi * 3.1 * t)
src = np.clip(t - wob - 0.002, 0, DUR - 1 / SR) * SR
music = np.stack([np.interp(src, np.arange(N), ch) for ch in music])
music = hp(lp(music, 7500), 35)

# fades and level
music *= np.clip(t / 0.6, 0, 1) * np.clip((DUR - t) / 1.6, 0, 1)
music /= np.max(np.abs(music)) / 0.89
pcm = (music.T * 32767).astype(np.int16)
with wave.open(os.path.join(here, 'music.wav'), 'wb') as f:
    f.setnchannels(2); f.setsampwidth(2); f.setframerate(SR)
    f.writeframes(pcm.tobytes())
print('music.wav', DUR, 's')
