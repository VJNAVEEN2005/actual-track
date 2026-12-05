"""Synthesize the 15 s score + SFX for the ActualTrack promo. Deterministic (seeded).
Run: python tools/score.py  -> assets/audio/score_raw.wav (then loudnorm with ffmpeg)."""
import numpy as np
from scipy.signal import butter, sosfilt, fftconvolve
from scipy.io import wavfile
import os

SR = 48000
DUR = 15.0
N = int(SR * DUR)
rng = np.random.default_rng(20261104)
L = np.zeros(N)
R = np.zeros(N)


def t_(d):
    return np.arange(int(d * SR)) / SR


def lp(x, f, o=2):
    return sosfilt(butter(o, f, "low", fs=SR, output="sos"), x)


def hp(x, f, o=2):
    return sosfilt(butter(o, f, "high", fs=SR, output="sos"), x)


def bp(x, lo, hi, o=2):
    return sosfilt(butter(o, [lo, hi], "band", fs=SR, output="sos"), x)


def add(sig, at, gain=1.0, pan=0.0):
    i = int(at * SR)
    if i >= N:
        return
    sig = sig[: N - i]
    L[i : i + len(sig)] += sig * gain * np.sqrt((1 - pan) / 2) * 1.414
    R[i : i + len(sig)] += sig * gain * np.sqrt((1 + pan) / 2) * 1.414


def hz(m):
    return 440.0 * 2 ** ((m - 69) / 12)


def saw(f, t):
    return 2 * ((f * t) % 1.0) - 1


def env_adsr(n, a, r):
    e = np.ones(n)
    na, nr = int(a * SR), int(r * SR)
    e[:na] = np.linspace(0, 1, na)
    if nr:
        e[-nr:] *= np.linspace(1, 0, nr)
    return e


IR = rng.standard_normal(int(1.6 * SR)) * np.exp(-np.arange(int(1.6 * SR)) / SR * 4.2)
IR = lp(IR, 6000) * 0.08


def verb(x):
    return fftconvolve(x, IR)[: len(x) + len(IR) - 1]


# ---------------- music bed ----------------
BEAT = 0.5
# chords change every 3 beats from the product reveal (2.5 s); intro holds Am7.
chords = [
    (0.0, 2.5, [57, 60, 64, 67]),  # Am7
    (2.5, 4.0, [57, 60, 64, 67]),  # Am7
    (4.0, 5.5, [53, 57, 60, 64]),  # Fmaj7
    (5.5, 7.0, [48, 55, 60, 64]),  # C
    (7.0, 8.5, [55, 59, 62, 67]),  # G
    (8.5, 10.0, [57, 60, 64, 67]),  # Am7
    (10.0, 11.5, [53, 57, 60, 65]),  # F
    (11.5, 15.0, [48, 55, 62, 64, 71]),  # Cmaj9 (end card)
]
roots = {0: 45, 2.5: 45, 4.0: 41, 5.5: 36, 7.0: 43, 8.5: 45, 10.0: 41, 11.5: 36}

pad = np.zeros(N)
for st, en, notes in chords:
    d = en - st + 0.6
    t = t_(d)
    s = np.zeros(len(t))
    for m in notes:
        for det in (-0.08, 0.0, 0.08):
            s += saw(hz(m + 12) * 2 ** (det / 12), t + rng.random())
    cutoff = 900 if st < 2.5 else (1600 if st < 11.5 else 2400)
    s = lp(s, cutoff, 2) * env_adsr(len(t), 0.25 if st < 2.5 else 0.05, 0.6) / 14
    i = int(st * SR)
    seg = s[: N - i]
    pad[i : i + len(seg)] += seg
pad[: int(2.5 * SR)] *= np.linspace(0.35, 1.0, int(2.5 * SR))  # intro swells in
end = int(13.6 * SR)
pad[end:] *= np.linspace(1, 0, N - end) ** 1.5
pv = verb(pad)[:N]
add(pad * 0.55 + pv * 0.6, 0, 0.9, -0.15)
add(pad * 0.55 + pv * 0.6, 0, 0.9, 0.15)

# kick (2.5 → 11.0), sidechain envelope
kick_times = [2.5 + BEAT * k for k in range(int((11.0 - 2.5) / BEAT))]
duck = np.ones(N)
for kt in kick_times:
    t = t_(0.32)
    f = 48 + 110 * np.exp(-t * 28)
    k = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 9)
    k += hp(rng.standard_normal(len(t)), 2000) * np.exp(-t * 180) * 0.25
    add(k, kt, 0.95)
    i = int(kt * SR)
    dn = int(0.22 * SR)
    duck[i : i + dn] = np.minimum(duck[i : i + dn], 1 - 0.6 * np.exp(-np.arange(dn) / SR * 14))

# bass: 8th-note pulse on chord roots, ducked
bass = np.zeros(N)
for st in sorted(roots):
    if st < 2.5:
        continue
    en = min(st + 1.5, 11.0) if st < 11.5 else None
    if en is None:
        continue
    k = 0
    while st + k * 0.25 < en - 0.01:
        t = t_(0.23)
        f = hz(roots[st])
        s = np.sin(2 * np.pi * f * t) * 0.8 + lp(saw(f * 2, t), 700) * 0.35
        s *= env_adsr(len(t), 0.004, 0.08)
        i = int((st + k * 0.25) * SR)
        bass[i : i + len(s)] += s
        k += 1
bass *= duck
add(bass, 0, 0.32)

# hats (offbeats) and snare (beats 2/4) from analytics onward
for k in range(int((11.0 - 5.5) / BEAT)):
    ht = 5.75 + BEAT * k
    t = t_(0.06)
    h = hp(rng.standard_normal(len(t)), 7500) * np.exp(-t * 70)
    add(h, ht, 0.12, 0.35 if k % 2 else -0.35)
for k in range(int((11.0 - 6.0) / 1.0)):
    stt = 6.0 + k * 1.0
    t = t_(0.25)
    s = bp(rng.standard_normal(len(t)), 900, 5000) * np.exp(-t * 20) * 0.6 + np.sin(2 * np.pi * 190 * t) * np.exp(-t * 30) * 0.5
    add(s + verb(s)[: len(s)] * 0.8, stt, 0.32)

# arp sparkle during sync (8.5 → 11.0)
arp = [69, 72, 76, 79, 76, 72]
for k in range(int((11.0 - 8.5) / 0.125)):
    t = t_(0.18)
    m = arp[k % len(arp)] + (0 if k < 12 else -4 if k < 24 else 0)
    s = (np.sin(2 * np.pi * hz(m + 12) * t) + 0.3 * np.sin(2 * np.pi * hz(m + 24) * t)) * np.exp(-t * 22)
    add(s, 8.5 + k * 0.125, 0.07, 0.4 if k % 2 else -0.4)

# ---------------- SFX ----------------
def whoosh(dur, f0, f1, seed, peak=0.65):
    r = np.random.default_rng(seed)
    t = t_(dur)
    n = r.standard_normal(len(t))
    out = np.zeros(len(t))
    steps = 24
    for j in range(steps):
        a, b = j * len(t) // steps, (j + 1) * len(t) // steps
        fc = f0 * (f1 / f0) ** (j / (steps - 1))
        out[a:b] = bp(n, max(fc * 0.6, 60), min(fc * 1.6, 20000))[a:b]
    x = t / dur
    e = np.where(x < peak, (x / peak) ** 2, ((1 - x) / (1 - peak)) ** 1.5)
    return out * e


def thud(f=85, d=0.22):
    t = t_(d)
    s = np.sin(2 * np.pi * np.cumsum(f + 60 * np.exp(-t * 40)) / SR) * np.exp(-t * 16)
    s += lp(rng.standard_normal(len(t)), 1800) * np.exp(-t * 90) * 0.35
    return s


def pop(f0=900, f1=420, d=0.09):
    t = t_(d)
    f = f1 + (f0 - f1) * np.exp(-t * 60)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 38)


def tick(f=3200):
    t = t_(0.025)
    return bp(rng.standard_normal(len(t)), f * 0.7, f * 1.4) * np.exp(-t * 260)


def pluck(m, d=0.6):
    t = t_(d)
    f = hz(m)
    s = sum(np.sin(2 * np.pi * f * h * t) * np.exp(-t * (7 + 4 * h)) / h for h in (1, 2, 3, 4))
    return s + verb(s)[: len(s)] * 0.6


def mx(*xs):
    out = np.zeros(max(len(x) for x in xs))
    for x in xs:
        out[: len(x)] += x
    return out


# intro: four line slams, exit swish, icon impact, letter ticks, zoom-through
for i, at in enumerate([0.0, 0.14, 0.25, 0.36]):
    add(thud(95 - i * 6, 0.18), at + 0.02, 0.55)
add(whoosh(0.32, 600, 3500, 11), 0.86, 0.25)
add(mx(thud(70, 0.35), pop(600, 300, 0.12) * 0.5), 1.12, 0.75)
for i in range(6):
    add(tick(2600 + 180 * i), 1.3 + i * 0.05, 0.18, -0.3 + 0.12 * i)
add(whoosh(0.5, 250, 5000, 12, 0.85), 2.02, 0.55)

# envelopes: sheet swoosh, three rising plucks on each landing, payoff stab, whip
add(whoosh(0.4, 300, 1800, 13, 0.4), 2.45, 0.3)
for i, (at, m) in enumerate([(3.68, 76), (4.10, 79), (4.52, 83)]):
    add(pluck(m), at, 0.32, -0.25 + 0.25 * i)
    add(pop(1000 + 150 * i, 500, 0.07), at, 0.22)
for m in (72, 76, 79, 84):
    add(pluck(m, 0.9), 4.63, 0.16)
add(whoosh(0.34, 400, 7000, 14, 0.8), 5.2, 0.55)

# analytics: callout pops, camera pan, line draw rise, net pill, iris
for i, at in enumerate([5.98, 6.18, 6.38, 6.58]):
    add(pop(800 + 120 * i, 380, 0.08), at, 0.32, -0.3 + 0.2 * i)
add(whoosh(0.7, 200, 1200, 15, 0.5), 6.85, 0.25)
add(whoosh(0.95, 500, 4000, 16, 0.9) * 0.6, 7.06, 0.22)
add(mx(pop(1200, 600, 0.08), tick(4000)), 7.92, 0.35)
add(whoosh(0.36, 300, 6000, 17, 0.85), 8.18, 0.5)

# sync: devices land, PIN digit ticks, verified, card flight, landing, synced
add(thud(80, 0.2), 8.66, 0.45)
add(thud(70, 0.2), 8.74, 0.35)
for i in range(6):
    add(tick(2200 + 240 * i), 9.33 + 0.07 * i, 0.3, -0.4 + 0.16 * i)
add(pop(1300, 700, 0.1), 9.53, 0.3)
add(whoosh(0.62, 300, 2600, 18, 0.55), 9.68, 0.45)
add(mx(thud(110, 0.16), tick(3000) * 0.6), 10.27, 0.5)
add(pop(1100, 550, 0.09), 10.47, 0.35)

# riser into the end card + impact on the mark
t = t_(1.05)
rise = whoosh(1.05, 300, 9000, 19, 0.97)
rise += lp(saw(110 * 2 ** (t / 1.05 * 2), t), 3000) * (t / 1.05) ** 2 * 0.25
add(rise, 10.47, 0.5)
add(whoosh(0.44, 200, 3000, 20, 0.9), 11.06, 0.35)
t = t_(1.8)
boom = np.sin(2 * np.pi * np.cumsum(38 + 90 * np.exp(-t * 18)) / SR) * np.exp(-t * 3.5)
boom += lp(rng.standard_normal(len(t)), 2500) * np.exp(-t * 12) * 0.4
add(boom + verb(boom)[: len(boom)] * 0.7, 11.53, 0.9)
for m in (60, 64, 67, 71, 74):
    add(pluck(m + 12, 1.6), 11.53, 0.12)

# end card: tagline lines, bar swish, CTA pop
for i, at in enumerate([11.94, 12.07, 12.2]):
    add(thud(100 - 8 * i, 0.16), at, 0.38)
add(whoosh(0.3, 1500, 7000, 21, 0.4), 12.42, 0.2)
add(pop(950, 480, 0.1), 12.98, 0.35)

mix = np.stack([L, R], axis=1)
mix /= np.max(np.abs(mix)) * 1.12
fade = int(0.08 * SR)
mix[-fade:] *= np.linspace(1, 0, fade)[:, None]
os.makedirs("assets/audio", exist_ok=True)
wavfile.write("assets/audio/score_raw.wav", SR, (mix * 32767).astype(np.int16))
print("ok", mix.shape)
