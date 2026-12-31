#!/usr/bin/env python3
"""Cuts the applause: python3 tools/crowd.py <folder with freesound downloads as 44.1 kHz wav, named by number> Sources/PinHigh/Resources/air
CC0 from freesound.org: 479967 (golf crowd) and 455659 (louder, with whistles)."""
import array, math, sys, wave
for name, num, start, long, fade, level in [("cheer", 479967, 9.0, 4.6, 2.2, -21), ("big", 455659, 0.3, 6.0, 3.0, -18)]:
    w = wave.open(f"{sys.argv[1]}/{num}.wav"); c, r = w.getnchannels(), w.getframerate(); assert r == 44100
    a = array.array("h", w.readframes(w.getnframes())); x = [sum(a[i:i + c]) / c / 32768 for i in range(0, len(a) - c + 1, c)][int(start * r):int((start + long) * r)]
    y = 0.0
    for i, v in enumerate(x): y += (v - y) * 0.02; x[i] = v - y       # rumble out
    lift = 10 ** (level / 20) / math.sqrt(sum(v * v for v in x[:3 * r]) / (3 * r)); n = len(x)
    out = array.array("h", (int(math.tanh(v * lift) * min(1, i / (0.05 * r)) * min(1, (n - i) / (fade * r)) ** 1.5 * 32000) for i, v in enumerate(x)))
    o = wave.open(f"{sys.argv[2]}/{name}.wav", "wb"); o.setnchannels(1); o.setsampwidth(2); o.setframerate(r); o.writeframes(out.tobytes()); print(name, n / r, "s, loudest", max(map(abs, out)))
