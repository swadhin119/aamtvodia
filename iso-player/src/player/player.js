'use strict';
/* global EmulatorJS, EJS_GameManager, host */
const { info } = host;
const PSP = info.system === 'psp';
// RetroArch gives every core its own sub-folder; ours maps straight onto the save folder on disk.
const SAVES = `/data/saves/${PSP ? 'PPSSPP' : 'PCSX-ReARMed'}`;

const toastBox = document.getElementById('toast');
let toastTimer;
function toast(text, ms = 2200) {
  toastBox.textContent = text;
  toastBox.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => toastBox.classList.remove('show'), ms);
}

// ---------- disc: files that read from the real ISO on demand ----------

const RAW = 2352;
const CHUNK = RAW * 128;
const cache = new Map(); // "file:chunk" -> bytes, oldest first

const bcd = (n) => (Math.floor(n / 10) << 4) | (n % 10);

/** The PS1 core only reads raw CD sectors, so a plain 2048-byte .iso gets its sector headers put back. */
function rawFromIso(file, first) {
  const plain = host.readDisc(file, first * 2048, 128 * 2048);
  const count = Math.floor(plain.length / 2048);
  const out = new Uint8Array(count * RAW);
  for (let i = 0; i < count; i++) {
    const at = i * RAW;
    const lba = first + i + 150;
    out.fill(255, at + 1, at + 11);
    out.set([bcd(Math.floor(lba / 4500)), bcd(Math.floor(lba / 75) % 60), bcd(lba % 75), 2, 0, 0, 8, 0, 0, 0, 8, 0], at + 12);
    out.set(plain.subarray(i * 2048, (i + 1) * 2048), at + 24);
  }
  return out;
}

const plainIso = !PSP && !info.cue && info.sectorSize === 2048;

function chunk(file, n) {
  const key = `${file}:${n}`;
  let data = cache.get(key);
  if (data) cache.delete(key);
  else data = plainIso ? rawFromIso(file, n * 128) : host.readDisc(file, n * CHUNK, CHUNK);
  cache.set(key, data);
  if (cache.size > 128) cache.delete(cache.keys().next().value);
  return data;
}

function mountDisc(FS, name, file, size) {
  const node = FS.createFile('/', name, {}, true, false);
  Object.defineProperty(node, 'usedBytes', { get: () => size, set() {} });
  node.stream_ops = {
    ...node.stream_ops,
    read(_stream, buffer, offset, length, position) {
      const total = Math.max(0, Math.min(length, size - position));
      let done = 0;
      while (done < total) {
        const at = position + done;
        const n = Math.floor(at / CHUNK);
        const part = chunk(file, n).subarray(at - n * CHUNK, at - n * CHUNK + total - done);
        if (!part.length) break;
        buffer.set(part, offset + done);
        done += part.length;
      }
      return done;
    },
  };
}

/** Puts the disc into the emulator's file system and returns the name to boot. */
function insertDisc(FS) {
  if (PSP) {
    const name = info.isCso ? 'game.cso' : 'game.iso';
    mountDisc(FS, name, 0, info.files[0].size);
    return name;
  }
  info.files.forEach((f, i) => mountDisc(FS, `track${i}.bin`, i, plainIso ? Math.floor(f.size / 2048) * RAW : f.size));
  let i = 0;
  const cue = info.cue
    ? info.cue.replace(/^(\s*FILE\s+)(?:"[^"]+"|\S+)/gim, (_, lead) => `${lead}"track${i++}.bin"`)
    : `FILE "track0.bin" BINARY\n  TRACK 01 MODE2/2352\n    INDEX 01 00:00:00\n`;
  FS.writeFile('/game.cue', cue);
  return 'game.cue';
}

// ---------- saves: keep the folder on disk identical to the console's memory card ----------

const known = new Map(); // relative path -> signature of what is on disk

function eachSave(FS, fn, dir = SAVES) {
  for (const name of FS.readdir(dir)) {
    if (name === '.' || name === '..') continue;
    const full = `${dir}/${name}`;
    const st = FS.stat(full);
    const rel = full.slice(SAVES.length + 1);
    if (FS.isDir(st.mode)) eachSave(FS, fn, full);
    else if (!PSP || rel.startsWith('PSP/SAVEDATA/')) fn(rel, full, `${st.size}:${+st.mtime}`);
  }
}

function restoreSaves(gm) {
  for (const { path, data } of host.loadSaves()) gm.writeFile(`${SAVES}/${path}`, data);
  eachSave(gm.FS, (rel, _full, sig) => known.set(rel, sig));
}

let pending = new Map();
let saveFailed = false;
/** A file is copied out once it has stopped changing between two looks, unless `force`. */
function syncSaves(FS, force) {
  const seen = new Set();
  const next = new Map();
  try {
    eachSave(FS, (rel, full, sig) => {
      seen.add(rel);
      if (known.get(rel) === sig) return;
      if (!force && pending.get(rel) !== sig) { next.set(rel, sig); return; }
      host.writeSave(rel, FS.readFile(full));
      known.set(rel, sig);
      if (!force) toast('Game saved');
    });
    for (const rel of [...known.keys()]) {
      if (!seen.has(rel)) { host.removeSave(rel); known.delete(rel); }
    }
    saveFailed = false;
  } catch (e) {
    console.error(e);
    if (!saveFailed) toast(`Could not write the save file: ${e.message}`, 8000);
    saveFailed = true;
  }
  pending = next;
}

// ---------- wiring into the emulator ----------

EmulatorJS.prototype.checkForUpdates = () => {}; // everything is local; never phone home
EmulatorJS.prototype.downloadRom = async function () { this.fileName = insertDisc(this.gameManager.FS); };
EJS_GameManager.prototype.mountFileSystems = async function () {
  this.mkdir('/data');
  this.mkdir('/data/saves');
  this.FS.mount(this.FS.filesystems.MEMFS, {}, '/data/saves');
  this.mkdir(SAVES);
  restoreSaves(this);
};

const off = { visible: false };
const emulator = new EmulatorJS('#game', {
  gameUrl: 'game',
  dataPath: '/engine/',
  system: PSP ? 'psp' : 'pcsx_rearmed',
  gameName: info.title,
  threads: PSP,
  startOnLoad: true,
  color: '#6c8cff',
  backgroundColor: '#000',
  disableDatabases: true,
  shaders: {},
  volume: 0.8,
  buttonOpts: { netplay: off, cacheManager: off, saveSavFiles: off, loadSavFiles: off, contextMenu: off, exitEmulation: off, enterFullscreen: off, exitFullscreen: off, screenRecord: off },
});

function saveState(name) {
  host.writeState(name, emulator.gameManager.getState());
}

function quickSave() {
  try { saveState('quick'); toast('Quick save done'); } catch (e) { toast(`Quick save failed: ${e.message}`, 5000); }
}

function quickLoad() {
  const state = host.loadState('quick');
  if (!state) { toast('No quick save yet (press F5 to make one)'); return; }
  emulator.gameManager.loadState(state);
  toast('Quick save loaded');
}

emulator.on('saveState', quickSave);
emulator.on('loadState', quickLoad);

function frames() { return emulator.gameManager.getFrameNum(); }

/** The core can only describe a snapshot while a game is really running inside it. */
function booted() { return emulator.gameManager.functions.saveStateInfo().split('|')[2] === '1'; }

function fail() {
  const box = document.createElement('div');
  box.id = 'failed';
  const h = document.createElement('h1');
  h.textContent = 'This game could not be started';
  const p = document.createElement('p');
  p.textContent = 'The disc image looks damaged or incomplete. Try copying or dumping it again. Close this window to go back.';
  box.append(h, p);
  document.body.append(box);
}

let running = false;
emulator.on('start', async () => {
  const gm = emulator.gameManager;
  const limit = Date.now() + 25000;
  const from = frames();
  while (frames() < from + 20 || !booted()) {
    if (Date.now() > limit) { fail(); return; }
    await new Promise((r) => setTimeout(r, 300));
  }
  const state = info.resume ? host.loadState('resume') : null;
  if (state) {
    gm.loadState(state);
    toast('Continuing where you left off');
  } else {
    toast('F5 quick save   F8 quick load   F11 full screen', 4000);
  }
  running = true;
  setInterval(() => {
    if (!PSP) gm.functions.saveSaveFiles(); // PS1 memory card: ask the core to write it out
    syncSaves(gm.FS, false);
  }, 2000);
});

window.addEventListener('keydown', (e) => {
  if (e.key === 'F11') host.toggleFullscreen();
  else if (running && e.key === 'F5' && !e.repeat) quickSave();
  else if (running && e.key === 'F8' && !e.repeat) quickLoad();
  else return;
  e.preventDefault();
  e.stopPropagation();
}, true);

host.onExit(() => {
  try {
    if (running) {
      const gm = emulator.gameManager;
      if (!PSP) gm.functions.saveSaveFiles();
      syncSaves(gm.FS, true);
      saveState('resume');
    }
  } catch (e) {
    console.error(e);
  } finally {
    host.done();
  }
});
