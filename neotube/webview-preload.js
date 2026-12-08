// Runs inside the YouTube <webview> (isolated world).
// - Routes the page's <video> audio through a Web Audio graph: 5-band EQ + volume boost
// - Live note detection (harmonic-sum spectrum analysis) for the piano trainer
// - Beat / energy / spectrum bars for the title-bar visualizer and the 3D companion
// - Ambient colour sampling, frame screenshots, focus-mode CSS and playback commands
const { ipcRenderer } = require('electron');

const hooked = new WeakSet();
let ctx = null, input, analyser, eq = [], outGain;
let fx = { enabled: true, bands: [0, 0, 0, 0, 0], boost: 100 };
let sensitivity = 55;
let freq = null, timeBuf = null;
let peakRef = 1e-6;
let lowAvg = 0, lastBeat = 0;
const hold = new Map(); // midi -> consecutive frames seen
let ambientCanvas = null, ambientOk = true;

const BAND_FREQS = [60, 230, 910, 3600, 14000];
const MIDI_LO = 36, MIDI_HI = 96; // C2..C7
const HARM = [[0, 1], [12, 0.6], [19, 0.45], [24, 0.35], [28, 0.28], [31, 0.22]];

function mainVideo() {
  return document.querySelector('video.html5-main-video') || document.querySelector('video');
}

function ensureGraph() {
  if (ctx) return;
  ctx = new AudioContext({ latencyHint: 'playback' });
  input = ctx.createGain();
  analyser = ctx.createAnalyser();
  analyser.fftSize = 16384;
  analyser.smoothingTimeConstant = 0.55;
  analyser.minDecibels = -100; analyser.maxDecibels = -10;
  freq = new Float32Array(analyser.frequencyBinCount);
  timeBuf = new Float32Array(2048);
  let node = input;
  BAND_FREQS.forEach((f, i) => {
    const b = ctx.createBiquadFilter();
    b.type = i === 0 ? 'lowshelf' : i === 4 ? 'highshelf' : 'peaking';
    b.frequency.value = f; b.Q.value = 1.0; b.gain.value = 0;
    node.connect(b); node = b; eq.push(b);
  });
  outGain = ctx.createGain();
  node.connect(outGain);
  outGain.connect(ctx.destination);
  input.connect(analyser);
  applyFx();
}

function hookVideos() {
  document.querySelectorAll('video').forEach(v => {
    if (hooked.has(v)) return;
    try {
      ensureGraph();
      const src = ctx.createMediaElementSource(v);
      src.connect(input);
      hooked.add(v);
      v.addEventListener('play', () => { ctx.state !== 'running' && ctx.resume(); sendState(); });
      v.addEventListener('pause', sendState);
      v.addEventListener('ratechange', sendState);
    } catch (e) { hooked.add(v); }
  });
}

function applyFx() {
  if (!ctx) return;
  eq.forEach((b, i) => { b.gain.setTargetAtTime(fx.enabled ? (fx.bands[i] || 0) : 0, ctx.currentTime, 0.05); });
  outGain.gain.setTargetAtTime(fx.enabled ? (fx.boost || 100) / 100 : 1, ctx.currentTime, 0.05);
}

const midiFreq = m => 440 * Math.pow(2, (m - 69) / 12);

function analyse() {
  if (!ctx || ctx.state !== 'running') return null;
  const v = mainVideo();
  analyser.getFloatFrequencyData(freq);
  analyser.getFloatTimeDomainData(timeBuf);
  let rms = 0; for (let i = 0; i < timeBuf.length; i++) rms += timeBuf[i] * timeBuf[i];
  rms = Math.sqrt(rms / timeBuf.length);

  const binHz = ctx.sampleRate / analyser.fftSize;
  const lin = i => Math.pow(10, freq[i] / 20);

  // Per-semitone magnitude (C1..C8 so harmonics are available)
  const noteMag = new Float32Array(128);
  const noteBin = new Int32Array(128);
  for (let m = 24; m <= 120; m++) {
    const f = midiFreq(m);
    let lo = Math.floor(f * Math.pow(2, -0.45 / 12) / binHz), hi = Math.ceil(f * Math.pow(2, 0.45 / 12) / binHz);
    if (hi >= freq.length) break;
    if (hi <= lo) hi = lo + 1;
    let best = 0, bi = lo;
    for (let i = lo; i <= hi; i++) { const a = lin(i); if (a > best) { best = a; bi = i; } }
    noteMag[m] = best; noteBin[m] = bi;
  }

  // Harmonic-sum salience
  const sal = new Float32Array(128);
  let maxSal = 0;
  for (let m = MIDI_LO; m <= MIDI_HI; m++) {
    let s = 0;
    for (const [off, w] of HARM) s += (noteMag[m + off] || 0) * w;
    const neighbour = Math.max(noteMag[m - 1], noteMag[m + 1]);
    if (noteMag[m] < neighbour * 0.9) s *= 0.35; // fundamental must be a real peak
    sal[m] = s; if (s > maxSal) maxSal = s;
  }
  peakRef = Math.max(peakRef * 0.992, maxSal);
  const thr = 0.78 - sensitivity * 0.0062;
  const gate = rms > 0.004;

  let cands = [];
  if (gate) {
    for (let m = MIDI_LO; m <= MIDI_HI; m++) {
      const r = sal[m] / peakRef;
      // reject phantom sub-octaves: the fundamental itself must be reasonably strong
      if (noteMag[m] < 0.45 * noteMag[m + 12] && noteMag[m] < 0.45 * noteMag[m + 19]) continue;
      if (r > thr && sal[m] >= sal[m - 1] && sal[m] >= sal[m + 1]) cands.push({ m, s: sal[m] });
    }
    // drop harmonics of stronger lower notes
    cands = cands.filter(c => !cands.some(o => o !== c && o.s > c.s * 0.7 && [12, 19, 24, 28].includes(c.m - o.m)));
    cands.sort((a, b) => b.s - a.s);
    cands = cands.slice(0, 4);
  }
  // temporal smoothing: a note must persist for 2 frames
  const seen = new Set(cands.map(c => c.m));
  for (const k of [...hold.keys()]) if (!seen.has(k)) hold.delete(k);
  cands.forEach(c => hold.set(c.m, (hold.get(c.m) || 0) + 1));
  const notes = cands.filter(c => hold.get(c.m) >= 2).map(c => ({ m: c.m, v: Math.min(1, c.s / peakRef) }));

  // Dominant pitch + cents (parabolic interpolation on the fundamental's peak bin)
  let pitch = null;
  if (notes.length) {
    const m = notes[0].m, i = noteBin[m];
    const a = freq[i - 1], b = freq[i], c = freq[i + 1];
    const p = 0.5 * (a - c) / (a - 2 * b + c || 1e-9);
    const hz = (i + (isFinite(p) ? p : 0)) * binHz;
    const exact = 69 + 12 * Math.log2(hz / 440);
    pitch = { hz: +hz.toFixed(2), midi: m, cents: Math.round((exact - m) * 100) };
  }

  // Chroma for key detection
  const chroma = new Array(12).fill(0);
  for (let m = MIDI_LO; m <= MIDI_HI; m++) chroma[m % 12] += noteMag[m] * noteMag[m];
  const cs = chroma.reduce((x, y) => x + y, 0) || 1;
  for (let i = 0; i < 12; i++) chroma[i] = +(chroma[i] / cs).toFixed(4);

  // Beat (low-frequency flux)
  let low = 0; const lb = Math.max(1, Math.floor(40 / binHz)), hb = Math.floor(160 / binHz);
  for (let i = lb; i <= hb; i++) low += lin(i);
  low /= (hb - lb + 1);
  lowAvg = lowAvg * 0.94 + low * 0.06;
  const now = performance.now();
  let beat = false;
  if (low > lowAvg * 1.4 && low > 0.002 && now - lastBeat > 260) { beat = true; lastBeat = now; }

  // 32 log-spaced bars for the visualizer
  const bars = [];
  for (let k = 0; k < 32; k++) {
    const f0 = 40 * Math.pow(16000 / 40, k / 32), f1 = 40 * Math.pow(16000 / 40, (k + 1) / 32);
    let mx = -100; for (let i = Math.floor(f0 / binHz); i <= Math.ceil(f1 / binHz); i++) mx = Math.max(mx, freq[i]);
    bars.push(Math.max(0, Math.min(1, (mx + 90) / 70)));
  }
  return {
    notes, pitch, chroma, beat, bars,
    energy: Math.min(1, rms * 6),
    playing: !!(v && !v.paused)
  };
}

function sendState() {
  const v = mainVideo();
  const title = (document.querySelector('h1.ytd-watch-metadata yt-formatted-string') || {}).textContent || document.title.replace(/ - YouTube$/, '');
  ipcRenderer.sendToHost('state', {
    paused: v ? v.paused : true, time: v ? v.currentTime : 0, duration: v ? v.duration || 0 : 0,
    rate: v ? v.playbackRate : 1, title, url: location.href, volume: v ? v.volume : 1
  });
}

function sampleAmbient() {
  if (!ambientOk) return;
  const v = mainVideo();
  if (!v || v.paused || v.readyState < 2) return;
  try {
    ambientCanvas = ambientCanvas || Object.assign(document.createElement('canvas'), { width: 16, height: 9 });
    const g = ambientCanvas.getContext('2d', { willReadFrequently: true });
    g.drawImage(v, 0, 0, 16, 9);
    const d = g.getImageData(0, 0, 16, 9).data;
    let r = 0, gg = 0, b = 0;
    for (let i = 0; i < d.length; i += 4) { r += d[i]; gg += d[i + 1]; b += d[i + 2]; }
    const n = d.length / 4;
    ipcRenderer.sendToHost('ambient', [Math.round(r / n), Math.round(gg / n), Math.round(b / n)]);
  } catch (e) { ambientOk = false; }
}

function screenshot() {
  const v = mainVideo();
  if (!v || !v.videoWidth) return ipcRenderer.sendToHost('shot', null);
  try {
    const c = document.createElement('canvas'); c.width = v.videoWidth; c.height = v.videoHeight;
    c.getContext('2d').drawImage(v, 0, 0);
    ipcRenderer.sendToHost('shot', c.toDataURL('image/png'));
  } catch (e) { ipcRenderer.sendToHost('shot', null); }
}

// ---------- Focus mode + skin ----------
const FOCUS_CSS = {
  shorts: `ytd-reel-shelf-renderer, ytd-rich-shelf-renderer[is-shorts], ytd-rich-section-renderer:has(ytd-rich-shelf-renderer[is-shorts]),
    ytd-guide-entry-renderer:has(a[title="Shorts"]), ytd-mini-guide-entry-renderer[aria-label="Shorts"],
    ytm-shorts-lockup-view-model, grid-shelf-view-model:has(ytm-shorts-lockup-view-model), ytd-video-renderer:has(a[href^="/shorts"]) { display: none !important; }`,
  comments: `#comments, ytd-comments { display: none !important; }`,
  sidebar: `#secondary #related, ytd-watch-next-secondary-results-renderer { display: none !important; }`
};
function styleEl(id) {
  let s = document.getElementById(id);
  if (!s) { s = document.createElement('style'); s.id = id; (document.head || document.documentElement).appendChild(s); }
  return s;
}
function applyFocus(f) {
  styleEl('neo-focus').textContent = Object.keys(FOCUS_CSS).filter(k => f && f[k]).map(k => FOCUS_CSS[k]).join('\n');
}
function applySkin(accent) {
  styleEl('neo-skin').textContent = `
    ::-webkit-scrollbar { width: 10px; height: 10px; }
    ::-webkit-scrollbar-thumb { background: ${accent}66; border-radius: 10px; border: 2px solid transparent; background-clip: padding-box; }
    ::-webkit-scrollbar-thumb:hover { background: ${accent}aa; background-clip: padding-box; }
    ::-webkit-scrollbar-track { background: transparent; }
    .ytp-play-progress, .ytp-swatch-background-color, .ytp-volume-slider-handle, .ytp-volume-slider-handle::before { background: ${accent} !important; }
    .ytp-scrubber-button { background: ${accent} !important; box-shadow: 0 0 10px ${accent}; }
    ytd-thumbnail-overlay-resume-playback-renderer #progress { background: ${accent} !important; }
  `;
}

// ---------- Player-only mode: the app's own (API) UI does the browsing, the page is just the player ----------
let playerOnly = false;
const PLAYER_ONLY_CSS = `
  html, body { overflow: hidden !important; background: #000 !important; }
  #masthead-container, ytd-masthead, tp-yt-app-drawer, #guide, ytd-mini-guide-renderer, #secondary, #below, #chat, ytd-comments,
  ytd-merch-shelf-renderer, #panels, ytd-engagement-panel-section-list-renderer, .ytp-chrome-top .ytp-chrome-top-buttons,
  .ytp-ce-element, .ytp-pause-overlay, .ytp-endscreen-content, .ytp-youtube-button, .ytp-miniplayer-button, .ytp-size-button,
  ytd-consent-bump-v2-lightbox, tp-yt-iron-overlay-backdrop, ytd-popup-container ytd-mealbar-promo-renderer { display: none !important; }
  #movie_player, .html5-video-player { position: fixed !important; inset: 0 !important; width: 100vw !important; height: 100vh !important; z-index: 2147483000 !important; background: #000 !important; }
  .html5-video-container, .html5-video-container video { width: 100vw !important; height: 100vh !important; left: 0 !important; top: 0 !important; }
  .html5-video-container video { object-fit: contain !important; }
  .ytp-chrome-bottom { left: 12px !important; width: calc(100vw - 24px) !important; }
  .ytp-progress-bar-container, .ytp-chapters-container, .ytp-chapter-hover-container { width: 100% !important; }
  ytd-app { --ytd-masthead-height: 0px !important; } #page-manager { margin-top: 0 !important; }
`;
function applyPlayerOnly() {
  styleEl('neo-player-only').textContent = playerOnly ? PLAYER_ONLY_CSS : '';
  window.dispatchEvent(new Event('resize'));
}
setInterval(() => { if (playerOnly && !document.getElementById('neo-player-only')) applyPlayerOnly(); }, 1500);
// tell the host when a video ends so the app's own queue can play the next one
let endedSent = false;
setInterval(() => {
  const v = mainVideo(); if (!v || !v.duration || document.querySelector('.ad-showing')) return;
  const ended = v.ended || (v.paused && v.currentTime >= v.duration - 0.6);
  if (ended && !endedSent) { endedSent = true; ipcRenderer.sendToHost('ended', videoId()); }
  if (!ended) endedSent = false;
}, 700);
window.addEventListener('resize', () => {});

// ---------- Commands from the host ----------
let lastFocus = null, lastAccent = null;
let pianoCodes = null; // when the piano is open, these keys play notes instead of YouTube shortcuts
const typing = () => { const a = document.activeElement; return a && (/INPUT|TEXTAREA/.test(a.tagName) || a.isContentEditable); };
window.addEventListener('keydown', e => {
  if (e.ctrlKey && !e.altKey && (['KeyK', 'KeyP', 'BracketLeft', 'BracketRight'].includes(e.code) || (e.shiftKey && e.code === 'KeyS'))) {
    e.preventDefault(); e.stopImmediatePropagation(); ipcRenderer.sendToHost('hotkey', { code: e.code, shift: e.shiftKey }); return;
  }
  if (pianoCodes && !typing() && !e.ctrlKey && !e.altKey && !e.metaKey && pianoCodes.includes(e.code)) {
    e.preventDefault(); e.stopImmediatePropagation(); ipcRenderer.sendToHost('key', { code: e.code, down: true, repeat: e.repeat });
  }
}, true);
window.addEventListener('keyup', e => {
  if (pianoCodes && pianoCodes.includes(e.code)) { e.preventDefault(); e.stopImmediatePropagation(); ipcRenderer.sendToHost('key', { code: e.code, down: false }); }
}, true);
ipcRenderer.on('cmd', (_e, c) => {
  const v = mainVideo();
  switch (c.type) {
    case 'toggle': if (v) v.paused ? v.play() : v.pause(); break;
    case 'play': v && v.play(); break;
    case 'pause': v && v.pause(); break;
    case 'next': { const b = document.querySelector('.ytp-next-button'); b ? b.click() : null; break; }
    case 'prev': { const b = document.querySelector('.ytp-prev-button'); if (b && getComputedStyle(b).display !== 'none') b.click(); else history.back(); break; }
    case 'seek': if (v) v.currentTime = Math.max(0, v.currentTime + c.delta); break;
    case 'rate': if (v) v.playbackRate = c.value; break;
    case 'volume': if (v) { v.volume = c.value; v.muted = c.value === 0; } break;
    case 'seekAbs': if (v) v.currentTime = Math.min(c.value, (v.duration || c.value)); break;
    case 'shot': screenshot(); break;
    case 'fx': fx = { ...fx, ...c.value }; applyFx(); break;
    case 'sens': sensitivity = c.value; break;
    case 'focus': lastFocus = c.value; applyFocus(c.value); break;
    case 'piano': pianoCodes = c.value; break;
    case 'segments': if (c.value.id === curVid) { segs = c.value.segs.map(x => ({ ...x, done: false })); markersKey = ''; } break;
    case 'sbcfg': sb = { ...sb, ...c.value }; markersKey = ''; if (!sb.markers) clearMarkers(); break;
    case 'seekTo': if (v) { v.currentTime = c.value; const sg = segs.find(x => Math.abs(x.segment[0] - c.value) < 0.5); if (sg) sg.done = true; } break;
    case 'accent': lastAccent = c.value; applySkin(c.value); break;
    case 'playerOnly': playerOnly = !!c.value; applyPlayerOnly(); break;
  }
});

// ---------- Loops ----------
setInterval(hookVideos, 1000);
setInterval(() => { const f = analyse(); if (f) ipcRenderer.sendToHost('audio', f); }, 50);
setInterval(sendState, 1000);
setInterval(sampleAmbient, 400);
// YouTube is a SPA that can rebuild <head>; keep our styles alive
setInterval(() => { if (lastFocus && !document.getElementById('neo-focus')) applyFocus(lastFocus); if (lastAccent && !document.getElementById('neo-skin')) applySkin(lastAccent); }, 2000);
window.addEventListener('DOMContentLoaded', () => { hookVideos(); ipcRenderer.sendToHost('ready'); });

// ---------- SponsorBlock: skip community-marked segments + progress-bar markers ----------
const SB_COLORS = { sponsor: '#00d400', selfpromo: '#ffff00', interaction: '#cc00ff', intro: '#00ffff', outro: '#0202ed', preview: '#008fd6', music_offtopic: '#ff9900', filler: '#7300ff' };
let curVid = null, segs = [], sb = { enabled: true, auto: true, markers: true }, markersKey = '';
function videoId() {
  try {
    const u = new URL(location.href);
    if (u.pathname === '/watch') return u.searchParams.get('v');
    const m = u.pathname.match(/^\/(shorts|live)\/([\w-]{11})/); return m ? m[2] : null;
  } catch { return null; }
}
function clearMarkers() { const w = document.getElementById('neo-sb'); if (w) w.remove(); markersKey = ''; }
function drawMarkers() {
  if (!sb.enabled || !sb.markers || !segs.length) return;
  const bar = document.querySelector('.ytp-progress-bar'), v = mainVideo();
  if (!bar || !v || !v.duration || !isFinite(v.duration) || document.querySelector('.ad-showing')) return;
  const key = curVid + segs.length + Math.round(v.duration);
  let wrap = document.getElementById('neo-sb');
  if (wrap && wrap.parentElement === bar && key === markersKey) return;
  if (wrap) wrap.remove();
  wrap = document.createElement('div'); wrap.id = 'neo-sb';
  wrap.style.cssText = 'position:absolute;left:0;right:0;top:0;bottom:0;pointer-events:none;z-index:40';
  for (const sg of segs) {
    const d = document.createElement('div');
    d.style.cssText = `position:absolute;top:0;bottom:0;left:${sg.segment[0] / v.duration * 100}%;width:${Math.max(0.3, (sg.segment[1] - sg.segment[0]) / v.duration * 100)}%;background:${SB_COLORS[sg.category] || '#0f0'};opacity:.9`;
    d.title = sg.category; wrap.appendChild(d);
  }
  bar.appendChild(wrap); markersKey = key;
}
function skipCheck() {
  if (!sb.enabled || !segs.length || document.querySelector('.ad-showing')) return;
  const v = mainVideo(); if (!v) return;
  const t = v.currentTime;
  for (const sg of segs) {
    const [a, b] = sg.segment;
    if (t < a - 0.5) sg.done = false; // re-arm when the user seeks back before it
    if (!sg.done && t >= a && t < b - 0.3) {
      sg.done = true;
      if (sg.actionType === 'mute') continue;
      if (sb.auto) { v.currentTime = b; ipcRenderer.sendToHost('skipped', { category: sg.category, from: a, to: b }); }
      else ipcRenderer.sendToHost('segment', { category: sg.category, from: a, to: b });
    }
  }
  // mute-type segments
  const mute = segs.some(sg => sg.actionType === 'mute' && t >= sg.segment[0] && t < sg.segment[1]);
  if (mute !== !!v.__neoMuted) { v.__neoMuted = mute; v.muted = mute; }
}
setInterval(() => {
  const id = videoId();
  if (id !== curVid) { curVid = id; segs = []; clearMarkers(); if (id) ipcRenderer.sendToHost('video', id); }
  drawMarkers();
}, 700);
setInterval(skipCheck, 200);
