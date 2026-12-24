#!/usr/bin/env python3
"""Synthesises assets/audio/victory.wav (applause + crowd cheer). Original procedural audio: no
recordings or third-party samples, so there is nothing to license. Replace the file to change it."""
import os, wave
import numpy as np

R = 44100
DUR = 3.8
N = int(R * DUR)
rng = np.random.default_rng(7)

def bandpass(x, lo, hi):
    f = np.fft.rfft(x)
    fr = np.fft.rfftfreq(len(x), 1 / R)
    g = 1 / np.sqrt(1 + (lo / np.maximum(fr, 1)) ** 6) / np.sqrt(1 + (fr / hi) ** 6)
    return np.fft.irfft(f * g, len(x))

t = np.arange(N) / R
swell = np.interp(t, [0, 0.12, 0.7, 2.2, DUR], [0.0, 0.8, 1.0, 0.6, 0.0])

# applause: a few thousand short claps, each a filtered noise click with its own colour and level
claps = np.zeros(N)
bank = []
for i in range(24):
    n = int(R * rng.uniform(0.006, 0.018))
    c = rng.standard_normal(n * 4)
    c = bandpass(c, rng.uniform(700, 1500), rng.uniform(2200, 5200))[:n]
    c *= np.exp(-np.arange(n) / (n / 5.0))
    bank.append(c / (np.abs(c).max() + 1e-9))
for _ in range(2600):
    at = rng.uniform(0, DUR - 0.05)
    c = bank[rng.integers(len(bank))]
    i = int(at * R)
    claps[i:i + len(c)] += c * rng.uniform(0.25, 1.0) * np.interp(at, t, swell)

# cheer: many voices ("yeaah / woo") - harmonic source shaped by two vowel formants
def voice():
    start = rng.uniform(0.0, 0.9)
    ln = rng.uniform(0.8, min(2.4, DUR - start))
    n = int(ln * R)
    u = np.linspace(0, 1, n)
    f0 = rng.uniform(180, 520)
    pitch = f0 * (0.82 + 0.3 * np.sin(np.pi * np.minimum(u * 1.4, 1.0) / 2) - 0.12 * u ** 2)
    pitch *= 1 + 0.02 * np.sin(2 * np.pi * rng.uniform(4.5, 6.5) * u * ln)
    ph = 2 * np.pi * np.cumsum(pitch) / R
    f1, f2 = (rng.uniform(600, 900), rng.uniform(1100, 1900)) if rng.random() < 0.6 else (rng.uniform(300, 450), rng.uniform(700, 1000))
    s = np.zeros(n)
    for h in range(1, 14):
        fh = f0 * h
        g = np.exp(-((fh - f1) / 180.0) ** 2) + 0.6 * np.exp(-((fh - f2) / 260.0) ** 2) + 0.04
        s += np.sin(h * ph + rng.uniform(0, 6.28)) * g / h ** 0.5
    env = np.minimum(u / 0.12, 1.0) * np.minimum((1 - u) / 0.35, 1.0)
    return int(start * R), s * env * rng.uniform(0.4, 1.0)

cheer = np.zeros(N)
for _ in range(34):
    i, s = voice()
    cheer[i:i + len(s)] += s[: N - i]
crowd = bandpass(rng.standard_normal(N), 350, 2600) * swell

def norm(x): return x / (np.abs(x).max() + 1e-9)
mix = 0.75 * norm(claps) + 0.55 * norm(cheer) + 0.16 * norm(crowd)
mix = norm(mix) * 0.85
fade = int(0.5 * R)
mix[-fade:] *= np.linspace(1, 0, fade)
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio", "victory.wav")
with wave.open(out, "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(R)
    w.writeframes((mix * 32767).astype(np.int16).tobytes())
seg = [float(np.sqrt(np.mean(mix[int(a * R):int((a + 0.4) * R)] ** 2))) for a in (0.0, 0.6, 1.6, 3.3)]
print("wrote", os.path.getsize(out), "bytes; peak %.2f; RMS at 0.0/0.6/1.6/3.3 s: %s" % (np.abs(mix).max(), [round(v, 3) for v in seg]))
