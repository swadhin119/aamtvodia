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
  function show(id) {
    $$('.panel').forEach(p => p.classList.toggle('show', p.id === id));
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

  // ------------------------------------------------------------------ sound effects
  const AC = () => Scorer.ctx();
  function unlockAudio() { try { const c = AC(); if (c.state !== 'running') c.resume(); } catch (e) {} }
  function noiseBuf(sec) {
    const c = AC(), b = c.createBuffer(1, c.sampleRate * sec, c.sampleRate), d = b.getChannelData(0);
    for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
    return b;
  }
  function tone(freq, dur, type = 'sine', vol = .25, when = 0) {
    const c = AC(), o = c.createOscillator(), g = c.createGain(), t = c.currentTime + when;
    o.type = type; o.frequency.value = freq; g.gain.setValueAtTime(vol, t); g.gain.exponentialRampToValueAtTime(.001, t + dur);
    o.connect(g).connect(c.destination); o.start(t); o.stop(t + dur + .05);
  }
  const SFX = {
    beep() { tone(880, .18, 'square', .12); },
    go() { tone(1320, .35, 'square', .14); },
    ding() { [523, 659, 784, 1047].forEach((f, i) => tone(f, .6, 'triangle', .18, i * .07)); },
    applause(sec = 2.6, vol = .5) {
      const c = AC(), nb = noiseBuf(.06);
      for (let i = 0; i < sec * 70; i++) {
        const s = c.createBufferSource(), f = c.createBiquadFilter(), g = c.createGain(), t = c.currentTime + Math.random() * sec;
        s.buffer = nb; f.type = 'bandpass'; f.frequency.value = 900 + Math.random() * 2200; f.Q.value = 1.2;
        const fade = 1 - (t - c.currentTime) / (sec * 1.2);
        g.gain.setValueAtTime(vol * fade * (.4 + Math.random() * .6), t); g.gain.exponentialRampToValueAtTime(.001, t + .05);
        s.connect(f).connect(g).connect(c.destination); s.start(t);
      }
    },
    boo() {
      const c = AC(), t = c.currentTime, g = c.createGain(), lp = c.createBiquadFilter();
      lp.type = 'lowpass'; lp.frequency.value = 700; g.gain.setValueAtTime(.0, t); g.gain.linearRampToValueAtTime(.22, t + .2);
      g.gain.linearRampToValueAtTime(0, t + 1.6); lp.connect(g).connect(c.destination);
      [150, 157, 196, 203].forEach(f => { const o = c.createOscillator(); o.type = 'sawtooth'; o.frequency.setValueAtTime(f, t); o.frequency.linearRampToValueAtTime(f * .7, t + 1.6); o.connect(lp); o.start(t); o.stop(t + 1.7); });
    },
    drumroll(sec = 1.3) {
      const c = AC(), nb = noiseBuf(.04);
      for (let t0 = 0; t0 < sec; t0 += .045) {
        const s = c.createBufferSource(), g = c.createGain(), f = c.createBiquadFilter(), t = c.currentTime + t0;
        s.buffer = nb; f.type = 'lowpass'; f.frequency.value = 1800; g.gain.setValueAtTime(.12 + .18 * t0 / sec, t); g.gain.exponentialRampToValueAtTime(.001, t + .04);
        s.connect(f).connect(g).connect(c.destination); s.start(t);
      }
      const s = c.createBufferSource(), g = c.createGain(), t = c.currentTime + sec;
      s.buffer = noiseBuf(1.2); g.gain.setValueAtTime(.3, t); g.gain.exponentialRampToValueAtTime(.001, t + 1.1);
      s.connect(g).connect(c.destination); s.start(t);
    },
    whoosh() {
      const c = AC(), s = c.createBufferSource(), f = c.createBiquadFilter(), g = c.createGain(), t = c.currentTime;
      s.buffer = noiseBuf(.5); f.type = 'bandpass'; f.frequency.setValueAtTime(300, t); f.frequency.exponentialRampToValueAtTime(3000, t + .4);
      g.gain.setValueAtTime(.25, t); g.gain.exponentialRampToValueAtTime(.001, t + .45); s.connect(f).connect(g).connect(c.destination); s.start(t);
    }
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
      `<div class="chip ${p.id === turnId ? 'turn' : ''}" style="--pc:${COLORS[p.cidx][0]}">${esc(p.name)} <b>${p.score}</b></div>`).join('');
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
      let done = false;
      const fin = () => { if (done) return; done = true; vid.onended = null; $('#screenTag').classList.remove('on'); res(); };
      vid.onended = fin;
      setTimeout(fin, (m.dur + 1.5) * 1000);
      const p = vid.play();
      if (p && p.catch) p.catch(() => { vid.muted = true; vid.play().catch(fin); });
    });
  }

  // ------------------------------------------------------------------ recording
  const WebRec = {
    stream: null, node: null, src: null, chunks: [], level: 0,
    async start() {
      try {
        this.stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: false, noiseSuppression: false } });
      } catch (e) { return false; }
      const c = AC(); this.chunks = []; this.rate = c.sampleRate;
      this.src = c.createMediaStreamSource(this.stream);
      this.node = c.createScriptProcessor(4096, 1, 1);
      this.node.onaudioprocess = e => {
        const d = e.inputBuffer.getChannelData(0); this.chunks.push(new Float32Array(d));
        let s = 0; for (let i = 0; i < d.length; i++) s += d[i] * d[i];
        this.level = Math.min(1, Math.sqrt(s / d.length) * 4);
      };
      const mute = c.createGain(); mute.gain.value = 0;
      this.src.connect(this.node); this.node.connect(mute).connect(c.destination);
      return true;
    },
    stop() {
      if (!this.node) return '';
      this.node.disconnect(); this.src.disconnect(); this.stream.getTracks().forEach(t => t.stop()); this.node = null;
      const len = this.chunks.reduce((a, c) => a + c.length, 0), all = new Float32Array(len);
      let o = 0; for (const c of this.chunks) { all.set(c, o); o += c.length; }
      const ratio = this.rate / 16000, n = Math.floor(len / ratio), pcm = new Int16Array(n);
      for (let i = 0; i < n; i++) pcm[i] = Math.max(-32768, Math.min(32767, all[Math.floor(i * ratio)] * 32767));
      const buf = new ArrayBuffer(44 + n * 2), v = new DataView(buf);
      const str = (o, s) => { for (let i = 0; i < 4; i++) v.setUint8(o + i, s.charCodeAt(i)); };
      str(0, 'RIFF'); v.setUint32(4, 36 + n * 2, true); str(8, 'WAVE'); str(12, 'fmt '); v.setUint32(16, 16, true);
      v.setUint16(20, 1, true); v.setUint16(22, 1, true); v.setUint32(24, 16000, true); v.setUint32(28, 32000, true);
      v.setUint16(32, 2, true); v.setUint16(34, 16, true); str(36, 'data'); v.setUint32(40, n * 2, true);
      new Int16Array(buf, 44).set(pcm);
      let bin = ''; const u = new Uint8Array(buf);
      for (let i = 0; i < u.length; i += 0x8000) bin += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000));
      return btoa(bin);
    }
  };
  const Mic = {
    async start() { return native ? Rec.start() : WebRec.start(); },
    level() { return native ? Rec.level() : WebRec.level; },
    stop() { return native ? Rec.stop() : WebRec.stop(); }
  };
  async function ensureMic() {
    if (!native) return true;
    if (App.micAllowed()) return true;
    App.askMic();
    const ok = await new Promise(res => { window.onMicPermission = v => res(v === '1'); setTimeout(() => res(App.micAllowed()), 15000); });
    if (!ok) toast('🎤 Mic permission chahiye! Settings > Apps > Meme Nakal Star > Permissions', 5000);
    return ok;
  }

  // Player's own turn on THIS device. Resolves {wav, score, parts, silent}.
  function recordTurn(p, m, handoff) {
    return new Promise(resolve => {
      bringOn(p);
      $('#pTurn').style.setProperty('--pc', COLORS[p.cidx][0]);
      $('#turnKicker').textContent = handoff ? '📱 PHONE IS PLAYER KO DO' : 'AAPKI BAARI';
      $('#turnWho').textContent = p.name;
      $('#turnMeme').textContent = '“' + m.title + '”';
      $('#turnControls').classList.remove('hidden');
      $('#recBox').classList.add('hidden'); $('#judging').classList.add('hidden');
      $('#readyBtn').disabled = false;
      show('pTurn');
      screenPoster(m);
      $('#replayMeme').onclick = async () => {
        $('#replayMeme').disabled = $('#readyBtn').disabled = true;
        await playMeme(m, 'DOBARA SUNO');
        $('#replayMeme').disabled = $('#readyBtn').disabled = false;
      };
      $('#readyBtn').onclick = async () => {
        unlockAudio();
        if (!(await ensureMic())) return;
        $('#turnControls').classList.add('hidden'); $('#recBox').classList.remove('hidden');
        $('#recUi').classList.add('hidden'); $('#countdown').classList.remove('hidden');
        for (const n of ['3', '2', '1']) {
          const c = $('#countdown'); c.textContent = n; c.style.animation = 'none'; void c.offsetWidth; c.style.animation = '';
          SFX.beep(); await sleep(800);
        }
        SFX.go();
        await sleep(250);
        const ok = await Mic.start();
        if (!ok) {
          toast('🎤 Mic start nahi hua. Permission check karo.', 4000);
          $('#turnControls').classList.remove('hidden'); $('#recBox').classList.add('hidden');
          return;
        }
        $('#countdown').classList.add('hidden'); $('#recUi').classList.remove('hidden');
        talking(true);
        const maxMs = Math.min(10, m.dur + 1.8) * 1000, t0 = Date.now();
        let stopped = false;
        const stop = () => { stopped = true; };
        $('#stopBtn').onclick = () => { if (Date.now() - t0 > 700) stop(); };
        while (!stopped && Date.now() - t0 < maxMs) {
          const lv = Mic.level();
          setMouth(Math.min(1, lv * 2.2));
          $('#levelBar').style.width = Math.min(100, lv * 220) + '%';
          $('#recProg').style.width = ((Date.now() - t0) / maxMs * 100) + '%';
          await sleep(50);
        }
        const wav = Mic.stop();
        talking(false);
        $('#recBox').classList.add('hidden'); $('#judging').classList.remove('hidden');
        let res = { score: 0, parts: { voice: 0, tone: 0, rhythm: 0, timing: 0 }, silent: true };
        try { if (wav) res = await Scorer.scoreClip(memeUrl(m), b64ToAb(wav)); } catch (e) { console.error(e); }
        resolve({ wav, score: res.score, parts: res.parts, silent: !!res.silent });
      };
    });
  }

  // Plays a recording on stage + reveals the score. Same on every device.
  async function performShow(msg) {
    const p = playerById(msg.pid) || { name: '?', cidx: 0, id: msg.pid };
    hidePanels();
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
    while (Date.now() - t0 < 1300) { big.innerHTML = (Math.random() * 100 | 0) + '<small>%</small>'; await sleep(60); }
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
    if (good) {
      $('#pointsLine').textContent = `+${msg.pts} points 🎉`; $('#pointsLine').className = 'good';
      crowd('cheer'); SFX.applause(msg.score >= 70 ? 3 : 2, msg.score >= 70 ? .6 : .35);
      floatEmojis(msg.score >= 70 ? ['👏', '😂', '🔥', '💯', '🤣', '⭐'] : ['👏', '🙂', '👍'], msg.score >= 70 ? 18 : 8);
      if (msg.score >= 85) { confetti(); SFX.ding(); }
    } else {
      big.classList.add('fail');
      $('#pointsLine').textContent = `0 points (${PASS}% chahiye tha)`; $('#pointsLine').className = 'bad';
      crowd('boo'); SFX.boo(); tomatoes(); floatEmojis(['😴', '🙄', '👎', '🤦'], 6);
    }
    await sleep(3400);
    crowd('calm');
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
        Scorer.memeFeatures(memeUrl(m)).catch(() => {});
        $('#roundPill').textContent = `ROUND ${msg.round}/${msg.rounds}`;
        $('#titleKicker').textContent = `ROUND ${msg.round}`;
        $('#titleMeme').textContent = '“' + m.title + '”';
        $('#titleSub').textContent = 'Dhyan se suno! 👂 Phir isi ki nakal karni hai';
        show('pTitle'); SFX.ding();
        currentOnStage = null; perf.classList.add('away');
        await sleep(1700);
        $('#pTitle').classList.remove('show');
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
        crowd('cheer'); confetti(); SFX.applause(3.5, .6); SFX.ding(); floatEmojis(['🏆', '👑', '🎉', '👏'], 20);
        setTimeout(() => crowd('calm'), 4000);
        return;
      }
      case 'lobby':
        G.players = msg.players; renderLobby(); return;
      case 'welcome':
        G.myId = msg.id; return;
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
  }
  function renderLobby() {
    const html = [0, 1, 2, 3].map(i => {
      const p = G.players[i];
      return p ? `<div class="pl" style="--pc:${COLORS[p.cidx][0]}">🎤 ${esc(p.name)}<small>${p.id === 'host' ? 'HOST' : p.id === G.myId ? 'AAP' : ''}</small></div>`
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
    G.running = false; G.mode = 'home'; G.players = []; G.myId = null; G.queue = null;
    Object.values(G.waiters).forEach(w => w(null));
    if (NET) NET.stopAll();
    if (window.Online) Online.stopAll();
    NET = window.Net || null;
    clearInterval(G.scanTimer);
    hud(false); screenIdle(); talking(false); crowd('calm'); currentOnStage = '__'; bringOn(null);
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
    show('pHost');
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
    show('pHost');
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
    const go = e.target.closest('[data-go]');
    if (go) {
      const v = go.dataset.go;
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
    dressPerformer(null);
    setRounds(0);
    try { G.memes = await (await fetch('memes/memes.json')).json(); } catch (e) { toast('Memes load nahi hue'); }
    G.deck = shuffle(G.memes);
    if (!hasNet) $$('[data-go=host],[data-go=join]').forEach(b => b.title = 'Sirf app mein');
    // warm up the scorer with a couple of memes in the background
    setTimeout(() => { G.deck.slice(-2).forEach(m => Scorer.memeFeatures(memeUrl(m)).catch(() => {})); }, 1500);
  }
  boot();
})();
