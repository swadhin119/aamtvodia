/* Voice imitation scorer.
 * Compares a player's recording with the meme's original audio and returns 0..100.
 * Features: MFCC (what is said / how it sounds), pitch contour (tone & expression),
 * energy envelope (rhythm), and duration. Timbre differences between people are
 * neutralised by comparing against a time-reversed copy of the original. */
(function (global) {
  'use strict';
  const SR = 16000, WIN = 400, HOP = 160, NFFT = 512, NMEL = 26, NCEP = 13;

  let _ctx = null;
  function ctx() {
    if (!_ctx) _ctx = new (window.AudioContext || window.webkitAudioContext)();
    return _ctx;
  }

  // Parses a WAV file directly (PCM16, PCM8, float32, mu-law) -> mono Float32 at 16 kHz.
  // Avoids the platform audio decoder, which is unreliable inside some Android WebViews.
  function mulaw(b) { b = ~b & 0xff; const s = b & 0x80, e = (b >> 4) & 7, m = b & 0x0f; let x = ((m << 3) + 132) << e; x -= 132; return (s ? -x : x) / 32768; }
  const MU = new Float32Array(256).map((_, i) => mulaw(i));
  function parseWav(ab) {
    const v = new DataView(ab);
    if (ab.byteLength < 44 || v.getUint32(0, false) !== 0x52494646 || v.getUint32(8, false) !== 0x57415645) return null;
    let off = 12, fmt = null, data = null;
    while (off + 8 <= ab.byteLength) {
      const id = v.getUint32(off, false), size = v.getUint32(off + 4, true), body = off + 8;
      if (id === 0x666d7420) fmt = { code: v.getUint16(body, true), ch: v.getUint16(body + 2, true), rate: v.getUint32(body + 4, true), bits: v.getUint16(body + 14, true) };
      else if (id === 0x64617461) { data = { off: body, len: Math.min(size, ab.byteLength - body) }; break; }
      off = body + size + (size & 1);
    }
    if (!fmt || !data) return null;
    const bps = fmt.bits / 8, frames = Math.floor(data.len / (bps * fmt.ch)), out = new Float32Array(frames);
    for (let i = 0; i < frames; i++) {
      let s = 0;
      for (let c = 0; c < fmt.ch; c++) {
        const o = data.off + (i * fmt.ch + c) * bps;
        if (fmt.code === 7) s += MU[v.getUint8(o)];
        else if (fmt.code === 3) s += v.getFloat32(o, true);
        else if (fmt.bits === 16) s += v.getInt16(o, true) / 32768;
        else if (fmt.bits === 8) s += (v.getUint8(o) - 128) / 128;
        else if (fmt.bits === 24) s += ((v.getUint8(o) | (v.getUint8(o + 1) << 8) | (v.getInt8(o + 2) << 16)) / 8388608);
        else if (fmt.bits === 32) s += v.getInt32(o, true) / 2147483648;
      }
      out[i] = s / fmt.ch;
    }
    if (fmt.rate === SR) return out;
    const n = Math.floor(frames * SR / fmt.rate), res = new Float32Array(n), step = fmt.rate / SR;
    for (let i = 0; i < n; i++) { const t = i * step, a = Math.floor(t), b = Math.min(frames - 1, a + 1); res[i] = out[a] + (out[b] - out[a]) * (t - a); }
    return res;
  }

  async function decodeTo16k(arrayBuffer) {
    const direct = parseWav(arrayBuffer);
    if (direct) return direct;
    const buf = await new Promise((res, rej) => {
      const p = ctx().decodeAudioData(arrayBuffer.slice(0), res, rej);
      if (p && p.then) p.then(res, rej);
    });
    const len = Math.max(1, Math.ceil(buf.duration * SR));
    const off = new OfflineAudioContext(1, len, SR);
    const src = off.createBufferSource();
    src.buffer = buf;
    src.connect(off.destination);
    src.start();
    const out = await off.startRendering();
    return out.getChannelData(0).slice();
  }

  // ---------------------------------------------------------------- DSP helpers
  const hamming = new Float32Array(WIN).map((_, i) => 0.54 - 0.46 * Math.cos(2 * Math.PI * i / (WIN - 1)));

  function fft(re, im) {
    const n = re.length;
    for (let i = 1, j = 0; i < n; i++) {
      let bit = n >> 1;
      for (; j & bit; bit >>= 1) j ^= bit;
      j ^= bit;
      if (i < j) { let t = re[i]; re[i] = re[j]; re[j] = t; t = im[i]; im[i] = im[j]; im[j] = t; }
    }
    for (let len = 2; len <= n; len <<= 1) {
      const ang = -2 * Math.PI / len, wr = Math.cos(ang), wi = Math.sin(ang);
      for (let i = 0; i < n; i += len) {
        let cr = 1, ci = 0;
        for (let k = 0; k < len / 2; k++) {
          const a = i + k, b = a + len / 2;
          const tr = re[b] * cr - im[b] * ci, ti = re[b] * ci + im[b] * cr;
          re[b] = re[a] - tr; im[b] = im[a] - ti; re[a] += tr; im[a] += ti;
          const ncr = cr * wr - ci * wi; ci = cr * wi + ci * wr; cr = ncr;
        }
      }
    }
  }

  // mel filterbank; alpha warps the frequency axis (vocal tract length normalisation)
  function makeBank(alpha) {
    const hz2mel = h => 2595 * Math.log10(1 + h / 700), mel2hz = m => 700 * (Math.pow(10, m / 2595) - 1);
    const lo = hz2mel(100), hi = hz2mel(6000), pts = [];
    for (let i = 0; i < NMEL + 2; i++) pts.push(Math.min(NFFT / 2 - 1, Math.floor((NFFT + 1) * mel2hz(lo + (hi - lo) * i / (NMEL + 1)) * alpha / SR)));
    const bank = [];
    for (let m = 1; m <= NMEL; m++) {
      const f = new Float32Array(NFFT / 2 + 1);
      for (let k = pts[m - 1]; k < pts[m]; k++) f[k] = (k - pts[m - 1]) / Math.max(1, pts[m] - pts[m - 1]);
      for (let k = pts[m]; k <= pts[m + 1]; k++) f[k] = (pts[m + 1] - k) / Math.max(1, pts[m + 1] - pts[m]);
      bank.push(f);
    }
    return bank;
  }
  const WARPS = [0.76, 0.84, 0.92, 1.0, 1.09, 1.19, 1.3];
  const BANKS = {};
  const bankFor = a => BANKS[a] || (BANKS[a] = makeBank(a));

  const dct = (() => {
    const d = [];
    for (let c = 1; c <= NCEP; c++) {
      const row = new Float32Array(NMEL);
      for (let m = 0; m < NMEL; m++) row[m] = Math.cos(Math.PI * c * (m + 0.5) / NMEL);
      d.push(row);
    }
    return d;
  })();

  function pitchOf(frame) {
    // normalised autocorrelation, 70..600 Hz
    const minLag = Math.floor(SR / 600), maxLag = Math.floor(SR / 70);
    let e0 = 0;
    for (let i = 0; i < frame.length; i++) e0 += frame[i] * frame[i];
    if (e0 < 1e-6) return 0;
    let best = 0, bestLag = 0;
    for (let lag = minLag; lag <= maxLag && lag < frame.length - 20; lag++) {
      let s = 0, e1 = 0;
      for (let i = 0; i + lag < frame.length; i++) { s += frame[i] * frame[i + lag]; e1 += frame[i + lag] * frame[i + lag]; }
      const r = s / Math.sqrt(e0 * e1 + 1e-9);
      if (r > best) { best = r; bestLag = lag; }
    }
    return best > 0.45 ? SR / bestLag : 0;
  }

  function features(x) {
    // pre-emphasis copy
    const y = new Float32Array(x.length);
    y[0] = x[0];
    for (let i = 1; i < x.length; i++) y[i] = x[i] - 0.95 * x[i - 1];
    const nFrames = Math.max(0, Math.floor((x.length - WIN) / HOP) + 1);
    const pows = [], energy = new Float32Array(nFrames), pitch = new Float32Array(nFrames);
    const re = new Float32Array(NFFT), im = new Float32Array(NFFT), pf = new Float32Array(640);
    for (let f = 0; f < nFrames; f++) {
      const o = f * HOP;
      re.fill(0); im.fill(0);
      let e = 0;
      for (let i = 0; i < WIN; i++) { re[i] = y[o + i] * hamming[i]; e += x[o + i] * x[o + i]; }
      energy[f] = 10 * Math.log10(e / WIN + 1e-10);
      fft(re, im);
      const pow = new Float32Array(NFFT / 2 + 1);
      for (let k = 0; k <= NFFT / 2; k++) pow[k] = re[k] * re[k] + im[k] * im[k];
      pows.push(pow);
      if (f % 2 === 0) { // pitch every other frame (cost), 40 ms window
        const len = Math.min(pf.length, x.length - o);
        for (let i = 0; i < len; i++) pf[i] = x[o + i];
        pitch[f] = pitchOf(pf.subarray(0, len));
      } else pitch[f] = -1;
    }
    for (let f = 1; f < nFrames; f += 2) pitch[f] = pitch[f - 1];
    return { pows, energy, pitch };
  }

  function mfccOf(pows, alpha) {
    const bank = bankFor(alpha);
    return pows.map(pow => {
      const logmel = new Float32Array(NMEL);
      for (let m = 0; m < NMEL; m++) {
        let s = 0; const fb = bank[m];
        for (let k = 0; k <= NFFT / 2; k++) if (fb[k]) s += fb[k] * pow[k];
        logmel[m] = Math.log(s + 1e-8);
      }
      const c = new Float32Array(NCEP);
      for (let i = 0; i < NCEP; i++) { let s = 0; for (let m = 0; m < NMEL; m++) s += dct[i][m] * logmel[m]; c[i] = s * (1 + 6 * Math.sin(Math.PI * (i + 1) / 22)); }
      return c;
    });
  }

  function activeRange(energy) {
    let max = -200;
    for (const e of energy) if (e > max) max = e;
    const thr = Math.max(max - 32, -58);
    let a = -1, b = -1, active = 0;
    for (let i = 0; i < energy.length; i++) if (energy[i] > thr) { if (a < 0) a = i; b = i; active++; }
    return { a: Math.max(0, a - 3), b: Math.min(energy.length - 1, b + 3), active, max };
  }

  function sliceFeat(F, a, b) {
    return { pows: F.pows.slice(a, b + 1), energy: F.energy.slice(a, b + 1), pitch: F.pitch.slice(a, b + 1) };
  }

  function cmvn(mfcc) {
    const n = mfcc.length, mean = new Float32Array(NCEP), sd = new Float32Array(NCEP);
    for (const c of mfcc) for (let i = 0; i < NCEP; i++) mean[i] += c[i] / n;
    for (const c of mfcc) for (let i = 0; i < NCEP; i++) sd[i] += (c[i] - mean[i]) ** 2 / n;
    for (let i = 0; i < NCEP; i++) sd[i] = Math.sqrt(sd[i]) + 1e-6;
    return mfcc.map(c => c.map((v, i) => (v - mean[i]) / sd[i]));
  }

  function downsample(arr, step) {
    const out = [];
    for (let i = 0; i < arr.length; i += step) out.push(arr[i]);
    return out;
  }

  // DTW over feature sequences; returns mean cost along best path and the path.
  function dtw(A, B, distFn) {
    const n = A.length, m = B.length, INF = 1e18;
    const band = Math.max(Math.abs(n - m) + 5, Math.floor(Math.max(n, m) * 0.35));
    const D = new Float64Array((n + 1) * (m + 1)).fill(INF);
    const L = new Uint16Array((n + 1) * (m + 1));
    D[0] = 0;
    for (let i = 1; i <= n; i++) {
      const jc = Math.round(i * m / n);
      const j0 = Math.max(1, jc - band), j1 = Math.min(m, jc + band);
      for (let j = j0; j <= j1; j++) {
        const d = distFn(A[i - 1], B[j - 1]);
        const k = i * (m + 1) + j;
        const a = D[k - m - 2], b = D[k - m - 1], c = D[k - 1];
        let best = a, len = L[k - m - 2];
        if (b < best) { best = b; len = L[k - m - 1]; }
        if (c < best) { best = c; len = L[k - 1]; }
        D[k] = best + d; L[k] = len + 1;
      }
    }
    const k = n * (m + 1) + m;
    if (D[k] >= INF) return { cost: 99, path: [] };
    // backtrack
    const path = [];
    let i = n, j = m;
    while (i > 0 && j > 0) {
      path.push([i - 1, j - 1]);
      const a = D[(i - 1) * (m + 1) + j - 1], b = D[(i - 1) * (m + 1) + j], c = D[i * (m + 1) + j - 1];
      if (a <= b && a <= c) { i--; j--; } else if (b <= c) i--; else j--;
    }
    path.reverse();
    return { cost: D[k] / L[k], path };
  }

  const euclid = (a, b) => { let s = 0; for (let i = 0; i < a.length; i++) s += (a[i] - b[i]) ** 2; return Math.sqrt(s); };

  function corr(xs, ys) {
    const n = xs.length;
    if (n < 4) return 0;
    let mx = 0, my = 0;
    for (let i = 0; i < n; i++) { mx += xs[i]; my += ys[i]; }
    mx /= n; my /= n;
    let sxy = 0, sx = 0, sy = 0;
    for (let i = 0; i < n; i++) { const a = xs[i] - mx, b = ys[i] - my; sxy += a * b; sx += a * a; sy += b * b; }
    return sx < 1e-9 || sy < 1e-9 ? 0 : sxy / Math.sqrt(sx * sy);
  }

  function semitones(pitch) {
    const voiced = Array.from(pitch).filter(p => p > 0).sort((a, b) => a - b);
    if (voiced.length < 5) return null;
    const med = voiced[voiced.length >> 1];
    return Array.from(pitch).map(p => p > 0 ? 12 * Math.log2(p / med) : NaN);
  }

  function resampleLin(arr, n) {
    const out = new Float32Array(n);
    for (let i = 0; i < n; i++) {
      const t = i * (arr.length - 1) / Math.max(1, n - 1), a = Math.floor(t), b = Math.min(arr.length - 1, a + 1);
      out[i] = arr[a] + (arr[b] - arr[a]) * (t - a);
    }
    return out;
  }

  const clamp01 = v => Math.max(0, Math.min(1, v));

  function prepare(samples, warps) {
    const F = features(samples);
    const r = activeRange(F.energy);
    if (r.a < 0 || r.active < 15) return { silent: true, maxDb: r.max };
    const S = sliceFeat(F, r.a, r.b);
    S.warped = {};
    for (const a of (warps || [1.0])) S.warped[a] = downsample(cmvn(mfccOf(S.pows, a)), 2);
    S.norm = S.warped[1.0] || S.warped[(warps || [1.0])[0]];
    S.pows = null;
    S.semi = semitones(S.pitch);
    S.voicedRatio = Array.from(S.pitch).filter(p => p > 0).length / S.pitch.length;
    S.silent = false;
    S.maxDb = r.max;
    S.frames = S.energy.length;
    return S;
  }

  /** Returns {score 0..100, parts:{voice,tone,rhythm,timing}} */
  function compare(O, R) {
    if (!R || R.silent || R.maxDb < -52) return { score: 0, silent: true, parts: { voice: 0, tone: 0, rhythm: 0, timing: 0 } };
    if (!O || O.silent) return { score: 50, parts: { voice: 50, tone: 50, rhythm: 50, timing: 50 } };

    // 1) spectral / phonetic similarity, timbre-neutralised by a reversed baseline
    // try every vocal-tract warp of the recording, keep the best match
    const Orev = O.norm.slice().reverse();
    let fwd = null, ratio = 9;
    for (const a of Object.keys(R.warped)) {
      const f = dtw(R.warped[a], O.norm, euclid), rv = dtw(R.warped[a], Orev, euclid);
      const q = f.cost / Math.max(1e-6, rv.cost);
      if (q < ratio) { ratio = q; fwd = f; }
    }
    const voice = clamp01((0.965 - ratio) / 0.17) * 0.85 + clamp01((4.6 - fwd.cost) / 2.0) * 0.15;

    // 2) pitch contour along the DTW path
    let tone = 0.3;
    if (O.semi && R.semi) {
      const xs = [], ys = [];
      for (const [i, j] of fwd.path) {
        const a = R.semi[i * 2], b = O.semi[j * 2];
        if (!isNaN(a) && !isNaN(b)) { xs.push(a); ys.push(b); }
      }
      const c = corr(xs, ys);
      const coverage = xs.length / Math.max(1, fwd.path.length);
      tone = clamp01((c + 0.1) / 0.85) * clamp01(coverage / 0.25);
    } else if (!O.semi && !R.semi) tone = 0.7;
    else tone = 0.15;

    // 3) rhythm: loudness envelope after linear time-normalisation
    const N = 60;
    const rhythm = clamp01((corr(resampleLin(R.energy, N), resampleLin(O.energy, N)) + 0.05) / 0.8);

    // 4) timing: how close the length is
    const lr = Math.abs(Math.log(R.frames / O.frames));
    const timing = clamp01(1 - lr / 0.9);

    let s = 0.42 * voice + 0.23 * tone + 0.2 * rhythm + 0.15 * timing;
    if (O.voicedRatio > 0.25) s *= clamp01(R.voicedRatio / 0.35) * 0.7 + 0.3; // noise / whisper only
    s *= 0.5 + 0.5 * clamp01(voice / 0.3);                                    // dialogue must match
    const score = Math.round(100 * clamp01(Math.pow(s, 0.85)));
    return {
      score, raw: { ratio: +ratio.toFixed(3), cost: +fwd.cost.toFixed(2), v: Math.round(voice*100) },
      parts: {
        voice: Math.round(voice * 100), tone: Math.round(tone * 100),
        rhythm: Math.round(rhythm * 100), timing: Math.round(timing * 100)
      }
    };
  }

  const memeCache = {};
  // url may be the meme's .wav; falls back to decoding the .mp4 if the wav is missing
  async function memeFeatures(url) {
    if (!memeCache[url]) {
      memeCache[url] = (async () => {
        let ab;
        try { const r = await fetch(url); if (!r.ok) throw new Error('http ' + r.status); ab = await r.arrayBuffer(); }
        catch (e) { ab = await (await fetch(url.replace(/\.wav$/, '.mp4'))).arrayBuffer(); }
        return prepare(await decodeTo16k(ab));
      })();
      memeCache[url].catch(() => { delete memeCache[url]; }); // never cache a failure
    }
    return memeCache[url];
  }

  async function scoreClip(memeUrl, recArrayBuffer) {
    const rec = await decodeTo16k(recArrayBuffer);
    let peak = 0; for (let i = 0; i < rec.length; i++) { const a = Math.abs(rec[i]); if (a > peak) peak = a; }
    let O = null;
    try { O = await memeFeatures(memeUrl); } catch (e) { console.error('meme audio', e); }
    let res;
    if (peak < 0.004) res = { score: 0, silent: true, parts: { voice: 0, tone: 0, rhythm: 0, timing: 0 } };
    else {
      // quiet phone mics: boost so the loudest part is near full scale
      const g = Math.min(40, 0.8 / peak);
      if (g > 1.05) for (let i = 0; i < rec.length; i++) rec[i] *= g;
      res = compare(O, prepare(rec, WARPS));
    }
    res.peak = peak; res.secs = rec.length / SR; res.memeOk = !!O;
    return res;
  }

  global.Scorer = { scoreClip, memeFeatures, decodeTo16k, parseWav, prepare, compare, ctx, MU };
})(window);
