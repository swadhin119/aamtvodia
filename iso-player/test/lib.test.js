'use strict';
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const zlib = require('zlib');
const { inspect, gamesIn, cueTracks } = require('../src/lib/iso');
const { Library, readJson } = require('../src/lib/library');
const { SaveFolder } = require('../src/lib/saves');
const { Engines, iniSet, iniGet } = require('../src/lib/engines');

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'isoplayer-'));
test.after(() => fs.rmSync(tmp, { recursive: true, force: true }));
const put = (name, data) => { const f = path.join(tmp, name); fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, data); return f; };

function record(name, lba, size, dir) {
  const b = Buffer.alloc(33 + name.length + (name.length % 2 ? 0 : 1));
  b[0] = b.length; b.writeUInt32LE(lba, 2); b.writeUInt32LE(size, 10); b[25] = dir ? 2 : 0; b[32] = name.length; b.write(name, 33, 'latin1');
  return b;
}
/** Tiny ISO9660 image; a nested object is a directory. */
function makeIso(tree) {
  const sectors = [];
  let next = 18;
  const alloc = (data) => { const lba = next; const n = Math.max(1, Math.ceil(data.length / 2048)); next += n; const b = Buffer.alloc(n * 2048); data.copy(b); sectors[lba] = b; return lba; };
  const dir = (t) => {
    const recs = Object.entries(t).map(([k, v]) => {
      if (Buffer.isBuffer(v)) return record(`${k};1`, alloc(v), v.length, false);
      return record(k, alloc(dir(v)), 2048, true);
    });
    return Buffer.concat([record('\0', 0, 2048, true), record('\x01', 0, 2048, true), ...recs]);
  };
  const root = alloc(dir(tree));
  const pvd = Buffer.alloc(2048); pvd[0] = 1; pvd.write('CD001', 1); record('\0', root, 2048, true).copy(pvd, 156);
  const out = Buffer.alloc(next * 2048); pvd.copy(out, 16 * 2048);
  sectors.forEach((b, lba) => b.copy(out, lba * 2048));
  return out;
}
function makeSfo(values) {
  const keys = Object.keys(values); const n = keys.length;
  const keyBuf = Buffer.from(keys.map((k) => `${k}\0`).join('')); const head = Buffer.alloc(20 + n * 16);
  head.writeUInt32LE(0x46535000, 0); head.writeUInt32LE(head.length, 8); head.writeUInt32LE(head.length + keyBuf.length, 12); head.writeUInt32LE(n, 16);
  const vals = []; let k = 0; let v = 0;
  keys.forEach((key, i) => {
    const data = Buffer.from(`${values[key]}\0`); const p = 20 + i * 16;
    head.writeUInt16LE(k, p); head.writeUInt16LE(0x0204, p + 2); head.writeUInt32LE(data.length, p + 4); head.writeUInt32LE(data.length, p + 8); head.writeUInt32LE(v, p + 12);
    k += key.length + 1; v += data.length; vals.push(data);
  });
  return Buffer.concat([head, keyBuf, ...vals]);
}
const PNG = Buffer.from('89504e470d0a1a0a0000', 'hex');
const pspIso = makeIso({ PSP_GAME: { 'PARAM.SFO': makeSfo({ DISC_ID: 'ULUS12345', TITLE: 'Test: Game' }), 'ICON0.PNG': PNG } });
const cnf = (s) => makeIso({ 'SYSTEM.CNF': Buffer.from(s) });
const toRaw = (iso, mode) => Buffer.concat(Array.from({ length: iso.length / 2048 }, (_, i) => {
  const s = Buffer.alloc(2352); Buffer.from('00ffffffffffffffffffff00', 'hex').copy(s); s[15] = mode;
  iso.copy(s, mode === 2 ? 24 : 16, i * 2048, (i + 1) * 2048); return s;
}));
function toCso(iso) {
  const n = iso.length / 2048; const head = Buffer.alloc(24 + (n + 1) * 4);
  head.write('CISO'); head.writeUInt32LE(24, 4); head.writeBigUInt64LE(BigInt(iso.length), 8); head.writeUInt32LE(2048, 16); head[20] = 1;
  const blocks = []; let pos = head.length;
  for (let i = 0; i < n; i++) {
    const raw = iso.subarray(i * 2048, (i + 1) * 2048); const z = zlib.deflateRawSync(raw); const plain = i % 2 === 0;
    head.writeUInt32LE((pos | (plain ? 0x80000000 : 0)) >>> 0, 24 + i * 4); const b = plain ? raw : z; blocks.push(b); pos += b.length;
  }
  head.writeUInt32LE(pos, 24 + n * 4); return Buffer.concat([head, ...blocks]);
}

test('PSP disc: title, serial and icon; .cso reads the same', () => {
  const a = inspect(put('a.iso', pspIso));
  assert.deepEqual([a.system, a.serial, a.title], ['psp', 'ULUS12345', 'Test: Game']);
  assert.deepEqual(a.icon, PNG);
  const b = inspect(put('b.cso', toCso(pspIso)));
  assert.equal(b.id, a.id);
});

test('PS1 and PS2 are told apart by SYSTEM.CNF', () => {
  const ps2 = inspect(put('Shadow_of_X (USA).iso', cnf('BOOT2 = cdrom0:\\SLUS_209.46;1\r\nVER = 1.00\r\n')));
  assert.deepEqual([ps2.system, ps2.serial, ps2.title], ['ps2', 'SLUS-20946', 'Shadow of X']);
  for (const mode of [1, 2]) {
    const ps1 = inspect(put(`m${mode}.bin`, toRaw(cnf('BOOT=cdrom:\\SCES_012.37;1\r\n'), mode)));
    assert.deepEqual([ps1.system, ps1.serial, ps1.sectorSize], ['ps1', 'SCES-01237', 2352]);
  }
  assert.equal(inspect(put('nocnf.iso', makeIso({ 'PSX.EXE': Buffer.alloc(9) }))).system, 'ps1');
});

test('GameCube, Wii, PC and unknown discs', () => {
  const gc = Buffer.alloc(0x9000); gc.write('GZLE01'); gc.writeUInt32BE(0xc2339f3d, 0x1c); gc.write('Wind Game', 0x20);
  assert.deepEqual([inspect(put('g.gcm', gc)).system, inspect(put('g.gcm', gc)).title], ['gc', 'Wind Game']);
  const wii = Buffer.alloc(0x9000); wii.writeUInt32BE(0x5d1c9ea3, 0x18);
  assert.equal(inspect(put('w.iso', wii)).system, 'wii');
  assert.equal(inspect(put('pc.iso', makeIso({ 'SETUP.EXE': Buffer.alloc(9) }))).system, 'pc');
  assert.equal(inspect(put('junk.iso', Buffer.alloc(0x9000, 7))).system, 'unknown');
  assert.throws(() => inspect(put('small.iso', Buffer.alloc(100))), /too small/);
  assert.throws(() => inspect(put('x.zip', Buffer.alloc(100))), /Extract/);
  assert.throws(() => inspect(put('x.pkg', Buffer.alloc(100))), /installers/);
});

test('PS3 disc: read from an .iso, encrypted ones are refused', () => {
  const disc = (boot) => makeIso({ PS3_GAME: { 'PARAM.SFO': makeSfo({ TITLE_ID: 'BLUS12345', TITLE: 'Test PS3' }), 'ICON0.PNG': PNG, USRDIR: { 'EBOOT.BIN': boot } } });
  const a = inspect(put('ps3.iso', disc(Buffer.from('SCE\0rest'))));
  assert.deepEqual([a.system, a.serial, a.title, a.icon], ['ps3', 'BLUS12345', 'Test PS3', PNG]);
  assert.throws(() => inspect(put('ps3enc.iso', disc(Buffer.from('random')))), /encrypted/);
});

test('PS3 and PS4 game folders, directly, through EBOOT.BIN or one level up', () => {
  const ps4 = path.dirname(put('all/CUSA00001/eboot.bin', 'x'));
  put('all/CUSA00001/sce_sys/param.sfo', makeSfo({ TITLE_ID: 'CUSA00001', TITLE: 'Test PS4', CATEGORY: 'gd' }));
  put('all/CUSA00001/sce_sys/icon0.png', PNG);
  const boot = put('all/BLES00001/PS3_GAME/USRDIR/EBOOT.BIN', 'x');
  put('all/BLES00001/PS3_GAME/PARAM.SFO', makeSfo({ TITLE_ID: 'BLES00001', TITLE: 'Test PS3' }));
  const ps3 = path.join(tmp, 'all', 'BLES00001');

  const a = inspect(ps4);
  assert.deepEqual([a.system, a.serial, a.title, a.path, a.folder, a.icon], ['ps4', 'CUSA00001', 'Test PS4', ps4, true, PNG]);
  assert.equal(inspect(path.join(ps4, 'eboot.bin')).id, a.id);
  for (const p of [ps3, path.join(ps3, 'PS3_GAME'), boot]) assert.deepEqual([inspect(p).system, inspect(p).path], ['ps3', ps3]);

  put('all/notes/readme.txt', 'x');
  assert.deepEqual(gamesIn(path.join(tmp, 'all')).sort(), [ps3, ps4]);
  assert.deepEqual(gamesIn(ps4), [ps4]);
  assert.throws(() => gamesIn(path.join(tmp, 'all', 'notes')), /No game was found/);
  put('CUSA00002-patch/eboot.bin', 'x');
  put('CUSA00002-patch/sce_sys/param.sfo', makeSfo({ TITLE_ID: 'CUSA00002', CATEGORY: 'gp' }));
  assert.throws(() => inspect(path.join(tmp, 'CUSA00002-patch')), /update/);
});

test('a .bin finds its .cue; cue names cannot leave the folder', () => {
  const bin = put('cd/Game.bin', toRaw(cnf('BOOT=cdrom:\\SCES_012.37;1'), 2));
  const cue = put('cd/Game.cue', 'FILE "Game.bin" BINARY\n TRACK 01 MODE2/2352\n');
  assert.equal(inspect(bin).path, cue);
  assert.throws(() => cueTracks(put('cd/evil.cue', 'FILE "../../etc/passwd" BINARY')), /same folder/);
});

test('library keeps the save folder when a game moves, and survives a broken file', () => {
  const dir = path.join(tmp, 'lib');
  const lib = new Library(dir);
  const game = lib.add(inspect(put('one.iso', pspIso)));
  assert.equal(game.saveDir, 'Test Game [ULUS12345]');
  lib.add(inspect(put('moved/two.iso', pspIso)));
  const again = new Library(dir);
  assert.equal(again.games.length, 1);
  assert.match(again.games[0].path, /two\.iso$/);
  fs.writeFileSync(path.join(dir, 'library.json'), '{oops');
  assert.deepEqual(readJson(path.join(dir, 'library.json'), 5), 5);
  assert.ok(fs.readdirSync(dir).some((f) => f.includes('.broken-')));
});

test('save folder round trip, scope and path safety', () => {
  const s = new SaveFolder(path.join(tmp, 'saves'), 'PSP/SAVEDATA');
  s.write('PSP/SAVEDATA/G1/DATA.BIN', Buffer.from('hi'));
  s.write('PSP/SYSTEM/x.ini', Buffer.from('no'));
  assert.deepEqual(s.loadAll().map((f) => [f.path, String(f.data)]), [['PSP/SAVEDATA/G1/DATA.BIN', 'hi']]);
  s.remove('PSP/SAVEDATA/G1/DATA.BIN');
  assert.deepEqual(s.loadAll(), []);
  assert.ok(fs.existsSync(path.join(tmp, 'saves')));
  assert.throws(() => s.write('../x', 'a'), /Bad save path/);
});

test('PCSX2 config: saves redirected, controller added, player mappings kept', () => {
  const e = new Engines({ dataDir: tmp, savesDir: tmp, settings: () => ({}) });
  const src = '[UI]\nSettingsVersion = 1\nSetupWizardIncomplete = true\n\n[Folders]\nBios = bios\nCache = cache\n\n[Pad1]\nCross = Keyboard/K\nCircle = SDL-0/FaceEast\n';
  const out = e.patchPcsx2(src, { Bios: 'C:\\b' });
  assert.deepEqual(iniGet(out, 'Folders', 'Bios'), ['C:\\b']);
  assert.deepEqual(iniGet(out, 'Folders', 'Cache'), ['cache']);
  assert.deepEqual(iniGet(out, 'UI', 'SetupWizardIncomplete'), ['false']);
  assert.deepEqual(iniGet(out, 'Pad1', 'Cross'), ['Keyboard/K', 'SDL-0/FaceSouth']);
  assert.deepEqual(iniGet(out, 'Pad1', 'Circle'), ['SDL-0/FaceEast']);
  assert.equal(e.patchPcsx2(out, { Bios: 'C:\\b' }), out); // running it again changes nothing
  assert.deepEqual(iniGet(iniSet('', 'A', { b: 1 }), 'A', 'b'), ['1']);
});

test('RPCS3 set-up: saves go to our folder, player settings survive a second start', async () => {
  const dir = path.join(tmp, 'r');
  const e = new Engines({ dataDir: dir, savesDir: path.join(dir, 'Saves'), settings: () => ({}) });
  e.setupRpcs3();
  const { root, config } = e.rpcs3Home();
  put(path.relative(tmp, path.join(config, 'config.yml')), 'mine');
  put('r/Saves/PS3/BLES00001/SAVE.DAT', 'progress');
  e.setupRpcs3();
  assert.equal(fs.readFileSync(path.join(config, 'config.yml'), 'utf8'), 'mine');
  assert.equal(fs.readFileSync(path.join(root, 'dev_hdd0/home/00000001/savedata/BLES00001/SAVE.DAT'), 'utf8'), 'progress');
  assert.equal(e.hasFirmware(), false);
  assert.equal(await e.installFirmware(put('no.pup', 'x')), false); // no RPCS3 here
});

test('BIOS check rejects other files', () => {
  const e = new Engines({ dataDir: path.join(tmp, 'b'), savesDir: tmp, settings: () => ({}) });
  assert.throws(() => e.addBios(put('no.bin', Buffer.alloc(4 << 20))), /not a PS2 BIOS/);
  const bios = Buffer.alloc(4 << 20); bios.write('RESET\0', 0x2700); bios.write('ROMVER\0', 0x2720);
  e.addBios(put('scph.bin', bios));
  assert.ok(e.hasBios());
});
