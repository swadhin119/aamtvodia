'use strict';
// Windows only: starts the emulators exactly as packaged and checks that each one picked up our configuration.
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const { Engines, PSP_STICK, iniGet } = require('../src/lib/engines');

// Not the temp folder: RPCS3 refuses to run from there.
const home = fs.mkdtempSync(path.join(os.homedir(), 'iso player ü '));
const unpacked = path.join(__dirname, '..', 'dist', 'win-unpacked');
const savesDir = path.join(home, 'Saves');
const engines = new Engines({ dataDir: path.join(home, 'data'), savesDir, bundledDir: path.join(unpacked, 'resources', 'engines'), settings: () => ({}) });
// Build machines have no graphics driver and so no Vulkan loader; borrow the one Electron ships.
process.env.PATH += `;${unpacked}`;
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

  // Real PS3 system software is Sony's, so only the way in is checked: RPCS3 runs, judges the file and exits.
  const pup = path.join(home, 'PS3UPDAT.PUP');
  fs.writeFileSync(pup, Buffer.concat([Buffer.from('SCEUF\0\0\0'), Buffer.alloc(4096)]));
  await assert.rejects(engines.installFirmware(pup), /could not be installed/);
  const { root: ps3 } = engines.rpcs3Home();
  assert.match(fs.readFileSync(path.join(ps3, 'log', 'RPCS3.log'), 'utf8'), /PUP file is invalid/);
  fs.writeFileSync(path.join(savesDir, 'PS3', 'probe'), 'x');
  assert.ok(fs.existsSync(path.join(ps3, 'dev_hdd0', 'home', '00000001', 'savedata', 'probe')));
  console.log('RPCS3 ok');

  const ps4Game = path.join(home, 'CUSA00000');
  fs.mkdirSync(ps4Game);
  fs.writeFileSync(path.join(ps4Game, 'eboot.bin'), Buffer.alloc(64));
  const ps4 = await engines.shadps4({ path: ps4Game });
  try {
    // It creates a home folder for each of its four users, inside our saves folder.
    await until('shadPS4 uses our save folder', () => fs.existsSync(path.join(savesDir, 'PS4', '1003', 'savedata')));
  } finally { stop(ps4); }
  console.log('shadPS4 ok');
})().then(() => process.exit(0), (e) => {
  console.error(e);
  const data = path.join(home, 'data', 'engines');
  for (const f of fs.readdirSync(data, { recursive: true })) if (/^(rpcs3|shadps4)-data/.test(f)) console.error(f);
  process.exit(1);
});
