// NeoTube X — renderer: title bar, YouTube webview, panels, FX, themes, companion controls.
(async function () {
  const $ = s => document.querySelector(s), $$ = s => [...document.querySelectorAll(s)];
  const neo = window.neo;
  let S = await neo.getSettings();
  // The webview must get its preload before its first navigation, so build it here.
  const yt = document.createElement('webview');
  yt.id = 'yt';
  yt.setAttribute('partition', 'persist:youtube');
  yt.setAttribute('allowpopups', '');
  yt.setAttribute('preload', await neo.webviewPreload());
  yt.setAttribute('src', 'https://www.youtube.com/');
  $('#stage').appendChild(yt);

  // ---------------- toast ----------------
  let toastT;
  const toast = (msg, ms = 2200) => { const t = $('#toast'); t.textContent = msg; t.classList.add('show'); clearTimeout(toastT); toastT = setTimeout(() => t.classList.remove('show'), ms); };
  const save = async patch => { S = await neo.setSettings(patch); return S; };

  // ---------------- webview ----------------
  let ready = false;
  const cmd = (type, extra = {}) => { if (ready) try { yt.send('cmd', { type, ...extra }); } catch {} };
  const pushPageSettings = () => { cmd('piano', { value: piano && piano.open ? window.PianoSense.CODES : null }); cmd('fx', { value: S.fx }); cmd('focus', { value: S.focus }); cmd('accent', { value: S.accent }); cmd('sens', { value: S.piano.sensitivity }); cmd('sbcfg', { value: S.sponsor }); };
  yt.addEventListener('dom-ready', () => { ready = true; pushPageSettings(); setTimeout(() => $('#boot').classList.add('gone'), 300); });
  yt.addEventListener('did-navigate-in-page', e => { updateDock(e.url); pushPageSettings(); });
  yt.addEventListener('did-navigate', e => { updateDock(e.url); });
  yt.addEventListener('did-fail-load', e => { if (e.errorCode !== -3 && e.isMainFrame) toast('Network issue: ' + e.errorDescription); });
  neo.on('navigate', url => yt.loadURL(url));

  function updateDock(url) {
    $$('#dock [data-go]').forEach(b => b.classList.toggle('active', url.replace(/\/$/, '') === b.dataset.go.replace(/\/$/, '')));
  }
  $$('#dock [data-go]').forEach(b => b.onclick = () => yt.loadURL(b.dataset.go));
  $$('[data-nav]').forEach(b => b.onclick = () => {
    const n = b.dataset.nav;
    if (n === 'back' && yt.canGoBack()) yt.goBack(); else if (n === 'forward' && yt.canGoForward()) yt.goForward(); else if (n === 'reload') yt.reload();
  });
  $('#search').onsubmit = e => {
    e.preventDefault();
    const q = $('#q').value.trim(); if (!q) return;
    if (/^(https?:\/\/)?(www\.|m\.)?(youtube\.com|youtu\.be)\//i.test(q)) yt.loadURL(q.startsWith('http') ? q : 'https://' + q);
    else if (S.api.key && S.api.search) apiSearch(q);
    else yt.loadURL('https://www.youtube.com/results?search_query=' + encodeURIComponent(q));
    $('#q').blur();
  };

  // ---------------- window controls ----------------
  $$('[data-win]').forEach(b => b.onclick = () => neo.win(b.dataset.win));
  $('#titlebar').addEventListener('dblclick', e => { if (e.target.closest('button,input,form,canvas')) return; neo.win('max'); });
  $('#btn-mini').onclick = () => neo.win('mini');
  $('#btn-pin').onclick = () => neo.win('pin');
  neo.on('pin-state', v => { $('#btn-pin').classList.toggle('on', v); toast(v ? 'Pinned on top' : 'Unpinned'); });
  neo.on('mini-state', v => { document.body.classList.toggle('mini', v); $('#btn-mini').classList.toggle('on', v); setTimeout(() => updatePerch(), 50); });
  document.body.classList.toggle('mini', !!S.mini);

  // ---------------- player state / media ----------------
  let player = { paused: true, rate: 1, title: '' };
  neo.on('media', c => cmd(c));
  yt.addEventListener('ipc-message', e => {
    const [d] = e.args;
    switch (e.channel) {
      case 'ready': ready = true; pushPageSettings(); break;
      case 'audio': onAudio(d); break;
      case 'state': {
        const prevTitle = player.title, prevPaused = player.paused;
        player = d; $('#speed-pill').textContent = (d.rate || 1).toFixed(2) + '×';
        neo.playerState({ paused: d.paused, title: d.title });
        const vid = (/[?&]v=([\w-]{11})/.exec(d.url) || /\/(?:shorts|live)\/([\w-]{11})/.exec(d.url) || [])[1] || null;
        neo.remote.state({ paused: d.paused, title: d.title, time: d.time, duration: d.duration, rate: d.rate, volume: d.volume, videoId: vid, piano: piano.open, mini: document.body.classList.contains('mini') });
        if (d.title && d.title !== prevTitle && !d.paused && /watch/.test(d.url)) neo.charSay(pick(['Now playing: ', 'Ooh, ', 'Let\'s go! ']) + d.title.slice(0, 46));
        if (prevPaused !== d.paused) neo.charAction(d.paused ? 'idle' : 'listen');
        break;
      }
      case 'key': piano.key_(d.code, d.down, d.repeat); break;
      case 'hotkey': hotkey(d.code, d.shift); break;
      case 'video': onVideo(d); break;
      case 'skipped': {
        sbStats.count++; sbStats.saved += d.to - d.from; showSbStats();
        lastSkip = d; toast(`⏭ Skipped ${SB_CATS[d.category]?.[0] || d.category} (${Math.round(d.to - d.from)}s) — click to undo`, 3500);
        if (Math.random() < 0.5) neo.charSay(pick(['Sponsor slashed! ⚔', 'Skipped that for you 😎', 'No ads on my watch!']));
        break;
      }
      case 'segment': lastSkip = d; toast(`${SB_CATS[d.category]?.[0] || d.category} segment — click to skip ⏭`, 4000); lastSkip.offer = true; break;
      case 'ambient': if (S.ambient) document.documentElement.style.setProperty('--amb', d.join(',')); break;
      case 'shot': if (!d) return toast('No video frame to capture'); neo.saveScreenshot(d).then(f => { if (f) { toast('Frame saved → ' + f.split(/[\\/]/).slice(-2).join('/')); lastShot = f; } }); break;
    }
  });
  let lastShot = null;
  let lastSkip = null;
  $('#toast').onclick = () => {
    if (lastSkip) { cmd('seekTo', { value: lastSkip.offer ? lastSkip.to : lastSkip.from }); lastSkip = null; $('#toast').classList.remove('show'); return; }
    lastShot && neo.showFile(lastShot);
  };
  $('#btn-shot').onclick = () => cmd('shot');
  const pick = a => a[Math.floor(Math.random() * a.length)];

  const SPEEDS = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3, 4];
  const stepSpeed = d => { const i = SPEEDS.findIndex(s => s >= (player.rate || 1) - 0.001); const n = SPEEDS[Math.max(0, Math.min(SPEEDS.length - 1, (i < 0 ? 3 : i) + d))]; cmd('rate', { value: n }); $('#speed-pill').textContent = n.toFixed(2) + '×'; player.rate = n; toast('Speed ' + n + '×'); };
  $('#speed-pill').onclick = () => stepSpeed(1);
  $('#speed-pill').oncontextmenu = e => { e.preventDefault(); stepSpeed(-1); };
  $('#speed-pill').onwheel = e => stepSpeed(e.deltaY < 0 ? 1 : -1);

  // ---------------- visualizer + audio routing ----------------
  const viz = $('#viz'), vg = viz.getContext('2d');
  let bars = new Array(32).fill(0);
  function onAudio(f) {
    bars = bars.map((b, i) => Math.max(f.bars[i] || 0, b * 0.82));
    piano.onFrame(f);
    neo.audioFrame({ beat: f.beat, energy: f.energy, playing: f.playing });
  }
  (function drawViz() {
    requestAnimationFrame(drawViz);
    const dpr = devicePixelRatio || 1, W = 180, H = 30;
    if (viz.width !== W * dpr) { viz.width = W * dpr; viz.height = H * dpr; }
    vg.setTransform(dpr, 0, 0, dpr, 0, 0); vg.clearRect(0, 0, W, H);
    const cs = getComputedStyle(document.body), a = cs.getPropertyValue('--accent').trim(), b = cs.getPropertyValue('--accent2').trim();
    const gr = vg.createLinearGradient(0, 0, W, 0); gr.addColorStop(0, a); gr.addColorStop(1, b);
    vg.fillStyle = gr; vg.shadowColor = a; vg.shadowBlur = 6;
    const bw = W / bars.length;
    bars.forEach((v, i) => { const h = Math.max(1.5, v * (H - 4)); vg.globalAlpha = 0.45 + v * 0.55; vg.fillRect(i * bw + 1, (H - h) / 2, bw - 2, h); });
    vg.globalAlpha = 1;
  })();

  // ---------------- piano ----------------
  const piano = new window.PianoSense({ onSettings: p => save(p), toast, onSensitivity: v => cmd('sens', { value: v }),
    getTitle: () => player.title || '', onSongStart: () => { if (!player.paused) cmd('pause'); } });
  piano.applySettings(S.piano);
  const togglePiano = (v = !piano.open) => { piano.show(v); cmd('piano', { value: v ? window.PianoSense.CODES : null }); $('#btn-piano').classList.toggle('on', v); if (v) toast('PianoSense on — play a song, glowing keys show what to press'); };
  $('#btn-piano').onclick = () => togglePiano();
  $('#p-close').onclick = () => togglePiano(false);

  // ---------------- side panel ----------------
  const openPanel = tab => {
    const p = $('#panel'), same = !p.classList.contains('hidden') && p.dataset.tab === tab;
    p.classList.toggle('hidden', same); p.dataset.tab = tab;
    $$('.tabs button').forEach(b => b.classList.toggle('active', b.dataset.tab === tab));
    $$('.tab').forEach(t => t.classList.toggle('hidden', t.dataset.tab !== tab));
    $('#btn-char').classList.toggle('on', !same && tab === 'char');
    $('#btn-fx').classList.toggle('on', !same && tab === 'fx');
    $('#btn-settings').classList.toggle('on', !same && !['char', 'fx'].includes(tab));
  };
  $$('.tabs button').forEach(b => b.onclick = () => openPanel(b.dataset.tab));
  $('#panel-close').onclick = () => { $('#panel').classList.add('hidden'); $$('.actions .tb').forEach(b => ['btn-pin', 'btn-mini', 'btn-piano'].includes(b.id) || b.classList.remove('on')); };
  $('#btn-char').onclick = () => openPanel('char');
  $('#btn-fx').onclick = () => openPanel('fx');
  $('#btn-settings').onclick = () => openPanel('look');
  $('#btn-mobile').onclick = () => openPanel('mobile');

  // ---------------- companion controls ----------------
  const PRESETS = {
    kaito: { hairStyle: 'spiky', name: 'Kaito', sub: 'Water blade', hair: '#1b2a6b', eyes: '#2ad4ff', skin: '#ffe0cc', outfit: '#1d3b5a', outfit2: '#7fd6ff', pattern: 'wave', blade: '#3fb8ff', accessory: 'mask', element: 'water' },
    akane: { hairStyle: 'flame', name: 'Akane', sub: 'Flame dancer', hair: '#ffcf3a', eyes: '#ff6a1a', skin: '#ffe3cf', outfit: '#2a1a14', outfit2: '#ff5a1f', pattern: 'flame', blade: '#ff4a1a', accessory: 'headband', element: 'flame' },
    raiko: { hairStyle: 'spiky', name: 'Raiko', sub: 'Thunder step', hair: '#f6d64a', eyes: '#ffe14d', skin: '#ffe6d3', outfit: '#16161e', outfit2: '#ffb31a', pattern: 'bolt', blade: '#ffe14d', accessory: 'none', element: 'thunder' },
    yuki: { hairStyle: 'long', name: 'Yuki', sub: 'Mist shadow', hair: '#e9ecff', eyes: '#9fb6ff', skin: '#fff0e6', outfit: '#262c44', outfit2: '#c9d4ff', pattern: 'hex', blade: '#cfe0ff', accessory: 'ribbon', element: 'mist' },
    hana: { hairStyle: 'twin', name: 'Hana', sub: 'Sakura breeze', hair: '#ff8fc8', eyes: '#c45cff', skin: '#ffe6dc', outfit: '#3a1430', outfit2: '#ffc2e0', pattern: 'sakura', blade: '#ff7ab8', accessory: 'ears', element: 'sakura' },
    oni: { hairStyle: 'bob', name: 'Kurogane', sub: 'Oni hunter', hair: '#121212', eyes: '#ff2244', skin: '#f2d6c4', outfit: '#140d10', outfit2: '#b3122e', pattern: 'checker', blade: '#ff2244', accessory: 'horns', element: 'flame' }
  };
  const pres = $('#c-presets');
  Object.entries(PRESETS).forEach(([id, p]) => {
    const b = document.createElement('button'); b.className = 'preset'; b.dataset.id = id;
    b.innerHTML = `<div class="sw" style="background:linear-gradient(135deg, ${p.hair} 0 33%, ${p.outfit2} 33% 66%, ${p.eyes} 66%)"></div><b>${p.name}</b><small>${p.sub}</small>`;
    b.onclick = async () => { const { name, sub, ...look } = p; await save({ character: { ...look, preset: id, customModel: null } }); fillChar(); neo.charAction('cheer'); };
    pres.appendChild(b);
  });
  const C = {
    enabled: ['#c-enabled', 'checked'], size: ['#c-size', 'value', Number], xPercent: ['#c-x', 'value', Number], attach: ['#c-attach', 'checked'],
    hair: ['#c-hair', 'value'], eyes: ['#c-eyes', 'value'], skin: ['#c-skin', 'value'], outfit: ['#c-outfit', 'value'], outfit2: ['#c-outfit2', 'value'], blade: ['#c-blade', 'value'],
    pattern: ['#c-pattern', 'value'], hairStyle: ['#c-hairStyle', 'value'], accessory: ['#c-accessory', 'value'], element: ['#c-element', 'value'], animSpeed: ['#c-anim', 'value', Number],
    reactMusic: ['#c-react', 'checked'], speech: ['#c-speech', 'checked'], followCursor: ['#c-follow', 'checked']
  };
  function fillChar() {
    const c = S.character;
    for (const [k, [sel, prop]] of Object.entries(C)) if (c[k] != null) $(sel)[prop] = c[k];
    $('#c-size-v').textContent = (+c.size).toFixed(2) + '×'; $('#c-x-v').textContent = c.xPercent == null ? 'seat' : Math.round(c.xPercent) + '%';
    updatePerch(); $('#c-anim-v').textContent = (+c.animSpeed).toFixed(2) + '×';
    $$('.preset').forEach(b => b.classList.toggle('on', b.dataset.id === c.preset && !c.customModel));
    $('#c-model-name').textContent = c.customModel ? 'Using: ' + c.customModel.split(/[\\/]/).pop() : 'Built-in procedural anime model';
  }
  for (const [k, [sel, prop, conv]] of Object.entries(C)) {
    const el = $(sel), ev = el.type === 'range' || el.type === 'color' ? 'input' : 'change';
    el.addEventListener(ev, async () => {
      const v = conv ? conv(el[prop]) : el[prop];
      const patch = { [k]: v };
      if (['hair', 'eyes', 'skin', 'outfit', 'outfit2', 'blade', 'pattern', 'hairStyle', 'accessory', 'element'].includes(k)) patch.preset = 'custom';
      await save({ character: patch }); fillChar();
    });
  }
  $$('[data-act]').forEach(b => b.onclick = () => neo.charAction(b.dataset.act));
  $('#c-model').onclick = async () => { const p = await neo.pickModel(); if (p) { await save({ character: { customModel: p, enabled: true } }); fillChar(); toast('Model loaded on the title bar'); } };
  $('#c-model-clear').onclick = async () => { await save({ character: { customModel: null } }); fillChar(); };
  $('#c-reset').onclick = async () => { S = await neo.resetCharacter(); fillChar(); };
  neo.on('char-settings-changed', c => { S.character = c; fillChar(); });
  $('#c-perch').onclick = async () => { await save({ character: { xPercent: null, attach: true } }); fillChar(); };
  // The perch is an empty, glowing seat in the title bar reserved for the companion,
  // so it never sits on buttons and never covers the YouTube page.
  function updatePerch() {
    const c = S.character;
    document.body.classList.toggle('no-perch', !c.enabled || !c.attach || c.xPercent != null || document.body.classList.contains('mini'));
    const r = $('#perch').getBoundingClientRect();
    neo.perch(r.width ? { x: Math.round(r.left), w: Math.round(r.width) } : null);
  }
  new ResizeObserver(updatePerch).observe($('#titlebar'));
  let cbT;
  neo.on('char-bubble', text => {
    const b = $('#char-bubble'); b.textContent = text;
    const c = S.character, pr = $('#perch').getBoundingClientRect();
    const cx = pr.width && c.xPercent == null ? pr.left + pr.width / 2 : 12 + 35 + (innerWidth - 70 - 24) * ((c.xPercent ?? 20) / 100);
    const left = Math.max(8, Math.min(innerWidth - 270, cx - 24));
    b.style.left = left + 'px'; b.style.setProperty('--tail', Math.max(10, cx - left - 5) + 'px');
    b.classList.add('show'); clearTimeout(cbT); cbT = setTimeout(() => b.classList.remove('show'), 3600);
  });
  fillChar();

  // ---------------- audio FX ----------------
  const FX_PRESETS = {
    flat: [0, 0, 0, 0, 0], bass: [8, 4, 0, 0, 1], vocal: [-2, -1, 3, 4, 1], anime: [4, 1, -1, 3, 5],
    night: [-3, 0, 1, -1, -4], cinema: [5, 2, -1, 2, 3], lofi: [3, 2, 0, -3, -8]
  };
  const BANDS = ['60', '230', '910', '3.6k', '14k'];
  const eqEl = $('#eq');
  BANDS.forEach((l, i) => {
    const d = document.createElement('div'); d.className = 'band';
    d.innerHTML = `<em>0</em><input type="range" min="-12" max="12" step="1" data-band="${i}"><small>${l}</small>`;
    eqEl.appendChild(d);
  });
  Object.keys(FX_PRESETS).forEach(k => {
    const b = document.createElement('button'); b.className = 'chip'; b.dataset.fx = k; b.textContent = k[0].toUpperCase() + k.slice(1);
    b.onclick = () => { setFx({ preset: k, bands: [...FX_PRESETS[k]] }); };
    $('#fx-presets').appendChild(b);
  });
  async function setFx(p) { await save({ fx: p }); cmd('fx', { value: S.fx }); fillFx(); }
  function fillFx() {
    $('#fx-enabled').checked = S.fx.enabled; $('#fx-boost').value = S.fx.boost; $('#fx-boost-v').textContent = S.fx.boost + '%';
    $$('#eq input').forEach((r, i) => { r.value = S.fx.bands[i]; r.previousElementSibling.textContent = (S.fx.bands[i] > 0 ? '+' : '') + S.fx.bands[i]; });
    $$('[data-fx]').forEach(b => b.classList.toggle('on', b.dataset.fx === S.fx.preset));
  }
  $$('#eq input').forEach((r, i) => r.oninput = () => { const bands = [...S.fx.bands]; bands[i] = +r.value; setFx({ bands, preset: 'custom' }); });
  $('#fx-enabled').onchange = e => setFx({ enabled: e.target.checked });
  $('#fx-boost').oninput = e => setFx({ boost: +e.target.value });
  fillFx();

  // ---------------- look ----------------
  const THEMES = { cyber: ['#05070f', '#00f0ff', '#ff2bd6'], sakura: ['#12070e', '#ff5fa8', '#ffb3d9'], crimson: ['#0c0405', '#ff2a3d', '#ff9a3c'], matrix: ['#020804', '#22ff88', '#b6ff00'], void: ['#07040f', '#9b5cff', '#00e1ff'], sunset: ['#0d0606', '#ff6a3d', '#ffd23c'] };
  Object.entries(THEMES).forEach(([k, [bg, a, b]]) => {
    const el = document.createElement('button'); el.className = 'theme'; el.dataset.theme = k; el.textContent = k[0].toUpperCase() + k.slice(1);
    el.style.background = `radial-gradient(circle at 80% 20%, ${a}, transparent 55%), radial-gradient(circle at 10% 90%, ${b}, transparent 50%), ${bg}`;
    el.onclick = async () => { await save({ theme: k, accent: a }); applyLook(); };
    $('#themes').appendChild(el);
  });
  function applyLook() {
    document.body.className = document.body.className.replace(/theme-\w+/g, '').trim() + ' theme-' + S.theme;
    document.documentElement.style.setProperty('--accent', S.accent);
    document.documentElement.style.setProperty('--glow', S.accent + '59');
    document.body.classList.toggle('glass', !!S.glass);
    document.body.classList.toggle('no-ambient', !S.ambient);
    if (!S.ambient) document.documentElement.style.setProperty('--amb', hexRgb(S.accent));
    $$('.theme').forEach(t => t.classList.toggle('on', t.dataset.theme === S.theme));
    $('#l-accent').value = S.accent; $('#l-glass').checked = S.glass; $('#l-ambient').checked = S.ambient; $('#l-tray').checked = !!S.closeToTray;
    cmd('accent', { value: S.accent });
  }
  const hexRgb = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16)).join(',');
  $('#l-accent').oninput = async e => { await save({ accent: e.target.value }); applyLook(); };
  $('#l-glass').onchange = async e => { await save({ glass: e.target.checked }); applyLook(); };
  $('#l-ambient').onchange = async e => { await save({ ambient: e.target.checked }); applyLook(); };
  $('#l-tray').onchange = async e => { await save({ closeToTray: e.target.checked }); };
  applyLook();

  // ---------------- SponsorBlock ----------------
  const SB_CATS = {
    sponsor: ['Sponsor', '#00d400'], selfpromo: ['Self-promo', '#ffff00'], interaction: ['Like/Subscribe reminder', '#cc00ff'], intro: ['Intro', '#00ffff'],
    outro: ['Endcards / credits', '#0202ed'], preview: ['Preview / recap', '#008fd6'], music_offtopic: ['Non-music part', '#ff9900'], filler: ['Filler / tangent', '#7300ff']
  };
  const sbStats = { count: 0, saved: 0 };
  const showSbStats = () => { $('#sb-stats').textContent = sbStats.count ? `${sbStats.count} segments skipped this session · ${Math.round(sbStats.saved / 60 * 10) / 10} min saved` : 'Nothing skipped yet.'; };
  async function onVideo(id) {
    if (!S.sponsor.enabled || !S.sponsor.categories.length) return;
    const segs = await neo.sbSegments(id, S.sponsor.categories);
    cmd('segments', { value: { id, segs } });
    if (segs.length) toast(`SponsorBlock: ${segs.length} segment${segs.length > 1 ? 's' : ''} found on this video`);
  }
  Object.entries(SB_CATS).forEach(([k, [label, col]]) => {
    const l = document.createElement('label'); l.className = 'sb-cat';
    const cb = document.createElement('input'); cb.type = 'checkbox'; cb.dataset.cat = k;
    const sw = document.createElement('i'); sw.style.background = col;
    l.append(cb, sw, label); $('#sb-cats').appendChild(l);
    cb.onchange = async () => { await save({ sponsor: { categories: $$('#sb-cats input:checked').map(x => x.dataset.cat) } }); };
  });
  function fillSb() {
    $('#sb-enabled').checked = S.sponsor.enabled; $('#sb-auto').checked = S.sponsor.auto; $('#sb-markers').checked = S.sponsor.markers;
    $$('#sb-cats input').forEach(cb => cb.checked = S.sponsor.categories.includes(cb.dataset.cat));
  }
  [['enabled', '#sb-enabled'], ['auto', '#sb-auto'], ['markers', '#sb-markers']].forEach(([k, sel]) => $(sel).onchange = async e => { await save({ sponsor: { [k]: e.target.checked } }); cmd('sbcfg', { value: S.sponsor }); });
  fillSb();

  // ---------------- YouTube Data API v3: explore grid ----------------
  const fmtNum = n => { n = +n || 0; return n >= 1e9 ? (n / 1e9).toFixed(1) + 'B' : n >= 1e6 ? (n / 1e6).toFixed(1) + 'M' : n >= 1e3 ? (n / 1e3).toFixed(1) + 'K' : String(n); };
  const fmtDur = iso => { const m = /PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?/.exec(iso || ''); if (!m) return ''; const [h, mi, se] = [+m[1] || 0, +m[2] || 0, +m[3] || 0]; return (h ? h + ':' + String(mi).padStart(2, '0') : mi) + ':' + String(se).padStart(2, '0'); };
  const ago = d => { const s = (Date.now() - new Date(d)) / 1000; const u = [[31536000, 'year'], [2592000, 'month'], [86400, 'day'], [3600, 'hour'], [60, 'minute']]; for (const [k, n] of u) if (s >= k) { const v = Math.floor(s / k); return `${v} ${n}${v > 1 ? 's' : ''} ago`; } return 'just now'; };
  let exState = null;
  function openExplore(title, sub) {
    $('#explore').classList.remove('hidden'); $('#ex-title').innerHTML = ''; $('#ex-title').append(title); $('#ex-sub').textContent = sub || '';
    $('#ex-grid').replaceChildren(Object.assign(document.createElement('div'), { className: 'ex-empty', textContent: 'Loading from YouTube API…' }));
  }
  $('#ex-close').onclick = () => $('#explore').classList.add('hidden');
  $('#ex-more').onclick = () => exState && exState.next && exState.load(exState.next, true);
  async function renderVideos(items, append) {
    const grid = $('#ex-grid'); if (!append) grid.replaceChildren();
    if (!items.length && !append) grid.append(Object.assign(document.createElement('div'), { className: 'ex-empty', textContent: 'No results.' }));
    items.forEach((v, i) => {
      const sn = v.snippet || {}, st = v.statistics || {}, id = typeof v.id === 'string' ? v.id : v.id.videoId;
      const card = document.createElement('div'); card.className = 'card'; card.style.animationDelay = (i * 25) + 'ms';
      const th = document.createElement('div'); th.className = 'th';
      const img = document.createElement('img'); img.loading = 'lazy'; img.src = (sn.thumbnails?.high || sn.thumbnails?.medium || sn.thumbnails?.default || {}).url || ''; th.append(img);
      if (v.contentDetails) th.append(Object.assign(document.createElement('span'), { className: 'dur', textContent: fmtDur(v.contentDetails.duration) }));
      const meta = document.createElement('div'); meta.className = 'meta';
      meta.append(Object.assign(document.createElement('div'), { className: 't', textContent: decode(sn.title || '') }),
        Object.assign(document.createElement('div'), { className: 'c', textContent: `${sn.channelTitle || ''} · ${sn.publishedAt ? ago(sn.publishedAt) : ''}` }));
      if (st.viewCount) meta.append(Object.assign(document.createElement('div'), { className: 'st', textContent: `👁 ${fmtNum(st.viewCount)}   👍 ${fmtNum(st.likeCount)}   💬 ${fmtNum(st.commentCount)}` }));
      card.append(th, meta);
      card.onclick = () => { $('#explore').classList.add('hidden'); yt.loadURL('https://www.youtube.com/watch?v=' + id); };
      grid.append(card);
    });
  }
  const decode = t => { const d = document.createElement('textarea'); d.innerHTML = t; return d.value; };
  const apiErr = e => { $('#ex-grid').replaceChildren(Object.assign(document.createElement('div'), { className: 'ex-empty', textContent: '⚠ ' + e })); };
  async function withDetails(ids) {
    if (!ids.length) return [];
    const r = await neo.ytApi('videos', { part: 'snippet,statistics,contentDetails', id: ids.join(','), maxResults: 50 });
    if (r.error) return [];
    const byId = new Map(r.items.map(x => [x.id, x])); return ids.map(i => byId.get(i)).filter(Boolean);
  }
  function apiSearch(q) {
    const t = document.createElement('span'); t.append('SEARCH '); t.append(Object.assign(document.createElement('b'), { textContent: q }));
    openExplore(t, 'via YouTube Data API');
    exState = { load: async (pageToken, append) => {
      const r = await neo.ytApi('search', { part: 'snippet', q, type: 'video', maxResults: 24, regionCode: S.api.region, ...(pageToken ? { pageToken } : {}) });
      if (r.error) return apiErr(r.error);
      exState.next = r.nextPageToken; renderVideos(await withDetails(r.items.map(x => x.id.videoId)), append);
    } };
    exState.load();
  }
  function apiChart(label, categoryId) {
    const t = document.createElement('span'); t.append(label + ' '); t.append(Object.assign(document.createElement('b'), { textContent: S.api.region }));
    openExplore(t, 'Most popular right now · YouTube Data API');
    exState = { load: async (pageToken, append) => {
      const r = await neo.ytApi('videos', { part: 'snippet,statistics,contentDetails', chart: 'mostPopular', regionCode: S.api.region, maxResults: 24, ...(categoryId ? { videoCategoryId: categoryId } : {}), ...(pageToken ? { pageToken } : {}) });
      if (r.error) return apiErr(r.error);
      exState.next = r.nextPageToken; renderVideos(r.items, append);
    } };
    exState.load();
  }
  $('#api-key').value = S.api.key; $('#api-region').value = S.api.region; $('#api-search').checked = S.api.search;
  $('#api-key').addEventListener('change', async e => { await save({ api: { key: e.target.value.trim() } }); $('#api-status').textContent = S.api.key ? 'Key saved.' : 'Key removed.'; });
  $('#api-region').onchange = e => save({ api: { region: e.target.value } });
  $('#api-search').onchange = e => save({ api: { search: e.target.checked } });
  $('#api-test').onclick = async () => {
    await save({ api: { key: $('#api-key').value.trim() } });
    $('#api-status').textContent = 'Testing…';
    const r = await neo.ytApi('videos', { part: 'id', chart: 'mostPopular', maxResults: 1, regionCode: S.api.region });
    $('#api-status').textContent = r.error ? '❌ ' + r.error : '✅ Connected! Search in the title bar now uses the API.';
  };
  $('#api-trending').onclick = () => apiChart('TRENDING');
  $('#api-music').onclick = () => apiChart('TOP MUSIC', '10');
  $('#api-anime').onclick = () => apiSearch('anime ost piano');
  // Dock "Hot" uses the API grid when a key is set
  const hotBtn = $('#dock [data-go$="trending"]');
  if (hotBtn) hotBtn.onclick = () => S.api.key ? apiChart('TRENDING') : yt.loadURL(hotBtn.dataset.go);

  // ---------------- phone remote ----------------
  async function showRemote(info) {
    $('#m-enabled').checked = !!info.enabled; $('#m-box').classList.toggle('hidden', !info.enabled);
    $('#btn-mobile').classList.toggle('live', !!info.enabled);
    $('#m-err').textContent = info.error ? '⚠ ' + info.error : (info.enabled && !info.urls.length ? '⚠ No Wi-Fi/LAN connection found on this PC.' : '');
    if (!info.enabled) return;
    if (info.qr) $('#m-qr').src = info.qr;
    $('#m-urls').replaceChildren(...info.urls.map(u => { const c = document.createElement('code'); c.textContent = u; c.title = 'Click to copy'; c.onclick = () => navigator.clipboard.writeText(u).then(() => toast('Link copied')); return c; }));
    showClients(info.clients);
  }
  const showClients = n => { $('#m-clients').textContent = n ? `📱 ${n} phone${n > 1 ? 's' : ''} connected` : 'No phone connected yet.'; $('#btn-mobile').title = n ? `Phone remote — ${n} connected` : 'Phone remote — control from your mobile'; };
  $('#m-enabled').onchange = async e => showRemote(await neo.remote.set(e.target.checked));
  $('#m-new').onclick = async () => { showRemote(await neo.remote.newLink()); toast('New link created — scan the new QR code'); };
  neo.on('remote-clients', n => { showClients(n); if (n) toast('📱 Phone connected'); });
  neo.remote.info().then(showRemote);
  const OK_URL = /^https:\/\/(www\.|m\.|music\.)?(youtube\.com|youtu\.be)\//i;
  neo.on('remote-cmd', c => {
    switch (c.type) {
      case 'toggle': case 'play': case 'pause': case 'next': case 'prev': case 'shot': cmd(c.type); break;
      case 'seek': cmd('seek', { delta: Math.max(-600, Math.min(600, +c.delta || 0)) }); break;
      case 'seekAbs': cmd('seekAbs', { value: Math.max(0, +c.value || 0) }); break;
      case 'rate': cmd('rate', { value: Math.max(0.25, Math.min(4, +c.value || 1)) }); player.rate = +c.value; break;
      case 'volume': cmd('volume', { value: Math.max(0, Math.min(1, +c.value)) }); break;
      case 'search': { const q = String(c.q || '').slice(0, 200).trim(); if (!q) break;
        if (OK_URL.test(q)) yt.loadURL(q); else if (S.api.key && S.api.search) apiSearch(q); else yt.loadURL('https://www.youtube.com/results?search_query=' + encodeURIComponent(q)); break; }
      case 'open': if (OK_URL.test(String(c.url || ''))) { $('#explore').classList.add('hidden'); yt.loadURL(c.url); } break;
      case 'char': if (['slash', 'wave', 'dance', 'sleep', 'cheer', 'turn'].includes(c.value)) neo.charAction(c.value); break;
      case 'say': neo.charSay(String(c.text || '').slice(0, 80)); break;
      case 'piano': togglePiano(!!c.value); break;
      case 'note': { const m = Math.round(+c.m); if (m >= 21 && m <= 108) { if (c.on) piano.noteOn(m); else piano.noteOff(m); } break; }
    }
  });

  // ---------------- focus + sleep timer ----------------
  ['shorts', 'comments', 'sidebar'].forEach(k => {
    const el = $('#f-' + k); el.checked = !!S.focus[k];
    el.onchange = async () => { await save({ focus: { [k]: el.checked } }); cmd('focus', { value: S.focus }); };
  });
  let sleepAt = 0, sleepT = null;
  function setSleep(min) {
    clearInterval(sleepT); sleepAt = min ? Date.now() + min * 60000 : 0;
    $('#btn-timer').classList.toggle('armed', !!min); $$('#timer-opts .chip').forEach(c => c.classList.toggle('on', +c.dataset.min === min && min > 0));
    if (!min) { $('#timer-label').textContent = 'Sleep'; return toast('Sleep timer off'); }
    toast(`Sleep timer: video pauses in ${min} min`); neo.charSay('I\'ll pause the video in ' + min + ' minutes. Sweet dreams!');
    const tick = () => {
      const left = sleepAt - Date.now();
      if (left <= 0) { clearInterval(sleepT); cmd('pause'); neo.charAction('sleep'); $('#timer-label').textContent = 'Sleep'; $('#btn-timer').classList.remove('armed'); toast('Sleep timer — paused. Good night 🌙', 4000); return; }
      $('#timer-label').textContent = Math.ceil(left / 60000) + 'm';
    };
    tick(); sleepT = setInterval(tick, 5000);
  }
  $$('#timer-opts .chip').forEach(c => c.onclick = () => setSleep(+c.dataset.min));
  $('#btn-timer').onclick = () => { const opts = [0, 15, 30, 60, 90]; const cur = sleepAt ? Math.ceil((sleepAt - Date.now()) / 60000) : 0; const next = opts.find(o => o > cur) ?? 0; setSleep(cur >= 90 ? 0 : next); };

  // ---------------- keyboard shortcuts (app focused) ----------------
  window.addEventListener('keydown', e => {
    const k = e.key.toLowerCase();
    if (e.ctrlKey && k === 'k') { e.preventDefault(); $('#q').focus(); $('#q').select(); }
    else if (e.ctrlKey && k === 'p') { e.preventDefault(); togglePiano(); }
    else if (e.ctrlKey && e.shiftKey && k === 's') { e.preventDefault(); cmd('shot'); }
    else if (e.ctrlKey && e.key === ']') stepSpeed(1);
    else if (e.ctrlKey && e.key === '[') stepSpeed(-1);
    else if (e.altKey && e.key === 'ArrowLeft') yt.canGoBack() && yt.goBack();
    else if (e.altKey && e.key === 'ArrowRight') yt.canGoForward() && yt.goForward();
    else if (e.key === 'F5') yt.reload();
    else if (e.key === 'Escape') { $('#panel').classList.add('hidden'); if (document.activeElement === $('#q')) $('#q').blur(); }
  });
  // Shortcuts forwarded while the YouTube page itself has focus
  function hotkey(code, shift) {
    if (code === 'KeyK') { $('#q').focus(); $('#q').select(); }
    else if (code === 'KeyP') togglePiano();
    else if (code === 'KeyS' && shift) cmd('shot');
    else if (code === 'BracketRight') stepSpeed(1);
    else if (code === 'BracketLeft') stepSpeed(-1);
  }

  // Resizable piano dock: drag its top edge
  (function () {
    const p = $('#piano'); let drag = null;
    p.addEventListener('pointerdown', e => { if (e.offsetY > 6 || e.target !== p) return; drag = { y: e.clientY, h: p.offsetHeight }; p.setPointerCapture(e.pointerId); });
    p.addEventListener('pointermove', e => {
      p.style.cursor = (e.offsetY <= 6 && e.target === p) || drag ? 'ns-resize' : '';
      if (!drag) return; const h = Math.max(220, Math.min(innerHeight - 200, drag.h + drag.y - e.clientY));
      document.documentElement.style.setProperty('--piano-h', h + 'px'); piano.layout();
    });
    p.addEventListener('pointerup', () => drag = null);
  })();
  window.addEventListener('resize', () => piano.layout());
})();
