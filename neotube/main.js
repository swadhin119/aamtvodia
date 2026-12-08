// NeoTube X — main process
// Futuristic YouTube desktop client with a 3D anime companion, piano trainer & audio FX.
const { app, BrowserWindow, ipcMain, screen, globalShortcut, Tray, Menu, nativeImage, shell, dialog, net } = require('electron');
const crypto = require('crypto');
const path = require('path');
const fs = require('fs');

app.commandLine.appendSwitch('autoplay-policy', 'no-user-gesture-required');
app.commandLine.appendSwitch('enable-transparent-visuals');

const SETTINGS_FILE = () => path.join(app.getPath('userData'), 'settings.json');
const DEFAULTS = {
  bounds: { width: 1360, height: 860 },
  theme: 'cyber', accent: '#00f0ff', glass: true, ambient: true,
  focus: { shorts: false, comments: false, sidebar: false },
  fx: { enabled: true, preset: 'flat', bands: [0, 0, 0, 0, 0], boost: 100 },
  character: {
    enabled: true, preset: 'kaito', size: 1, xPercent: 82, attach: true,
    hair: '#1b2a6b', eyes: '#2ad4ff', skin: '#ffe0cc', outfit: '#1d3b5a', outfit2: '#7fd6ff',
    pattern: 'wave', hairStyle: 'spiky', blade: '#3fb8ff', accessory: 'mask', element: 'water',
    animSpeed: 1, reactMusic: true, speech: true, followCursor: true, customModel: null
  },
  piano: { labels: 'both', range: 61, sensitivity: 55, instrument: 'grand', volume: 70, echo: false, keyNames: {} },
  api: { key: '', region: 'IN', search: true },
  sponsor: { enabled: true, auto: true, markers: true, categories: ['sponsor', 'selfpromo', 'interaction'] }
};

let settings = loadSettings();
let mainWin = null, charWin = null, tray = null;
let charFree = null; // position when detached {x,y}
let quitting = false;

function deepMerge(base, extra) {
  const out = Array.isArray(base) ? [...base] : { ...base };
  for (const k of Object.keys(extra || {})) {
    if (extra[k] && typeof extra[k] === 'object' && !Array.isArray(extra[k]) && base[k] && typeof base[k] === 'object') out[k] = deepMerge(base[k], extra[k]);
    else out[k] = extra[k];
  }
  return out;
}
function loadSettings() {
  try { return deepMerge(DEFAULTS, JSON.parse(fs.readFileSync(SETTINGS_FILE(), 'utf8'))); }
  catch { return JSON.parse(JSON.stringify(DEFAULTS)); }
}
let saveTimer = null;
function saveSettings() {
  clearTimeout(saveTimer);
  saveTimer = setTimeout(() => {
    try { fs.mkdirSync(path.dirname(SETTINGS_FILE()), { recursive: true }); fs.writeFileSync(SETTINGS_FILE(), JSON.stringify(settings, null, 2)); } catch (e) { console.error(e); }
  }, 300);
}

function iconPath() { return path.join(__dirname, 'build', 'icon.png'); }

function createMain() {
  const b = settings.bounds || {};
  mainWin = new BrowserWindow({
    width: b.width || 1360, height: b.height || 860, x: b.x, y: b.y,
    minWidth: 820, minHeight: 520,
    frame: false, backgroundColor: '#05070f', show: false,
    title: 'NeoTube X', icon: iconPath(),
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true, nodeIntegration: false, webviewTag: true
    }
  });
  mainWin.loadFile(path.join(__dirname, 'src', 'index.html'));
  mainWin.once('ready-to-show', () => { mainWin.show(); if (settings.maximized) mainWin.maximize(); });

  const sync = () => { placeCharacter(); rememberBounds(); };
  ['move', 'resize', 'maximize', 'unmaximize', 'restore'].forEach(ev => mainWin.on(ev, sync));
  mainWin.on('minimize', () => charWin && charWin.hide());
  mainWin.on('restore', () => showCharIfEnabled());
  mainWin.on('show', () => showCharIfEnabled());
  mainWin.on('focus', () => { if (charWin && !charWin.isDestroyed() && charWin.isVisible()) charWin.moveTop(); });
  mainWin.on('maximize', () => send('win-state', { maximized: true }));
  mainWin.on('unmaximize', () => send('win-state', { maximized: false }));
  mainWin.on('close', (e) => {
    if (!quitting && settings.closeToTray) { e.preventDefault(); mainWin.hide(); charWin && charWin.hide(); }
  });
  mainWin.on('closed', () => { mainWin = null; if (charWin && !charWin.isDestroyed()) charWin.destroy(); app.quit(); });

  // Open target=_blank links from the webview inside the app (youtube) or in browser (others)
  app.on('web-contents-created', (_e, wc) => {
    wc.setWindowOpenHandler(({ url }) => {
      if (/^https:\/\/(www\.|m\.)?youtube\.com\//.test(url)) { send('navigate', url); }
      else if (/^https?:/.test(url)) shell.openExternal(url);
      return { action: 'deny' };
    });
  });
}

function rememberBounds() {
  if (!mainWin || mainWin.isMinimized()) return;
  settings.maximized = mainWin.isMaximized();
  if (!settings.maximized && !settings.mini) settings.bounds = mainWin.getBounds();
  saveSettings();
}

// ---------------- 3D character overlay window ----------------
const CHAR_BASE = { w: 240, h: 300 };
function charSize() {
  const s = Math.max(0.4, Math.min(3, settings.character.size || 1));
  return { w: Math.round(CHAR_BASE.w * s), h: Math.round(CHAR_BASE.h * s) };
}
function createCharacter() {
  if (charWin && !charWin.isDestroyed()) return;
  const { w, h } = charSize();
  charWin = new BrowserWindow({
    width: w, height: h, transparent: true, frame: false, resizable: false,
    skipTaskbar: true, hasShadow: false, focusable: true, alwaysOnTop: false,
    backgroundColor: '#00000000', show: false, parent: undefined,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, nodeIntegration: false, backgroundThrottling: false }
  });
  charWin.setIgnoreMouseEvents(true, { forward: true });
  charWin.loadFile(path.join(__dirname, 'src', 'character.html'));
  charWin.once('ready-to-show', () => { placeCharacter(); showCharIfEnabled(); });
  charWin.on('closed', () => { charWin = null; });
}
function showCharIfEnabled() {
  if (!settings.character.enabled) { charWin && !charWin.isDestroyed() && charWin.hide(); return; }
  if (!charWin || charWin.isDestroyed()) { createCharacter(); return; }
  if (mainWin && mainWin.isVisible() && !mainWin.isMinimized()) { placeCharacter(); charWin.showInactive(); charWin.setAlwaysOnTop(true, 'floating'); }
}
function placeCharacter() {
  if (!charWin || charWin.isDestroyed() || !mainWin) return;
  const { w, h } = charSize();
  const c = settings.character;
  let x, y;
  if (c.attach || !charFree) {
    const mb = mainWin.getBounds();
    const pct = Math.max(0, Math.min(100, c.xPercent ?? 80)) / 100;
    x = Math.round(mb.x + 12 + (mb.width - w - 24) * pct);
    // Character "sits" on the title bar: the seat line is ~82% down the overlay window,
    // aligned with the middle of the 46px title bar.
    y = Math.round(mb.y + 26 - h * 0.86);
    const wa = screen.getDisplayMatching(mb).workArea;
    if (y < wa.y) y = wa.y; // maximized at top of screen: stay visible
  } else { x = charFree.x; y = charFree.y; }
  charWin.setBounds({ x, y, width: w, height: h });
}

// ---------------- IPC ----------------
function send(ch, data) { if (mainWin && !mainWin.isDestroyed()) mainWin.webContents.send(ch, data); }
function sendChar(ch, data) { if (charWin && !charWin.isDestroyed()) charWin.webContents.send(ch, data); }

ipcMain.handle('settings:get', () => settings);
ipcMain.handle('settings:set', (_e, patch) => {
  const prevChar = JSON.stringify(settings.character);
  settings = deepMerge(settings, patch || {});
  saveSettings();
  if (patch && patch.character) {
    if (patch.character.attach) charFree = null;
    if (charWin && !charWin.isDestroyed() && patch.character.size !== undefined) placeCharacter();
    showCharIfEnabled();
    placeCharacter();
    if (prevChar !== JSON.stringify(settings.character)) sendChar('char-settings', settings.character);
  }
  return settings;
});
ipcMain.handle('settings:reset-character', () => {
  settings.character = JSON.parse(JSON.stringify(DEFAULTS.character));
  saveSettings(); charFree = null; placeCharacter(); sendChar('char-settings', settings.character);
  return settings;
});

ipcMain.on('win', (_e, cmd) => {
  if (!mainWin) return;
  if (cmd === 'min') mainWin.minimize();
  else if (cmd === 'max') mainWin.isMaximized() ? mainWin.unmaximize() : mainWin.maximize();
  else if (cmd === 'close') mainWin.close();
  else if (cmd === 'mini') toggleMini();
  else if (cmd === 'pin') { const v = !mainWin.isAlwaysOnTop(); mainWin.setAlwaysOnTop(v, 'floating'); send('pin-state', v); if (charWin && v) charWin.setAlwaysOnTop(true, 'screen-saver'); }
});

function toggleMini() {
  settings.mini = !settings.mini;
  if (settings.mini) {
    settings.preMini = mainWin.getBounds();
    if (mainWin.isMaximized()) mainWin.unmaximize();
    const wa = screen.getDisplayMatching(settings.preMini).workArea;
    mainWin.setMinimumSize(360, 220);
    mainWin.setBounds({ width: 480, height: 300, x: wa.x + wa.width - 500, y: wa.y + wa.height - 320 }, true);
    mainWin.setAlwaysOnTop(true, 'floating');
  } else {
    mainWin.setAlwaysOnTop(false);
    mainWin.setMinimumSize(820, 520);
    if (settings.preMini) mainWin.setBounds(settings.preMini, true);
  }
  send('mini-state', settings.mini);
  placeCharacter();
}

// Audio analysis frames from the YouTube webview are relayed to the companion (beat / energy / mood).
ipcMain.on('audio-frame', (_e, f) => sendChar('audio', f));
ipcMain.on('player-state', (_e, s) => sendChar('player', s));
ipcMain.on('char-say', (_e, text) => sendChar('say', text));
ipcMain.on('char-action', (_e, a) => sendChar('action', a));

// Companion window: click-through except where the character is drawn
ipcMain.on('char-hover', (_e, over) => { if (charWin && !charWin.isDestroyed()) charWin.setIgnoreMouseEvents(!over, { forward: true }); });
let dragStart = null;
ipcMain.on('char-drag', (_e, d) => {
  if (!charWin || charWin.isDestroyed()) return;
  const p = screen.getCursorScreenPoint();
  if (d === 'start') { const b = charWin.getBounds(); dragStart = { dx: p.x - b.x, dy: p.y - b.y, moved: false }; return; }
  if (d === 'end') {
    if (dragStart && dragStart.moved && settings.character.attach && mainWin) {
      // Dragging along the bar: update the x position instead of detaching
      const mb = mainWin.getBounds(); const b = charWin.getBounds(); const { w } = charSize();
      const pct = Math.round(((b.x - mb.x - 12) / Math.max(1, mb.width - w - 24)) * 100);
      settings.character.xPercent = Math.max(0, Math.min(100, pct)); saveSettings();
      send('char-settings-changed', settings.character); placeCharacter();
    }
    dragStart = null; return;
  }
  if (!dragStart) return;
  dragStart.moved = true;
  const { w, h } = charSize();
  if (settings.character.attach) {
    const cur = charWin.getBounds();
    charWin.setBounds({ x: p.x - dragStart.dx, y: cur.y, width: w, height: h });
  } else {
    charFree = { x: p.x - dragStart.dx, y: p.y - dragStart.dy };
    charWin.setBounds({ ...charFree, width: w, height: h });
  }
});

// Cursor position for the character's eyes/head to follow
setInterval(() => {
  if (!charWin || charWin.isDestroyed() || !charWin.isVisible()) return;
  const p = screen.getCursorScreenPoint(); const b = charWin.getBounds();
  sendChar('cursor', { x: (p.x - (b.x + b.width / 2)) / 600, y: (p.y - (b.y + b.height * 0.35)) / 600 });
}, 50);

ipcMain.handle('pick-model', async () => {
  const r = await dialog.showOpenDialog(mainWin, { title: 'Choose a 3D model', filters: [{ name: '3D models', extensions: ['glb', 'gltf', 'vrm'] }], properties: ['openFile'] });
  if (r.canceled || !r.filePaths[0]) return null;
  return r.filePaths[0];
});
ipcMain.handle('read-model', async (_e, p) => {
  try { return fs.readFileSync(p); } catch { return null; }
});

ipcMain.handle('save-screenshot', async (_e, dataUrl) => {
  try {
    const dir = path.join(app.getPath('pictures'), 'NeoTube');
    fs.mkdirSync(dir, { recursive: true });
    const file = path.join(dir, `frame-${new Date().toISOString().replace(/[:.]/g, '-')}.png`);
    fs.writeFileSync(file, Buffer.from(dataUrl.split(',')[1], 'base64'));
    return file;
  } catch (e) { return null; }
});
ipcMain.on('show-file', (_e, f) => shell.showItemInFolder(f));
// ---------------- YouTube Data API v3 (user's own key) ----------------
const API_ENDPOINTS = new Set(['search', 'videos', 'channels', 'playlistItems', 'videoCategories']);
ipcMain.handle('yt-api', async (_e, { endpoint, params }) => {
  const key = (settings.api && settings.api.key || '').trim();
  if (!key) return { error: 'Add your YouTube API key in Settings → API first.' };
  if (!API_ENDPOINTS.has(endpoint)) return { error: 'Unsupported endpoint' };
  try {
    const qs = new URLSearchParams({ ...params, key });
    const r = await net.fetch(`https://www.googleapis.com/youtube/v3/${endpoint}?${qs}`);
    const j = await r.json();
    if (!r.ok) return { error: (j.error && j.error.message) || ('HTTP ' + r.status) };
    return j;
  } catch (e) { return { error: e.message }; }
});

// ---------------- SponsorBlock (privacy-preserving hash-prefix lookup) ----------------
const sbCache = new Map();
ipcMain.handle('sb-segments', async (_e, { id, categories }) => {
  if (!/^[\w-]{11}$/.test(id || '')) return [];
  const ck = id + '|' + categories.join(',');
  if (sbCache.has(ck)) return sbCache.get(ck);
  try {
    const prefix = crypto.createHash('sha256').update(id).digest('hex').slice(0, 4);
    const url = `https://sponsor.ajay.app/api/skipSegments/${prefix}?categories=${encodeURIComponent(JSON.stringify(categories))}&actionTypes=${encodeURIComponent('["skip","mute"]')}`;
    const r = await net.fetch(url);
    if (r.status === 404) { sbCache.set(ck, []); return []; }
    if (!r.ok) return [];
    const arr = await r.json();
    const hit = (arr || []).find(v => v.videoID === id);
    const segs = hit ? hit.segments.map(sg => ({ segment: sg.segment, category: sg.category, UUID: sg.UUID, actionType: sg.actionType })) : [];
    sbCache.set(ck, segs);
    return segs;
  } catch (e) { return []; }
});

// ---------------- Saved piano songs ----------------
const SONGS_FILE = () => path.join(app.getPath('userData'), 'songs.json');
const readSongs = () => { try { return JSON.parse(fs.readFileSync(SONGS_FILE(), 'utf8')); } catch { return []; } };
const writeSongs = list => { fs.mkdirSync(path.dirname(SONGS_FILE()), { recursive: true }); fs.writeFileSync(SONGS_FILE(), JSON.stringify(list)); return list; };
ipcMain.handle('songs:list', () => readSongs());
ipcMain.handle('songs:save', (_e, song) => {
  const list = readSongs();
  const i = list.findIndex(x => x.id === song.id);
  if (i >= 0) list[i] = song; else list.unshift(song);
  return writeSongs(list);
});
ipcMain.handle('songs:delete', (_e, id) => writeSongs(readSongs().filter(x => x.id !== id)));

ipcMain.handle('webview-preload', () => 'file://' + path.join(__dirname, 'webview-preload.js').replace(/\\/g, '/'));

// ---------------- Tray + shortcuts ----------------
function createTray() {
  try {
    const img = nativeImage.createFromPath(iconPath()).resize({ width: 18, height: 18 });
    tray = new Tray(img);
    tray.setToolTip('NeoTube X');
    tray.setContextMenu(Menu.buildFromTemplate([
      { label: 'Show NeoTube X', click: () => { mainWin.show(); mainWin.focus(); } },
      { label: 'Play / Pause', click: () => send('media', 'toggle') },
      { label: 'Next video', click: () => send('media', 'next') },
      { label: 'Toggle companion', click: () => { settings.character.enabled = !settings.character.enabled; saveSettings(); showCharIfEnabled(); send('char-settings-changed', settings.character); } },
      { type: 'separator' },
      { label: 'Quit', click: () => { quitting = true; app.quit(); } }
    ]));
    tray.on('click', () => { if (mainWin) { mainWin.show(); mainWin.focus(); } });
  } catch (e) { console.warn('tray unavailable', e.message); }
}
function registerShortcuts() {
  const map = {
    MediaPlayPause: 'toggle', MediaNextTrack: 'next', MediaPreviousTrack: 'prev',
    'CommandOrControl+Shift+Space': 'toggle', 'CommandOrControl+Shift+Right': 'next', 'CommandOrControl+Shift+M': 'mini'
  };
  for (const [acc, cmd] of Object.entries(map)) {
    try { globalShortcut.register(acc, () => cmd === 'mini' ? toggleMini() : send('media', cmd)); } catch {}
  }
}

const gotLock = app.requestSingleInstanceLock();
if (!gotLock) app.quit();
else {
  app.on('second-instance', () => { if (mainWin) { if (mainWin.isMinimized()) mainWin.restore(); mainWin.show(); mainWin.focus(); } });
  app.whenReady().then(() => {
    // Present a standard Chrome UA so YouTube / Google sign-in treat the app like a normal browser
    app.userAgentFallback = app.userAgentFallback.replace(/ Electron\/\S+/, '').replace(/ neotube[^ ]*/i, '');
    if (process.platform === 'win32') app.setAppUserModelId('com.neotube.x');
    createMain();
    createCharacter();
    createTray();
    registerShortcuts();
  });
}
app.on('before-quit', () => { quitting = true; });
app.on('will-quit', () => globalShortcut.unregisterAll());
app.on('window-all-closed', () => app.quit());
