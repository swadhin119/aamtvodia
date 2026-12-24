/* Meme Nakal Star — game logic.
 * Modes: solo | local (pass & play, 2-4) | host | client (Wi-Fi party, max 4).
 * The host (or the single device in solo/local) is the "director" that runs rounds;
 * every device renders the same show from the messages it gets. */
(function () {
  'use strict';
  const $ = s => document.querySelector(s);
  const $$ = s => Array.from(document.querySelectorAll(s));
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const COLORS = [['#ff4d6d', '#a3203e'], ['#4dabff', '#1f4fa3'], ['#ffd84d', '#b88a0f'], ['#5dff8f', '#1a8c46']];
  const HAIR = [
    'M58 62 Q56 22 100 20 Q146 22 142 62 Q132 40 100 42 Q70 40 58 62 Z',
    'M56 70 Q50 18 100 16 Q152 18 144 70 Q140 44 120 36 Q110 50 92 40 Q76 46 60 44 Z',
    'M60 58 Q62 14 100 12 Q140 14 140 58 L136 40 L124 50 L116 34 L104 48 L94 32 L84 48 L74 36 L64 50 Z',
    'M54 80 Q46 20 100 18 Q154 20 146 80 Q150 50 136 44 Q120 30 100 34 Q80 30 64 44 Q50 50 54 80 Z'
  ];
  const HAIRCOL = ['#1d1410', '#5a2d0c', '#2b1b3d', '#0d0d0d'];
  const PASS = 40;                 // below this % = 0 points
  const native = !!window.Rec;
  const hasNet = !!window.Net;   // native Wi-Fi bridge
  let NET = window.Net || null;  // active transport: Wi-Fi bridge or Online relay

  const G = {
    mode: 'home', players: [], rounds: 5, localCount: 2, myId: null, running: false,
    memes: [], deck: [], waiters: {}, lobbyOpen: false, hostsSeen: {}
  };
  window.G = G;

  // ------------------------------------------------------------------ UI helpers
  const MUSIC_PANELS = ['pHome', 'pHow', 'pSetup', 'pHost', 'pJoin', 'pWait', 'pOnline', 'pLeader', 'pBoard', 'pFinal'];
  function show(id) {
    $$('.panel').forEach(p => p.classList.toggle('show', p.id === id));
    if (MUSIC_PANELS.includes(id) && typeof Music !== 'undefined') Music.start();
  }
  function hidePanels() { $$('.panel').forEach(p => p.classList.remove('show')); }
  let toastT;
  function toast(msg, ms = 2600) {
    const t = $('#toast'); t.textContent = msg; t.classList.add('on');
    clearTimeout(toastT); toastT = setTimeout(() => t.classList.remove('on'), ms);
  }
  function confirmBox(text) {
    return new Promise(res => {
      const prev = $$('.panel.show').map(p => p.id);
      $('#alertText').textContent = text; show('pAlert');
      const done = v => { $('#alertYes').onclick = $('#alertNo').onclick = null; $('#pAlert').classList.remove('show'); prev.forEach(id => $('#' + id).classList.add('show')); res(v); };
      $('#alertYes').onclick = () => done(true); $('#alertNo').onclick = () => done(false);
    });
  }
  const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  function shuffle(a) { a = a.slice(); for (let i = a.length - 1; i > 0; i--) { const j = Math.random() * (i + 1) | 0; [a[i], a[j]] = [a[j], a[i]]; } return a; }
  const memeById = id => G.memes.find(m => m.id === id);
  const memeUrl = m => 'memes/' + m.id + '.mp4';
  const memeAudioUrl = m => 'memes/' + m.id + '.wav';
  const playerById = id => G.players.find(p => p.id === id);

  function b64ToAb(b64) {
    const bin = atob(b64), u = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i);
    return u.buffer;
  }

  // 16-bit PCM WAV -> 8-bit mu-law WAV (half the size) for sending over the internet
  function shrink(b64) {
    if (!b64 || NET !== window.Online) return b64;
    try {
      const src = new DataView(b64ToAb(b64));
      if (src.getUint16(20, true) !== 1 || src.getUint16(34, true) !== 16) return b64;
      const rate = src.getUint32(24, true), n = (src.byteLength - 44) >> 1;
      const buf = new ArrayBuffer(44 + n), v = new DataView(buf), u = new Uint8Array(buf);
      const s4 = (o, s) => { for (let i = 0; i < 4; i++) v.setUint8(o + i, s.charCodeAt(i)); };
      s4(0, 'RIFF'); v.setUint32(4, 36 + n, true); s4(8, 'WAVE'); s4(12, 'fmt '); v.setUint32(16, 16, true);
      v.setUint16(20, 7, true); v.setUint16(22, 1, true); v.setUint32(24, rate, true); v.setUint32(28, rate, true);
      v.setUint16(32, 1, true); v.setUint16(34, 8, true); s4(36, 'data'); v.setUint32(40, n, true);
      for (let i = 0; i < n; i++) {
        let x = src.getInt16(44 + 2 * i, true), sign = 0;
        if (x < 0) { sign = 0x80; x = -x; }
        x = Math.min(32635, x) + 132;
        let exp = 7; for (let m = 0x4000; (x & m) === 0 && exp > 0; m >>= 1) exp--;
        u[44 + i] = ~(sign | (exp << 4) | ((x >> (exp + 3)) & 0x0f)) & 0xff;
      }
      let bin = ''; for (let i = 0; i < u.length; i += 0x8000) bin += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000));
      return btoa(bin);
    } catch (e) { return b64; }
  }

  // ------------------------------------------------------------------ sound: effects + music
  const AC = () => Scorer.ctx();
  function unlockAudio() { try { const c = AC(); if (c.state !== 'running') c.resume(); } catch (e) {} }
  // sound setting: 2 = effects + music, 1 = effects only, 0 = all game sounds off (voices still play)
  G.sound = localStorage.getItem('mnSound') === null ? 2 : +localStorage.getItem('mnSound');
  let sfxBus = null, musicBus = null;
  function OUT() {
    const c = AC();
    if (!sfxBus) { sfxBus = c.createGain(); sfxBus.connect(c.destination); musicBus = c.createGain(); musicBus.connect(c.destination); applySound(); }
    return sfxBus;
  }
  function applySound() {
    if (!sfxBus) return;
    sfxBus.gain.value = G.sound > 0 ? 1 : 0;
    musicBus.gain.value = G.sound > 1 ? 1 : 0;
    $('#muteBtn').textContent = ['🔇', '🔊', '🔊🎵'][G.sound];
  }
  function noiseBuf(sec) {
    const c = AC(), b = c.createBuffer(1, Math.max(1, c.sampleRate * sec), c.sampleRate), d = b.getChannelData(0);
    for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
    return b;
  }
  let _noise = null; const NOISE = () => _noise || (_noise = noiseBuf(2));
  function tone(freq, dur, type = 'sine', vol = .25, when = 0, dest) {
    const c = AC(), o = c.createOscillator(), g = c.createGain(), t = c.currentTime + when;
    o.type = type; o.frequency.value = freq; g.gain.setValueAtTime(vol, t); g.gain.exponentialRampToValueAtTime(.001, t + dur);
    o.connect(g).connect(dest || OUT()); o.start(t); o.stop(t + dur + .05);
    return o;
  }
  function noiseHit(when, dur, vol, type, freq, q = 1, dest) {
    const c = AC(), s = c.createBufferSource(), f = c.createBiquadFilter(), g = c.createGain(), t = c.currentTime + when;
    s.buffer = NOISE(); f.type = type; f.frequency.value = freq; f.Q.value = q;
    g.gain.setValueAtTime(vol, t); g.gain.exponentialRampToValueAtTime(.001, t + dur);
    s.connect(f).connect(g).connect(dest || OUT()); s.start(t, Math.random()); s.stop(t + dur + .05);
  }
  const SFX = {
    click() { tone(1200, .05, 'square', .05); tone(700, .06, 'triangle', .06, .02); },
    beep() { tone(880, .18, 'square', .12); },
    go() { tone(1320, .3, 'square', .12); tone(1760, .3, 'square', .08, .08); },
    blip() { tone(1500, .08, 'sine', .15); },
    tick() { tone(2200 + Math.random() * 400, .03, 'square', .04); },
    ding() { [523, 659, 784, 1047].forEach((f, i) => tone(f, .6, 'triangle', .18, i * .07)); },
    oops() { tone(400, .15, 'square', .1); tone(300, .25, 'square', .1, .15); },
    turn() { [392, 523, 659].forEach((f, i) => tone(f, .25, 'square', .08, i * .09)); },
    fanfare() {
      const n = [[523, 0], [523, .12], [523, .24], [659, .36], [784, .6], [659, .78], [784, .9]];
      n.forEach(([f, t]) => { tone(f, .35, 'sawtooth', .07, t); tone(f / 2, .35, 'square', .04, t); });
      this.cymbal(.9);
    },
    victory() {
      const n = [523, 659, 784, 1047, 784, 1047, 1319];
      n.forEach((f, i) => { tone(f, .4, 'square', .07, i * .13); tone(f * 1.5, .4, 'triangle', .05, i * .13); });
      [262, 330, 392].forEach(f => tone(f, 1.6, 'sawtooth', .05, .9));
      this.cymbal(.9);
    },
    cymbal(when = 0) { noiseHit(when, 1.2, .18, 'highpass', 6000, .7); },
    applause(sec = 2.6, vol = .5) {
      const c = AC();
      for (let i = 0; i < sec * 70; i++) {
        const t = Math.random() * sec, fade = 1 - t / (sec * 1.2);
        noiseHit(t, .05, vol * fade * (.4 + Math.random() * .6), 'bandpass', 900 + Math.random() * 2200, 1.2);
      }
      for (let i = 0; i < 5; i++) tone(1800 + Math.random() * 900, .25, 'sine', .03, Math.random() * sec); // whistles
    },
    // crowd laughing: bursts of vowel-like "ha" sounds
    laugh(sec = 2) {
      const c = AC();
      for (let v = 0; v < 6; v++) {
        const base = 140 + Math.random() * 160, start = Math.random() * .4;
        for (let t = start; t < sec; t += .17 + Math.random() * .08) {
          const o = c.createOscillator(), f1 = c.createBiquadFilter(), g = c.createGain(), at = c.currentTime + t;
          o.type = 'sawtooth'; o.frequency.setValueAtTime(base * (1.1 - t / sec * .2), at);
          f1.type = 'bandpass'; f1.frequency.value = 800 + Math.random() * 300; f1.Q.value = 3;
          g.gain.setValueAtTime(0, at); g.gain.linearRampToValueAtTime(.05 * (1 - t / sec), at + .02); g.gain.exponentialRampToValueAtTime(.001, at + .13);
          o.connect(f1).connect(g).connect(OUT()); o.start(at); o.stop(at + .15);
          noiseHit(t, .04, .03, 'bandpass', 2500, 2);
        }
      }
    },
    airhorn() {
      const c = AC(), t = c.currentTime;
      [[0, .45], [.55, .2], [.8, .9]].forEach(([w, d]) => {
        [466, 470, 932].forEach(f => {
          const o = c.createOscillator(), g = c.createGain(), lfo = c.createOscillator(), lg = c.createGain();
          o.type = 'sawtooth'; o.frequency.value = f; lfo.frequency.value = 7; lg.gain.value = 6; lfo.connect(lg).connect(o.frequency);
          g.gain.setValueAtTime(0, t + w); g.gain.linearRampToValueAtTime(.07, t + w + .02); g.gain.setValueAtTime(.07, t + w + d - .05); g.gain.linearRampToValueAtTime(0, t + w + d);
          o.connect(g).connect(OUT()); o.start(t + w); lfo.start(t + w); o.stop(t + w + d + .05); lfo.stop(t + w + d + .05);
        });
      });
    },
    // sad trombone "wah wah wah waaah"
    trombone() {
      const c = AC(), t0 = c.currentTime;
      [[294, 0, .35], [277, .4, .35], [262, .8, .35], [247, 1.2, 1.1]].forEach(([f, w, d], i) => {
        const o = c.createOscillator(), lp = c.createBiquadFilter(), g = c.createGain(), t = t0 + w;
        o.type = 'sawtooth'; o.frequency.setValueAtTime(f, t);
        if (i === 3) { const l = c.createOscillator(), lg = c.createGain(); l.frequency.value = 5; lg.gain.value = 5; l.connect(lg).connect(o.frequency); l.start(t); l.stop(t + d); o.frequency.linearRampToValueAtTime(f * .94, t + d); }
        lp.type = 'lowpass'; lp.frequency.setValueAtTime(400, t); lp.frequency.linearRampToValueAtTime(1400, t + .1); lp.frequency.linearRampToValueAtTime(500, t + d);
        g.gain.setValueAtTime(0, t); g.gain.linearRampToValueAtTime(.16, t + .04); g.gain.setValueAtTime(.16, t + d - .08); g.gain.linearRampToValueAtTime(0, t + d);
        o.connect(lp).connect(g).connect(OUT()); o.start(t); o.stop(t + d + .05);
      });
    },
    boo() {
      const c = AC(), t = c.currentTime, g = c.createGain(), lp = c.createBiquadFilter();
      lp.type = 'lowpass'; lp.frequency.value = 700; g.gain.setValueAtTime(.0, t); g.gain.linearRampToValueAtTime(.16, t + .2);
      g.gain.linearRampToValueAtTime(0, t + 1.6); lp.connect(g).connect(OUT());
      [150, 157, 196, 203].forEach(f => { const o = c.createOscillator(); o.type = 'sawtooth'; o.frequency.setValueAtTime(f, t); o.frequency.linearRampToValueAtTime(f * .7, t + 1.6); o.connect(lp); o.start(t); o.stop(t + 1.7); });
    },
    splat() { noiseHit(0, .25, .3, 'lowpass', 600, 1); tone(90, .2, 'sine', .3); },
    drumroll(sec = 1.3) {
      for (let t0 = 0; t0 < sec; t0 += .045) noiseHit(t0, .04, .12 + .18 * t0 / sec, 'lowpass', 1800);
      noiseHit(sec, 1.1, .3, 'highpass', 3000, .7); tone(60, .5, 'sine', .4, sec);
    },
    whoosh() {
      const c = AC(), s = c.createBufferSource(), f = c.createBiquadFilter(), g = c.createGain(), t = c.currentTime;
      s.buffer = NOISE(); f.type = 'bandpass'; f.frequency.setValueAtTime(300, t); f.frequency.exponentialRampToValueAtTime(3000, t + .4);
      g.gain.setValueAtTime(.2, t); g.gain.exponentialRampToValueAtTime(.001, t + .45); s.connect(f).connect(g).connect(OUT()); s.start(t); s.stop(t + .5);
    },
    record() { tone(988, .12, 'sine', .15); tone(1319, .2, 'sine', .15, .12); },
    callOn() { [660, 880, 1320].forEach((f, i) => tone(f, .14, 'sine', .14, i * .1)); },
    callOff() { [1320, 880, 660].forEach((f, i) => tone(f, .14, 'sine', .12, i * .1)); }
  };

  // background music: a small procedural loop (menus, lobby, scoreboard)
  const Music = {
    on: false, step: 0, next: 0, timer: null, ducked: false, gain: null,
    bpm: 112,
    chords: [[220, 277, 330], [196, 247, 294], [175, 220, 262], [196, 247, 294]],
    start() {
      if (this.on) return;
      try { OUT(); } catch (e) { return; }
      const c = AC();
      this.gain = c.createGain(); this.gain.gain.value = this.ducked ? .25 : 1; this.gain.connect(musicBus);
      this.on = true; this.step = 0; this.next = c.currentTime + .1;
      this.timer = setInterval(() => this.sched(), 60);
    },
    stop() {
      if (!this.on) return;
      this.on = false; clearInterval(this.timer);
      const g = this.gain, c = AC();
      g.gain.setTargetAtTime(0, c.currentTime, .15); setTimeout(() => g.disconnect(), 800);
    },
    duck(on) { this.ducked = on; if (this.gain) this.gain.gain.setTargetAtTime(on ? .2 : 1, AC().currentTime, .1); },
    sched() {
      const c = AC(), spb = 60 / this.bpm / 2;
      while (this.next < c.currentTime + .25) {
        const s = this.step, t = this.next - c.currentTime, ch = this.chords[Math.floor(s / 8) % 4];
        if (s % 8 === 0 || s % 8 === 3 || s % 8 === 6) tone(ch[0] / 2, spb * 1.6, 'triangle', .09, t, this.gain);        // bass
        if (s % 2 === 0) tone(ch[(s / 2) % 3] * 2, spb * .9, 'square', .018, t, this.gain);                                  // arp
        if (s % 4 === 2) tone(ch[1], spb * 2, 'sine', .03, t, this.gain);
        if (s % 2 === 1) noiseHit(t, .03, .025, 'highpass', 8000, .7, this.gain);                                           // hat
        if (s % 8 === 4) noiseHit(t, .12, .06, 'bandpass', 1800, .8, this.gain);                                           // snare
        if (s % 8 === 0) tone(55, .18, 'sine', .14, t, this.gain);                                                         // kick
        this.step++; this.next += spb;
      }
    }
  };
  // quiet crowd murmur during the show
  const Crowd = {
    node: null,
    start() {
      if (this.node) return;
      try {
        const c = AC(), s = c.createBufferSource(), f = c.createBiquadFilter(), g = c.createGain();
        s.buffer = NOISE(); s.loop = true; f.type = 'bandpass'; f.frequency.value = 500; f.Q.value = .6; g.gain.value = .018;
        s.connect(f).connect(g).connect(OUT()); s.start(); this.node = s;
      } catch (e) {}
    },
    stop() { if (this.node) { try { this.node.stop(); } catch (e) {} this.node = null; } }
  };

  // ------------------------------------------------------------------ stage
  const perf = $('#performer'), stage = $('#stage'), aud = $('#audience');
  function buildAudience() {
    let html = '';
    const n = Math.ceil(window.innerWidth / 52) + 2;
    for (let row = 0; row < 2; row++)
      for (let i = 0; i < n; i++) {
        const left = (i / n) * 108 - 4 + (row ? 3 : 0) + (Math.random() * 2 - 1);
        const delay = (Math.random() * 1.5).toFixed(2);
        html += `<div class="fan ${row ? '' : 'back'}" style="left:${left}%;bottom:${row ? -6 : 12}%;animation-delay:${delay}s;${row ? '' : 'z-index:-1'}">` +
          `<div class="a l"></div><div class="a r"></div><div class="h"></div><div class="b"></div></div>`;
      }
    aud.innerHTML = html;
    crowd('calm');
  }
  function crowd(mode) { aud.className = mode; }

  function dressPerformer(p) {
    const idx = Math.max(0, p ? p.cidx : 0);
    perf.style.setProperty('--pc', COLORS[idx][0]);
    perf.style.setProperty('--pc2', COLORS[idx][1]);
    $('#hair').setAttribute('d', HAIR[idx % HAIR.length]);
    $('#hair').setAttribute('fill', HAIRCOL[idx % HAIRCOL.length]);
    $('#nameTag').textContent = p ? p.name : 'MEME NAKAL STAR';
  }
  let currentOnStage = null;
  async function bringOn(p) {
    if (currentOnStage === (p && p.id)) return;
    currentOnStage = p && p.id;
    perf.classList.add('away'); SFX.whoosh();
    await sleep(350);
    perf.classList.remove('away'); perf.classList.add('enter');
    dressPerformer(p);
    void perf.offsetWidth;
    perf.classList.remove('enter');
    perf.classList.add('idle');
    await sleep(450);
  }
  function setMouth(v) {
    v = Math.max(0, Math.min(1, v));
    const m = $('#mouth');
    m.setAttribute('ry', (2.5 + v * 15).toFixed(1));
    m.setAttribute('rx', (12 + v * 3).toFixed(1));
    $('#teeth').setAttribute('opacity', v > .15 ? '1' : '0');
    $('#head').style.transform = `rotate(${(Math.sin(Date.now() / 160) * v * 6).toFixed(1)}deg)`;
    $('#armR').style.transform = `rotate(${(-v * 55).toFixed(0)}deg)`;
    $('#armL').style.transform = `rotate(${(v * 25 * Math.sin(Date.now() / 220)).toFixed(0)}deg)`;
    $('#browL').setAttribute('transform', `translate(0 ${(-v * 5).toFixed(1)})`);
    $('#browR').setAttribute('transform', `translate(0 ${(-v * 5).toFixed(1)})`);
  }
  function talking(on) {
    perf.classList.toggle('talk', on); perf.classList.toggle('idle', !on);
    stage.classList.toggle('live', on);
    if (!on) setMouth(0);
  }
  // blinking
  setInterval(() => {
    const e = $('#eyes'); e.style.transform = 'scaleY(.1)'; e.style.transformBox = 'fill-box'; e.style.transformOrigin = 'center';
    setTimeout(() => e.style.transform = '', 130);
  }, 3200);

  function floatEmojis(list, n = 14) {
    const fx = $('#fx');
    for (let i = 0; i < n; i++) {
      const d = document.createElement('div');
      d.className = 'float'; d.textContent = list[Math.random() * list.length | 0];
      d.style.left = (5 + Math.random() * 90) + '%'; d.style.animationDelay = (Math.random() * 1.2) + 's';
      fx.appendChild(d); setTimeout(() => d.remove(), 3600);
    }
  }
  function confetti() {
    const fx = $('#fx'), cols = ['#ffd84d', '#ff6ad5', '#7ef0ff', '#5dff8f', '#ff4d6d'];
    for (let i = 0; i < 70; i++) {
      const d = document.createElement('div');
      d.className = 'confetti'; d.style.left = Math.random() * 100 + '%'; d.style.background = cols[i % cols.length];
      d.style.animationDelay = Math.random() * .8 + 's'; d.style.animationDuration = (2 + Math.random() * 1.5) + 's';
      fx.appendChild(d); setTimeout(() => d.remove(), 4500);
    }
  }
  function tomatoes() {
    const fx = $('#fx'), r = perf.getBoundingClientRect();
    for (let i = 0; i < 6; i++) {
      setTimeout(() => {
        const d = document.createElement('div'), sx = Math.random() * window.innerWidth;
        d.className = 'tomato'; d.textContent = '🍅'; d.style.left = sx + 'px';
        const tx = r.left + r.width * (.25 + Math.random() * .5) - sx, ty = -(window.innerHeight * .05 + Math.random() * r.height * .7);
        d.style.setProperty('--tx', tx + 'px'); d.style.setProperty('--ty', (ty - window.innerHeight * .05) + 'px');
        fx.appendChild(d);
        setTimeout(() => {
          d.remove();
          SFX.splat();
          const s = document.createElement('div'); s.className = 'splat'; s.textContent = '💥';
          s.style.left = (sx + tx - 20) + 'px'; s.style.top = (window.innerHeight * .95 + ty - window.innerHeight * .05 - 30) + 'px';
          fx.appendChild(s); setTimeout(() => s.remove(), 1500);
        }, 1000);
      }, i * 220);
    }
  }

  // HUD
  function renderHud(turnId) {
    $('#scoreBar').innerHTML = G.players.map(p =>
      `<div class="chip ${p.id === turnId ? 'turn' : ''} ${Call.members[p.id] ? 'incall' : ''}" data-pid="${esc(p.id)}" style="--pc:${COLORS[p.cidx][0]}">${esc(p.name)} <b>${p.score}</b></div>`).join('');
  }
  function hud(on) { $('#hud').classList.toggle('hidden', !on); }

  // ------------------------------------------------------------------ meme screen
  const vid = $('#memeVid');
  const blobs = {};
  async function memeSrc(m) {
    if (!blobs[m.id]) {
      try { blobs[m.id] = URL.createObjectURL(await (await fetch(memeUrl(m))).blob()); }
      catch (e) { return memeUrl(m); }
    }
    return blobs[m.id];
  }
  function screenIdle() {
    vid.pause(); vid.removeAttribute('src'); vid.dataset.id = ''; vid.load();
    $('#screenText').classList.remove('hidden'); $('#screenTag').classList.remove('on');
  }
  async function screenPoster(m) {
    vid.pause(); vid.poster = 'memes/' + m.id + '.jpg';
    $('#screenText').classList.add('hidden');
    const src = await memeSrc(m);
    if (vid.dataset.id !== m.id) { vid.src = src; vid.dataset.id = m.id; vid.load(); }
  }
  async function playMeme(m, tag = 'ORIGINAL') {
    const src = await memeSrc(m);
    return new Promise(res => {
      $('#screenText').classList.add('hidden');
      $('#screenTag').textContent = '▶ ' + tag; $('#screenTag').classList.add('on');
      if (vid.dataset.id !== m.id) { vid.poster = 'memes/' + m.id + '.jpg'; vid.src = src; vid.dataset.id = m.id; }
      vid.currentTime = 0; vid.muted = false;
      Live.hold = true;
      let done = false;
      const fin = () => { if (done) return; done = true; vid.onended = null; Live.hold = false; $('#screenTag').classList.remove('on'); res(); };
      vid.onended = fin;
      setTimeout(fin, (m.dur + 1.5) * 1000);
      const p = vid.play();
      if (p && p.catch) p.catch(() => { vid.muted = true; vid.play().catch(fin); });
    });
  }

  // ------------------------------------------------------------------ recording
  const WebRec = {
    stream: null, node: null, src: null, chunks: [], level: 0, peak: 0, drainedIdx: 0, err: '',
    async start(call) {
      this.err = '';
      try {
        this.stream = await navigator.mediaDevices.getUserMedia({ audio: call
          ? { echoCancellation: true, noiseSuppression: true, autoGainControl: true }
          : { echoCancellation: false, noiseSuppression: false, autoGainControl: true } });
      } catch (e) { this.err = e.name === 'NotAllowedError' ? 'no-permission' : 'mic-busy'; return false; }
      const c = AC(); this.chunks = []; this.rate = c.sampleRate; this.peak = 0; this.drainedIdx = 0;
      this.src = c.createMediaStreamSource(this.stream);
      this.node = c.createScriptProcessor(2048, 1, 1);
      this.node.onaudioprocess = e => {
        const d = e.inputBuffer.getChannelData(0); this.chunks.push(new Float32Array(d));
        let s = 0, mx = 0; for (let i = 0; i < d.length; i++) { s += d[i] * d[i]; const a = Math.abs(d[i]); if (a > mx) mx = a; }
        this.level = Math.min(1, Math.sqrt(s / d.length) * 5); if (mx > this.peak) this.peak = mx;
      };
      const mute = c.createGain(); mute.gain.value = 0;
      this.src.connect(this.node); this.node.connect(mute).connect(c.destination);
      return true;
    },
    pcm16(chunks) {
      const len = chunks.reduce((a, c) => a + c.length, 0), all = new Float32Array(len);
      let o = 0; for (const c of chunks) { all.set(c, o); o += c.length; }
      const ratio = this.rate / 16000, n = Math.floor(len / ratio), pcm = new Int16Array(n);
      for (let i = 0; i < n; i++) pcm[i] = Math.max(-32768, Math.min(32767, all[Math.floor(i * ratio)] * 32767));
      return pcm;
    },
    drain() {
      if (!this.node || this.drainedIdx >= this.chunks.length) return '';
      const pcm = this.pcm16(this.chunks.slice(this.drainedIdx)); this.drainedIdx = this.chunks.length;
      return abToB64(pcm.buffer);
    },
    stop() {
      if (!this.node) return '';
      this.node.disconnect(); this.src.disconnect(); this.stream.getTracks().forEach(t => t.stop()); this.node = null;
      return abToB64(pcmToWav(this.pcm16(this.chunks), 16000));
    }
  };
  function abToB64(buf) {
    const u = new Uint8Array(buf); let bin = '';
    for (let i = 0; i < u.length; i += 0x8000) bin += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000));
    return btoa(bin);
  }
  function pcmToWav(pcm, rate) {
    const n = pcm.length, buf = new ArrayBuffer(44 + n * 2), v = new DataView(buf);
    const str = (o, s) => { for (let i = 0; i < 4; i++) v.setUint8(o + i, s.charCodeAt(i)); };
    str(0, 'RIFF'); v.setUint32(4, 36 + n * 2, true); str(8, 'WAVE'); str(12, 'fmt '); v.setUint32(16, 16, true);
    v.setUint16(20, 1, true); v.setUint16(22, 1, true); v.setUint32(24, rate, true); v.setUint32(28, rate * 2, true);
    v.setUint16(32, 2, true); v.setUint16(34, 16, true); str(36, 'data'); v.setUint32(40, n * 2, true);
    new Int16Array(buf, 44).set(pcm);
    return buf;
  }
  // Two recording engines: 'native' (Android AudioRecord) and 'web' (WebView getUserMedia).
  // Phones differ; whichever actually delivers sound is remembered.
  const Mic = {
    busy: false, cur: null, err: '',
    get engine() { return native ? (localStorage.getItem('mnMicEngine') || 'native') : 'web'; },
    set engine(v) { localStorage.setItem('mnMicEngine', v); },
    other(e) { return e === 'native' ? 'web' : 'native'; },
    async startWith(e, call) {
      this.err = '';
      let ok = false;
      try { ok = e === 'native' ? (call && Rec.startCall ? Rec.startCall() : Rec.start()) : await WebRec.start(call); } catch (x) { this.err = String(x.message || x); }
      if (!ok && !this.err) this.err = e === 'native' ? Rec.lastError() : WebRec.err;
      if (ok) { this.cur = e; this.busy = true; }
      return ok;
    },
    // start with the preferred engine, fall back to the other one
    async start() {
      const first = this.engine;
      if (await this.startWith(first)) return true;
      const err1 = this.err;
      if (native && await this.startWith(this.other(first))) return true;
      this.err = err1 || this.err;
      return false;
    },
    level() { return this.cur === 'native' ? Rec.level() : WebRec.level; },
    peak() { return this.cur === 'native' ? Rec.peak() : WebRec.peak; },
    error() { return this.err || (this.cur === 'native' ? Rec.lastError() : WebRec.err); },
    drain() { return this.cur === 'native' ? Rec.drain() : WebRec.drain(); },
    stop() {
      this.busy = false;
      const wav = this.cur === 'native' ? Rec.stop() : WebRec.stop();
      if (this.cur === 'native' && Rec.lastError()) this.err = Rec.lastError();
      return wav;
    },
    info() {
      let d = { engine: this.cur || this.engine, peak: +this.peak().toFixed(4), error: this.error() };
      if (native && this.cur === 'native') { try { d = Object.assign(JSON.parse(Rec.info()), d); } catch (e) {} }
      if (native) d.perm = App.micAllowed();
      return d;
    }
  };
  function diagText(d) {
    return Object.entries(d).map(([k, v]) => k + ': ' + v).join(' • ');
  }
  async function ensureMic() {
    if (!native) return true;
    if (App.micAllowed()) return true;
    App.askMic();
    const ok = await new Promise(res => { window.onMicPermission = v => res(v === '1'); setTimeout(() => res(App.micAllowed()), 20000); });
    if (!ok && await confirmBox('🎤 Mic permission band hai. Bina mic ke nakal record nahi hogi. Settings kholein?')) App.openSettings();
    return ok;
  }
  function micErrorText(code) {
    if (code === 'no-permission') return '🎤 Mic permission nahi mili. Settings > Apps > Meme Nakal Star > Permissions > Microphone ON karo.';
    if (code === 'mic-busy') return '🎤 Mic koi aur app use kar raha hai (call, voice recorder, Google Assistant). Usko band karke try karo.';
    if (code === 'silent-mic') return '🎤 Phone ka mic awaaz nahi de raha. Koi aur app mic pakde baitha hai ya mic band hai.';
    if (code === 'silenced') return '🎤 Android ne mic chup kara diya — koi aur app (call, recorder, Assistant) mic use kar raha hai. Usko band karo.';
    if (/NotAllowed|Permission/i.test(code)) return '🎤 Mic permission nahi mili. Settings > Apps > Meme Nakal Star > Permissions > Microphone ON karo.';
    return '🎤 Mic start nahi hua (' + (code || 'unknown') + ').';
  }

  // ------------------------------------------------------------------ live voice + group call
  // IMA ADPCM (4 bit/sample) at 8 kHz: 32 kbit/s, half of mu-law
  const ADPCM = (() => {
    const IDX = [-1, -1, -1, -1, 2, 4, 6, 8, -1, -1, -1, -1, 2, 4, 6, 8];
    const STEP = [7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118,
      130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282,
      1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493,
      10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767];
    return {
      // Int16Array -> Uint8Array: [pred lo, pred hi, index, nibbles...]
      encode(x) {
        const out = new Uint8Array(3 + Math.ceil(x.length / 2));
        let pred = x.length ? x[0] : 0, idx = 0;
        // start each packet with a step size that fits its loudness (packets are decoded independently)
        let md = 0; for (let i = 1; i < Math.min(x.length, 80); i++) md += Math.abs(x[i] - x[i - 1]);
        md /= Math.max(1, Math.min(x.length, 80) - 1);
        while (idx < 88 && STEP[idx] < md / 2) idx++;
        out[0] = pred & 255; out[1] = (pred >> 8) & 255; out[2] = idx;
        for (let i = 0; i < x.length; i++) {
          let step = STEP[idx], diff = x[i] - pred, code = 0;
          if (diff < 0) { code = 8; diff = -diff; }
          let dq = step >> 3;
          if (diff >= step) { code |= 4; diff -= step; dq += step; }
          if (diff >= step >> 1) { code |= 2; diff -= step >> 1; dq += step >> 1; }
          if (diff >= step >> 2) { code |= 1; dq += step >> 2; }
          pred += (code & 8) ? -dq : dq;
          pred = pred > 32767 ? 32767 : pred < -32768 ? -32768 : pred;
          idx += IDX[code]; idx = idx < 0 ? 0 : idx > 88 ? 88 : idx;
          if (i & 1) out[3 + (i >> 1)] |= code << 4; else out[3 + (i >> 1)] = code;
        }
        return out;
      },
      // Uint8Array -> Float32Array
      decode(u) {
        let pred = (u[0] | (u[1] << 8)) << 16 >> 16, idx = Math.min(88, u[2]);
        const n = (u.length - 3) * 2, out = new Float32Array(n);
        for (let i = 0; i < n; i++) {
          const code = (u[3 + (i >> 1)] >> ((i & 1) * 4)) & 15, step = STEP[idx];
          let dq = step >> 3;
          if (code & 4) dq += step; if (code & 2) dq += step >> 1; if (code & 1) dq += step >> 2;
          pred += (code & 8) ? -dq : dq;
          pred = pred > 32767 ? 32767 : pred < -32768 ? -32768 : pred;
          idx += IDX[code]; idx = idx < 0 ? 0 : idx > 88 ? 88 : idx;
          out[i] = pred / 32768;
        }
        return out;
      }
    };
  })();
  window.ADPCM = ADPCM;

  // ---------------- direct phone-to-phone voice (WebRTC, Opus + echo cancel), like a normal call app
  const Rtc = {
    pcs: {}, stream: null, failed: {}, enabled: !!window.RTCPeerConnection,
    ice: [{ urls: ['stun:stun.l.google.com:19302', 'stun:stun1.l.google.com:19302'] }, { urls: 'stun:stun.cloudflare.com:3478' }],
    me() { return Live.myPid(); },
    signal(to, d) {
      if (!Live.isParty()) return;
      const m = JSON.stringify({ t: 'rtc', from: this.me(), to, d });
      if (G.mode === 'host') NET.sendTo(to, m); else NET.send(m);
    },
    setStream(s) {
      this.stream = s;
      const tr = s ? s.getAudioTracks()[0] || null : null;
      for (const pid of Object.keys(this.pcs)) { const st = this.pcs[pid]; if (st.sender) st.sender.replaceTrack(tr).catch(() => {}); }
    },
    track() { return this.stream ? this.stream.getAudioTracks()[0] || null : null; },
    // the lower id makes the offer, so two phones never both offer
    ensure(pid) {
      if (!this.enabled || !Call.on || pid === this.me() || !Call.members[pid]) return;
      if (this.pcs[pid] || Date.now() - (this.failed[pid] || 0) < 15000) return;
      if (this.me() < pid) this.create(pid, true);
    },
    create(pid, offer) {
      let pc;
      try { pc = new RTCPeerConnection({ iceServers: this.ice }); } catch (e) { this.enabled = false; return null; }
      const st = this.pcs[pid] = { pc, sender: null, audio: null, an: null, cand: [], ok: false, t0: Date.now() };
      if (offer) { st.sender = pc.addTransceiver('audio', { direction: 'sendrecv' }).sender; if (this.track()) st.sender.replaceTrack(this.track()).catch(() => {}); }
      pc.onicecandidate = e => { if (e.candidate) this.signal(pid, { k: 'ice', c: e.candidate.toJSON ? e.candidate.toJSON() : e.candidate }); };
      pc.ontrack = e => {
        const s = e.streams && e.streams[0] ? e.streams[0] : new MediaStream([e.track]);
        // a (muted) media element keeps the remote stream flowing into WebAudio on Chrome/WebView
        if (!st.audio) { st.audio = document.createElement('audio'); st.audio.autoplay = true; st.audio.muted = true; st.audio.setAttribute('playsinline', ''); document.body.appendChild(st.audio); }
        st.audio.srcObject = s; st.audio.muted = true;
        const p = st.audio.play(); if (p && p.catch) p.catch(() => {});
        try {
          const c = AC(); unlockAudio();
          const src = c.createMediaStreamSource(s), an = c.createAnalyser(), gain = c.createGain();
          an.fftSize = 512; gain.gain.value = 0;
          src.connect(an); an.connect(gain); gain.connect(c.destination);
          st.src = src; st.an = an; st.gain = gain; st.buf = new Float32Array(512);
        } catch (x) { console.warn('rtc audio', x); }
        this.watch();
      };
      const upd = () => {
        const s = pc.connectionState || pc.iceConnectionState;
        st.ok = s === 'connected' || s === 'completed';
        if (s === 'failed') { this.failed[pid] = Date.now(); this.close(pid); setTimeout(() => this.ensure(pid), 16000); }
        Call.renderBar();
      };
      pc.onconnectionstatechange = upd; pc.oniceconnectionstatechange = upd;
      // nothing after 12 s -> give up on direct, the relay keeps carrying the voice
      st.to = setTimeout(() => { if (!st.ok && this.pcs[pid] === st) { this.failed[pid] = Date.now(); this.close(pid); } }, 12000);
      if (offer) pc.createOffer().then(o => pc.setLocalDescription(o)).then(() => this.signal(pid, { k: 'offer', sdp: pc.localDescription.sdp })).catch(() => this.close(pid));
      Call.renderBar();
      return st;
    },
    async onSignal(from, d) {
      if (!d) return;
      if (d.k === 'no') { this.failed[from] = Date.now() + 1e9; this.close(from, true); return; }
      if (!this.enabled) { if (d.k === 'offer') this.signal(from, { k: 'no' }); return; }
      try {
        if (d.k === 'offer') {
          if (!Call.on) return;
          if (this.pcs[from]) this.close(from, true);
          const st = this.create(from, false); if (!st) return;
          await st.pc.setRemoteDescription({ type: 'offer', sdp: d.sdp });
          const tc = st.pc.getTransceivers()[0];
          if (tc) { tc.direction = 'sendrecv'; st.sender = tc.sender; if (this.track()) await tc.sender.replaceTrack(this.track()).catch(() => {}); }
          await st.pc.setLocalDescription(await st.pc.createAnswer());
          this.signal(from, { k: 'answer', sdp: st.pc.localDescription.sdp });
          this.flushCand(st);
        } else if (d.k === 'answer') {
          const st = this.pcs[from]; if (!st) return;
          await st.pc.setRemoteDescription({ type: 'answer', sdp: d.sdp });
          this.flushCand(st);
        } else if (d.k === 'ice') {
          const st = this.pcs[from]; if (!st) return;
          if (st.pc.remoteDescription) await st.pc.addIceCandidate(d.c).catch(() => {}); else st.cand.push(d.c);
        } else if (d.k === 'hear') this.hears[from] = Date.now();
        else if (d.k === 'bye') this.close(from, true);
      } catch (e) { console.warn('rtc', e); }
    },
    flushCand(st) { const c = st.cand; st.cand = []; c.forEach(x => st.pc.addIceCandidate(x).catch(() => {})); },
    close(pid, quiet) {
      const st = this.pcs[pid]; if (!st) return;
      delete this.pcs[pid]; clearTimeout(st.to);
      if (!quiet) this.signal(pid, { k: 'bye' });
      try { st.pc.close(); } catch (e) {}
      if (st.audio) { st.audio.srcObject = null; st.audio.remove(); }
      try { if (st.gain) st.gain.disconnect(); if (st.src) st.src.disconnect(); } catch (e) {}
      delete this.hears[pid];
      Call.renderBar();
    },
    closeAll() { Object.keys(this.pcs).forEach(p => this.close(p)); this.failed = {}; this.hears = {}; },
    connected(pid) { const s = this.pcs[pid]; return !!(s && s.ok); },
    // I really hear this player directly: sound measured on the direct link and packets still coming
    heard(pid) { const s = this.pcs[pid]; return !!(s && s.ok && s.verified); },
    hears: {},
    // the relay may stay quiet only if every other player told me they hear me directly, and I send audio
    allDirect() {
      if (!this.track()) return false;
      const now = Date.now();
      return Object.keys(Call.members).every(p => p === this.me() || (this.hears[p] && now - this.hears[p] < 5000));
    },
    muted: false,
    muteRemote(m) { this.muted = m; this.gains(); },
    gains() {
      const c = window.__ac;
      for (const pid in this.pcs) {
        const st = this.pcs[pid]; if (!st.gain) continue;
        const v = st.verified && st.ok && !this.muted && !Call.deaf ? 1.4 : 0;
        try { st.gain.gain.setTargetAtTime(v, st.gain.context.currentTime, 0.03); } catch (e) { st.gain.gain.value = v; }
      }
    },
    sendEnabled(on) { const t = this.stream && this.stream.getAudioTracks()[0]; if (t) t.enabled = on; },
    // speaking rings for direct audio
    watch() {
      if (this.watchT) return;
      this.watchT = setInterval(() => {
        let any = false;
        for (const pid in this.pcs) {
          const st = this.pcs[pid]; if (!st.an) continue; any = true;
          st.an.getFloatTimeDomainData(st.buf);
          let s = 0; for (let i = 0; i < st.buf.length; i++) s += st.buf[i] * st.buf[i];
          const rms = Math.sqrt(s / st.buf.length);
          st.lvl = rms;
          if (rms > 0.006 && st.ok && st.flow) { if (!st.verified) { st.verified = true; this.gains(); Call.renderBar(); } }
          if (rms > 0.01 && st.ok && st.verified) Call.speaking(pid, rms);
        }
        if (!any) { clearInterval(this.watchT); this.watchT = null; }
      }, 150);
      // packets still arriving? if not, stop trusting the direct link
      this.statT = this.statT || setInterval(async () => {
        const ids = Object.keys(this.pcs);
        if (!ids.length) return;
        for (const pid of ids) {
          const st = this.pcs[pid]; if (!st) continue;
          let pk = 0;
          try { (await st.pc.getStats()).forEach(r => { if (r.type === 'inbound-rtp' && (r.kind === 'audio' || r.mediaType === 'audio')) pk += r.packetsReceived || 0; }); } catch (e) {}
          st.flow = pk > (st.pk || 0); st.pk = pk; st.pkTotal = pk;
          if ((!st.flow || !st.ok) && st.verified) { st.verified = false; this.gains(); Call.renderBar(); }
          if (st.verified) this.signal(pid, { k: 'hear' });
        }
      }, 1000);
    },
    diag() {
      const out = [];
      for (const pid in this.pcs) {
        const st = this.pcs[pid], p = playerById(pid);
        out.push(`${p ? p.name : pid}: ${st.pc.connectionState || st.pc.iceConnectionState}${st.verified ? ' ✅sun raha' : ''} pk=${st.pkTotal || 0} lvl=${(st.lvl || 0).toFixed(3)} sunta-hai-mujhe=${this.hears[pid] && Date.now() - this.hears[pid] < 5000 ? 'haan' : 'nahi'}`);
      }
      return out.join('\n') || 'direct: koi nahi' + (this.enabled ? '' : ' (WebRTC nahi hai)');
    }
  };
  window.Rtc = Rtc;

  const Live = {
    seq: 0, timer: null, players: {}, kind: '', hold: false, lastRemote: 0, hang: 0, floor: 0.01,
    // PCM16 16k base64 -> {pcm8: Int16Array at 8 kHz, rms}
    down(b64) {
      const u = b64ToAb(b64), v = new DataView(u), n = (u.byteLength >> 2), out = new Int16Array(n);
      let s = 0;
      for (let i = 0; i < n; i++) { const x = (v.getInt16(4 * i, true) + v.getInt16(4 * i + 2, true)) >> 1; out[i] = x; s += x * x; }
      return { pcm: out, rms: n ? Math.sqrt(s / n) / 32768 : 0 };
    },
    isParty() { return (G.mode === 'host' || G.mode === 'client') && NET; },
    myPid() { return G.mode === 'host' ? 'host' : G.myId; },
    // kind: 'turn' (my imitation), 'ptt' (hold to talk) or 'call' (open mic group call)
    begin(kind) {
      this.end();
      if (!this.isParty()) return;
      this.kind = kind === true ? 'ptt' : kind === false ? 'turn' : kind;
      this.timer = setInterval(() => this.flush(), kind === 'call' ? 120 : 200);
    },
    flush() {
      const d = Mic.drain();
      if (!d || !this.isParty()) return;
      const { pcm, rms } = this.down(d);
      if (this.kind === 'call') {
        Call.level = rms;
        const silent = this.hold || Call.muted;
        Rtc.sendEnabled(!silent);
        if (silent) return;                                                    // game audio playing / muted
        // adaptive voice gate: follows the room's background noise, so normal speech always opens it
        this.floor = rms < this.floor ? this.floor * 0.7 + rms * 0.3 : this.floor * 0.985 + rms * 0.015;
        let thr = Math.max(0.004, Math.min(0.03, this.floor * 2.5));
        // the phone's own mic (no browser echo canceller) hears the loudspeaker: a bit stricter then
        if (Call.engine === 'native' && Date.now() - this.lastRemote < 300) thr = Math.max(thr, 0.025);
        if (rms > thr) { this.hang = Date.now() + 700; Call.meSpeaking(); }
        if (Date.now() > this.hang) return;
        if (Rtc.allDirect()) return;                                           // everyone hears me directly
      }
      const msg = JSON.stringify({ t: 'live', pid: this.myPid(), s: this.seq++, c: 'a', a: abToB64(ADPCM.encode(pcm).buffer), k: this.kind });
      this.tx++;
      if (G.mode === 'host') NET.broadcast(msg); else NET.send(msg);
    },
    end() { if (this.timer) { clearInterval(this.timer); this.timer = null; if (this.kind !== 'call') this.flush(); } this.kind = ''; },
    // play someone else's chunk
    rx: {}, tx: 0,
    play(msg) {
      if (msg.k === 'call') this.rx[msg.pid] = (this.rx[msg.pid] || 0) + 1;
      if (msg.pid === this.myPid() || G.recording) return;   // never play into my own recording
      if (msg.k === 'call' && (!Call.on || Call.deaf || Rtc.heard(msg.pid))) return;   // speaker off / already heard directly
      const c = AC(); unlockAudio();
      const bytes = Uint8Array.from(atob(msg.a), ch => ch.charCodeAt(0));
      if (bytes.length < 4) return;
      let d;
      if (msg.c === 'a') d = ADPCM.decode(bytes);
      else { d = new Float32Array(bytes.length); for (let i = 0; i < bytes.length; i++) d[i] = Scorer.MU[bytes[i]]; }
      const n = d.length, buf = c.createBuffer(1, n, 8000);
      buf.getChannelData(0).set(d);
      const st = this.players[msg.pid] || (this.players[msg.pid] = { next: 0, gain: null, g: 3 });
      if (!st.gain) {
        st.gain = c.createGain(); const lim = c.createDynamicsCompressor();
        lim.threshold.value = -10; lim.knee.value = 6; lim.ratio.value = 12; lim.attack.value = 0.003; lim.release.value = 0.15;
        st.gain.connect(lim).connect(c.destination);
      }
      // auto volume: quiet phones are boosted so every voice comes out clear
      let pr = 0; for (let i = 0; i < d.length; i += 2) pr += d[i] * d[i]; pr = Math.sqrt(pr / Math.max(1, d.length / 2));
      if (pr > 0.004) { const want = Math.max(1.5, Math.min(12, 0.16 / pr)); st.g = st.g * 0.7 + want * 0.3; }
      st.gain.gain.value = msg.k === 'call' ? st.g * Call.volume : 1.8;
      const now = c.currentTime;
      if (st.next < now + 0.03 || st.next > now + 0.9) st.next = now + 0.18; // jitter buffer
      const src = c.createBufferSource();
      src.buffer = buf; src.connect(st.gain);
      src.start(st.next); st.next += buf.duration;
      this.lastRemote = Date.now() + Math.max(0, (st.next - now) * 1000);
      const p = playerById(msg.pid);
      let rms = 0; for (let i = 0; i < n; i += 4) rms += d[i] * d[i]; rms = Math.sqrt(rms / (n / 4));
      if (msg.k === 'call' || msg.k === 'ptt' || msg.ptt) Call.speaking(msg.pid, rms);
      else if (currentOnStage === msg.pid) {
        $('#screenTag').textContent = '🔴 LIVE: ' + (p ? p.name : ''); $('#screenTag').classList.add('on');
        $('#watchSub').textContent = '🔴 LIVE — abhi bol raha hai, suno! 👂';
        talking(true); setTimeout(() => setMouth(rms * 7), Math.max(0, (st.next - buf.duration - now) * 1000));
        clearTimeout(this.liveOff); this.liveOff = setTimeout(() => { talking(false); $('#screenTag').classList.remove('on'); }, 900);
      }
    }
  };

  window.Live = Live;
  // ---------------- party voice: everyone hears everyone automatically; one mic button to talk any time
  const Call = {
    on: false, mic: false, wantMic: false, paused: false, deaf: false, muted: false, level: 0, volume: 1,
    members: {}, mics: {}, talkers: {}, checkT: null, engine: '',
    send(o) { if (!Live.isParty()) return; const m = JSON.stringify(Object.assign({ t: 'callst', pid: Live.myPid() }, o)); if (G.mode === 'host') NET.broadcast(m); else NET.send(m); },
    announce(quiet) { if (this.on) this.send({ on: 1, mic: this.mic ? 1 : 0, quiet: quiet ? 1 : 0 }); },
    audioMode(on) { /* phone call mode sends sound to the earpiece on some phones: keep the normal loudspeaker */ },
    // join as a listener (no mic needed)
    join() {
      if (this.on || !Live.isParty()) return;
      this.on = true; this.members[Live.myPid()] = true;
      this.announce(true);
      setTimeout(() => { if (this.on && !this.mic) toast('🎙 Baat karni hai? Mic button dabao — sab sunenge', 3500); }, 1800);
      Object.keys(this.members).forEach(p => Rtc.ensure(p));
    },
    async openMic() {
      // the web engine also feeds the direct (WebRTC) call, so it is tried first
      const pref = localStorage.getItem('mnCallEngine') || 'web';
      const order = native ? [pref, pref === 'web' ? 'native' : 'web'] : ['web'];
      for (const e of order) {
        if (await Mic.startWith(e, true)) { this.engine = e; Rtc.setStream(e === 'web' ? WebRec.stream : null); this.audioMode(true); return true; }
      }
      return false;
    },
    async micOn() {
      if (this.mic) return true;
      if (this.opening) return this.opening;
      if (!Live.isParty()) return false;
      this.join();
      if (G.recording || this.paused) { this.wantMic = true; toast('🎤 Aapki baari ke baad mic chalu hoga'); this.render(); return false; }
      this.opening = (async () => {
        unlockAudio();
        if (!(await ensureMic())) return false;
        if (Mic.busy) Mic.stop();
        if (!(await this.openMic())) { toast(micErrorText(Mic.error()), 5000); return false; }
        this.mic = true; this.wantMic = true;
        Live.begin('call');
        this.announce();
        SFX.callOn();
        this.watchSilent();
        return true;
      })();
      const ok = await this.opening; this.opening = null; this.render();
      return ok;
    },
    micOff(keepWant) {
      if (!keepWant) this.wantMic = false;
      if (!this.mic) { this.render(); return; }
      clearTimeout(this.checkT);
      Live.end(); Rtc.setStream(null);
      if (Mic.busy && !G.recording) Mic.stop();
      this.mic = false; this.audioMode(false);
      this.announce(keepWant);
      if (!keepWant) SFX.callOff();
      this.render();
    },
    toggleMic() { if (this.mic || (this.wantMic && this.paused)) this.micOff(); else this.micOn(); },
    toggleDeaf() {
      this.deaf = !this.deaf;
      Rtc.muteRemote(!!G.recording); Rtc.gains();
      toast(this.deaf ? '🔇 Dusron ki awaaz band' : '🔊 Dusron ki awaaz chalu');
      this.render();
    },
    // if this mic engine gives nothing for 4 s, switch to the other one once
    watchSilent() {
      clearTimeout(this.checkT);
      if (!native) return;
      this.checkT = setTimeout(async () => {
        if (!this.mic || this.paused || G.recording) return;
        if (Mic.peak() > 0.0005) { localStorage.setItem('mnCallEngine', this.engine); return; }
        Live.end(); Mic.stop();
        const other = this.engine === 'web' ? 'native' : 'web';
        if (await Mic.startWith(other, true)) { this.engine = other; Rtc.setStream(other === 'web' ? WebRec.stream : null); localStorage.setItem('mnCallEngine', other); toast('🔧 Dusra mic tarika laga diya'); }
        else if (!(await this.openMic())) { this.micOff(); toast(micErrorText(Mic.error()), 5000); return; }
        Live.begin('call');
      }, 4000);
    },
    // my recording turn / mic test: release the mic and mute others, then go back
    pause() {
      if (this.paused) return;
      this.paused = true;
      Rtc.muteRemote(true);
      if (this.mic) this.micOff(true);
      this.render();
    },
    async resume() {
      if (!this.paused) return;
      this.paused = false;
      Rtc.muteRemote(false);
      if (this.wantMic && Live.isParty()) await this.micOn();
      this.render();
    },
    leave() {
      this.micOff();
      Rtc.closeAll(); Rtc.stream = null;
      if (this.on) this.send({ on: 0 });
      this.on = false;
      delete this.members[Live.myPid()];
    },
    meSpeaking() { this.speaking(Live.myPid(), this.level); },
    speaking(pid, rms) {
      this.talkers[pid] = Date.now();
      clearTimeout(this.talkT); this.talkT = setTimeout(() => this.renderTalk(), 650);
      this.renderTalk();
    },
    renderTalk() {
      const now = Date.now(), names = [];
      for (const pid of Object.keys(this.talkers)) {
        if (now - this.talkers[pid] > 600) { delete this.talkers[pid]; continue; }
        const p = playerById(pid); if (p) names.push(p.id === Live.myPid() ? 'Aap' : p.name);
      }
      const b = $('#talkBubble');
      if (names.length) { b.textContent = '🗣 ' + names.join(', ') + (names.length > 1 ? ' bol rahe hain' : ' bol raha hai…'); b.classList.add('on'); }
      else b.classList.remove('on');
      $$('.chip, .pl').forEach(el => el.classList.toggle('speaking', !!(el.dataset.pid && this.talkers[el.dataset.pid])));
      $$('#callBar .cm').forEach(el => el.classList.toggle('talk', !!this.talkers[el.dataset.cpid]));
    },
    onStatus(msg) {
      if (msg.on) this.members[msg.pid] = true; else delete this.members[msg.pid];
      const had = !!this.mics[msg.pid];
      this.mics[msg.pid] = !!(msg.on && msg.mic);
      if (msg.on) Rtc.ensure(msg.pid); else Rtc.close(msg.pid, true);
      const p = playerById(msg.pid);
      if (p && msg.pid !== Live.myPid() && !msg.quiet && !had && this.mics[msg.pid]) SFX.blip();
      this.render();
    },
    diag() {
      const me = Live.myPid(), lines = [];
      lines.push(`Main: ${me} | mic ${this.mic ? 'ON' : 'off'} (${this.engine || '-'}) | level ${(this.level || 0).toFixed(3)} | bheja ${Live.tx}`);
      lines.push(`Net: ${NET === window.Online ? 'online, servers ' + (Online._up ? Online._up().length : '?') : 'Wi-Fi'}${Online.weak ? ' (kamzor)' : ''}`);
      for (const pid of Object.keys(this.members)) if (pid !== me) {
        const p = playerById(pid);
        lines.push(`${p ? p.name : pid}: mic ${this.mics[pid] ? 'ON' : 'off'} | relay se mila ${Live.rx[pid] || 0}`);
      }
      lines.push(Rtc.diag());
      return lines.join('\n');
    },
    reset() { this.leave(); this.members = {}; this.mics = {}; this.talkers = {}; this.paused = false; this.deaf = false; this.wantMic = false; this.render(); },
    render() {
      const party = !!(Live.isParty() && (G.mode === 'host' || G.myId));
      if (party && !this.on) this.join();
      const btn = $('#callBtn');
      btn.classList.toggle('hidden', !party);
      btn.classList.toggle('on', this.mic);
      btn.classList.toggle('paused', !this.mic && this.wantMic && this.paused);
      btn.querySelector('span').textContent = this.mic ? 'Mic ON' : (this.wantMic && this.paused ? 'Baari ke baad' : 'Bolo');
      const spk = $('#callMute');
      spk.classList.toggle('hidden', !party);
      spk.textContent = this.deaf ? '🔇' : '🔊';
      $('#pttBtn').classList.add('hidden');
      $$('[data-pid]').forEach(el => el.classList.toggle('incall', !!this.members[el.dataset.pid]));
      this.renderBar();
    },
    // call bar: who is here, whose mic is on, who is talking, and how each one is connected
    renderBar() {
      const bar = $('#callBar'); if (!bar) return;
      if (!this.on || !Live.isParty()) { bar.classList.remove('on'); bar.innerHTML = ''; return; }
      const me = Live.myPid();
      const ids = (G.players || []).map(p => p.id).filter(id => this.members[id]);
      bar.innerHTML = `<b>${this.paused ? '⏸' : '🔊'}</b>` + ids.map(pid => {
        const p = playerById(pid), name = pid === me ? 'Aap' : (p ? p.name : '?');
        const mic = (pid === me ? this.mic : this.mics[pid]) ? '🎙' : '🔇';
        const how = pid === me ? '' : Rtc.heard(pid) ? '🔗' : '☁️';
        const col = p ? COLORS[p.cidx % COLORS.length][0] : '#fff';
        return `<span class="cm${this.talkers[pid] ? ' talk' : ''}${(pid === me ? this.mic : this.mics[pid]) ? ' mic' : ''}" data-cpid="${esc(pid)}" style="--pc:${col}">${mic}${how} ${esc(name)}</span>`;
      }).join('');
      bar.classList.add('on');
    }
  };
  window.Call = Call;

  function speakBubble(p, rms) { if (p) Call.speaking(p.id, rms); }
  // the mic button: tap = mic on/off, hold = talk only while holding
  function setupPtt() {
    const btn = $('#callBtn');
    let t0 = 0, wasOn = false, down = false;
    btn.addEventListener('pointerdown', e => {
      e.preventDefault(); e.stopPropagation();
      if (down) return;
      down = true; t0 = Date.now(); wasOn = Call.mic || (Call.wantMic && Call.paused);
      if (!wasOn) Call.micOn();
    });
    const up = async e => {
      if (!down) return;
      down = false;
      const held = Date.now() - t0 > 600;
      if (wasOn) { if (!held || e.type === 'pointerup') Call.micOff(); return; }
      if (held) { if (Call.opening) await Call.opening; Call.micOff(); }   // push-to-talk released
    };
    btn.addEventListener('pointerup', up);
    btn.addEventListener('pointercancel', up);
    btn.addEventListener('click', e => e.stopPropagation());
    G.stopPtt = () => {};
    $('#callMute').addEventListener('click', e => { e.stopPropagation(); Call.toggleDeaf(); });
    $('#callBar').addEventListener('click', e => { e.stopPropagation(); confirmBox('📞 Call ki jaankari (screenshot bhejo agar dikkat ho):\n\n' + Call.diag()); });
  }
  function pttVisible() { Call.render(); }

  // ---------------- mic test screen
  const MicTest = {
    wav: '',
    open(back) {
      G.micBack = back || 'pHome';
      this.wav = ''; $('#mtPlay').disabled = true;
      $('#mtResult').textContent = '"Test karo" dabao aur 3 second bolo: "Hello, mic check, 1 2 3!"';
      $('#mtResult').className = 'info';
      this.renderEngine(); $('#mtDiag').textContent = native ? '' : 'Browser mode';
      show('pMic');
    },
    renderEngine() {
      $$('#pMic [data-eng]').forEach(b => b.classList.toggle('on', b.dataset.eng === Mic.engine));
      $$('#pMic [data-eng=native]').forEach(b => b.disabled = !native);
    },
    async run(engine, secs = 3) {
      unlockAudio();
      if (!(await ensureMic())) return null;
      Music.stop();
      $('#mtResult').textContent = '🔴 Bolo… (' + (engine === 'web' ? 'WebView mic' : 'Native mic') + ')'; $('#mtResult').className = 'info';
      const ok = await Mic.startWith(engine);
      if (!ok) { const d = Mic.info(); d.engine = engine; $('#mtDiag').textContent = diagText(d); return { ok: false, engine, err: Mic.err, peak: 0 }; }
      const t0 = Date.now();
      while (Date.now() - t0 < secs * 1000) {
        const lv = Mic.level();
        $('#mtLevel').style.width = Math.min(100, Math.max(2, lv * 220)) + '%';
        $('#mtProg').style.width = ((Date.now() - t0) / (secs * 10)) + '%';
        await sleep(50);
      }
      const d = Mic.info();
      const wav = Mic.stop();
      $('#mtLevel').style.width = '0%';
      let peak = 0;
      if (wav) { const x = Scorer.parseWav(b64ToAb(wav)); if (x) for (let i = 0; i < x.length; i++) { const a = Math.abs(x[i]); if (a > peak) peak = a; } }
      d.peak = +peak.toFixed(4); d.bytes = wav ? Math.round(wav.length * .75) : 0;
      $('#mtDiag').textContent = diagText(d);
      return { ok: !!wav, engine, wav, peak, err: Mic.error() };
    },
    report(r) {
      const name = r.engine === 'web' ? 'WebView mic' : 'Native mic';
      if (!r.ok) { $('#mtResult').textContent = '❌ ' + name + ': ' + micErrorText(r.err); $('#mtResult').className = 'warn'; return; }
      this.wav = r.wav; $('#mtPlay').disabled = false;
      if (r.peak < 0.002) { $('#mtResult').textContent = '❌ ' + name + ' se bilkul awaaz nahi aayi.'; $('#mtResult').className = 'warn'; }
      else if (r.peak < 0.03) { $('#mtResult').textContent = '⚠️ ' + name + ' kaam kar raha hai par awaaz dheemi hai (' + Math.round(r.peak * 100) + '%). Paas se bolo. ▶ Suno se check karo.'; $('#mtResult').className = 'info'; Mic.engine = r.engine; }
      else { $('#mtResult').textContent = '✅ ' + name + ' badhiya kaam kar raha hai! (level ' + Math.round(r.peak * 100) + '%) ▶ Suno dabake apni awaaz suno.'; $('#mtResult').className = 'ok'; Mic.engine = r.engine; SFX.ding(); }
      this.renderEngine();
    },
    async test() { $('#mtTest').disabled = $('#mtFix').disabled = true; this.report(await this.run(Mic.engine) || { ok: false, engine: Mic.engine, err: 'no-permission' }); $('#mtTest').disabled = $('#mtFix').disabled = false; },
    async autofix() {
      if (!native) return this.test();
      $('#mtTest').disabled = $('#mtFix').disabled = true;
      const results = [];
      for (const e of ['native', 'web']) {
        $('#mtResult').textContent = '🔍 ' + (e === 'web' ? 'WebView mic' : 'Native mic') + ' check… bolte raho!';
        const r = await this.run(e, 2.5);
        if (!r) break;
        results.push(r);
        if (r.ok && r.peak >= 0.03) break;
      }
      const best = results.filter(r => r.ok).sort((a, b) => b.peak - a.peak)[0];
      this.report(best || results[results.length - 1] || { ok: false, engine: 'native', err: 'no-permission' });
      $('#mtTest').disabled = $('#mtFix').disabled = false;
    },
    async play() {
      if (!this.wav) return;
      const c = AC(); unlockAudio();
      const x = Scorer.parseWav(b64ToAb(this.wav));
      let peak = 0; for (let i = 0; i < x.length; i++) peak = Math.max(peak, Math.abs(x[i]));
      const g = peak > 0.001 ? Math.min(30, 0.8 / peak) : 1;
      const buf = c.createBuffer(1, x.length, 16000), d = buf.getChannelData(0);
      for (let i = 0; i < x.length; i++) d[i] = x[i] * g;
      const s = c.createBufferSource(); s.buffer = buf; s.connect(c.destination); s.start();
    }
  };

  // Player's own turn on THIS device. Resolves {wav, score, parts, silent}.
  function recordTurn(p, m, handoff) {
    return new Promise(resolve => {
      bringOn(p);
      if (G.stopPtt) G.stopPtt();
      Music.stop(); Crowd.stop();
      $('#pTurn').style.setProperty('--pc', COLORS[p.cidx][0]);
      $('#turnKicker').textContent = handoff ? '📱 PHONE IS PLAYER KO DO' : 'AAPKI BAARI';
      $('#turnWho').textContent = p.name;
      $('#turnMeme').textContent = '“' + m.title + '”';
      $('#turnControls').classList.remove('hidden');
      $('#recBox').classList.add('hidden'); $('#judging').classList.add('hidden'); $('#retryBox').classList.add('hidden');
      $('#readyBtn').disabled = false;
      show('pTurn');
      SFX.turn();
      if (native) App.vibrate(120);
      screenPoster(m);
      let tries = 0;
      $('#replayMeme').onclick = async () => {
        $('#replayMeme').disabled = $('#readyBtn').disabled = true;
        await playMeme(m, 'DOBARA SUNO');
        $('#replayMeme').disabled = $('#readyBtn').disabled = false;
      };
      const finish = r => { G.recording = false; Call.resume(); resolve(r); };
      $('#skipBtn').onclick = () => finish({ wav: '', score: 0, parts: { voice: 0, tone: 0, rhythm: 0, timing: 0 }, silent: true });
      $('#retryBtn').onclick = () => { $('#retryBox').classList.add('hidden'); $('#readyBtn').onclick(); };
      $('#readyBtn').onclick = async () => {
        unlockAudio();
        if (!(await ensureMic())) return;
        Call.pause();
        tries++;
        G.recording = true;
        $('#turnControls').classList.add('hidden'); $('#recBox').classList.remove('hidden');
        $('#recUi').classList.add('hidden'); $('#countdown').classList.remove('hidden'); $('#micWarn').classList.add('hidden');
        for (const n of ['3', '2', '1']) {
          const c = $('#countdown'); c.textContent = n; c.style.animation = 'none'; void c.offsetWidth; c.style.animation = '';
          SFX.beep(); await sleep(800);
        }
        SFX.go();
        await sleep(350);                       // let the "go" sound end before the mic opens
        const ok = await Mic.start();
        if (!ok) {
          G.recording = false;
          toast(micErrorText(Mic.error()), 6000);
          $('#turnControls').classList.remove('hidden'); $('#recBox').classList.add('hidden');
          return;
        }
        Live.begin(false);
        if (native) App.vibrate(60);
        $('#countdown').classList.add('hidden'); $('#recUi').classList.remove('hidden');
        talking(true);
        const maxMs = Math.min(10, m.dur + 1.8) * 1000, t0 = Date.now();
        let stopped = false;
        $('#stopBtn').onclick = () => { if (Date.now() - t0 > 700) stopped = true; };
        while (!stopped && Date.now() - t0 < maxMs) {
          const lv = Mic.level();
          setMouth(Math.min(1, lv * 2.2));
          $('#levelBar').style.width = Math.min(100, Math.max(2, lv * 220)) + '%';
          $('#recProg').style.width = ((Date.now() - t0) / maxMs * 100) + '%';
          if (Date.now() - t0 > 2000 && Mic.peak() < 0.002) $('#micWarn').classList.remove('hidden');
          await sleep(50);
        }
        Live.end();
        const wav = Mic.stop();
        talking(false);
        $('#recBox').classList.add('hidden'); $('#judging').classList.remove('hidden');
        $('#judging').textContent = '🧑‍⚖️ Judges soch rahe hain…';
        let res = null, err = '';
        try { if (wav) res = await Scorer.scoreClip(memeAudioUrl(m), b64ToAb(wav)); else err = Mic.error() || 'empty'; }
        catch (e) { console.error(e); err = e.message || String(e); }
        $('#judging').classList.add('hidden');
        const diag = Mic.info();
        if ((!res || res.silent) && native && !G.triedOther && (res ? res.peak < 0.002 : true)) {
          // nothing came through this engine: switch to the other one automatically
          G.triedOther = true;
          Mic.engine = Mic.other(Mic.cur || Mic.engine);
          $('#retryText').textContent = '🔧 Is phone pe pehla mic tarika kaam nahi kiya. Dusra tarika (' + (Mic.engine === 'web' ? 'WebView mic' : 'Native mic') + ') laga diya — ek baar phir bolo!';
          $('#retryDiag').textContent = diagText(diag);
          $('#retryBtn').textContent = '🔁 Phir se bolo';
          $('#retryBox').classList.remove('hidden');
          G.recording = false; SFX.oops();
          return;
        }
        if (!res || res.silent) {
          $('#retryDiag').textContent = diagText(diag);
          // nothing usable recorded: explain and let them try again instead of silently giving 0
          const why = err ? micErrorText(err)
            : res.peak < 0.002 ? '🎤 Mic se bilkul awaaz nahi aayi. Phone ka neeche wala mic dhakna mat, aur zor se bolo!'
              : '🤫 Awaaz bahut dheemi thi. Phone muh ke paas rakh ke zor se bolo!';
          $('#retryText').textContent = why;
          $('#retryBtn').textContent = tries >= 3 ? '🔁 Ek aur baar' : '🔁 Phir se bolo';
          $('#retryBox').classList.remove('hidden');
          G.recording = false;
          SFX.oops();
          return;
        }
        G.triedOther = false;
        Mic.engine = Mic.cur || Mic.engine;   // this engine works: remember it
        finish({ wav, score: res.score, parts: res.parts, silent: false });
      };
    });
  }

  // Plays a recording on stage + reveals the score. Same on every device.
  async function performShow(msg) {
    const p = playerById(msg.pid) || { name: '?', cidx: 0, id: msg.pid };
    hidePanels(); Music.stop(); Crowd.start();
    await bringOn(p);
    renderHud(p.id);
    if (msg.wav) {
      try {
        const c = AC(); unlockAudio();
        const buf = await c.decodeAudioData(b64ToAb(msg.wav));
        const src = c.createBufferSource(), an = c.createAnalyser(), g = c.createGain();
        g.gain.value = 1.6; an.fftSize = 1024;
        src.buffer = buf; src.connect(g); g.connect(an); an.connect(c.destination);
        const data = new Float32Array(an.fftSize);
        $('#screenTag').textContent = '🎤 ' + p.name.toUpperCase() + ' KI NAKAL'; $('#screenTag').classList.add('on');
        talking(true);
        Live.hold = true;
        await new Promise(res => {
          let end = false;
          src.onended = () => { end = true; res(); };
          src.start();
          (function loop() {
            if (end) return;
            an.getFloatTimeDomainData(data);
            let s = 0; for (let i = 0; i < data.length; i++) s += data[i] * data[i];
            setMouth(Math.sqrt(s / data.length) * 7);
            requestAnimationFrame(loop);
          })();
          setTimeout(() => { if (!end) { end = true; try { src.stop(); } catch (e) {} res(); } }, (buf.duration + 1) * 1000);
        });
        Live.hold = false;
      } catch (e) { console.error(e); }
      talking(false);
      $('#screenTag').classList.remove('on');
    }
    // score reveal
    $('#pScore').style.setProperty('--pc', COLORS[p.cidx][0]);
    $('#scoreWho').textContent = p.name;
    const big = $('#bigScore'); big.classList.remove('fail');
    $('#verdict').textContent = '🥁 …'; $('#pointsLine').textContent = ''; $('#pointsLine').className = '';
    const labels = { voice: '🗣 Dialog/Awaaz', tone: '🎵 Tone', rhythm: '🥁 Rhythm', timing: '⏱ Timing' };
    $('#parts').innerHTML = Object.keys(labels).map(k => `<div><span>${labels[k]}<em>${msg.parts[k]}%</em></span><i><b style="width:0" data-w="${msg.parts[k]}"></b></i></div>`).join('');
    show('pScore');
    SFX.drumroll(1.3);
    const t0 = Date.now();
    while (Date.now() - t0 < 1300) { big.innerHTML = (Math.random() * 100 | 0) + '<small>%</small>'; SFX.tick(); await sleep(70); }
    big.innerHTML = msg.score + '<small>%</small>';
    $$('#parts b').forEach(b => b.style.width = b.dataset.w + '%');
    let verdict, good = msg.pts > 0;
    if (msg.silent) verdict = '🤐 Kuch bola hi nahi!';
    else if (msg.score >= 85) verdict = '🔥 HUBAHU COPY! Legend!';
    else if (msg.score >= 70) verdict = '😂 Zabardast Nakal!';
    else if (msg.score >= 55) verdict = '👍 Badhiya, chalega!';
    else if (msg.score >= PASS) verdict = '😅 Bas pass ho gaye!';
    else verdict = '🍅 Nakal FAIL!';
    $('#verdict').textContent = verdict;
    const rec = Stats.addPerformance(p.name, G.curMeme ? G.curMeme.title : '', msg.score, msg.silent);
    if (rec) { $('#pointsLine').dataset.rec = rec; }
    if (good) {
      $('#pointsLine').textContent = `+${msg.pts} points 🎉`; $('#pointsLine').className = 'good';
      crowd('cheer'); SFX.applause(msg.score >= 70 ? 3 : 2, msg.score >= 70 ? .6 : .35);
      floatEmojis(msg.score >= 70 ? ['👏', '😂', '🔥', '💯', '🤣', '⭐'] : ['👏', '🙂', '👍'], msg.score >= 70 ? 18 : 8);
      if (msg.score >= 70) SFX.laugh(msg.score >= 85 ? 2.4 : 1.6);
      if (msg.score >= 85) { confetti(); SFX.airhorn(); }
      if (rec === 'top1') { setTimeout(() => { toast('🏆 NAYA RECORD! Ab tak ki sabse best nakal!', 3500); SFX.fanfare(); }, 900); }
    } else {
      big.classList.add('fail');
      $('#pointsLine').textContent = `0 points (${PASS}% chahiye tha)`; $('#pointsLine').className = 'bad';
      crowd('boo'); SFX.trombone(); setTimeout(() => SFX.boo(), 600); tomatoes(); floatEmojis(['😴', '🙄', '👎', '🤦'], 6);
    }
    await sleep(3400);
    crowd('calm');
  }

  // ------------------------------------------------------------------ leaderboard (saved on this phone)
  const Stats = {
    load() {
      try { return Object.assign({ players: {}, top: [] }, JSON.parse(localStorage.getItem('mnStats') || '{}')); }
      catch (e) { return { players: {}, top: [] }; }
    },
    save(s) { localStorage.setItem('mnStats', JSON.stringify(s)); },
    key: n => String(n).trim().toLowerCase(),
    entry(s, name) {
      const k = this.key(name);
      return s.players[k] || (s.players[k] = { name, games: 0, wins: 0, points: 0, bestGame: 0, nakals: 0, bestNakal: 0, sum: 0 });
    },
    // returns 'top1' for a new all-time best, 'top' if it entered the top list, '' otherwise
    addPerformance(name, meme, score, silent) {
      const s = this.load(), e = this.entry(s, name);
      e.name = name; e.nakals++; e.sum += score; if (score > e.bestNakal) e.bestNakal = score;
      let rec = '';
      if (!silent && score > 0) {
        const prevBest = s.top.length ? s.top[0].score : -1;
        const item = { name, meme, score, at: Date.now() };
        s.top.push(item);
        s.top.sort((a, b) => b.score - a.score || a.at - b.at);
        s.top = s.top.slice(0, 25);
        if (s.top.includes(item)) rec = (prevBest >= 0 && score > prevBest) ? 'top1' : 'top';
      }
      this.save(s);
      return rec;
    },
    addGame(players) {
      const s = this.load(), sorted = players.slice().sort((a, b) => b.score - a.score);
      sorted.forEach((p, i) => {
        const e = this.entry(s, p.name);
        e.name = p.name; e.games++; e.points += p.score; if (p.score > e.bestGame) e.bestGame = p.score;
        if (i === 0 && players.length > 1 && p.score > 0 && p.score > sorted[1].score) e.wins++;
      });
      s.games = (s.games || 0) + 1;
      this.save(s);
    },
    reset() { localStorage.setItem('mnStats', '{}'); }
  };
  window.Stats = Stats;
  function renderLeader(tab) {
    const s = Stats.load();
    $$('.tab').forEach(t => t.classList.toggle('on', t.dataset.tab === tab));
    const medal = i => ['🥇', '🥈', '🥉'][i] || '#' + (i + 1);
    let html = '';
    if (tab === 'champs') {
      const list = Object.values(s.players).filter(p => p.games > 0 || p.nakals > 0)
        .sort((a, b) => b.wins - a.wins || b.points - a.points).slice(0, 20);
      html = list.length ? `<div class="lrow head"><span></span><span class="ln">Naam</span><span>🏆 Jeet</span><span>Points</span><span>Best</span></div>` +
        list.map((p, i) => `<div class="lrow"><span>${medal(i)}</span><span class="ln">${esc(p.name)}<small>${p.games} show • avg ${p.nakals ? Math.round(p.sum / p.nakals) : 0}%</small></span><span>${p.wins}</span><span>${p.points}</span><span>${p.bestNakal}%</span></div>`).join('')
        : '<div class="empty">Abhi koi record nahi. Ek game khelo! 🎤</div>';
    } else {
      html = s.top.length ? s.top.slice(0, 20).map((t, i) =>
        `<div class="lrow top"><span>${medal(i)}</span><span class="ln">${esc(t.name)}<small>“${esc(t.meme)}”</small></span><span class="sc">${t.score}%</span></div>`).join('')
        : '<div class="empty">Abhi koi nakal record nahi hui. 🎤</div>';
    }
    $('#leaderBody').innerHTML = html;
    $('#leaderSub').textContent = `Is phone pe ab tak ${s.games || 0} show khele gaye`;
  }
  function openLeader(back) {
    G.leaderBack = back || 'pHome';
    renderLeader('champs');
    show('pLeader');
  }

  // ------------------------------------------------------------------ message handling (all devices)
  async function handle(msg) {
    switch (msg.t) {
      case 'start':
        G.players = msg.players; G.rounds = msg.rounds; G.running = true;
        hud(true); renderHud(); return;
      case 'meme': {
        const m = memeById(msg.memeId);
        G.curMeme = m;
        Scorer.memeFeatures(memeAudioUrl(m)).catch(() => {});
        $('#roundPill').textContent = `ROUND ${msg.round}/${msg.rounds}`;
        $('#titleKicker').textContent = `ROUND ${msg.round}`;
        $('#titleMeme').textContent = '“' + m.title + '”';
        $('#titleSub').textContent = 'Dhyan se suno! 👂 Phir isi ki nakal karni hai';
        show('pTitle'); Music.stop(); Crowd.start(); SFX.fanfare();
        currentOnStage = null; perf.classList.add('away');
        await sleep(1700);
        $('#pTitle').classList.remove('show');
        Crowd.stop();
        await playMeme(m);
        await sleep(400);
        return;
      }
      case 'turn': {
        const p = playerById(msg.pid);
        renderHud(msg.pid);
        if (G.mode === 'client' && msg.pid === G.myId) {
          const clip = await recordTurn(p, G.curMeme, false);
          $('#judging').textContent = '📤 Bhej rahe hain…';
          NET.send(JSON.stringify(Object.assign({ t: 'clip', pid: G.myId }, clip, { wav: shrink(clip.wav) })));
          return;
        }
        if (msg.pid !== G.myId) {
          hidePanels();
          await bringOn(p);
          $('#pWatch').style.setProperty('--pc', COLORS[p.cidx][0]);
          $('#watchWho').textContent = p.name;
          $('#watchSub').textContent = 'nakal ki taiyaari kar raha hai… 🎤';
          show('pWatch');
        }
        return;
      }
      case 'perform': {
        const p = playerById(msg.pid);
        if (p && G.mode === 'client') { p.score = msg.total; }
        await performShow(msg);
        return;
      }
      case 'board': {
        G.players.forEach(p => { const q = msg.players.find(x => x.id === p.id); if (q) { p.score = q.score; p.last = q.last; } });
        renderHud();
        const sorted = G.players.slice().sort((a, b) => b.score - a.score);
        $('#boardTitle').textContent = msg.round < msg.rounds ? `Round ${msg.round} ke baad` : 'Final Score';
        $('#board').innerHTML = sorted.map((p, i) =>
          `<div class="brow" style="--pc:${COLORS[p.cidx][0]}"><span class="rk">#${i + 1}</span><span class="nm">${esc(p.name)}</span><span class="pt">${p.score}<span class="gain">${p.last ? '+' + p.last : ''}</span></span></div>`).join('');
        $('#boardSub').textContent = msg.round < msg.rounds ? 'Agla meme aa raha hai… 🎬' : '';
        show('pBoard');
        await sleep(3200);
        return;
      }
      case 'final': {
        G.running = false;
        G.players.forEach(p => { const q = msg.players.find(x => x.id === p.id); if (q) p.score = q.score; });
        Stats.addGame(G.players);
        const s = G.players.slice().sort((a, b) => b.score - a.score);
        const order = s.length >= 3 ? [s[1], s[0], s[2]] : s.length === 2 ? [s[1], s[0]] : [s[0]];
        const faces = ['🥇', '🥈', '🥉'];
        $('#podium').innerHTML = order.map(p => {
          const rank = s.indexOf(p), h = [150, 110, 80][rank];
          return `<div class="pod p${rank + 1}" style="--pc:${COLORS[p.cidx][0]}"><div class="face">${faces[rank]}</div><div class="n">${esc(p.name)}</div><div class="blk" style="height:${h}px">${p.score}</div></div>`;
        }).join('');
        $('#finalList').innerHTML = s.length > 3 ? `#4 ${esc(s[3].name)} — ${s[3].score}` : (s.length === 1 ? `Total score: <b>${s[0].score}</b> / ${G.rounds * 100}` : '');
        $('#againBtn').classList.toggle('hidden', G.mode === 'client');
        show('pFinal');
        await bringOn(s[0]);
        crowd('cheer'); confetti(); SFX.applause(3.5, .6); SFX.victory(); floatEmojis(['🏆', '👑', '🎉', '👏'], 20);
        Crowd.stop();
        setTimeout(() => crowd('calm'), 4000);
        return;
      }
      case 'lobby':
        G.players = msg.players; renderLobby(); Call.render();
        Call.announce(true);
        return;
      case 'welcome':
        G.myId = msg.id; pttVisible(); return;
      case 'full':
        toast('Party full hai (max 4) 😕'); goHome(); return;
      case 'busy':
        toast('Show already chal raha hai, thoda ruko'); goHome(); return;
      case 'reset':
        G.running = false; G.players = msg.players; hud(false); screenIdle(); bringOn(null);
        show('pWait'); $('#waitText').textContent = 'Host ke agla show shuru karne ka intezaar…'; renderLobby(); return;
    }
  }

  // ------------------------------------------------------------------ director (solo / local / host)
  function all(msg) {
    if (G.mode === 'host') NET.broadcast(JSON.stringify(msg));
    return handle(msg);
  }
  function waitClip(pid, ms) {
    return new Promise(res => {
      const t = setTimeout(() => { delete G.waiters[pid]; res(null); }, ms);
      G.waiters[pid] = clip => { clearTimeout(t); delete G.waiters[pid]; res(clip); };
    });
  }
  async function getClip(p, m) {
    const isLocal = G.mode !== 'host' || p.id === 'host';
    if (G.mode === 'host') NET.broadcast(JSON.stringify({ t: 'turn', pid: p.id }));
    renderHud(p.id);
    if (isLocal) return recordTurn(p, m, G.mode === 'local' && G.players.length > 1);
    await handle({ t: 'turn', pid: p.id });
    const clip = await waitClip(p.id, 120000);
    return clip || { wav: '', score: 0, parts: { voice: 0, tone: 0, rhythm: 0, timing: 0 }, silent: true };
  }
  async function director() {
    G.players.forEach(p => { p.score = 0; p.last = 0; });
    if (G.deck.length < G.rounds) G.deck = shuffle(G.memes);
    G.running = true;
    await all({ t: 'start', players: G.players, rounds: G.rounds });
    for (let r = 1; r <= G.rounds; r++) {
      if (!G.running) return;
      const m = G.deck.pop();
      await all({ t: 'meme', round: r, rounds: G.rounds, memeId: m.id });
      for (const p of G.players.slice()) {
        if (!G.running) return;
        if (p.gone) continue;
        const clip = await getClip(p, m);
        if (!G.running) return;
        const pts = clip.score >= PASS ? clip.score : 0;
        p.score += pts; p.last = pts;
        await all({ t: 'perform', pid: p.id, wav: shrink(clip.wav), score: clip.score, parts: clip.parts, silent: clip.silent, pts, total: p.score });
      }
      if (!G.running) return;
      if (G.players.length > 1 || r === G.rounds)
        await all({ t: 'board', round: r, rounds: G.rounds, players: G.players.map(p => ({ id: p.id, score: p.score, last: p.last })) });
    }
    if (G.running) await all({ t: 'final', players: G.players.map(p => ({ id: p.id, score: p.score })) });
  }

  // ------------------------------------------------------------------ network glue
  window.NetIn = function (from, raw) {
    let msg; try { msg = JSON.parse(raw); } catch (e) { return; }
    if (msg.t === 'rtc') {                          // call setup between two phones (host passes it on)
      if (G.mode === 'host') { if (msg.from !== from) return; if (msg.to !== 'host') { NET.sendTo(msg.to, raw); return; } }
      else if (msg.to !== G.myId) return;
      Rtc.onSignal(msg.from, msg.d);
      return;
    }
    if (msg.t === 'live' || msg.t === 'callst') {  // real-time voice: never queued
      if (G.mode === 'host') { if (msg.pid !== from) return; NET.broadcast(raw); }
      if (msg.t === 'live') Live.play(msg); else Call.onStatus(msg);
      return;
    }
    if (G.mode === 'host') {
      if (msg.t === 'hello') {
        if (G.running) { NET.sendTo(from, JSON.stringify({ t: 'busy' })); setTimeout(() => NET.kick(from), 500); return; }
        const used = G.players.map(p => p.cidx);
        const cidx = [0, 1, 2, 3].find(i => !used.includes(i));
        if (cidx === undefined) { NET.sendTo(from, JSON.stringify({ t: 'full' })); return; }
        G.players.push({ id: from, name: (msg.name || 'Player').slice(0, 12), cidx, score: 0 });
        NET.sendTo(from, JSON.stringify({ t: 'welcome', id: from }));
        hostLobbyChanged();
        SFX.ding();
        toast(`${msg.name} party mein aaya! 🎉`);
      } else if (msg.t === 'clip' && msg.pid === from && G.waiters[from]) {
        G.waiters[from](msg);
      }
    } else if (G.mode === 'client') {
      // play messages one after another so the show stays in order on slow phones
      G.queue = (G.queue || Promise.resolve()).then(() => G.mode === 'client' && handle(msg)).catch(e => console.error(e));
    }
  };
  window.NetEvent = function (type, data) {
    if (type === 'netReset') { $('#netBadge').classList.remove('on'); return; }
    if (type === 'netWeak' || type === 'netOk') { $('#netBadge').classList.toggle('on', type === 'netWeak'); if (type === 'netOk' && G.mode !== 'home') toast('📶 Net wapas aa gaya', 1500); return; }
    if (type === 'peerLeft') { delete Call.members[data]; Rtc.close(data, true); Call.render(); }
    if (type === 'peerLeft' && G.mode === 'host') {
      const p = playerById(data);
      if (!p) return;
      if (G.running) { p.gone = true; toast(`${p.name} chala gaya 😢`); if (G.waiters[data]) G.waiters[data](null); }
      else { G.players = G.players.filter(x => x.id !== data); hostLobbyChanged(); }
    } else if (type === 'connected' && G.mode === 'client') {
      NET.scanStop();
      NET.send(JSON.stringify({ t: 'hello', name: G.myName }));
      $('#joinStatus').textContent = '';
      show('pWait'); $('#waitText').textContent = 'Connected! Host ke show shuru karne ka intezaar… ⏳';
      setTimeout(pttVisible, 1500);
    } else if (type === 'disconnected' && G.mode === 'client') {
      toast('Host se connection toot gaya 📴', 4000); goHome();
    } else if (type === 'error' && G.mode === 'client') {
      if (NET === window.Online) { $('#onlineStatus').textContent = '❌ ' + data; G.mode = 'home'; }
      else $('#joinStatus').textContent = '❌ ' + data + ' — same Wi-Fi/hotspot pe ho?';
    } else if (type === 'relayLost' && G.mode === 'host') {
      toast('Internet connection toot gaya 📴', 4000); goHome();
    } else if (type === 'hostFound' && G.mode === 'client') {
      try { const h = JSON.parse(data); G.hostsSeen[h.ip] = Object.assign(h, { seen: Date.now() }); renderHosts(); } catch (e) {}
    }
  };
  function hostLobbyChanged() {
    NET.broadcast(JSON.stringify({ t: 'lobby', players: G.players }));
    renderLobby();
    Call.announce(true);
  }
  function renderLobby() {
    const html = [0, 1, 2, 3].map(i => {
      const p = G.players[i];
      return p ? `<div class="pl ${Call.members[p.id] ? 'incall' : ''}" data-pid="${esc(p.id)}" style="--pc:${COLORS[p.cidx][0]}">🎤 ${esc(p.name)}<small>${p.id === 'host' ? 'HOST' : p.id === G.myId ? 'AAP' : ''}</small></div>`
        : `<div class="pl empty">Khaali seat…</div>`;
    }).join('');
    $('#hostLobby').innerHTML = html; $('#clientLobby').innerHTML = html;
    const b = $('#startHost'); b.disabled = G.players.length < 2;
  }
  function renderHosts() {
    const now = Date.now();
    const hs = Object.values(G.hostsSeen).filter(h => now - h.seen < 5000);
    $('#hostList').innerHTML = hs.length ? hs.map(h =>
      `<div class="pl hostItem" data-ip="${esc(h.ip)}">📡 ${esc(h.name)} ki party<small>${h.players}/4 • ${esc(h.ip)}</small></div>`).join('')
      : '<div class="pl empty">Abhi koi party nahi mili… (manual IP bhi daal sakte ho)</div>';
    $$('.hostItem').forEach(el => el.onclick = () => doJoin(el.dataset.ip));
  }
  function doJoin(ip) {
    if (!ip) return;
    G.myName = ($('#joinName').value.trim() || 'Player').slice(0, 12);
    localStorage.setItem('mnName', G.myName);
    $('#joinStatus').textContent = '⏳ ' + ip + ' se jud rahe hain…';
    NET.join(ip);
  }

  // ------------------------------------------------------------------ navigation
  function goHome() {
    Call.reset();
    G.running = false; G.mode = 'home'; G.players = []; G.myId = null; G.queue = null;
    Object.values(G.waiters).forEach(w => w(null));
    if (NET) NET.stopAll();
    if (window.Online) Online.stopAll();
    NET = window.Net || null;
    clearInterval(G.scanTimer);
    hud(false); screenIdle(); talking(false); crowd('calm'); currentOnStage = '__'; bringOn(null);
    Crowd.stop(); if (G.stopPtt) G.stopPtt(); pttVisible();
    show('pHome');
  }
  function setupLocal(solo) {
    G.mode = solo ? 'solo' : 'local';
    $('#setupTitle').textContent = solo ? '🎤 Solo Show' : '📱 Pass & Play';
    $('#countStepper').classList.toggle('hidden', solo);
    renderNameInputs();
    show('pSetup');
  }
  function renderNameInputs() {
    const n = G.mode === 'solo' ? 1 : G.localCount;
    const saved = JSON.parse(localStorage.getItem('mnNames') || '[]');
    const cur = $$('#nameInputs input').map(i => i.value);
    $('#nameInputs').innerHTML = Array.from({ length: n }, (_, i) =>
      `<input maxlength="12" style="--pc:${COLORS[i][0]}" placeholder="Player ${i + 1}" value="${esc(cur[i] || saved[i] || '')}">`).join('');
    $('#pcVal').textContent = G.localCount;
  }
  function setRounds(d) {
    G.rounds = Math.max(1, Math.min(15, G.rounds + d));
    $('#rcVal').textContent = G.rounds; $$('.rcVal').forEach(e => e.textContent = G.rounds);
  }
  function startLocal() {
    const names = $$('#nameInputs input').map((i, k) => (i.value.trim() || 'Player ' + (k + 1)).slice(0, 12));
    localStorage.setItem('mnNames', JSON.stringify(names));
    G.players = names.map((n, i) => ({ id: 'L' + i, name: n, cidx: i, score: 0 }));
    hidePanels();
    director().catch(e => { console.error(e); toast('Error: ' + e.message); });
  }
  function startHosting() {
    if (!hasNet) { toast('Party mode sirf app mein chalega'); return; }
    NET = window.Net;
    G.mode = 'host';
    const name = ($('#hostName').value.trim() || localStorage.getItem('mnName') || 'Host').slice(0, 12);
    $('#hostName').value = name;
    const ip = NET.hostStart(name);
    if (!ip) { toast('Host start nahi hua — Wi-Fi ya Hotspot on karo'); G.mode = 'home'; return; }
    G.players = [{ id: 'host', name, cidx: 0, score: 0 }];
    $('#pHost h2').textContent = '📡 Party Host';
    $('#hostInfo').innerHTML = `Dosto ko bolo same Wi-Fi/hotspot pe <b>Party Join</b> dabayein.<br>Ya IP daalein: <b>${esc(ip)}</b>`;
    renderLobby();
    show('pHost'); pttVisible();
  }
  function startJoin() {
    if (!hasNet) { toast('Party mode sirf app mein chalega'); return; }
    NET = window.Net;
    G.mode = 'client'; G.hostsSeen = {};
    $('#joinName').value = localStorage.getItem('mnName') || '';
    $('#joinStatus').textContent = '';
    renderHosts();
    NET.scanStart();
    clearInterval(G.scanTimer); G.scanTimer = setInterval(renderHosts, 1500);
    show('pJoin');
  }

  // ---------------- online (internet) party
  function openOnline() {
    $('#onName').value = localStorage.getItem('mnName') || '';
    $('#onlineStatus').textContent = '';
    $('#onCreate').disabled = $('#onJoin').disabled = false;
    show('pOnline');
  }
  function onlineName() {
    const n = ($('#onName').value.trim() || 'Player').slice(0, 12);
    localStorage.setItem('mnName', n); return n;
  }
  async function onlineCreate() {
    const name = onlineName();
    NET = Online; G.mode = 'host';
    $('#onCreate').disabled = $('#onJoin').disabled = true;
    $('#onlineStatus').textContent = '⏳ Room ban raha hai…';
    let code;
    try { code = await Online.createRoom(); }
    catch (e) {
      $('#onCreate').disabled = $('#onJoin').disabled = false;
      if (G.mode === 'host') { $('#onlineStatus').textContent = '❌ ' + e.message + ' — internet check karo'; G.mode = 'home'; NET = window.Net || null; }
      return;
    }
    if (G.mode !== 'host') return;
    G.players = [{ id: 'host', name, cidx: 0, score: 0 }];
    $('#hostName').value = name;
    $('#pHost h2').textContent = '🌍 Online Room';
    $('#hostInfo').innerHTML = `Dosto ko ye <b>Room Code</b> bhejo:<div class="roomCode">${code}</div>` +
      `<button class="btn ghost small" id="copyCode">📋 Code copy karo</button>Woh <b style="font-size:inherit">🌍 Online Party → Join</b> mein daalein. Kahin se bhi, kisi bhi internet pe!`;
    $('#copyCode').onclick = () => {
      const t = `Meme Nakal Star khelo! 🎤 Online Party → Join → Room code: ${code}`;
      (navigator.clipboard ? navigator.clipboard.writeText(t) : Promise.reject()).then(() => toast('Code copy ho gaya ✅'), () => toast('Code: ' + code));
    };
    renderLobby();
    show('pHost'); pttVisible();
  }
  function onlineJoin() {
    const code = $('#onCode').value.trim().toUpperCase();
    if (code.replace(/[^A-Z0-9]/g, '').length !== 6) { $('#onlineStatus').textContent = '❌ 6 akshar ka room code daalo'; return; }
    G.myName = onlineName();
    NET = Online; G.mode = 'client';
    $('#onlineStatus').textContent = '⏳ Room dhoondh rahe hain…';
    Online.join(code);
  }

  window.onBackButton = async function () {
    const open = $$('.panel.show').map(p => p.id)[0];
    if (open === 'pAlert') { $('#alertNo').click(); return; }
    if (G.mode === 'home' && (open === 'pHome' || !open)) {
      if (await confirmBox('Game band karna hai?')) App.exit();
      return;
    }
    if (G.running || G.mode === 'host' || G.mode === 'client') {
      if (await confirmBox('Show chhod ke home jaana hai?')) goHome();
    } else goHome();
  };

  // ------------------------------------------------------------------ wiring
  document.addEventListener('click', e => {
    unlockAudio();
    if (e.target.closest('.btn,.tab')) SFX.click();
    const tab = e.target.closest('.tab');
    if (tab) renderLeader(tab.dataset.tab);
    const go = e.target.closest('[data-go]');
    if (go) {
      const v = go.dataset.go;
      if (v === 'leader') openLeader($$('.panel.show').map(p => p.id)[0]);
      else if (v === 'mictest') { Call.pause(); MicTest.open($$('.panel.show').map(p => p.id)[0]); }
      else if (v === 'micBack') { show(G.micBack || 'pHome'); if (!G.recording && G.micBack !== 'pTurn') Call.resume(); }
      else if (v === 'leaderBack') show(G.leaderBack || 'pHome');
      if (v === 'home') show('pHome');
      else if (v === 'how') show('pHow');
      else if (v === 'solo') setupLocal(true);
      else if (v === 'local') setupLocal(false);
      else if (v === 'host') startHosting();
      else if (v === 'join') startJoin();
      else if (v === 'online') openOnline();
      else if (v === 'leave') goHome();
    }
    const pc = e.target.closest('[data-pc]');
    if (pc) { G.localCount = Math.max(2, Math.min(4, G.localCount + +pc.dataset.pc)); renderNameInputs(); }
    const rc = e.target.closest('[data-rc]');
    if (rc) setRounds(+rc.dataset.rc);
  });
  $('#startLocal').onclick = startLocal;
  $('#startHost').onclick = () => {
    if (G.players.length < 2) return;
    localStorage.setItem('mnName', G.players[0].name);
    NET.setLobbyOpen(false);
    hidePanels();
    director().catch(e => { console.error(e); toast('Error: ' + e.message); });
  };
  $('#hostName').addEventListener('input', () => {
    if (G.mode === 'host' && G.players[0]) { G.players[0].name = $('#hostName').value.trim().slice(0, 12) || 'Host'; hostLobbyChanged(); }
  });
  $('#joinManual').onclick = () => doJoin($('#joinIp').value.trim());
  $('#onCreate').onclick = onlineCreate;
  $('#mtTest').onclick = () => MicTest.test();
  $('#mtFix').onclick = () => MicTest.autofix();
  $('#mtPlay').onclick = () => MicTest.play();
  $$('#pMic [data-eng]').forEach(b => b.onclick = () => { Mic.engine = b.dataset.eng; MicTest.renderEngine(); });
  $('#retryMicTest').onclick = () => { MicTest.open('pTurn'); };
  $('#muteBtn').onclick = e => {
    e.stopPropagation(); unlockAudio();
    G.sound = (G.sound + 2) % 3; localStorage.setItem('mnSound', G.sound); OUT(); applySound();
    toast(['🔇 Game sounds band (awaaz phir bhi aayegi)', '🔊 Sirf effects', '🔊🎵 Effects + Music'][G.sound], 1500);
  };
  $('#resetStats').onclick = async () => {
    if (await confirmBox('Leaderboard ke saare record mita dein?')) { Stats.reset(); renderLeader('champs'); }
  };
  $('#onJoin').onclick = onlineJoin;
  $('#againBtn').onclick = () => {
    if (G.mode === 'host') {
      G.players = G.players.filter(p => !p.gone);
      G.players.forEach(p => p.score = 0);
      NET.broadcast(JSON.stringify({ t: 'reset', players: G.players }));
      hud(false); screenIdle(); NET.setLobbyOpen(true); renderLobby(); show('pHost');
    } else { hud(false); hidePanels(); director(); }
  };

  // ------------------------------------------------------------------ boot
  async function boot() {
    buildAudience();
    setupPtt(); pttVisible();
    $('#muteBtn').textContent = ['🔇', '🔊', '🔊🎵'][G.sound];
    window.onAppResume = () => { if (Mic.busy && !G.recording) { Live.end(); Mic.stop(); } };
    dressPerformer(null);
    setRounds(0);
    try { G.memes = await (await fetch('memes/memes.json')).json(); } catch (e) { toast('Memes load nahi hue'); }
    G.deck = shuffle(G.memes);
    if (!hasNet) $$('[data-go=host],[data-go=join]').forEach(b => b.title = 'Sirf app mein');
    // warm up the scorer with a couple of memes in the background
    setTimeout(() => { G.deck.slice(-2).forEach(m => Scorer.memeFeatures(memeAudioUrl(m)).catch(() => {})); }, 1500);
  }
  boot();
})();
