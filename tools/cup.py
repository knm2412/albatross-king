#!/usr/bin/env python3
"""Cuts the ball dropping in the cup: python3 tools/cup.py <593482 from freesound as 44.1 kHz wav> Sources/PinHigh/Resources/air
CC0 from freesound.org: 593482, "Golf ball in hole", by Scottrex05."""
import array, sys, wave
w = wave.open(sys.argv[1]); c, r = w.getnchannels(), w.getframerate(); assert r == 44100
a = array.array("h", w.readframes(w.getnframes())); x = [sum(a[i:i + c]) / c / 32768 for i in range(0, len(a) - c + 1, c)][int(1.0 * r):int(1.75 * r)]
top = max(map(abs, x)); at = max(next(i for i, v in enumerate(x) if abs(v) > top * 0.12) - 60, 0); x = x[at:at + int(0.62 * r)]; n = len(x)
out = array.array("h", (int(v / top * min(1, i / 40) * min(1, (n - i) / (0.15 * r)) * 0.85 * 32767) for i, v in enumerate(x)))
o = wave.open(f"{sys.argv[2]}/cup.wav", "wb"); o.setnchannels(1); o.setsampwidth(2); o.setframerate(r); o.writeframes(out.tobytes()); print("cup", n / r, "s, from", 1 + at / r)
