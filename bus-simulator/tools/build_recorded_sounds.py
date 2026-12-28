"""Turns CC0 field recordings into the game's loops and one-shots. Run after build_sounds.py, whose files it replaces.
python build_recorded_sounds.py <recordings dir> <assets/audio> [engines|effects|places]...   Sources and licences: assets/CREDITS.md"""
import sys, wave, subprocess, numpy as np
from scipy.signal import fftconvolve
SRC, OUT = sys.argv[1:3]; PART = sys.argv[3:]; SR = 32000
def rec(i, a=0., b=None):
    c = ["ffmpeg", "-v", "error", "-ss", str(a)] + (["-t", str(b - a)] if b else []) + ["-i", f"{SRC}/{i}.ogg", "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"]
    x = np.frombuffer(subprocess.run(c, capture_output=True, check=True).stdout, np.float32).astype(float); return x - x.mean()
rms = lambda x: np.sqrt((x ** 2).mean()) + 1e-9
def filt(x, g): return np.fft.irfft(np.fft.rfft(x) * g(np.fft.rfftfreq(len(x), 1 / SR)), len(x))
def band(x, lo, hi=15500): return filt(x, lambda f: 1 / np.sqrt(1 + (lo / np.maximum(f, .1)) ** 8) / np.sqrt(1 + (f / hi) ** 8))
def speed(x, r):   # Plays r times faster (pitch and tempo).
    if r > 1: x = filt(x, lambda f: (f < SR / 2 / r * .97).astype(float))
    return np.interp(np.arange(0, len(x) - 1, r), np.arange(len(x)), x)
def loop(x, fade=.25, search=0.):
    """Closes a loop by cross-fading its tail over its head, at the length where the two match best."""
    k = int(fade * SR); best = len(x) - k
    if search:
        h = x[:k]; s = [(np.dot(h, x[p:p + k]) / rms(x[p:p + k]), p) for p in range(len(x) - k - int(search * SR), len(x) - k, 2)]; best = max(s)[1]
        a = np.linspace(0, 1, k); y = x[:best].copy(); y[:k] = x[:k] * a + x[best:best + k] * (1 - a); return y
    a = np.linspace(0, np.pi / 2, k); y = x[:best].copy(); y[:k] = x[:k] * np.sin(a) + x[best:best + k] * np.cos(a); return y
def even(x, win=1.5, k=.6):   # Levels out slow loudness changes so a bed does not pump each time it repeats.
    n = int(win * SR); e = np.sqrt(np.maximum(fftconvolve(np.pad(x ** 2, n, "reflect"), np.hanning(n) / np.hanning(n).sum(), "same")[n:-n], 0)); return x * (e.mean() / (e + e.mean() * .1)) ** k
def shot(x, a=.005, z=.15):
    x = x.copy(); n = int(a * SR); m = int(z * SR); x[:n] *= np.linspace(0, 1, n); x[-m:] *= np.linspace(1, 0, m) ** 2; return x
def save(name, x, level, peak=.9):
    """level: loudness in dB RMS. Peaks above the ceiling are rounded off rather than clipped."""
    x = x / rms(x) * 10 ** (level / 20); x = np.where(np.abs(x) > .6, np.sign(x) * (.6 + (peak - .6) * np.tanh((np.abs(x) - .6) / (peak - .6))), x)
    with wave.open(f"{OUT}/{name}.wav", "wb") as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((x * 32767).astype("<i2").tobytes())
    print(f"{name:18s}{len(x)/SR:6.2f}s  rms {20*np.log10(rms(x)):6.1f}  peak {np.abs(x).max():.2f}  seam {abs(x[0]-x[-1]):.3f}")

F = np.geomspace(25, 15000, 120)
def tint(x):   # Smoothed spectrum, in dB, at the frequencies F: the "body" of a sound without its pitch.
    p = np.abs(np.fft.rfft(x * np.hanning(len(x)))) ** 2; c = np.concatenate([[0], np.cumsum(p)]); k = len(x) / SR; w = 2 ** .28
    lo = (F / w * k).astype(int); hi = np.minimum((F * w * k).astype(int) + 1, len(p)); return 10 * np.log10((c[hi] - c[lo]) / (hi - lo) + 1e-12)

def shape(x, want, k=1., lim=18):
    d = want - tint(x); d -= np.average(d, weights=np.exp(-((np.log2(F / 300)) / 2) ** 2)); d = np.clip(d * k, -lim, lim); return filt(x, lambda f: 10 ** (np.interp(np.log(np.maximum(f, 1)), np.log(F), d) / 20))

def motor(src, rpm_src, targets):
    """Speeds a steady idle up to each rpm, then gives it back the pipe and block resonances it had, which do not move with rpm."""
    body = tint(src)
    for name, rpm, bright, pull, lv in targets:
        y = speed(src, rpm / rpm_src); tilt = bright * np.log2(np.maximum(F, 200) / 200); want = body + tilt
        if pull is not None: want = want * .45 + (pull - pull.mean() + body.mean()) * .55
        save(name, loop(shape(y, want)[:int(4.6 * SR)], .3, .22), lv)

def engines():
    # Bus: a parked six-cylinder coach at 602 rpm; the pulling loops take their colour from a bus accelerating away.
    idle = band(rec(453415, 2, 22), 22); pull = tint(rec(831721, 4.2, 6.0))
    motor(idle, 602, [("diesel_650_off", 650, 0, None, -17), ("diesel_950_off", 950, .4, None, -17), ("diesel_1300_off", 1300, .8, None, -17), ("diesel_1700_off", 1700, 1.1, None, -17), ("diesel_2150_off", 2150, 1.4, None, -17),
        ("diesel_950_on", 950, .8, pull, -15), ("diesel_1300_on", 1300, 1.2, pull, -15), ("diesel_1700_on", 1700, 1.5, pull, -15), ("diesel_2150_on", 2150, 1.8, pull, -15)])
    motor(band(rec(450808, 3, 40), 22), 560, [("truck", 1500, 1., pull, -15)])
    motor(band(rec(637884, 1, 30), 20), 1110, [("tractor", 1300, .5, None, -15)])
    x = band(rec(657763, 15, 26), 25); save("bike", loop(speed(x, 1.25)[:int(5 * SR)], .3, .2), -16)
    save("engine_start", shot(band(rec(868287, 0, 3.0), 30), .01, 1.1), -17)

def effects():
    air = band(rec(504865, 0, 1.6), 250); t = np.arange(len(air)) / SR
    save("air_purge", shot(air, .003, .5), -18); save("brake_release_1", shot(speed(air, 1.15)[:int(.75 * SR)] * np.exp(-t[:int(.75 * SR)] / .25), .004, .2), -20)
    save("brake_release_2", shot(speed(air, .92)[:int(.9 * SR)] * np.exp(-t[:int(.9 * SR)] / .22), .004, .3), -20); save("brake_release_3", shot(band(rec(192170, 11.0, 11.9), 500), .01, .3), -20)
    d = lambda a, b: band(rec(520753, a, b), 70)
    save("door_open", shot(np.concatenate([shot(d(1.85, 2.72), .02, .1), shot(d(3.25, 4.65), .01, .3)]), .01, .3), -19)
    save("door_close", shot(np.concatenate([shot(d(1.95, 2.65), .02, .08) * .7, shot(d(4.65, 6.5), .01, .3)]), .01, .3), -20)
    c = band(rec(860718), 1200); e = np.convolve(np.abs(c), np.ones(160) / 160, "same"); on = []
    for i in np.argsort(-e)[::40]:
        if all(abs(i - j) > SR * .15 for j in on) and SR * .5 < i < len(c) - SR: on.append(i)
        if len(on) > 12: break
    on.sort(); full = band(rec(860718), 500)
    for name, i in (("indicator_on", on[2]), ("indicator_off", on[3])): save(name, shot(full[i - 400:i + 3000], .003, .05), -24)
    save("skid", loop(even(band(rec(71739, 5.0, 7.4), 250)), .3), -17); save("crash", shot(rec(332058, 0, .9), .002, .25), -11)
    for k, a in enumerate((.85, 5.35, 20.05)): save(f"creak_{k+1}", shot(band(rec(86234, a, a + .75), 180), .03, .3), -23)
    save("tyre_gravel", loop(even(band(rec(251662, 3, 12), 45)), .6), -16)

    h = band(rec(653001, 1.25, 3.4), 120); save("horn_truck", shot(even(h, .4, .7), .03, .5), -13)

def places():
    save("passengers", loop(even(band(rec(433776, 200, 224), 220, 5000)), 1.5), -21)
    save("wind", loop(even(band(rec(264440, 8, 26), 45)), 1.2), -19)      # Cabin of a bus at highway speed.
    save("station", loop(even(band(rec(564721, 1, 20), 60)), 1.5), -20); save("city", loop(even(band(rec(585731, 35, 80), 60)), 2.), -20)
    save("countryside", loop(band(rec(690626, 15, 50), 120), 2.), -22); save("night", loop(band(rec(502907, 8, 32), 150), 2.), -24); save("sea", loop(rec(852826), 1.5), -20)
    save("rain_roof", loop(even(band(rec(339489, 64, 82), 60)), 1.5), -19); save("rain_out", loop(even(band(rec(470484, 5, 28), 120)), 1.5), -19)

for p in PART or ['engines', 'effects', 'places']: globals()[p]()
