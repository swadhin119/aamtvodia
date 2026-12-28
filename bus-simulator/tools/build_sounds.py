"""Original audio, modelled from how each source makes its sound. python build_sounds.py <out dir> [group]
Loops are built with circular FFT filtering, so they repeat without a seam."""
import sys, wave, numpy as np
from pathlib import Path
OUT = Path(sys.argv[1]); WHAT = sys.argv[2:] or ["engine", "air", "road", "horn", "people", "place", "traffic", "key", "yard"]; SR = 32000; TAU = 2 * np.pi
R = np.random.default_rng(7)

def save(name, x, peak=.8, loop=True):
    if not loop: k = min(200, len(x) // 8); x = x.copy(); x[:20] *= np.linspace(0, 1, 20); x[-k:] *= np.linspace(1, 0, k)
    x = x - x.mean(); x = x / np.abs(x).max() * peak
    with wave.open(str(OUT / f"{name}.wav"), "wb") as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((x * 32767).astype("<i2").tobytes())
    rms = np.sqrt((x ** 2).mean()); f = np.abs(np.fft.rfft(x)); fr = np.fft.rfftfreq(len(x), 1 / SR); print(f"{name:18s}{len(x)/SR:5.2f}s rms {20*np.log10(rms):6.1f} dB centroid {(f*fr).sum()/f.sum():6.0f} Hz seam {abs(x[0]-x[-1]):.3f}")
def norm(x): return x / (np.sqrt((x ** 2).mean()) + 1e-9)
def spec(x, gain): return np.fft.irfft(np.fft.rfft(x) * gain(np.fft.rfftfreq(len(x), 1 / SR)), len(x))
def band(x, lo, hi, s=1.):
    return spec(x, lambda f: 1 / (1 + (lo / np.maximum(f, 1e-3)) ** (4 * s)) ** .5 / (1 + (f / hi) ** (4 * s)) ** .5)
def noise(n, slope=0.): return spec(R.standard_normal(n), lambda f: np.maximum(f, 20.) ** -slope * 20 ** slope)
def smooth(n, hz): return norm(spec(R.standard_normal(n), lambda f: np.exp(-(f / hz) ** 2)))
def ir(modes, n):
    """Sum of damped modes (Hz, decay s, gain): how a pipe, panel or block rings when struck."""
    t = np.arange(n) / SR; y = np.zeros(n)
    for f, d, g in modes: y += g * np.sin(TAU * f * t) * np.exp(-t / d)
    return y
def conv(x, h): return np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(h, len(x)), len(x))
def drive(x, k): return np.tanh(norm(x) * k)
def room(x, d=.5, wet=.3, loop=True):
    n = len(x); m = int(d * SR); h = np.zeros(max(n, m)); h[:m] = R.standard_normal(m) * np.exp(-np.arange(m) / (m / 5)); h = band(h, 150, 4500)
    return norm(x) * (1 - wet) + norm(conv(x if loop else np.pad(x, (0, max(0, len(h) - n))), h[:max(n, m)]))[:n] * wet

def balance(x, want):
    """Steers the energy in five bands toward fixed shares. Phone speakers reproduce little under 200 Hz, so
    the growl has to live in the low mids, and neighbouring rpm loops must match for clean cross-fades."""
    c = np.array([60, 180, 550, 1700, 4500]); e = np.array([0, 100, 300, 1000, 3000, SR / 2])
    for _ in range(3):
        p = np.abs(np.fft.rfft(x)) ** 2; f = np.fft.rfftfreq(len(x), 1 / SR); have = np.array([p[(f >= a) & (f < b)].sum() for a, b in zip(e, e[1:])]) / p.sum(); g = np.clip(np.sqrt(np.array(want) / np.maximum(have, 1e-4)), .1, 8)
        x = spec(x, lambda f: np.exp(np.interp(np.log(np.maximum(f, 20)), np.log(c), np.log(g))))
    return x

def engine(rpm, load, cyl=6, seconds=3., pipe=(), block=(), rough=.12, clatter=.5, intake=.25, stroke=4):
    """Firing pulses with cylinder-to-cylinder scatter, driven through the exhaust and the engine block."""
    revs = 2 if stroke == 4 else 1; cycle = revs * 60 / rpm; N = max(8, round(seconds / cycle)); n = int(round(N * cycle * SR)); ex = np.zeros(n); kn = np.zeros(n); tick = np.zeros(n)
    bias = 1 + rough * R.standard_normal(cyl); off = R.standard_normal(cyl) * .008; wander = 1 + .05 * smooth(N, SR / 12)
    for c in range(N):
        for k in range(cyl):
            p = ((c + (k + off[k] + R.normal(0, .004)) / cyl) * cycle * SR) % n; g = bias[k] * wander[c] * (1 + R.normal(0, rough * .7))
            w = int(SR * (.0030 + .9 / rpm)); a = np.arange(w) / w; ex[(int(p) + np.arange(w)) % n] += g * (np.sin(np.pi * a ** .6) * np.exp(-2.2 * a))
            kn[int(p) % n] += g * (1 + .5 * R.standard_normal()); tick[int(p + SR * cycle / cyl * .43) % n] += .6 + .4 * R.random(); tick[int(p + SR * cycle / cyl * .71) % n] += .35
    fire = rpm / 60 * cyl / revs; body = norm(conv(ex - ex.mean(), ir(pipe, SR // 3))); knock = norm(conv(kn, ir(block, SR // 12) * (1 + .4 * R.standard_normal(SR // 12))))
    env = conv(ex, np.exp(-np.arange(SR // 20) / (SR * .006))); env = env / env.max(); breath = norm(band(noise(n, .4), 180, 2600) * (.3 + env)); tk = norm(conv(tick, ir([(2300, .0018, 1), (3900, .0011, .8), (5600, .0008, .5)], 900)))
    whine = sum(a * np.sin(TAU * round(rpm / 60 * h * n / SR) / n * np.arange(n) + .6 * smooth(n, 3)) for h, a in ((17, .5), (23.5, .3), (31, .25)))
    x = body * (.75 + .5 * load) + knock * clatter * (1.15 - .35 * load) * (1 - .25 * min(1, rpm / 2600)) + breath * intake * (.4 + load) + tk * .11 + norm(whine) * .05
    x = spec(x, lambda f: 1 / (1 + (f / 2600) ** 2) ** .75)  # Engine cover and distance soften the top.
    x = balance(x, (.20, .36, .27, .145, .025) if cyl >= 3 else (.12, .38, .32, .155, .025))
    return drive(x, .26 + .24 * load)

D_PIPE = [(47, .060, 1.0), (92, .045, .9), (143, .030, .62), (214, .022, .45), (318, .014, .30), (465, .009, .2), (690, .006, .13)]
D_BLOCK = [(620, .008, .6), (980, .006, .8), (1450, .005, 1.), (1980, .004, .8), (2650, .003, .6), (3500, .002, .4), (4600, .0015, .2)]
def turbo(n):
    t = np.arange(n) / SR; f0 = 5200.; f = round(f0 * n / SR) * SR / n; j = .35 * smooth(n, 6)
    return norm(np.sin(TAU * f * t + j) + .35 * np.sin(TAU * f * 1.5 * t + 1.7 * j)) * (1 + .12 * smooth(n, 8)) + .8 * norm(band(noise(n), 3500, 7500))

if "engine" in WHAT:
    for rpm in (650, 950, 1300, 1700, 2150):
        for nm, load in (("off", .08), ("on", 1.)):
            if rpm == 650 and load == 1.: continue
            x = engine(rpm, load, pipe=D_PIPE, block=D_BLOCK, clatter=.62 if rpm < 1000 else .45); save(f"diesel_{rpm}_{nm}", x, .85)
    save("turbo", turbo(SR * 2), .5)
    n = int(SR * .9); t = np.arange(n) / SR; fl = np.maximum(0, np.sin(TAU * np.cumsum(34 - 14 * t) / SR)) ** 2; save("turbo_release", band(noise(n), 900, 5200) * (.25 + fl) * np.exp(-t / .22) * np.minimum(1, t / .015), .6, False)
    n = int(SR * 2.4); t = np.arange(n) / SR; cr = np.zeros(n)
    f = np.cumsum(np.where(t < 1.35, 8.5 + 1.5 * np.sin(t * 9), 0)) / SR; cr = norm(np.sin(TAU * f * 11) * (.6 + .4 * np.sin(TAU * f)) + .6 * np.sin(TAU * f * 26)) * (t < 1.35) + .5 * norm(band(noise(n), 300, 2500)) * (t < 1.35) * (.5 + .5 * np.sin(TAU * f)); e = engine(650, .3, seconds=3, pipe=D_PIPE, block=D_BLOCK)[:n]
    save("engine_start", cr * .5 + norm(e) * np.clip((t - 1.2) / .25, 0, 1) * (1 + 1.2 * np.exp(-np.maximum(0, t - 1.4) / .3)), .8, False)
    n = int(SR * 1.3); t = np.arange(n) / SR; save("engine_stop", engine(560, .05, seconds=2, pipe=D_PIPE, block=D_BLOCK)[:n] * np.exp(-t / .3) * (1 + .5 * np.sin(TAU * 9 * t)), .7, False)

def hiss(sec, lo, hi, att, dec, tone=0., wob=0.):
    n = int(SR * sec); t = np.arange(n) / SR; sweep = band(noise(n), lo, hi) * np.exp(-t / dec) + band(noise(n), lo * .5, hi * .45) * np.exp(-t / (dec * 1.8)) * .6
    x = norm(sweep) * np.minimum(1, t / att)
    if tone: x += norm(np.sin(TAU * np.cumsum(tone * (1 - .25 * t / sec)) / SR + .5 * smooth(n, 60))) * np.exp(-t / dec) * wob
    return x
def thump(sec, modes, click=.3):
    n = int(SR * sec); t = np.arange(n) / SR; x = norm(np.pad(ir(modes, n), 0)); return x + click * norm(band(noise(n), 300, 3500) * np.exp(-t / .012))
if "air" in WHAT:
    save("brake_apply", hiss(.45, 500, 3800, .03, .10), .5, False)
    for i, (d, lo, hi) in enumerate(((.20, 1500, 9000), (.30, 1300, 8000), (.26, 1700, 9500))): save(f"brake_release_{i+1}", hiss(1.3, lo, hi, .006, d), .75, False)
    n = int(SR * 1.9); p = hiss(1.9, 900, 8500, .004, .38); t = np.arange(n) / SR; save("air_purge", p + .8 * norm(band(noise(n), 200, 1800) * np.exp(-t / .07)), .85, False)
    save("shift", np.concatenate([thump(.12, [(160, .02, 1), (420, .012, .6)], .5) * .5, hiss(.35, 1800, 8000, .01, .06) * .6]), .5, False)
    ti = thump(.09, [(2100, .004, 1), (3400, .003, .8), (1200, .006, .5)], .5); to = thump(.09, [(1500, .005, 1), (2600, .003, .6), (900, .007, .6)], .5); save("indicator_on", ti, .55, False); save("indicator_off", to, .45, False)
    n = int(SR * 1.9); t = np.arange(n) / SR
    for nm, end in (("door_open", 1.45), ("door_close", 1.55)):
        x = np.zeros(n); h = hiss(1.4, 1200, 7000, .02, .45); x[:len(h)] += h * .6; mo = band(noise(n), 120, 900) * np.exp(-((t - end / 2) / .4) ** 2); x += norm(mo) * .5
        th = thump(.32, [(74, .05, 1), (138, .04, .8), (310, .02, .5), (880, .012, .3)], .6) * (1.6 if nm == "door_close" else .9); i = int(end * SR); x[i:i + len(th)] += th[:n - i]
        rub = band(noise(n), 700, 2400) * np.exp(-((t - .15) / .07) ** 2); x += norm(rub) * .18; save(nm, x, .7, False)
    n = int(SR * 1.5); t = np.arange(n) / SR; x = norm(np.sin(TAU * round(96 * n / SR) / n * np.arange(n) + .3 * smooth(n, 5))) * .12 + norm(band(noise(n), 250, 700)) * .08
    for c, w, g in ((.33, .17, 1.), (1.08, .17, .85)): x += norm(band(noise(n), 900, 3800)) * np.exp(-((t - c) / w) ** 2) * .5 * g * (1 + .3 * np.sin(TAU * 41 * t))
    for c in (.64, 1.39): i = int(c * SR); q = thump(.1, [(190, .015, 1), (640, .008, .6)], .4) * .55; x[i:i + len(q)] += q[:n - i]
    save("wiper", x, .6)
    for i, m in enumerate(([(58, .09, 1), (104, .06, .7), (212, .03, .4)], [(66, .07, 1), (131, .05, .8), (260, .03, .5), (720, .01, .3)], [(49, .1, 1), (93, .07, .8), (181, .03, .5), (1100, .008, .25)])): save(f"thump_{i+1}", thump(.45, m, .35), .8, False)
    for i in range(3):
        n = int(SR * .7); t = np.arange(n) / SR; f = 210 + 70 * i + 60 * np.sin(TAU * (1.1 + .3 * i) * t); ph = np.cumsum(f) / SR; st = np.maximum(0, np.sin(TAU * ph)) ** 8; save(f"creak_{i+1}", norm(conv(st, ir([(740 + 90 * i, .012, 1), (1320, .008, .7), (2250, .005, .5)], 2000))) * np.sin(np.pi * t / .7) ** 1.5 * (1 + .4 * smooth(n, 14)), .4, False)
    n = int(SR * 1.2); t = np.arange(n) / SR; cr = thump(1.2, [(61, .12, 1), (118, .09, .9), (287, .06, .6), (523, .05, .5), (1130, .03, .4), (2210, .02, .3)], 1.2); deb = np.zeros(n)
    for k in range(26): i = int(R.exponential(.18) * SR) + 900; q = ir([(R.uniform(1500, 6000), .012, R.random())], 1500); deb[i:i + 1500] += q[:max(0, n - i)] if i < n else 0
    save("crash", cr + .3 * norm(deb), .95, False)

def grains(n, rate, f0, f1, d0, d1, pow_=2.):
    x = np.zeros(n)
    for _ in range(int(rate * n / SR)):
        f = np.exp(R.uniform(np.log(f0), np.log(f1))); d = R.uniform(d0, d1); m = int(d * 6 * SR); g = R.random() ** pow_; x[(R.integers(n) + np.arange(m)) % n] += g * np.exp(-np.arange(m) / (d * SR)) * np.sin(TAU * f * np.arange(m) / SR + R.uniform(0, 6))
    return x
if "road" in WHAT:
    n = SR * 4; am = 1 + .10 * smooth(n, 3); save("tyre_dry", (norm(band(noise(n, .5), 70, 900)) + .28 * norm(band(noise(n), 700, 1500)) + .1 * norm(band(noise(n), 1500, 4500))) * am, .7)
    save("tyre_wet", (.55 * norm(band(noise(n, .5), 80, 800)) + .9 * norm(band(noise(n), 1600, 8500)) * (1 + .15 * smooth(n, 7)) + .25 * norm(grains(n, 500, 1800, 6000, .001, .003))) * am, .7)
    save("tyre_gravel", .5 * norm(band(noise(n, .5), 60, 700)) + norm(grains(n, 900, 300, 3800, .001, .005, 3)) + .25 * norm(band(noise(n), 900, 5000) * (1 + .5 * smooth(n, 20))), .8)
    save("skid", norm(band(noise(n // 2), 600, 1500, 2)) + .8 * norm(sum(np.sin(TAU * round(f * 2) / 2 * np.arange(n // 2) / SR + 2.2 * smooth(n // 2, 25)) for f in (742, 861, 1190))), .6)
    save("rain_out", norm(band(noise(n), 900, 9000)) * .6 + norm(grains(n, 1400, 1500, 9000, .0006, .003, 4)) + .3 * norm(band(noise(n, .6), 150, 900)), .6)
    rf = norm(conv(grains(n, 260, 250, 1600, .002, .008, 3), ir([(190, .02, 1), (340, .015, .8), (610, .01, .5)], 2600))); save("rain_roof", rf + .35 * norm(band(noise(n), 250, 2600)) + .3 * norm(grains(n, 500, 900, 4200, .001, .003, 3)), .7)
    save("wind", norm(band(noise(n, .8), 90, 700)) * (1 + .3 * smooth(n, 1.5)) + .35 * norm(band(noise(n), 700, 2600)) * (1 + .4 * smooth(n, 2)), .6)
    x = np.zeros(n)
    for f, d in ((310, .02), (870, .012), (1640, .008), (2480, .005)): x += norm(conv(grains(n, 26, f * .97, f * 1.03, .002, .004, 3), ir([(f, d, 1)], 3000)))
    save("cabin_rattle", x + .4 * norm(band(noise(n, .7), 60, 300)), .6)

def trumpet(f, sec, bright=1., att=.03, rel=.08, drift=.004):
    n = int(sec * SR); t = np.arange(n) / SR; bend = 1 - .03 * np.exp(-t / .03); ph = np.cumsum(f * bend * (1 + drift * smooth(n, 7))) / SR; x = np.zeros(n)
    for h in range(1, 26):
        if f * h > 11000: break
        fr = f * h; g = (1 / h ** .55) * np.exp(-((np.log2(fr / (1250 * bright))) / 1.5) ** 2); x += g * np.sin(TAU * h * ph + h * h * .4)
    x = norm(x) + .05 * norm(band(noise(n), 1200, 6000)); return x * np.minimum(1, t / att) * np.minimum(1, (sec - t) / rel)
def horn_loop(name, fs, bright, sec=1., extra=0.):
    n = int(sec * SR); t = np.arange(n) / SR; x = np.zeros(n)
    for f in fs:
        f = round(f * sec) / sec
        for h in range(1, 30):
            if f * h > 11000: break
            x += (1 / h ** .5) * np.exp(-((np.log2(f * h / (1300 * bright))) / 1.4) ** 2) * np.sin(TAU * f * h * t + h * h * .37 + f)
    save(name, np.tanh(norm(x) * .8) * (1 + .03 * smooth(n, 9)) + extra * norm(band(noise(n), 1500, 6000)), .85)
if "horn" in WHAT:
    horn_loop("horn_air", (277, 349, 415), 1., extra=.06); horn_loop("horn_electric", (392, 494), 1.5); horn_loop("horn_low", (185, 233), .8, extra=.05)
    seq = [(466, .13), (587, .13), (466, .13), (587, .13), (698, .34)]; save("horn_melody", np.concatenate([np.concatenate([trumpet(f, d, 1.1, .012, .03) + .7 * trumpet(f * 1.26, d, 1.1, .012, .03), np.zeros(int(.015 * SR))]) for f, d in seq]), .8, False)
    save("horn_car", np.concatenate([trumpet(415, .22, 1.7) + trumpet(523, .22, 1.7), np.zeros(2600), trumpet(415, .42, 1.7) + trumpet(523, .42, 1.7)]), .8, False)
    save("horn_auto", np.concatenate([trumpet(620, .12, 2.1, .008, .03), np.zeros(1900), trumpet(620, .12, 2.1, .008, .03), np.zeros(1900), trumpet(620, .2, 2.1, .008, .03)]), .7, False)
    save("horn_truck", trumpet(233, 1.0, .9, .05, .15) + trumpet(294, 1.0, .9, .05, .15), .85, False); save("horn_bike", trumpet(505, .3, 1.9, .01, .04), .7, False)

VOW = [(730, 1090, 2440), (530, 1840, 2480), (390, 1990, 2550), (570, 840, 2410), (440, 1020, 2240), (660, 1720, 2410), (300, 870, 2240)]
def talker(n, f0):
    """Glottal pulses through moving formants, with syllables, pauses and pitch movement. No real words."""
    out = np.zeros(n); p = int(R.uniform(0, .8) * SR)
    while p < n:
        for _ in range(R.integers(4, 13)):
            m = int(R.uniform(.11, .24) * SR); t = np.arange(m) / m; pitch = f0 * (1 + .12 * R.standard_normal()) * (1.08 - .16 * t); ph = np.cumsum(pitch) / SR; src = ((ph % 1) < .12).astype(float); a, b = VOW[R.integers(7)], VOW[R.integers(7)]; s = np.zeros(m)
            for q in range(3):
                S_ = np.fft.rfft(src); f = np.fft.rfftfreq(m, 1 / SR); w = 70 + 40 * q
                ya, yb = (np.fft.irfft(S_ / (1 + ((f - c[q]) / w) ** 2) ** .5, m) for c in (a, b)); s += (ya * (1 - t) + yb * t) * (1, .55, .25)[q]
            s = norm(s) * np.sin(np.pi * t) ** .6
            if R.random() < .45: k = min(m, int(.05 * SR)); s[:k] += norm(band(noise(k), 2000, 6500)) * np.hanning(k) * .35
            i = np.arange(p, p + m) % n; out[i] += s * R.uniform(.5, 1); p += int(m * .92)
            if p >= n: break
        p += int(R.exponential(1.3) * SR + .3 * SR)
    return out
if "people" in WHAT:
    n = SR * 9; x = sum(talker(n, f) * R.uniform(.3, 1) for f in (105, 118, 128, 96, 205, 220, 188)); save("passengers", room(band(x, 180, 3200), .5, .45) + .10 * norm(band(noise(n), 100, 1500)), .55)
    n = SR * 11; x = sum(talker(n, R.choice([R.uniform(95, 140), R.uniform(180, 240)])) * R.uniform(.2, 1) for _ in range(16)); st = room(band(x, 160, 3600), 1.4, .6); steps = grains(n, 9, 160, 900, .006, .02, 1.5); ch = np.zeros(n)
    for i, f in enumerate((659, 523, 392)): m = int(1.4 * SR); s = int((2.2 + i * .42) * SR); t = np.arange(m) / SR; ch[s:s + m] += (np.sin(TAU * f * t) + .3 * np.sin(TAU * 2.01 * f * t)) * np.exp(-t / .45)
    e = np.resize(engine(650, .1, seconds=11, pipe=D_PIPE, block=D_BLOCK), n); save("station", st + .16 * norm(steps) + .5 * room(ch, 1.4, .5) + .22 * norm(band(e, 30, 700)) + .1 * norm(band(noise(n, .5), 80, 900)), .6)

if "place" in WHAT:
    n = SR * 12; bed = norm(band(noise(n, 1.), 35, 420)) * (1 + .25 * smooth(n, .4)); far = np.zeros(n)
    for _ in range(7): h = band(trumpet(R.choice([392, 440, 523, 311]), R.uniform(.15, .5), 1.2), 250, 1500); i = (R.integers(n) + np.arange(len(h))) % n; far[i] += h * R.uniform(.2, 1)
    save("city", bed + .5 * norm(band(noise(n, .6), 250, 1600)) * (1 + .3 * smooth(n, .5)) + room(far, 1.6, .8) * .35 + .0, .6)
    b = np.zeros(n)
    for _ in range(26):
        f0 = R.uniform(2300, 4600); p = R.integers(n); g = R.uniform(.15, 1); kind = R.integers(3)
        for k in range(R.integers(2, 7)):
            m = int(R.uniform(.05, .14) * SR); t = np.arange(m) / m; f = f0 * (1 + (.18 * np.sin(np.pi * t) if kind == 0 else .22 * (1 - t) if kind == 1 else .05 * np.sin(TAU * 3 * t))); b[(p + np.arange(m)) % n] += g * np.sin(TAU * np.cumsum(f) / SR) * np.sin(np.pi * t) ** 1.4; p += int(m * R.uniform(1.3, 2.4))
    save("countryside", room(b, .9, .45) * .5 + .5 * norm(band(noise(n, .3), 300, 3500)) * (1 + .5 * smooth(n, .35)) + .3 * norm(band(noise(n, .9), 80, 500)), .55)
    t = np.arange(n) / SR; cr = np.zeros(n)
    for _ in range(7): f = R.uniform(3600, 5200); q = R.integers(9, 17); cr += np.sin(TAU * round(f * 12) / 12 * t) * np.maximum(0, np.sin(TAU * q * 2 * t)) ** 2 * (np.sin(TAU * round(R.uniform(6, 14)) / 12 * t + R.uniform(0, 6)) > -.2) * R.uniform(.2, 1)
    save("night", band(cr, 1500, 7000) / 3 + .5 * norm(band(noise(n, .7), 100, 900)) * (1 + .3 * smooth(n, .3)), .45)
    sw = (.5 + .5 * np.sin(TAU * t / 6 + .6 * np.sin(TAU * t / 12))) ** 2; save("sea", norm(band(noise(n, .7), 60, 1200)) * (.3 + sw) + .6 * norm(band(noise(n), 1200, 7000)) * np.roll(sw, 9000) ** 2, .6)

if "traffic" in WHAT:
    P4 = [(82, .03, 1), (165, .025, .8), (290, .015, .5), (480, .01, .35), (820, .006, .2)]; B4 = [(900, .003, .5), (1800, .002, .4), (3200, .001, .2)]
    save("car_petrol", engine(2100, .5, 4, pipe=P4, block=B4, clatter=.14, rough=.05, intake=.3), .7); save("bike", engine(2300, .6, 1, pipe=[(75, .04, 1), (150, .03, .9), (260, .02, .6), (520, .01, .4), (900, .006, .2)], block=B4, clatter=.25, rough=.1), .8)
    save("auto", engine(2700, .6, 1, pipe=[(140, .02, .8), (310, .016, 1), (620, .01, .7), (1150, .006, .5), (1900, .003, .3)], block=B4, clatter=.4, rough=.16), .75); save("truck", engine(1500, .8, 6, pipe=D_PIPE, block=D_BLOCK, clatter=.5), .85)
    save("tractor", engine(1250, .8, 3, pipe=[(55, .06, 1), (110, .045, 1), (190, .03, .8), (340, .016, .5), (640, .008, .3)], block=D_BLOCK, clatter=.55, rough=.2), .85)

if "key" in WHAT:
    n = int(SR * .75); t = np.arange(n) / SR; x = np.zeros(n)
    for at, a in ((0, .5), (.09, .8), (.17, 1)): c = thump(.10, [(2600, .006, 1), (4100, .004, .8), (1500, .008, .6)], .5) * a; i = int(at * SR); x[i:i + len(c)] += c   # The blade slides in past the pins
    for q in range(9): f = R.uniform(4200, 8200); i = int(R.uniform(.05, .5) * SR); m = n - i; x[i:] += R.uniform(.10, .28) * np.sin(TAU * f * t[:m]) * np.exp(-t[:m] / R.uniform(.02, .07))   # Ring and tag
    save("key_in", x, .6, False); save("key_turn", np.concatenate([thump(.07, [(1900, .006, 1), (3100, .004, .7), (800, .008, .8)], .5), thump(.12, [(1300, .008, 1), (2700, .004, .6)], .4) * .6]), .55, False)
    n = int(SR * 1.5); t = np.arange(n) / SR; x = np.zeros(n)
    for i in range(3): k = int(i * .42 * SR); m = n - k; u = t[:m]; x[k:] += (np.sin(TAU * 1046 * u) + .35 * np.sin(TAU * 2093 * u) + .12 * np.sin(TAU * 3140 * u)) * np.exp(-u / .16) * np.minimum(1, u / .004)
    save("chime", x, .5, False)
if "yard" in WHAT:
    n = int(SR * 2); t = np.arange(n) / SR; hum = sum(a * np.sin(TAU * f * t) for f, a in ((50, .3), (100, .9), (200, .5), (300, .28), (500, .10))) * (1 + .06 * np.sin(TAU * 7 * t))   # Pump motor, flow in the hose, the meter ticking
    x = norm(hum) * .8 + norm(band(noise(n, .3), 500, 2600)) * .55 * (1 + .18 * smooth(n, 6) / 3)
    for q in range(20): c = thump(.02, [(3200, .002, 1), (2100, .003, .7)], .4); i = int(q * n / 20); x[i:i + len(c)] += c * .5
    save("pump", x, .6)
    x = np.zeros(int(SR * 2.4)); i = 0   # Ratchet, two strokes, and a spanner laid down
    for start, m in ((0, 13), (.85, 15)):
        for q in range(m): c = thump(.03, [(2900, .004, 1), (4700, .003, .8), (1300, .005, .5)], .6) * R.uniform(.6, 1); i = int((start + q * .045) * SR); x[i:i + len(c)] += c
    for f, d_, a in ((1870, .22, .9), (3120, .15, .7), (5230, .08, .5)): i = int(1.75 * SR); u = np.arange(len(x) - i) / SR; x[i:] += a * np.sin(TAU * f * u) * np.exp(-u / d_)
    save("wrench", room(x, .3, .15, False), .6, False)
    c = thump(.28, [(95, .05, 1), (170, .035, .8), (420, .02, .4)], .35); x = np.zeros(int(SR * .3)); x[:len(c)] += c[:len(x)]; x += norm(band(noise(len(x)), 300, 2200)) * np.exp(-np.arange(len(x)) / SR / .04) * .5 * np.abs(x).max(); save("parcel", x, .7, False)
