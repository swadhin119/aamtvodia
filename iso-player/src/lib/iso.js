'use strict';
// Reads just enough of a disc image to answer "which console is this, and what is the game called?"
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');
const crypto = require('crypto');

const SECTOR = 2048;
const SYNC = Buffer.from([0, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 0]);

class IsoError extends Error {}

/** Uniform "give me 2048-byte sector N" access over .iso, raw .bin (2352) and .cso images. */
class DiscImage {
  constructor(file) {
    this.fd = fs.openSync(file, 'r');
    try {
      this.fileSize = fs.fstatSync(this.fd).size;
      const head = this.raw(0, 24);
      this.magic = head.toString('latin1', 0, 8);
      if (head.subarray(0, 12).equals(SYNC)) {
        this.kind = 'raw';
        this.dataOffset = head[15] === 2 ? 24 : 16;
        this.size = Math.floor(this.fileSize / 2352) * SECTOR;
      } else if (this.magic.startsWith('CISO')) {
        this.kind = 'cso';
        this.size = Number(head.readBigUInt64LE(8));
        this.blockSize = head.readUInt32LE(16);
        this.align = head[21];
        if (!this.blockSize || this.blockSize > 1 << 20 || this.blockSize % SECTOR) throw new IsoError('This .cso file is damaged.');
      } else {
        this.kind = 'iso';
        this.size = this.fileSize;
      }
    } catch (e) {
      this.close();
      throw e;
    }
  }

  close() {
    if (this.fd !== null) fs.closeSync(this.fd);
    this.fd = null;
  }

  raw(pos, len) {
    const buf = Buffer.alloc(len);
    const n = fs.readSync(this.fd, buf, 0, len, pos);
    return buf.subarray(0, n);
  }

  sector(n) {
    if (this.kind === 'raw') return this.raw(n * 2352 + this.dataOffset, SECTOR);
    if (this.kind === 'iso') return this.raw(n * SECTOR, SECTOR);
    const pos = n * SECTOR;
    const block = Math.floor(pos / this.blockSize);
    const index = this.raw(24 + block * 4, 8);
    if (index.length < 8) return Buffer.alloc(0);
    const a = index.readUInt32LE(0);
    const start = (a & 0x7fffffff) * 2 ** this.align;
    const end = (index.readUInt32LE(4) & 0x7fffffff) * 2 ** this.align;
    if (end < start || end - start > this.blockSize * 2 + 2 ** this.align) return Buffer.alloc(0);
    let data = this.raw(start, a & 0x80000000 ? this.blockSize : end - start);
    if (!(a & 0x80000000)) data = zlib.inflateRawSync(data, { finishFlush: zlib.constants.Z_SYNC_FLUSH, maxOutputLength: this.blockSize * 2 });
    return data.subarray(pos % this.blockSize, (pos % this.blockSize) + SECTOR);
  }

  read(lba, bytes) {
    const parts = [];
    for (let i = 0; i < Math.ceil(bytes / SECTOR); i++) parts.push(this.sector(lba + i));
    return Buffer.concat(parts).subarray(0, bytes);
  }

  /** The ISO9660 primary volume descriptor, or null when the image has no such filesystem. */
  volume() {
    const pvd = this.sector(16);
    return pvd.length === SECTOR && pvd[0] === 1 && pvd.toString('latin1', 1, 6) === 'CD001' ? pvd : null;
  }

  list(dir) {
    const out = new Map();
    const data = this.read(dir.lba, Math.min(dir.size, 1 << 20));
    for (let pos = 0; pos < data.length;) {
      const len = data[pos];
      if (len === 0) { pos = (Math.floor(pos / SECTOR) + 1) * SECTOR; continue; }
      if (len < 34 || pos + len > data.length) break;
      const name = data.toString('latin1', pos + 33, pos + 33 + data[pos + 32]).replace(/;\d+$/, '').replace(/\.$/, '');
      out.set(name.toUpperCase(), { lba: data.readUInt32LE(pos + 2), size: data.readUInt32LE(pos + 10), dir: !!(data[pos + 25] & 2) });
      pos += len;
    }
    return out;
  }

  file(entries, name, max) {
    const e = entries.get(name);
    return e && !e.dir ? this.read(e.lba, Math.min(e.size, max)) : null;
  }
}

/** PARAM.SFO key/value table, the same on PSP, PS3 and PS4. */
function parseSfo(buf) {
  const out = {};
  if (!buf || buf.length < 20 || buf.readUInt32LE(0) !== 0x46535000) return out;
  const keys = buf.readUInt32LE(8);
  const values = buf.readUInt32LE(12);
  const count = Math.min(buf.readUInt32LE(16), 256);
  for (let i = 0; i < count && 20 + i * 16 + 16 <= buf.length; i++) {
    const p = 20 + i * 16;
    const k = keys + buf.readUInt16LE(p);
    const v = values + buf.readUInt32LE(p + 12);
    const len = buf.readUInt32LE(p + 4);
    if (k >= buf.length || v + len > buf.length) continue;
    const key = buf.toString('latin1', k, buf.indexOf(0, k));
    if (buf.readUInt16LE(p + 2) === 0x0204) out[key] = buf.toString('utf8', v, v + len).replace(/\0.*$/s, '');
  }
  return out;
}

function clean(s) {
  return String(s || '').replace(/[\0-\x1f\x7f]+/g, ' ').replace(/\s+/g, ' ').trim();
}

function titleFromFile(file) {
  return clean(path.basename(file, path.extname(file)).replace(/_/g, ' ').replace(/\s*[([][^)\]]*[)\]]/g, '')) || 'Unknown game';
}

/** Files named by a .cue sheet, resolved next to it. Names never escape the cue's own folder. */
function cueTracks(cueFile) {
  const text = fs.readFileSync(cueFile, 'utf8');
  const files = [];
  for (const m of text.matchAll(/^\s*FILE\s+(?:"([^"]+)"|(\S+))/gim)) {
    const name = path.basename((m[1] || m[2]).replace(/\\/g, '/'));
    const full = path.join(path.dirname(cueFile), name);
    if (!fs.existsSync(full)) throw new IsoError(`The .cue file needs "${name}", but it is not in the same folder.`);
    files.push(full);
  }
  if (!files.length) throw new IsoError('This .cue file does not name any disc image.');
  return files;
}

/** A lone .bin usually has a .cue beside it; that sheet knows about audio tracks, so prefer it. */
function findCue(bin) {
  for (const name of fs.readdirSync(path.dirname(bin))) {
    if (path.extname(name).toLowerCase() !== '.cue') continue;
    const cue = path.join(path.dirname(bin), name);
    try {
      if (cueTracks(cue).includes(bin)) return cue;
    } catch { /* a cue for some other disc */ }
  }
  return null;
}

const isDir = (p) => { try { return fs.statSync(p).isDirectory(); } catch { return false; } };
const isFile = (p) => { try { return fs.statSync(p).isFile(); } catch { return false; } };

/** PS3 and PS4 games are often dumped as folders. Accepts the folder itself or the EBOOT.BIN inside it. */
function findFolderGame(input) {
  let dir = path.resolve(input);
  if (!isDir(dir)) {
    if (path.basename(dir).toLowerCase() !== 'eboot.bin') return null;
    dir = path.dirname(dir);
    if (path.basename(dir).toUpperCase() === 'USRDIR') dir = path.dirname(dir);
  }
  if (path.basename(dir).toUpperCase() === 'PS3_GAME') dir = path.dirname(dir);
  for (const [system, meta, boot] of [
    ['ps4', 'sce_sys', 'eboot.bin'],
    ['ps3', 'PS3_GAME', 'PS3_GAME/USRDIR/EBOOT.BIN'],
    ['ps3', '', 'USRDIR/EBOOT.BIN'],
  ]) {
    const sfo = path.join(dir, meta, system === 'ps4' ? 'param.sfo' : 'PARAM.SFO');
    if (isFile(sfo) && isFile(path.join(dir, boot))) return { system, dir, sfo, icon: path.join(dir, meta, system === 'ps4' ? 'icon0.png' : 'ICON0.PNG') };
  }
  return null;
}

function inspectFolder({ system, dir, sfo, icon }) {
  const data = fs.readFileSync(sfo);
  const values = parseSfo(data);
  if (system === 'ps4' && /^gp/.test(values.CATEGORY)) throw new IsoError('This is a PS4 update, not the game. Keep it next to the game folder, named like the game folder with "-UPDATE" at the end, then add the game folder.');
  const serial = clean(values.TITLE_ID);
  const print = crypto.createHash('sha1').update(data).digest('hex').slice(0, 10);
  const png = isFile(icon) ? fs.readFileSync(icon) : null;
  return {
    path: dir, folder: true, system, serial, title: clean(values.TITLE) || path.basename(dir), icon: png && isPng(png) ? png : null,
    id: [system, serial.replace(/[^A-Za-z0-9]/g, ''), print].filter(Boolean).join('-'),
  };
}

const isPng = (b) => b.subarray(1, 4).toString('latin1') === 'PNG';

/** What to add for a dropped folder: the game it is, or else the games directly inside it. */
function gamesIn(dir) {
  if (!isDir(dir) || findFolderGame(dir)) return [dir];
  const found = fs.readdirSync(dir).map((n) => path.join(dir, n))
    .filter((p) => (isDir(p) ? findFolderGame(p) : /\.(iso|cso|cue|gcm)$/i.test(p)));
  if (!found.length) throw new IsoError('No game was found in this folder. A PS4 game folder has eboot.bin and sce_sys inside, a PS3 one has PS3_GAME.');
  return found;
}

function inspect(input) {
  const folder = findFolderGame(input);
  if (folder) return inspectFolder(folder);
  let file = path.resolve(input);
  const ext = path.extname(file).toLowerCase();
  if (ext === '.pkg') throw new IsoError('.pkg files are installers and cannot be played directly. Add the PS4 game folder (with eboot.bin inside), or a PS3 .iso or folder.');
  if (ext === '.chd') throw new IsoError('.chd files are not supported yet. Please use an .iso, .cso or .bin/.cue.');
  if (['.zip', '.7z', '.rar'].includes(ext)) throw new IsoError('This is a compressed archive. Extract it first, then drop the .iso from inside it.');
  if (ext === '.bin' || ext === '.img') file = findCue(file) || file;
  const image = path.extname(file).toLowerCase() === '.cue' ? cueTracks(file)[0] : file;

  const disc = new DiscImage(image);
  try {
    if (disc.size < 0x8800) throw new IsoError('This file is too small to be a game disc.');
    const info = { path: file, serial: '', title: '', icon: null, system: 'unknown', size: disc.fileSize, sectorSize: disc.kind === 'raw' ? 2352 : 2048 };

    const nintendo = disc.raw(0, 0x60);
    const wii = nintendo.readUInt32BE(0x18) === 0x5d1c9ea3;
    if (wii || nintendo.readUInt32BE(0x1c) === 0xc2339f3d) {
      info.system = wii ? 'wii' : 'gc';
      info.serial = clean(nintendo.toString('latin1', 0, 6));
      info.title = clean(nintendo.toString('latin1', 0x20, 0x60).replace(/\0.*$/s, ''));
    } else {
      const pvd = disc.volume();
      if (pvd) detectIso9660(disc, pvd, info);
      else if (disc.raw(0x10000, 20).toString('latin1') === 'MICROSOFT*XBOX*MEDIA') info.system = 'xbox';
    }
    if (!info.title) info.title = titleFromFile(file);

    // Same disc => same id, wherever the file is moved or whatever it is renamed to.
    const print = crypto.createHash('sha1').update(disc.sector(16)).update(disc.sector(0)).update(String(disc.size)).digest('hex').slice(0, 10);
    info.id = [info.system, info.serial.replace(/[^A-Za-z0-9]/g, ''), print].filter(Boolean).join('-');
    return info;
  } finally {
    disc.close();
  }
}

function detectIso9660(disc, pvd, info) {
  const root = disc.list({ lba: pvd.readUInt32LE(158), size: pvd.readUInt32LE(166) });
  const has = (n) => root.has(n);

  if (has('PSP_GAME')) {
    const game = disc.list(root.get('PSP_GAME'));
    const sfo = parseSfo(disc.file(game, 'PARAM.SFO', 1 << 16));
    const icon = disc.file(game, 'ICON0.PNG', 1 << 20);
    info.system = 'psp';
    info.serial = clean(sfo.DISC_ID);
    info.title = clean(sfo.TITLE);
    if (icon && isPng(icon)) info.icon = icon;
    return;
  }
  if (has('PS3_GAME')) {
    const game = disc.list(root.get('PS3_GAME'));
    const boot = game.has('USRDIR') && disc.file(disc.list(game.get('USRDIR')), 'EBOOT.BIN', 4);
    // The file system of a PS3 disc is readable even when its contents are still encrypted.
    if (boot && !['SCE\0', '\x7fELF'].includes(boot.toString('latin1'))) throw new IsoError('This PS3 disc image is still encrypted. Dump your disc again as a decrypted ISO or folder.');
    const sfo = parseSfo(disc.file(game, 'PARAM.SFO', 1 << 16));
    const icon = disc.file(game, 'ICON0.PNG', 4 << 20);
    info.system = 'ps3';
    info.serial = clean(sfo.TITLE_ID);
    info.title = clean(sfo.TITLE);
    if (icon && isPng(icon)) info.icon = icon;
    return;
  }
  const cnf = disc.file(root, 'SYSTEM.CNF', 4096);
  if (cnf) {
    const m = /^\s*(BOOT2?)\s*=\s*cdrom0?:\\*([^\s;]+)/im.exec(cnf.toString('latin1'));
    if (m) {
      info.system = m[1].toUpperCase() === 'BOOT2' ? 'ps2' : 'ps1';
      const s = /([A-Z]{4})[_-]?(\d{3})\.?(\d{2})/i.exec(m[2]);
      if (s) info.serial = `${s[1].toUpperCase()}-${s[2]}${s[3]}`;
      return;
    }
  }
  if (has('PSX.EXE')) info.system = 'ps1';
  else if (has('AUTORUN.INF') || [...root.keys()].some((n) => /^(SETUP|INSTALL|AUTORUN).*\.(EXE|MSI)$/.test(n))) info.system = 'pc';
}

module.exports = { inspect, gamesIn, cueTracks, parseSfo, DiscImage, IsoError };
