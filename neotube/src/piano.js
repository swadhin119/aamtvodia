// PianoSense — live note detection display, PC-keyboard key guide, song-key detection,
// tuner, falling-note roll, note sheet and a playable Web Audio piano.
(function () {
  const NAMES = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
  const SARGAM = ['Sa', 're', 'Re', 'ga', 'Ga', 'ma', 'Ma', 'Pa', 'dha', 'Dha', 'ni', 'Ni'];
  const isBlack = m => [1, 3, 6, 8, 10].includes(m % 12);
  const nameOf = m => NAMES[m % 12] + (Math.floor(m / 12) - 1);
  // Virtual-piano layout (physical key codes → semitone offset from the base octave)
  const PC_MAP = {
    KeyZ: 0, KeyS: 1, KeyX: 2, KeyD: 3, KeyC: 4, KeyV: 5, KeyG: 6, KeyB: 7, KeyH: 8, KeyN: 9, KeyJ: 10, KeyM: 11, Comma: 12,
    KeyQ: 12, Digit2: 13, KeyW: 14, Digit3: 15, KeyE: 16, KeyR: 17, Digit5: 18, KeyT: 19, Digit6: 20, KeyY: 21, Digit7: 22, KeyU: 23,
    KeyI: 24, Digit9: 25, KeyO: 26, Digit0: 27, KeyP: 28
  };
  const CODE_LABEL = c => c.replace('Key', '').replace('Digit', '').replace('Comma', ',');
  const RANGES = { 49: [36, 84], 61: [36, 96], 88: [21, 108] };
  // Krumhansl-Kessler key profiles
  const MAJ = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88];
  const MIN = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17];

  class PianoSense {
    constructor(opts) {
      this.opts = opts; // { onSettings(patch), toast(msg) }
      this.keysCanvas = document.getElementById('p-keys');
      this.rollCanvas = document.getElementById('p-roll');
      this.sheet = document.getElementById('p-sheet');
      this.base = 60; // PC keyboard lower row starts at C4
      this.labels = 'both'; this.range = 61; this.instrument = 'grand'; this.volume = 0.7;
      this.detected = new Map(); // midi -> velocity (0..1)
      this.userDown = new Map(); // midi -> voice
      this.segments = []; // roll: {m, t0, t1, user}
      this.openSeg = new Map();
      this.chromaAcc = new Array(12).fill(0);
      this.key = null; this.showScale = false;
      this.lastDominant = null; this.sheetNotes = [];
      this.score = 0; this.combo = 0;
      this.open = false; this.ctx = null;
      this.keyNames = {};          // midi -> custom name given by the user
      this.echo = false; this.echoVoices = new Map(); // piano plays the detected notes live
      this.rec = null;             // recording of the song's notes
      this.player = null;          // saved-song playback / practice
      this.easy = true;            // Easy mode: 2 big octaves, melody only, big PRESS display
      this.pops = []; this.sparks = []; this.hud = null; this.lastHud = '';
      this.bindUI();
      new ResizeObserver(() => this.layout()).observe(this.keysCanvas.parentElement);
      new ResizeObserver(() => this.layout()).observe(this.rollCanvas.parentElement);
      requestAnimationFrame(t => this.loop(t));
    }

    applySettings(p) {
      this.labels = p.labels || 'both'; this.range = +p.range || 61; this.instrument = p.instrument || 'grand';
      this.volume = (p.volume ?? 70) / 100;
      document.getElementById('p-labels').value = this.labels;
      document.getElementById('p-range').value = String(this.range);
      document.getElementById('p-inst').value = this.instrument;
      document.getElementById('p-sens').value = p.sensitivity ?? 55;
      document.getElementById('p-vol').value = p.volume ?? 70;
      this.keyNames = { ...(p.keyNames || {}) };
      this.echo = !!p.echo; document.getElementById('p-echo').classList.toggle('on', this.echo);
      this.easy = p.easy !== false; this.syncEasyUI();
      this.layout();
    }

    bindUI() {
      const save = () => this.opts.onSettings({ piano: {
        labels: this.labels, range: this.range, instrument: this.instrument,
        sensitivity: +document.getElementById('p-sens').value, volume: Math.round(this.volume * 100), echo: this.echo, easy: this.easy } });
      this.saveSettings = save;
      document.getElementById('p-labels').onchange = e => { this.labels = e.target.value; save(); };
      document.getElementById('p-range').onchange = e => { this.range = +e.target.value; this.layout(); save(); };
      document.getElementById('p-inst').onchange = e => { this.instrument = e.target.value; save(); this.preview(); };
      document.getElementById('p-sens').oninput = e => { this.opts.onSensitivity(+e.target.value); save(); };
      document.getElementById('p-vol').oninput = e => { this.volume = +e.target.value / 100; save(); };
      document.getElementById('p-scale').onclick = e => { this.showScale = !this.showScale; e.target.classList.toggle('on', this.showScale); };
      document.getElementById('p-clear').onclick = () => { this.sheetNotes = []; this.sheet.innerHTML = ''; this.segments = []; this.chromaAcc.fill(0); this.key = null; this.score = 0; this.updateScore(); document.getElementById('p-key').textContent = 'listening…'; };
      document.getElementById('p-copy').onclick = () => {
        const txt = this.sheetNotes.map(n => `${nameOf(n)}${this.pcKey(n) ? '(' + this.pcKey(n) + ')' : ''}`).join(' ');
        navigator.clipboard.writeText(txt || '').then(() => this.opts.toast(txt ? 'Notes copied — paste them anywhere to practise' : 'No notes detected yet'));
      };

      document.getElementById('p-echo').onclick = e => {
        this.echo = !this.echo; e.target.classList.toggle('on', this.echo); save();
        if (!this.echo) [...this.echoVoices.keys()].forEach(m => this.echoOff(m));
        this.opts.toast(this.echo ? 'Echo on — the piano now plays along with the song' : 'Echo off');
      };
      document.getElementById('p-easy').onclick = () => { this.setEasy(!this.easy); save(); };
      document.getElementById('p-rec').onclick = () => this.rec ? this.stopRec() : this.startRec();
      document.getElementById('p-songs').onclick = () => this.popOpen === 'songs' ? this.closePop() : this.showSongs();
      document.getElementById('pl-pause').onclick = () => this.pauseSong();
      document.getElementById('pl-stop').onclick = () => this.stopSong();
      document.getElementById('pl-speed').onchange = e => { if (this.player) this.player.speed = +e.target.value; };
      this.keysCanvas.addEventListener('contextmenu', e => {
        e.preventDefault(); const r = this.keysCanvas.getBoundingClientRect(); const m = this.hit(e.clientX - r.left, e.clientY - r.top);
        if (m != null) this.renameKey(m, e.clientX);
      });

      // Mouse play
      const kc = this.keysCanvas;
      let mouseNote = null;
      const at = e => { const r = kc.getBoundingClientRect(); return this.hit(e.clientX - r.left, e.clientY - r.top); };
      kc.addEventListener('pointerdown', e => { kc.setPointerCapture(e.pointerId); mouseNote = at(e); if (mouseNote != null) this.noteOn(mouseNote); });
      kc.addEventListener('pointermove', e => { if (mouseNote == null) return; const m = at(e); if (m !== mouseNote) { this.noteOff(mouseNote); mouseNote = m; if (m != null) this.noteOn(m); } });
      const up = () => { if (mouseNote != null) this.noteOff(mouseNote); mouseNote = null; };
      kc.addEventListener('pointerup', up); kc.addEventListener('pointercancel', up);

      // PC keyboard play (also fed from the YouTube page via key())
      window.addEventListener('keydown', e => {
        if (e.ctrlKey || e.metaKey || e.altKey || /INPUT|SELECT|TEXTAREA/.test(document.activeElement.tagName)) return;
        if (this.key_(e.code, true, e.repeat)) e.preventDefault();
      });
      window.addEventListener('keyup', e => this.key_(e.code, false));
      window.addEventListener('blur', () => [...this.userDown.keys()].forEach(m => this.noteOff(m)));
    }

    setEasy(v) {
      this.easy = !!v; this.syncEasyUI();
      // Easy needs room for the big "PRESS" HUD: grow the dock if it is small
      const root = document.documentElement, cur = parseFloat(getComputedStyle(root).getPropertyValue('--piano-h')) || 300;
      if (this.easy && cur < 380) root.style.setProperty('--piano-h', Math.round(Math.min(420, Math.max(cur, innerHeight * 0.46))) + 'px');
      this.layout();
      if (this.opts.onSettings) this.opts.onSettings({ piano: { easy: this.easy } });
    }
    syncEasyUI() {
      const b = document.getElementById('p-easy'); if (b) { b.classList.toggle('on', this.easy); b.textContent = this.easy ? '✨ Easy ON' : '✨ Easy'; }
      document.getElementById('piano').classList.toggle('easy', this.easy);
    }
    // bring any note into the visible / PC-keyboard window (Easy mode)
    fold(m) { if (!this.easy) return m; while (m < this.base) m += 12; while (m > this.base + 23) m -= 12; return m; }
    key_(code, down, repeat) {
      if (!this.open) return false;
      if (code === 'ArrowLeft' || code === 'ArrowRight') { if (down) this.shiftOctave(code === 'ArrowRight' ? 12 : -12); return true; }
      if (!(code in PC_MAP)) return false;
      if (down) { if (!repeat) this.noteOn(this.base + PC_MAP[code]); } else this.noteOff(this.base + PC_MAP[code]);
      return true;
    }
    shiftOctave(d) {
      const [lo, hi] = RANGES[this.range];
      this.base = Math.max(lo - (lo % 12), Math.min(hi - 24, this.base + d));
      document.getElementById('p-oct').textContent = `${nameOf(this.base)}–${nameOf(this.base + 23)}`;
      if (this.easy && this.geo) this.layout();
    }
    pcKey(m) {
      const off = m - this.base;
      const code = Object.keys(PC_MAP).find(c => PC_MAP[c] === off && c !== 'Comma');
      return code ? CODE_LABEL(code) : null;
    }
    label(m) {
      const tonic = this.key ? this.key.tonic : 0;
      const w = nameOf(m), s = SARGAM[(m - tonic + 120) % 12];
      return this.labels === 'western' ? w : this.labels === 'sargam' ? s : this.labels === 'keys' ? '' : w + ' ' + s;
    }

    show(v) { this.open = v; document.getElementById('piano').classList.toggle('hidden', !v); document.body.classList.toggle('piano-open', v); if (v) { this.layout(); this.shiftOctave(0); } }

    // ---------- geometry ----------
    layout() {
      const dpr = window.devicePixelRatio || 1;
      for (const c of [this.keysCanvas, this.rollCanvas]) {
        const r = c.parentElement.getBoundingClientRect();
        c.width = Math.max(1, Math.round(r.width * dpr)); c.height = Math.max(1, Math.round(r.height * dpr));
        c.style.width = r.width + 'px'; c.style.height = r.height + 'px';
      }
      const [lo, hi] = this.easy ? [this.base, this.base + 24] : RANGES[this.range];
      this.lo = lo; this.hi = hi;
      const W = this.keysCanvas.width / dpr;
      const whites = []; for (let m = lo; m <= hi; m++) if (!isBlack(m)) whites.push(m);
      const ww = W / whites.length;
      this.geo = new Map();
      whites.forEach((m, i) => this.geo.set(m, { x: i * ww, w: ww, black: false }));
      for (let m = lo; m <= hi; m++) if (isBlack(m)) { const prev = this.geo.get(m - 1); if (prev) this.geo.set(m, { x: prev.x + ww - ww * 0.31, w: ww * 0.62, black: true }); }
      this.ww = ww; this.dpr = dpr;
    }
    hit(x, y) {
      const H = this.keysCanvas.height / this.dpr;
      for (const [m, g] of this.geo) if (g.black && x >= g.x && x <= g.x + g.w && y <= H * 0.62) return m;
      for (const [m, g] of this.geo) if (!g.black && x >= g.x && x <= g.x + g.w) return m;
      return null;
    }

    // ---------- detection input ----------
    onFrame(f) {
      const now = performance.now();
      let notes = f.notes || [];
      if (this.easy) { const top = f.pitch ? f.pitch.midi : (notes[0] && notes[0].m); notes = top != null ? [{ m: this.fold(top), v: 1 }] : []; }
      const next = new Map(notes.map(n => [n.m, n.v]));
      const pianoEl = document.getElementById('piano'); pianoEl.style.setProperty('--pulse', (f.energy || 0).toFixed(2));
      if (f.beat) { pianoEl.classList.remove('beat'); void pianoEl.offsetWidth; pianoEl.classList.add('beat'); }
      // roll segments
      for (const [m] of next) if (!this.openSeg.has(m)) {
        const s = { m, t0: now, t1: null }; this.segments.push(s); this.openSeg.set(m, s);
        this.recOn(m, 'song'); if (this.echo && !this.player) this.echoOn(m, next.get(m));
      }
      for (const [m, s] of this.openSeg) if (!next.has(m)) { s.t1 = now; this.openSeg.delete(m); this.recOff(m, 'song'); this.echoOff(m); }
      this.detected = next;

      // dominant note + PC key guide
      const noteEl = document.getElementById('p-note'), pressEl = document.getElementById('p-press');
      if (f.pitch) {
        const m = this.fold(f.pitch.midi);
        noteEl.textContent = `${nameOf(m)} · ${f.pitch.hz}Hz`;
        if (!this.player) { const k = this.pcKey(m); pressEl.textContent = (k ? k : (m < this.base ? '← shift' : 'shift →')) + (this.keyNames[m] ? ' · ' + this.keyNames[m] : ''); }
        document.getElementById('p-cents').textContent = (f.pitch.cents > 0 ? '+' : '') + f.pitch.cents + '¢';
        document.getElementById('p-needle').style.left = (50 + f.pitch.cents) + '%';
        if (m !== this.lastDominant) this.pushSheet(m);
        this.lastDominant = m;
      } else if (!f.notes || !f.notes.length) { this.lastDominant = null; }

      // key detection (exponential accumulation of chroma)
      if (f.chroma && f.energy > 0.02) {
        for (let i = 0; i < 12; i++) this.chromaAcc[i] = this.chromaAcc[i] * 0.995 + f.chroma[i];
        if (!this._kt || now - this._kt > 700) { this._kt = now; this.detectKey(); }
      }
    }
    pushSheet(m) {
      this.sheetNotes.push(m); if (this.sheetNotes.length > 400) this.sheetNotes.shift();
      const el = document.createElement('span'); el.className = 'n new';
      const k = this.pcKey(m);
      el.textContent = (this.keyNames[m] ? this.keyNames[m] + ' ' : '') + nameOf(m);
      if (k) { const b = document.createElement('b'); b.textContent = k; el.appendChild(b); }
      this.sheet.querySelectorAll('.new').forEach(n => n.classList.remove('new'));
      this.sheet.appendChild(el);
      while (this.sheet.children.length > 60) this.sheet.firstChild.remove();
      this.sheet.scrollLeft = this.sheet.scrollWidth;
    }
    detectKey() {
      const c = this.chromaAcc; const sum = c.reduce((a, b) => a + b, 0); if (sum < 1) return;
      const corr = (prof, t) => {
        const xs = c.map((_, i) => c[(i + t) % 12]); const mx = xs.reduce((a, b) => a + b) / 12, mp = prof.reduce((a, b) => a + b) / 12;
        let n = 0, dx = 0, dp = 0; for (let i = 0; i < 12; i++) { n += (xs[i] - mx) * (prof[i] - mp); dx += (xs[i] - mx) ** 2; dp += (prof[i] - mp) ** 2; }
        return n / Math.sqrt(dx * dp || 1);
      };
      let best = { r: -2 };
      for (let t = 0; t < 12; t++) { const a = corr(MAJ, t), b = corr(MIN, t); if (a > best.r) best = { r: a, tonic: t, minor: false }; if (b > best.r) best = { r: b, tonic: t, minor: true }; }
      this.key = best;
      document.getElementById('p-key').textContent = `${NAMES[best.tonic]} ${best.minor ? 'minor' : 'major'}  (Sa=${NAMES[best.tonic]})`;
    }
    inScale(m) {
      if (!this.key) return true;
      const steps = this.key.minor ? [0, 2, 3, 5, 7, 8, 10] : [0, 2, 4, 5, 7, 9, 11];
      return steps.includes((m - this.key.tonic + 120) % 12);
    }

    // ---------- synth ----------
    audio() {
      if (!this.ctx) {
        this.ctx = new AudioContext();
        this.master = this.ctx.createGain(); this.master.gain.value = 0.9;
        const comp = this.ctx.createDynamicsCompressor(); comp.threshold.value = -14;
        // small convolution-free "room": feedback delay
        const d = this.ctx.createDelay(); d.delayTime.value = 0.09; const fb = this.ctx.createGain(); fb.gain.value = 0.22; const wet = this.ctx.createGain(); wet.gain.value = 0.18;
        this.master.connect(comp); this.master.connect(d); d.connect(fb); fb.connect(d); d.connect(wet); wet.connect(comp);
        comp.connect(this.ctx.destination);
      }
      if (this.ctx.state !== 'running') this.ctx.resume();
      return this.ctx;
    }
    voice(m, gainMul = 1) {
      const ctx = this.audio(), t = ctx.currentTime, f = 440 * Math.pow(2, (m - 69) / 12);
      const out = ctx.createGain(); out.gain.value = 0; out.connect(this.master);
      const v = this.volume * gainMul * (m < 48 ? 0.5 : 0.36);
      const oscs = [];
      const osc = (type, freq, gain, det = 0) => { const o = ctx.createOscillator(); o.type = type; o.frequency.value = freq; o.detune.value = det; const g = ctx.createGain(); g.gain.value = gain; o.connect(g); oscs.push(o); return g; };
      let sustain = false;
      if (this.instrument === 'grand') {
        const lp = ctx.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.setValueAtTime(Math.min(12000, f * 9), t); lp.frequency.exponentialRampToValueAtTime(Math.max(400, f * 2), t + 1.6);
        [osc('triangle', f, 0.9, -3), osc('sine', f * 2, 0.25, 4), osc('sine', f * 3, 0.08)].forEach(g => g.connect(lp)); lp.connect(out);
        out.gain.setValueAtTime(0, t); out.gain.linearRampToValueAtTime(v, t + 0.006); out.gain.exponentialRampToValueAtTime(v * 0.25, t + 1.2); out.gain.exponentialRampToValueAtTime(0.0005, t + 4);
      } else if (this.instrument === 'epiano') {
        const car = ctx.createOscillator(); car.frequency.value = f; const mod = ctx.createOscillator(); mod.frequency.value = f * 1; const mg = ctx.createGain();
        mg.gain.setValueAtTime(f * 2.2, t); mg.gain.exponentialRampToValueAtTime(f * 0.1, t + 1.0); mod.connect(mg); mg.connect(car.frequency); car.connect(out); oscs.push(car, mod);
        out.gain.setValueAtTime(0, t); out.gain.linearRampToValueAtTime(v, t + 0.004); out.gain.exponentialRampToValueAtTime(0.0005, t + 3);
      } else if (this.instrument === 'synth') {
        const lp = ctx.createBiquadFilter(); lp.type = 'lowpass'; lp.Q.value = 6; lp.frequency.setValueAtTime(f * 12, t); lp.frequency.exponentialRampToValueAtTime(f * 2.5, t + 0.4);
        [osc('sawtooth', f, 0.35, -9), osc('sawtooth', f, 0.35, 9), osc('square', f / 2, 0.15)].forEach(g => g.connect(lp)); lp.connect(out);
        out.gain.setValueAtTime(0, t); out.gain.linearRampToValueAtTime(v * 0.8, t + 0.02); out.gain.linearRampToValueAtTime(v * 0.55, t + 0.3); sustain = true;
      } else {
        [1, 2, 3, 4, 6].forEach((h, i) => osc('sine', f * h, [0.6, 0.4, 0.25, 0.18, 0.1][i]).connect(out));
        out.gain.setValueAtTime(0, t); out.gain.linearRampToValueAtTime(v * 0.6, t + 0.03); sustain = true;
      }
      oscs.forEach(o => o.start(t));
      return { out, oscs, sustain };
    }
    preview() { this.noteOn(this.base + 7); setTimeout(() => this.noteOff(this.base + 7), 350); }
    noteOn(m) {
      if (this.userDown.has(m)) return;
      const vc = this.voice(m); this.userDown.set(m, vc);
      const s = { m, t0: performance.now(), t1: null, user: true }; this.segments.push(s); vc.seg = s;
      this.recOn(m, 'you');
      const P = this.player;
      if (P && P.mode === 'practice') { this.practiceHit(m); return; }
      // play-along scoring: does it match what the song (or the saved song) is playing right now?
      const target = P ? [...P.active.keys()] : [...this.detected.keys()];
      const hit = target.some(d => d % 12 === m % 12);
      if (target.length) {
        if (hit) { this.combo++; this.score += 10 * Math.min(5, this.combo); this.flash = { m, t: performance.now(), ok: true }; this.celebrate(m, true); }
        else { this.combo = 0; this.flash = { m, t: performance.now(), ok: false }; this.celebrate(m, false); }
        this.updateScore();
      }
    }
    noteOff(m) {
      const vc = this.userDown.get(m); if (!vc) return; this.userDown.delete(m);
      vc.seg.t1 = performance.now();
      this.recOff(m, 'you');
      this.release(vc);
    }
    release(vc) {
      const t = this.ctx.currentTime, rel = vc.sustain ? 0.25 : 0.35;
      vc.out.gain.cancelScheduledValues(t); vc.out.gain.setValueAtTime(Math.max(0.0005, vc.out.gain.value), t); vc.out.gain.exponentialRampToValueAtTime(0.0005, t + rel);
      vc.oscs.forEach(o => o.stop(t + rel + 0.05));
    }

    // ---------- echo: the piano plays what the song plays ----------
    echoOn(m, v = 0.7) {
      if (this.echoVoices.has(m)) return;
      this.echoVoices.set(m, this.voice(m, 0.45 + v * 0.35));
    }
    echoOff(m) { const vc = this.echoVoices.get(m); if (!vc) return; this.echoVoices.delete(m); this.release(vc); }

    // ---------- recording a song's notes ----------
    startRec() {
      if (this.player) this.stopSong();
      this.rec = { t0: performance.now(), notes: [], open: new Map(), title: (this.opts.getTitle && this.opts.getTitle()) || '' };
      const b = document.getElementById('p-rec'); b.classList.add('rec');
      this._recT = setInterval(() => { const s = (performance.now() - this.rec.t0) / 1000; b.textContent = '⏹ ' + fmt(s); if (s > 900) this.stopRec(); }, 250);
      this.opts.toast('Recording — play the song on YouTube (or play yourself). Press ⏹ to stop & save.');
    }
    recOn(m, src) {
      if (!this.rec) return; const k = src + m; if (this.rec.open.has(k)) return;
      const n = { m, t: (performance.now() - this.rec.t0) / 1000, d: 0, src };
      this.rec.open.set(k, n); this.rec.notes.push(n);
    }
    recOff(m, src) {
      if (!this.rec) return; const n = this.rec.open.get(src + m); if (!n) return;
      n.d = (performance.now() - this.rec.t0) / 1000 - n.t; this.rec.open.delete(src + m);
    }
    stopRec() {
      const R = this.rec; if (!R) return;
      clearInterval(this._recT); const b = document.getElementById('p-rec'); b.classList.remove('rec'); b.textContent = '⏺ Rec';
      const end = (performance.now() - R.t0) / 1000;
      for (const n of R.open.values()) n.d = end - n.t;
      this.rec = null;
      let notes = R.notes.filter(n => n.d >= 0.08).sort((a, b) => a.t - b.t);
      if (notes.length < 3) return this.opts.toast('Not enough notes recorded — try a song with clear piano/melody');
      const t0 = notes[0].t;
      notes = notes.map(n => ({ m: n.m, t: +(n.t - t0).toFixed(3), d: +Math.min(n.d, 4).toFixed(3) }));
      const duration = Math.max(...notes.map(n => n.t + n.d));
      this.showForm('Save song', [{ id: 'name', label: 'Song name', value: R.title || 'My song ' + new Date().toLocaleDateString() }], async v => {
        const song = { id: Date.now().toString(36), name: v.name.trim() || 'Untitled', created: Date.now(), source: R.title, notes, duration: +duration.toFixed(2) };
        await window.neo.songs.save(song);
        this.opts.toast(`Saved “${song.name}” — ${notes.length} notes. Open 📚 Songs to play or learn it without the video.`, 4000);
      });
    }

    // ---------- popover helpers ----------
    pop() { return document.getElementById('p-pop'); }
    closePop() { this.pop().classList.add('hidden'); this.popOpen = null; }
    openPop(kind, x) {
      const p = this.pop(); p.replaceChildren(); p.classList.remove('hidden'); this.popOpen = kind;
      if (x != null) { p.style.left = Math.max(8, Math.min(innerWidth - 300, x - 140)) + 'px'; p.style.right = 'auto'; } else { p.style.left = 'auto'; p.style.right = '10px'; }
      return p;
    }
    el(tag, props = {}, ...kids) { const e = document.createElement(tag); Object.assign(e, props); kids.forEach(k => e.append(k)); return e; }
    showForm(title, fields, onOk, extra) {
      const p = this.openPop('form', extra && extra.x);
      p.append(this.el('div', { className: 'pop-title', textContent: title }));
      const inputs = {};
      for (const f of fields) {
        const inp = this.el('input', { value: f.value || '', placeholder: f.placeholder || '', spellcheck: false });
        inputs[f.id] = inp; p.append(this.el('label', { className: 'pop-field' }, this.el('span', { textContent: f.label }), inp));
      }
      const ok = () => { const v = {}; for (const k in inputs) v[k] = inputs[k].value; this.closePop(); onOk(v); };
      const row = this.el('div', { className: 'btn-row' }, this.el('button', { className: 'btn sm', textContent: 'Save', onclick: ok }));
      if (extra && extra.reset) row.append(this.el('button', { className: 'btn ghost sm', textContent: 'Reset', onclick: () => { this.closePop(); extra.reset(); } }));
      row.append(this.el('button', { className: 'btn ghost sm', textContent: 'Cancel', onclick: () => this.closePop() }));
      p.append(row);
      Object.values(inputs).forEach(i => i.addEventListener('keydown', e => { e.stopPropagation(); if (e.key === 'Enter') ok(); if (e.key === 'Escape') this.closePop(); }));
      const first = Object.values(inputs)[0]; if (first) { first.focus(); first.select(); }
    }

    // ---------- custom key names ----------
    renameKey(m, x) {
      this.showForm(`Name for key ${nameOf(m)}${this.pcKey(m) ? '  (PC key ' + this.pcKey(m) + ')' : ''}`,
        [{ id: 'name', label: 'Key name (shown on the key, in the sheet and PRESS)', value: this.keyNames[m] || '', placeholder: 'e.g. Dil, Do, Hook-1' }],
        v => this.setKeyName(m, v.name.trim().slice(0, 12)), { x, reset: () => this.setKeyName(m, '') });
    }
    setKeyName(m, name) {
      if (name) this.keyNames[m] = name; else delete this.keyNames[m];
      this.opts.onSettings({ piano: { keyNames: { [m]: name } } });
    }

    // ---------- saved songs: list / play / learn ----------
    async showSongs() {
      const list = await window.neo.songs.list();
      const p = this.openPop('songs');
      const head = this.el('div', { className: 'pop-title' }, `📚 Your piano songs (${list.length})`);
      const imp = this.el('button', { className: 'btn ghost sm', textContent: 'Import', title: 'Import a song JSON from the clipboard', onclick: () => this.importSong() });
      head.append(imp); p.append(head);
      if (!list.length) p.append(this.el('p', { className: 'hint', textContent: 'No songs yet. Play a song on YouTube, press ⏺ Rec, then ⏹ to save it. After that you can Play it or Learn it here — no video needed.' }));
      const wrap = this.el('div', { className: 'song-list' }); p.append(wrap);
      for (const s of list) {
        const row = this.el('div', { className: 'song' });
        row.append(this.el('div', { className: 'song-info' }, this.el('b', { textContent: s.name }), this.el('small', { textContent: `${fmt(s.duration)} · ${s.notes.length} notes` })));
        const btns = this.el('div', { className: 'song-btns' },
          this.el('button', { className: 'btn sm', textContent: '▶ Play', title: 'Piano plays the song', onclick: () => { this.closePop(); this.startSong(s, 'play'); } }),
          this.el('button', { className: 'btn ghost sm', textContent: '🎓 Learn', title: 'Waits for you to press each key', onclick: () => { this.closePop(); this.startSong(s, 'practice'); } }),
          this.el('button', { className: 'btn ghost sm', textContent: '✎', title: 'Rename', onclick: () => this.showForm('Rename song', [{ id: 'name', label: 'Song name', value: s.name }], async v => { s.name = v.name.trim() || s.name; await window.neo.songs.save(s); this.showSongs(); }) }),
          this.el('button', { className: 'btn ghost sm', textContent: '⧉', title: 'Copy song (share as JSON)', onclick: () => navigator.clipboard.writeText(JSON.stringify({ neotubeSong: 1, ...s })).then(() => this.opts.toast('Song copied — share it, then Import on another PC')) }),
          this.el('button', { className: 'btn ghost sm', textContent: '🗑', title: 'Delete', onclick: async () => { await window.neo.songs.remove(s.id); this.showSongs(); } }));
        row.append(btns); wrap.append(row);
      }
    }
    async importSong() {
      try {
        const j = JSON.parse(await navigator.clipboard.readText());
        if (!Array.isArray(j.notes) || !j.notes.every(n => Number.isFinite(n.m) && Number.isFinite(n.t))) throw 0;
        const notes = j.notes.map(n => ({ m: Math.max(21, Math.min(108, Math.round(n.m))), t: +n.t, d: Math.max(0.05, +n.d || 0.3) }));
        await window.neo.songs.save({ id: Date.now().toString(36), name: String(j.name || 'Imported song').slice(0, 80), created: Date.now(), source: 'import', notes, duration: Math.max(...notes.map(n => n.t + n.d)) });
        this.opts.toast('Song imported'); this.showSongs();
      } catch { this.opts.toast('Clipboard has no NeoTube song — copy one with ⧉ first'); }
    }
    startSong(song, mode) {
      this.stopSong(); if (this.rec) this.stopRec();
      let notes = song.notes.slice().sort((a, b) => a.t - b.t);
      let groups = [];
      for (const n of notes) { const g = groups[groups.length - 1]; if (g && n.t - g.t < 0.07) g.notes.push(n); else groups.push({ t: n.t, notes: [n] }); }
      if (this.easy) {
        // Easy: melody only (highest note of each chord), folded into the two big octaves
        const ms0 = notes.map(n => n.m).sort((a, b) => a - b), med0 = ms0[Math.floor(ms0.length / 2)];
        this.base = 60; this.shiftOctave(Math.floor((med0 - 66) / 12) * 12);
        groups = groups.map(g => { const top = g.notes.reduce((a, b) => (b.m > a.m ? b : a)); return { t: g.t, notes: [{ ...top, m: this.fold(top.m) }] }; });
        notes = groups.map(g => g.notes[0]);
      }
      this.player = { song, notes, groups, gi: 0, need: null, mode, t: -2, speed: +document.getElementById('pl-speed').value || 1, paused: false, idx: 0, active: new Map(), last: performance.now() };
      // move the PC-keyboard window to where most of the song lives
      if (!this.easy) { const ms = notes.map(n => n.m).sort((a, b) => a - b), med = ms[Math.floor(ms.length / 2)]; this.base = 60; this.shiftOctave(Math.floor((med - 66) / 12) * 12); }
      this.layout();
      document.getElementById('pl-name').textContent = song.name;
      document.getElementById('pl-mode').textContent = mode === 'play' ? '▶ PLAY' : '🎓 LEARN';
      document.getElementById('pl-hint').textContent = mode === 'play' ? 'Play along — matching notes score points' : 'Press the glowing key (any octave) to move on';
      document.getElementById('pl-pause').textContent = '⏸';
      document.getElementById('p-player').classList.remove('hidden');
      this.score = 0; this.combo = 0; this.updateScore();
      this.opts.onSongStart && this.opts.onSongStart();
    }
    pauseSong() {
      const P = this.player; if (!P) return; P.paused = !P.paused;
      document.getElementById('pl-pause').textContent = P.paused ? '▶' : '⏸';
      if (P.paused) [...P.active.keys()].forEach(m => this.autoOff(m));
    }
    stopSong(done) {
      const P = this.player; if (!P) return;
      [...P.active.keys()].forEach(m => this.autoOff(m));
      this.player = null; document.getElementById('p-player').classList.add('hidden');
      document.getElementById('p-press').textContent = '—';
      if (done) this.opts.toast(`🎉 “${P.song.name}” finished — score ${this.score}`, 3500);
    }
    autoOn(m, end) {
      const P = this.player; this.autoOff(m);
      P.active.set(m, { vc: P.mode === 'play' ? this.voice(m, 0.9) : null, end });
    }
    autoOff(m) { const P = this.player; const a = P && P.active.get(m); if (!a) return; P.active.delete(m); if (a.vc) this.release(a.vc); }
    pcKeyAny(m) { for (let x = this.base; x < this.base + 24; x++) if (x % 12 === m % 12) return this.pcKey(x); return null; }
    practiceHit(m) {
      const P = this.player, now = performance.now();
      if (!P.need) { this.flash = { m, t: now, ok: false }; return; }
      if (P.need.has(m % 12)) {
        P.need.delete(m % 12); this.flash = { m, t: now, ok: true };
        if (!P.need.size) { this.combo++; this.score += 10 * Math.min(5, this.combo); P.gi++; P.need = null; this.updateScore(); this.celebrate(m, true); }
      } else { this.combo = 0; this.flash = { m, t: now, ok: false }; this.updateScore(); this.celebrate(m, false); }
    }
    tickSong(now) {
      const P = this.player; if (!P) return;
      const dt = Math.min(0.1, (now - P.last) / 1000); P.last = now;
      if (P.paused) return;
      if (P.mode === 'practice') {
        const g = P.groups[P.gi];
        if (!g) return this.stopSong(true);
        const nt = P.t + dt * P.speed;
        if (nt >= g.t) { P.t = g.t; if (!P.need) { P.need = new Set(g.notes.map(n => n.m % 12)); } } else P.t = nt;
        const target = g.notes.map(n => n.m);
        document.getElementById('p-press').textContent = target.map(x => (this.pcKeyAny(x) || nameOf(x)) + (this.keyNames[x] ? '·' + this.keyNames[x] : '')).join(' + ');
        P.target = new Set(target);
      } else {
        P.t += dt * P.speed;
        while (P.idx < P.notes.length && P.notes[P.idx].t <= P.t) { const n = P.notes[P.idx++]; this.autoOn(n.m, n.t + Math.max(0.12, n.d)); }
        for (const [m, a] of P.active) if (P.t >= a.end) this.autoOff(m);
        const cur = [...P.active.keys()];
        if (cur.length) document.getElementById('p-press').textContent = cur.map(x => this.pcKeyAny(x) || nameOf(x)).join(' + ');
        if (P.idx >= P.notes.length && !P.active.size) return this.stopSong(true);
      }
      if (!this._plT || now - this._plT > 250) { this._plT = now; document.getElementById('pl-time').textContent = `${fmt(Math.max(0, P.t))} / ${fmt(P.song.duration)}`; }
    }
    celebrate(m, ok) {
      const k = this.geo && this.geo.get(m); if (!k) return;
      const x = k.x + k.w / 2, now = performance.now();
      const words = this.combo >= 20 ? ['LEGENDARY!', 'GODLIKE!'] : this.combo >= 10 ? ['AMAZING!', 'ON FIRE!'] : this.combo >= 4 ? ['GREAT!', 'NICE!'] : ['PERFECT!', 'GOOD!'];
      this.pops.push({ x, t: now, ok, text: ok ? words[Math.floor(Math.random() * words.length)] + (this.combo > 1 ? ' x' + this.combo : '') : 'MISS' });
      if (ok) for (let i = 0; i < 16; i++) { const a = Math.random() * Math.PI - Math.PI; const sp = 60 + Math.random() * 160; this.sparks.push({ x, y: null, vx: Math.cos(a) * sp, vy: Math.sin(a) * sp, t: now, hue: Math.random() }); }
      if (ok && this.combo > 0 && this.combo % 10 === 0 && this.opts.onCombo) this.opts.onCombo(this.combo);
    }
    // the big "what to press" target used by the HUD and sent to phones
    computeHud() {
      const P = this.player; let target = [];
      if (P && P.mode === 'practice' && P.target) target = [...P.target];
      else if (P) target = [...P.active.keys()];
      else target = [...this.detected.keys()];
      const m = target[0];
      return {
        mode: P ? P.mode : 'live', song: P ? P.song.name : '',
        target, press: m != null ? target.map(x => this.pcKeyAny(x) || '?').join(' + ') : '',
        name: m != null ? target.map(x => this.keyNames[x] || nameOf(x)).join(' + ') : '',
        combo: this.combo, score: this.score
      };
    }
    updateScore() { document.getElementById('p-score').textContent = this.score + (this.combo > 1 ? `  x${Math.min(5, this.combo)}` : ''); }

    // ---------- drawing ----------
    loop(t) {
      requestAnimationFrame(tt => this.loop(tt));
      this.tickSong(t);
      if (!this.open || !this.geo) return;
      this.hud = this.computeHud();
      if (this.opts.onHud && (!this._hudT || t - this._hudT > 120)) {
        const key = JSON.stringify(this.hud);
        if (key !== this.lastHud) { this.lastHud = key; this._hudT = t; this.opts.onHud(this.hud); }
      }
      this.drawRoll(t); this.drawKeys(t);
    }
    css(v) { return getComputedStyle(document.body).getPropertyValue(v).trim(); }
    drawRoll(now) {
      this.drawRollBase(now);
      const c = this.rollCanvas, g = c.getContext('2d'), dpr = this.dpr, W = c.width / dpr, H = c.height / dpr;
      g.setTransform(dpr, 0, 0, dpr, 0, 0);
      const acc = this.css('--accent'), acc2 = this.css('--accent2');
      // Easy HUD: giant key to press
      if (this.easy && this.hud && this.hud.press) {
        const big = Math.min(64, H * 0.42);
        g.save(); g.textAlign = 'center'; g.textBaseline = 'middle';
        g.shadowColor = acc; g.shadowBlur = 28; g.fillStyle = '#fff'; g.font = `900 ${big}px Segoe UI, sans-serif`;
        const pulse = 1 + 0.04 * Math.sin(now / 140);
        g.translate(W / 2, H * 0.42); g.scale(pulse, pulse); g.fillText(this.hud.press, 0, 0); g.restore();
        g.save(); g.textAlign = 'center'; g.fillStyle = acc2; g.shadowColor = acc2; g.shadowBlur = 12; g.font = `700 ${Math.max(11, big * 0.26)}px Segoe UI, sans-serif`;
        g.fillText('PRESS  ·  ' + this.hud.name, W / 2, H * 0.42 + big * 0.62); g.restore();
      }
      if (this.combo > 2) { g.save(); g.textAlign = 'right'; g.font = '800 16px Segoe UI, sans-serif'; g.fillStyle = acc; g.shadowColor = acc; g.shadowBlur = 12; g.fillText(`🔥 ${this.combo} COMBO`, W - 14, 24); g.restore(); }
      // popups
      this.pops = this.pops.filter(p => now - p.t < 900);
      for (const p of this.pops) {
        const k = (now - p.t) / 900;
        g.save(); g.globalAlpha = 1 - k; g.textAlign = 'center'; g.font = `900 ${p.ok ? 18 : 14}px Segoe UI, sans-serif`;
        g.fillStyle = p.ok ? '#3dffa8' : '#ff4d6d'; g.shadowColor = g.fillStyle; g.shadowBlur = 14;
        g.fillText(p.text, Math.max(50, Math.min(W - 50, p.x)), H - 18 - k * 60); g.restore();
      }
      // sparks
      this.sparks = this.sparks.filter(sp => now - sp.t < 800);
      for (const sp of this.sparks) {
        const dt = (now - sp.t) / 1000; const x = sp.x + sp.vx * dt, y = H - 6 + sp.vy * dt + 260 * dt * dt;
        g.fillStyle = sp.hue > 0.5 ? acc : acc2; g.globalAlpha = Math.max(0, 1 - dt / 0.8); g.shadowColor = g.fillStyle; g.shadowBlur = 8;
        g.fillRect(x - 2, y - 2, 4, 4);
      }
      g.globalAlpha = 1; g.shadowBlur = 0;
    }
    drawRollBase(now) {
      const c = this.rollCanvas, g = c.getContext('2d'), dpr = this.dpr, W = c.width / dpr, H = c.height / dpr;
      g.setTransform(dpr, 0, 0, dpr, 0, 0); g.clearRect(0, 0, W, H);
      const acc = this.css('--accent'), acc2 = this.css('--accent2');
      // octave guide lines
      g.strokeStyle = 'rgba(255,255,255,.05)'; g.lineWidth = 1;
      for (const [m, k] of this.geo) if (m % 12 === 0) { g.beginPath(); g.moveTo(k.x + .5, 0); g.lineTo(k.x + .5, H); g.stroke(); }
      if (this.player) {
        // Saved song: notes fall from the top onto the keys (Synthesia style)
        const P = this.player, pps = 120, ahead = H / pps;
        for (const n of P.notes) {
          if (n.t + n.d < P.t - 0.5) continue; if (n.t > P.t + ahead) break;
          const k = this.geo.get(n.m); if (!k) continue;
          const yB = H - (n.t - P.t) * pps, yT = yB - Math.max(0.08, n.d) * pps;
          const x = k.x + (k.black ? 0 : k.w * 0.12), w = k.black ? k.w : k.w * 0.76;
          const isTarget = P.mode === 'practice' && P.groups[P.gi] && P.groups[P.gi].notes.includes(n);
          const col = isTarget ? acc : acc2;
          g.shadowColor = col; g.shadowBlur = isTarget ? 18 : 8; g.fillStyle = col + (isTarget ? 'ee' : 'aa');
          roundRect(g, x, yT, w, Math.max(4, yB - yT), 4); g.fill();
          if (w > 14 && yB - yT > 14) { g.shadowBlur = 0; g.fillStyle = '#fff'; g.font = '700 10px Consolas, monospace'; g.textAlign = 'center'; g.fillText(this.keyNames[n.m] || this.pcKeyAny(n.m) || nameOf(n.m), x + w / 2, yB - 4); }
        }
        g.shadowBlur = 0; g.strokeStyle = acc + '66'; g.beginPath(); g.moveTo(0, H - 0.5); g.lineTo(W, H - 0.5); g.stroke();
        return;
      }
      const speed = 90; // px per second, notes rise from the keyboard
      this.segments = this.segments.filter(s => !s.t1 || (now - s.t1) / 1000 * speed < H + 20);
      for (const s of this.segments) {
        const k = this.geo.get(s.m); if (!k) continue;
        const yBottom = H - ((now - (s.t1 || now)) / 1000) * speed;
        const yTop = H - ((now - s.t0) / 1000) * speed;
        const x = k.x + (k.black ? 0 : k.w * 0.12), w = k.black ? k.w : k.w * 0.76;
        const col = s.user ? acc : acc2;
        g.shadowColor = col; g.shadowBlur = 10; g.fillStyle = col + (s.user ? 'cc' : 'aa');
        roundRect(g, x, Math.max(-10, yTop), w, Math.max(3, yBottom - yTop), 3); g.fill();
      }
      g.shadowBlur = 0;
    }
    drawKeys(now) {
      const c = this.keysCanvas, g = c.getContext('2d'), dpr = this.dpr, W = c.width / dpr, H = c.height / dpr;
      g.setTransform(dpr, 0, 0, dpr, 0, 0); g.clearRect(0, 0, W, H);
      const acc = this.css('--accent'), acc2 = this.css('--accent2');
      const flash = this.flash && now - this.flash.t < 300 ? this.flash : null;
      const pcLo = this.base, pcHi = this.base + 28;
      const drawKey = (m, k) => {
        const h = k.black ? H * 0.62 : H - 2;
        let fill;
        if (k.black) { const gr = g.createLinearGradient(0, 0, 0, h); gr.addColorStop(0, '#1b1f2e'); gr.addColorStop(1, '#05060a'); fill = gr; }
        else { const gr = g.createLinearGradient(0, 0, 0, h); gr.addColorStop(0, '#f4f7ff'); gr.addColorStop(1, '#cfd8ea'); fill = gr; }
        g.fillStyle = fill; roundRect(g, k.x + 1, 0, k.w - 2, h, k.black ? 3 : 5); g.fill();
        if (this.showScale && this.key && !this.inScale(m)) { g.fillStyle = k.black ? 'rgba(0,0,0,.5)' : 'rgba(10,14,30,.35)'; roundRect(g, k.x + 1, 0, k.w - 2, h, 4); g.fill(); }
        if (this.showScale && this.key && (m - this.key.tonic) % 12 === 0) { g.fillStyle = acc + '55'; roundRect(g, k.x + 1, h - 8, k.w - 2, 6, 3); g.fill(); }
        // PC-mapped zone underline
        if (m >= pcLo && m <= pcHi && !k.black) { g.fillStyle = acc + '33'; g.fillRect(k.x + 1, h - 3, k.w - 2, 3); }
        const P = this.player;
        const det = P ? (P.active.has(m) ? 1 : 0) : this.detected.get(m), user = this.userDown.has(m);
        if (P && P.mode === 'practice' && P.target && [...P.target].some(x => x % 12 === m % 12) && (m >= pcLo && m < pcLo + 24 || P.target.has(m))) {
          const pulse = 0.5 + 0.5 * Math.sin(now / 160);
          g.save(); g.strokeStyle = acc; g.lineWidth = 3; g.shadowColor = acc; g.shadowBlur = 10 + pulse * 14; roundRect(g, k.x + 2.5, 2.5, k.w - 5, h - 5, 4); g.stroke();
          g.fillStyle = acc + Math.round(40 + pulse * 60).toString(16).padStart(2, '0'); g.fill(); g.restore();
        }
        if (det || user) {
          const col = user ? acc : acc2;
          g.save(); g.shadowColor = col; g.shadowBlur = 22; g.fillStyle = col + (user ? 'ee' : Math.round(120 + (det || 0) * 135).toString(16).padStart(2, '0'));
          roundRect(g, k.x + 2, k.black ? 1 : 2, k.w - 4, h - 3, 4); g.fill(); g.restore();
        }
        if (flash && flash.m === m) { g.fillStyle = flash.ok ? 'rgba(61,255,168,.6)' : 'rgba(255,77,109,.55)'; roundRect(g, k.x + 2, 2, k.w - 4, h - 4, 4); g.fill(); }
        // labels
        const pk = this.pcKey(m);
        g.textAlign = 'center';
        const cn = this.keyNames[m];
        if (cn) {
          g.font = `800 ${Math.min(k.black ? 8 : 10, this.ww * 0.36)}px Segoe UI, sans-serif`;
          g.fillStyle = k.black ? '#fff' : (det || user ? '#fff' : acc2);
          const txt = cn.length > 6 && this.ww < 40 ? cn.slice(0, 5) + '…' : cn;
          g.fillText(txt, k.x + k.w / 2, k.black ? h * 0.3 : h * 0.3);
        }
        if (!k.black) {
          const lab = this.label(m);
          if (lab && (this.ww > 22 || m % 12 === 0)) {
            const parts = lab.split(' ');
            g.fillStyle = det || user ? '#fff' : '#4b5677'; g.font = `600 ${Math.min(11, this.ww * 0.42)}px Segoe UI, sans-serif`;
            g.fillText(parts[0], k.x + k.w / 2, h - (parts[1] ? 22 : 9));
            if (parts[1]) { g.fillStyle = det || user ? '#fff' : '#8a6ea8'; g.font = `${Math.min(10, this.ww * 0.38)}px Segoe UI, sans-serif`; g.fillText(parts[1], k.x + k.w / 2, h - 9); }
          }
          if (pk) { badge(g, k.x + k.w / 2, h * 0.68 - 10, pk, det ? acc2 : acc, Math.min(10, this.ww * 0.42)); }
        } else if (pk && this.ww > 14) { badge(g, k.x + k.w / 2, h - 12, pk, det ? acc2 : acc, Math.min(9, this.ww * 0.38)); }
      };
      for (const [m, k] of this.geo) if (!k.black) drawKey(m, k);
      for (const [m, k] of this.geo) if (k.black) drawKey(m, k);
    }
  }
  function roundRect(g, x, y, w, h, r) { g.beginPath(); g.roundRect ? g.roundRect(x, y, w, h, r) : g.rect(x, y, w, h); }
  function badge(g, x, y, text, col, size) {
    g.font = `700 ${size}px Consolas, monospace`; const w = Math.max(size + 4, g.measureText(text).width + 6);
    g.fillStyle = col + '30'; g.strokeStyle = col; g.lineWidth = 1; roundRect(g, x - w / 2, y - size, w, size + 5, 3); g.fill(); g.stroke();
    g.fillStyle = col; g.fillText(text, x, y + 1);
  }
  function fmt(s) { s = Math.max(0, s || 0); return Math.floor(s / 60) + ':' + String(Math.floor(s % 60)).padStart(2, '0'); }
  window.PianoSense = PianoSense;
  window.PianoSense.nameOf = nameOf;
  window.PianoSense.CODES = [...Object.keys(PC_MAP), 'ArrowLeft', 'ArrowRight'];
})();
