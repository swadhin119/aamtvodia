'use strict';
// Windows only: starts the emulators exactly as packaged and checks that each one picked up our configuration.
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const { Engines, PSP_STICK, iniGet } = require('../src/lib/engines');

const home = fs.mkdtempSync(path.join(os.tmpdir(), 'iso player ü '));
const savesDir = path.join(home, 'Saves');
const engines = new Engines({ dataDir: path.join(home, 'data'), savesDir, bundledDir: path.join(__dirname, '..', 'dist', 'win-unpacked', 'resources', 'engines'), settings: () => ({}) });
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const stop = (child) => { try { execFileSync('taskkill', ['/pid', String(child.pid), '/t', '/f'], { stdio: 'ignore' }); } catch { /* already gone */ } };

async function until(what, check) {
  for (let i = 0; i < 60; i++) { if (check()) return; await wait(500); }
  throw new Error(`Timed out: ${what}`);
}

(async () => {
  const game = { path: path.join(home, 'game.iso'), saveDir: 'Smoke [TEST]' };
  fs.writeFileSync(game.path, Buffer.alloc(0x10000));

  const psp = await engines.ppsspp(game);
  try {
    await until('PPSSPP uses our memory stick folder', () => fs.existsSync(path.join(savesDir, PSP_STICK, 'PSP', 'SAVEDATA')));
  } finally { stop(psp); }
  console.log('PPSSPP ok');

  const bios = Buffer.alloc(4 << 20);
  bios.write('RESET\0', 0x2700);
  bios.write('ROMVER\0', 0x2710);
  const biosFile = path.join(home, 'bios.bin');
  fs.writeFileSync(biosFile, bios);
  engines.addBios(biosFile);
  const ps2 = await engines.pcsx2(game);
  try {
    const root = path.dirname(ps2.spawnfile);
    const ini = fs.readFileSync(path.join(root, 'inis', 'PCSX2.ini'), 'utf8');
    assert.deepEqual(iniGet(ini, 'Folders', 'MemoryCards'), [path.join(savesDir, 'PS2', game.saveDir, 'memcards')]);
    assert.deepEqual(iniGet(ini, 'Pad1', 'Cross'), ['Keyboard/K', 'SDL-0/FaceSouth']);
    await until('PCSX2 writes its log', () => fs.existsSync(path.join(root, 'logs', 'emulog.txt')));
  } finally { stop(ps2); }
  console.log('PCSX2 ok');
})().then(() => process.exit(0), (e) => { console.error(e); process.exit(1); });
