'use strict';
const { app, BrowserWindow, Menu, dialog, ipcMain, protocol, shell, powerSaveBlocker } = require('electron');
const fs = require('fs');
const path = require('path');
const { inspect, gamesIn, cueTracks, IsoError } = require('./lib/iso');
const { Library, readJson, writeAtomic } = require('./lib/library');
const { SaveFolder } = require('./lib/saves');
const { Engines, DLL_MISSING, DLL_HELP, PSP_STICK } = require('./lib/engines');

// Tests point this at a throw-away folder.
const ROOT = process.env.ISO_PLAYER_HOME;
if (ROOT) app.setPath('userData', path.join(ROOT, 'data'));
const dataDir = app.getPath('userData');
const savesDir = path.join(ROOT || path.join(app.getPath('documents'), 'ISO Player'), 'Saves');
const settingsFile = path.join(dataDir, 'settings.json');

const NAMES = { psp: 'PSP', ps1: 'PlayStation', ps2: 'PlayStation 2', gc: 'GameCube', wii: 'Wii', ps3: 'PlayStation 3', ps4: 'PlayStation 4', xbox: 'Xbox', pc: 'PC' };
const SITES = {
  dolphin: 'https://dolphin-emu.org/download/',
  firmware: 'https://www.playstation.com/en-us/support/hardware/ps3/system-software/',
};
const GAME_FILES = ['iso', 'cso', 'bin', 'cue', 'img', 'gcm'];

protocol.registerSchemesAsPrivileged([{ scheme: 'app', privileges: { standard: true, secure: true, supportFetchAPI: true, stream: true } }]);
if (!app.requestSingleInstanceLock()) app.quit();

let library;
let engines;
let settings;
let mainWindow = null;
/** The one running game: { game, startedAt, kind: 'web' | 'native', window?, child?, saves?, files? } */
let session = null;
let launching = false;
let blocker = null;

// ---------- serving the UI and the built-in emulator ----------

function engineRoot(part) {
  return app.isPackaged
    ? path.join(process.resourcesPath, 'web-engine', part)
    : path.join(__dirname, '..', 'node_modules', '@emulatorjs', part === 'data' ? 'emulatorjs/data' : part);
}

function resolveUrl(url) {
  const [, top, ...rest] = decodeURIComponent(new URL(url).pathname).split('/');
  const rel = rest.join('/');
  let base;
  if (top === 'ui' || top === 'player') base = path.join(__dirname, top);
  else if (top === 'cover') return library.get(rel.replace(/\.png$/, '')) ? library.coverFile(rel.replace(/\.png$/, '')) : null;
  else if (top === 'engine') {
    const core = /^cores\/(?:reports\/)?(ppsspp|pcsx_rearmed)[.-]/.exec(rel);
    base = engineRoot(core ? `core-${core[1]}` : 'data');
    if (core) return path.join(base, rel.slice('cores/'.length));
  } else return null;
  const full = path.resolve(base, rel);
  return full.startsWith(base + path.sep) ? full : null;
}

const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json', '.png': 'image/png', '.svg': 'image/svg+xml', '.wasm': 'application/wasm' };

async function serve(request) {
  const file = resolveUrl(request.url);
  let body;
  try {
    body = await fs.promises.readFile(file);
  } catch {
    return new Response('Not found', { status: 404 });
  }
  return new Response(request.method === 'HEAD' ? null : body, {
    headers: {
      'content-type': TYPES[path.extname(file)] || 'application/octet-stream',
      'content-length': String(body.length),
      // Both are required for SharedArrayBuffer, which the PSP core needs for its threads.
      'cross-origin-opener-policy': 'same-origin',
      'cross-origin-embedder-policy': 'require-corp',
      // The emulator cores are compiled with code that needs eval; only the player page allows it.
      'content-security-policy': `default-src 'self' blob: data:; script-src 'self' blob: 'wasm-unsafe-eval'${new URL(request.url).pathname.startsWith('/player/') ? " 'unsafe-eval'" : ''}; style-src 'self' 'unsafe-inline'; worker-src 'self' blob:; connect-src 'self' blob: data:; object-src 'none'; base-uri 'none'`,
    },
  });
}

function lockDown(win) {
  win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  win.webContents.on('will-navigate', (e) => e.preventDefault());
}

// ---------- library window ----------

function createMainWindow() {
  mainWindow = new BrowserWindow({
    width: 1120, height: 740, minWidth: 720, minHeight: 480, backgroundColor: '#12141c', title: 'ISO Player', show: false,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), spellcheck: false },
  });
  lockDown(mainWindow);
  mainWindow.once('ready-to-show', () => mainWindow.show());
  mainWindow.on('closed', () => { mainWindow = null; });
  mainWindow.loadURL('app://local/ui/index.html');
}

function listGames() {
  return library.games
    .map((g) => ({
      id: g.id, title: g.title, serial: g.serial, system: g.system, systemName: NAMES[g.system] || 'Unknown',
      lastPlayed: g.lastPlayed, playSeconds: g.playSeconds, missing: !fs.existsSync(g.path),
      cover: fs.existsSync(library.coverFile(g.id)), canResume: !!resumeFile(g), playing: session?.game.id === g.id,
    }))
    .sort((a, b) => b.lastPlayed - a.lastPlayed || a.title.localeCompare(b.title));
}

function refresh() { mainWindow?.webContents.send('games-changed'); }
function notify(message) { mainWindow?.webContents.send('notice', message); }

function addFiles(dropped) {
  const added = [];
  const errors = [];
  const attempt = (file, fn) => {
    try {
      fn();
    } catch (e) {
      errors.push(`${path.basename(file)}: ${e instanceof IsoError ? e.message : `could not be read (${e.code || e.message})`}`);
    }
  };
  const files = [];
  for (const item of dropped) attempt(item, () => files.push(...gamesIn(item)));
  for (const file of files) {
    attempt(file, () => {
      const info = inspect(file);
      if (info.system === 'unknown') throw new IsoError('No supported console game was found inside this file.');
      if (info.system === 'xbox') throw new IsoError('This is an Xbox game. That console is not supported.');
      added.push(library.add(info).id);
    });
  }
  refresh();
  return { added, errors };
}

// ---------- playing ----------

function saveRoot(game) {
  return game.system === 'psp' ? path.join(savesDir, PSP_STICK) : path.join(savesDir, { ps1: 'PS1', ps2: 'PS2' }[game.system] || '', game.saveDir);
}

/** Built-in emulator snapshots live outside the console's own save data. */
function stateFile(game, name) { return path.join(savesDir, 'States', game.saveDir, `${name}.state`); }

function resumeFile(game) {
  if (game.system === 'ps2') return engines.resumeState(path.join(saveRoot(game), 'sstates'));
  const file = stateFile(game, 'resume');
  return fs.existsSync(file) ? file : null;
}

async function play(id, fresh) {
  const game = library.get(id);
  if (!game) return { error: 'This game is no longer in the library.' };
  if (session || launching) return { error: 'Another game is running. Close it first.' };
  if (!fs.existsSync(game.path)) return { missing: true };
  launching = true;
  try {
    if (game.system === 'pc') {
      const problem = await shell.openPath(game.path);
      return problem ? { error: `Windows could not open this disc: ${problem}` } : { notice: 'This is a PC game disc. It is opening as a drive: run Setup inside it to install the game.' };
    }
    if (game.system === 'ps2' && !engines.hasBios()) return { needBios: true };

    if (game.system === 'ps3' && await engines.locate('rpcs3') && !engines.hasFirmware()) return { needFirmware: true };

    let child = null;
    if (game.system === 'psp') child = await engines.ppsspp(game);
    else if (game.system === 'ps2') child = await engines.pcsx2({ ...game, fresh });
    else if (game.system === 'ps3') child = await engines.rpcs3(game);
    else if (game.system === 'ps4') child = await engines.shadps4(game);
    else if (game.system === 'gc' || game.system === 'wii') child = await engines.dolphin(game);

    if (child) startNative(game, child);
    else if (game.system === 'psp' || game.system === 'ps1') startWeb(game, fresh);
    else return { needEngine: { ps2: 'pcsx2', ps3: 'rpcs3', ps4: 'shadps4' }[game.system] || 'dolphin' };
    return {};
  } catch (e) {
    return { error: e.message };
  } finally {
    launching = false;
  }
}

function begin(next) {
  session = { startedAt: Date.now(), ...next };
  blocker = powerSaveBlocker.start('prevent-display-sleep');
  library.update(next.game.id, { lastPlayed: Date.now() });
  refresh();
}

function finish() {
  if (!session) return;
  const { game, startedAt } = session;
  session = null;
  powerSaveBlocker.stop(blocker);
  const now = library.get(game.id);
  if (now) library.update(game.id, { playSeconds: now.playSeconds + Math.round((Date.now() - startedAt) / 1000) });
  if (mainWindow) { mainWindow.restore(); mainWindow.show(); refresh(); } else if (!BrowserWindow.getAllWindows().length) app.quit();
}

function startNative(game, child) {
  begin({ game, kind: 'native', child });
  mainWindow?.minimize();
  child.once('exit', (code) => {
    const quick = Date.now() - session.startedAt < 15000;
    finish();
    if (code === DLL_MISSING) return notify(DLL_HELP);
    // shadPS4 also reports success when it could not load the game.
    if (!quick || (!code && game.system !== 'ps4')) return;
    notify(game.system === 'ps4'
      ? 'This game closed right away. PS4 emulation is still young and many games do not run yet. It also needs a decrypted dump and an up-to-date graphics driver.'
      : 'The emulator closed right away. Please update your graphics driver and try again.');
  });
}

function startWeb(game, fresh) {
  // The disc is read in place, piece by piece, so even a 1.8 GB game needs no extra memory.
  const cue = path.extname(game.path).toLowerCase() === '.cue';
  const paths = cue ? cueTracks(game.path) : [game.path];
  const files = [];
  const window = new BrowserWindow({
    width: 1100, height: 680, backgroundColor: '#000', title: game.title, fullscreenable: true, show: false,
    webPreferences: { preload: path.join(__dirname, 'player', 'preload.js'), sandbox: false, spellcheck: false, backgroundThrottling: false, autoplayPolicy: 'no-user-gesture-required' },
  });
  lockDown(window);
  window.on('page-title-updated', (e) => e.preventDefault());
  try {
    for (const p of paths) {
      files.push({ path: p, size: fs.statSync(p).size });
    }
    const saves = new SaveFolder(saveRoot(game), game.system === 'psp' ? 'PSP/SAVEDATA' : '');
    begin({ game, kind: 'web', window, files, saves, cue: cue ? fs.readFileSync(game.path, 'utf8') : null, resume: !fresh });
  } catch (e) {
    window.destroy();
    throw e;
  }
  window.once('ready-to-show', () => { window.show(); mainWindow?.hide(); });
  let closing = false;
  window.on('close', (e) => {
    if (closing) return;
    e.preventDefault();
    closing = true;
    // Give the page a moment to write its last save; never let a hung emulator block closing.
    window.webContents.send('player-exit');
    setTimeout(() => { if (!window.isDestroyed()) window.destroy(); }, 10000);
  });
  window.webContents.on('render-process-gone', () => { window.destroy(); notify('The game stopped unexpectedly. Your last in-game save is safe.'); });
  window.on('closed', finish);
  window.loadURL('app://local/player/index.html');
}

function ipcPlayer() {
  const mine = (e) => {
    if (session?.kind !== 'web' || e.sender !== session.window.webContents) throw new Error('No game is running in this window.');
    return session;
  };
  const sync = (channel, fn) => ipcMain.on(channel, (e, ...args) => {
    try { e.returnValue = { ok: fn(mine(e), ...args) ?? null }; } catch (err) { e.returnValue = { error: err.message }; }
  });

  sync('player-info', (s) => ({
    title: s.game.title, system: s.game.system, sectorSize: s.game.sectorSize, cue: s.cue, resume: s.resume,
    isCso: path.extname(s.game.path).toLowerCase() === '.cso',
    files: s.files.map(({ size }) => ({ size })), paths: s.files.map((f) => f.path),
  }));
  sync('player-load-saves', (s) => s.saves.loadAll());
  sync('player-write-save', (s, rel, data) => s.saves.write(rel, data));
  sync('player-remove-save', (s, rel) => s.saves.remove(rel));
  const slot = (name) => { if (!/^(resume|quick)$/.test(name)) throw new Error('Bad state name'); return name; };
  sync('player-load-state', (s, name) => { const f = stateFile(s.game, slot(name)); return fs.existsSync(f) ? fs.readFileSync(f) : null; });
  sync('player-write-state', (s, name, data) => writeAtomic(stateFile(s.game, slot(name)), data));
  ipcMain.on('player-fullscreen', (e) => { const w = mine(e).window; w.setFullScreen(!w.isFullScreen()); });
  ipcMain.on('player-done', (e) => { const { window } = mine(e); window.destroy(); });
}

function ipcLibrary() {
  const handle = (channel, fn) => ipcMain.handle(channel, (e, ...args) => {
    if (e.sender !== mainWindow?.webContents) throw new Error('Not allowed');
    return fn(...args);
  });
  handle('games', listGames);
  handle('add-files', (files) => addFiles(files.filter((f) => typeof f === 'string' && f)));
  handle('browse', async () => {
    const r = await dialog.showOpenDialog(mainWindow, { title: 'Choose game files', properties: ['openFile', 'multiSelections'], filters: [{ name: 'Game discs', extensions: GAME_FILES }, { name: 'All files', extensions: ['*'] }] });
    return addFiles(r.filePaths);
  });
  handle('browse-folder', async () => {
    const r = await dialog.showOpenDialog(mainWindow, { title: 'Choose a PS3 or PS4 game folder', properties: ['openDirectory', 'multiSelections'] });
    return addFiles(r.filePaths);
  });
  handle('play', (id, fresh) => play(id, !!fresh));
  handle('remove', (id) => { if (session?.game.id !== id) library.remove(id); refresh(); });
  handle('open-saves', () => { fs.mkdirSync(savesDir, { recursive: true }); return shell.openPath(savesDir); });
  handle('show-file', (id) => { const g = library.get(id); if (g) shell.showItemInFolder(g.path); });
  handle('relocate', async (id) => {
    const r = await dialog.showOpenDialog(mainWindow, { title: 'Where is this game now?', ...(library.get(id)?.folder ? { properties: ['openDirectory'] } : { properties: ['openFile'], filters: [{ name: 'Game discs', extensions: GAME_FILES }] }) });
    if (r.canceled) return {};
    const info = inspect(r.filePaths[0]);
    if (info.id !== id) return { error: 'That file is a different game.' };
    library.add(info);
    refresh();
    return { ok: true };
  });
  handle('choose-bios', async () => {
    const r = await dialog.showOpenDialog(mainWindow, { title: 'Choose your PS2 BIOS file', properties: ['openFile'], filters: [{ name: 'PS2 BIOS', extensions: ['bin', 'rom0'] }, { name: 'All files', extensions: ['*'] }] });
    if (r.canceled) return {};
    try { engines.addBios(r.filePaths[0]); return { ok: true }; } catch (e) { return { error: e.message }; }
  });
  handle('choose-firmware', async () => {
    const r = await dialog.showOpenDialog(mainWindow, { title: 'Choose PS3UPDAT.PUP', properties: ['openFile'], filters: [{ name: 'PS3 system software', extensions: ['pup'] }] });
    if (r.canceled) return {};
    if (session || launching) return { error: 'Another game is running. Close it first.' };
    launching = true;
    notify('Installing the PS3 system software. This takes a minute or two.');
    try { return { ok: await engines.installFirmware(r.filePaths[0]) }; } catch (e) { return { error: e.message }; } finally { launching = false; }
  });
  handle('choose-engine', async (name) => {
    if (!['dolphin', 'pcsx2', 'rpcs3', 'shadps4'].includes(name)) throw new Error('Unknown emulator');
    const r = await dialog.showOpenDialog(mainWindow, { title: 'Choose the emulator program', properties: ['openFile'], filters: process.platform === 'win32' ? [{ name: 'Programs', extensions: ['exe'] }] : [] });
    if (r.canceled) return {};
    settings.enginePaths = { ...settings.enginePaths, [name]: r.filePaths[0] };
    writeAtomic(settingsFile, JSON.stringify(settings, null, 2));
    return { ok: true };
  });
  handle('open-site', (name) => { if (Object.hasOwn(SITES, name)) return shell.openExternal(SITES[name]); });
}

// ---------- start-up ----------

const discArgs = (argv) => argv.slice(1).filter((a) => !a.startsWith('-') && GAME_FILES.includes(path.extname(a).slice(1).toLowerCase()) && fs.existsSync(a));

async function openFromArgs(argv, cwd) {
  const { added, errors } = addFiles(discArgs(argv).map((a) => path.resolve(cwd, a)));
  if (errors.length) notify(errors.join('\n'));
  // "Open with > ISO Player" should simply start the game.
  if (added.length === 1) mainWindow?.webContents.send('play-request', added[0]);
}

app.on('second-instance', (_e, argv, cwd) => {
  if (session) return;
  if (!mainWindow) createMainWindow(); else { mainWindow.restore(); mainWindow.focus(); }
  openFromArgs(argv, cwd);
});

app.whenReady().then(() => {
  settings = readJson(settingsFile, {});
  library = new Library(dataDir);
  engines = new Engines({ dataDir, savesDir, bundledDir: app.isPackaged ? path.join(process.resourcesPath, 'engines') : path.join(__dirname, '..', 'vendor', 'win'), settings: () => settings });
  Menu.setApplicationMenu(null);
  protocol.handle('app', serve);
  ipcPlayer();
  ipcLibrary();
  createMainWindow();
  mainWindow.webContents.once('did-finish-load', () => openFromArgs(process.argv, process.cwd()));
});

app.on('window-all-closed', () => { if (!session) app.quit(); });
