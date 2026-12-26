'use strict';
// Launching the native emulators (PPSSPP, PCSX2, Dolphin) already configured, with saves in our folder.
const fs = require('fs');
const path = require('path');
const { spawn, execFile } = require('child_process');
const { writeAtomic } = require('./library');

const EXE = { ppsspp: 'PPSSPPWindows64.exe', pcsx2: 'pcsx2-qt.exe', dolphin: 'Dolphin.exe' };

// Must not be called just "PSP": PPSSPP treats a folder with that name as the inner PSP folder itself.
const PSP_STICK = 'PSP Memory Stick';

/** Minimal INI editor: keeps every other line as it was. Array values become repeated keys. */
function iniSet(text, section, values) {
  const lines = text.split(/\r?\n/);
  let start = lines.findIndex((l) => l.trim() === `[${section}]`);
  if (start < 0) { lines.push(`[${section}]`); start = lines.length - 1; }
  let end = lines.findIndex((l, i) => i > start && /^\s*\[.*\]\s*$/.test(l));
  if (end < 0) end = lines.length;
  const body = lines.slice(start + 1, end).filter((l) => !Object.hasOwn(values, l.split('=')[0].trim()));
  while (body.length && !body[body.length - 1].trim()) body.pop();
  for (const [k, v] of Object.entries(values)) for (const x of [].concat(v)) body.push(`${k} = ${x}`);
  lines.splice(start + 1, end - start - 1, ...body, '');
  return lines.join('\n');
}

function iniGet(text, section, key) {
  let here = false;
  const out = [];
  for (const l of text.split(/\r?\n/)) {
    if (/^\s*\[.*\]\s*$/.test(l)) here = l.trim() === `[${section}]`;
    else if (here && l.split('=')[0].trim() === key) out.push(l.slice(l.indexOf('=') + 1).trim());
  }
  return out;
}

// Added next to PCSX2's own keyboard defaults, so a USB/Bluetooth controller works without setup.
const PAD = {
  Up: 'DPadUp', Down: 'DPadDown', Left: 'DPadLeft', Right: 'DPadRight',
  Cross: 'FaceSouth', Circle: 'FaceEast', Square: 'FaceWest', Triangle: 'FaceNorth',
  Select: 'Back', Start: 'Start', L1: 'LeftShoulder', R1: 'RightShoulder', L2: '+LeftTrigger', R2: '+RightTrigger',
  L3: 'LeftStick', R3: 'RightStick',
  LUp: '-LeftY', LDown: '+LeftY', LLeft: '-LeftX', LRight: '+LeftX',
  RUp: '-RightY', RDown: '+RightY', RLeft: '-RightX', RRight: '+RightX',
};

class Engines {
  constructor({ dataDir, bundledDir, savesDir, settings }) {
    Object.assign(this, { dataDir, bundledDir, savesDir, settings });
  }

  /**
   * Path of a usable emulator, or null. Bundled ones are first copied to a writable place,
   * because both keep their configuration next to the program.
   */
  async locate(name) {
    const custom = this.settings().enginePaths?.[name];
    if (custom && fs.existsSync(custom)) return { exe: custom, managed: false };
    const source = this.bundledDir && path.join(this.bundledDir, name);
    if (process.platform !== 'win32' || !source || !fs.existsSync(path.join(source, EXE[name]))) return null;
    const version = fs.readFileSync(path.join(source, 'VERSION'), 'utf8').trim();
    const dir = path.join(this.dataDir, 'engines', `${name}-${version}`);
    const done = path.join(dir, '.ready');
    if (!fs.existsSync(done)) {
      await fs.promises.cp(source, dir, { recursive: true });
      await fs.promises.writeFile(done, '');
    }
    return { exe: path.join(dir, EXE[name]), managed: true };
  }

  async ppsspp(game) {
    const engine = await this.locate('ppsspp');
    if (!engine) return null;
    if (engine.managed) {
      // PPSSPP reads its memory stick location from installed.txt (UTF-8 with BOM).
      const stick = path.join(this.savesDir, PSP_STICK);
      fs.mkdirSync(stick, { recursive: true });
      fs.writeFileSync(path.join(path.dirname(engine.exe), 'installed.txt'), `\ufeff${stick}`);
    }
    return this.spawn(engine.exe, ['--fullscreen', '--pause-menu-exit', game.path]);
  }

  biosDir() { return path.join(this.dataDir, 'bios', 'ps2'); }

  hasBios() {
    try { return fs.readdirSync(this.biosDir()).length > 0; } catch { return false; }
  }

  /** PS2 BIOS images are 4-8 MB and contain a ROM directory starting with "RESET" and a "ROMVER" entry. */
  addBios(file) {
    const { size } = fs.statSync(file);
    const data = size >= 4 << 20 && size <= 8 << 20 ? fs.readFileSync(file) : null;
    const at = data ? data.subarray(0, 8 << 20).indexOf('RESET\0') : -1;
    if (at < 0 || at % 16 || data.indexOf('ROMVER\0', at) < 0) throw new Error('This is not a PS2 BIOS file. It should be a 4 MB .bin file dumped from a PlayStation 2.');
    fs.rmSync(this.biosDir(), { recursive: true, force: true });
    writeAtomic(path.join(this.biosDir(), path.basename(file)), data);
  }

  async pcsx2(game) {
    const engine = await this.locate('pcsx2');
    if (!engine) return null;
    let env = process.env;
    let root;
    if (process.platform === 'win32') {
      root = path.dirname(engine.exe);
      if (!engine.managed) return this.spawn(engine.exe, ['-batch', '-fullscreen', '--', game.path]);
      fs.writeFileSync(path.join(root, 'portable.txt'), '');
    } else {
      const config = path.join(this.dataDir, 'engines', 'pcsx2-config');
      env = { ...env, XDG_CONFIG_HOME: config };
      root = path.join(config, 'PCSX2');
      fs.mkdirSync(root, { recursive: true });
    }
    const ini = path.join(root, 'inis', 'PCSX2.ini');
    if (!fs.existsSync(ini)) {
      // Let PCSX2 write its own complete defaults; we only change what we need.
      await new Promise((resolve) => execFile(engine.exe, ['-testconfig'], { env, timeout: 60000, windowsHide: true }, resolve));
      if (!fs.existsSync(ini)) throw new Error('PCSX2 could not start. Installing the latest "Microsoft Visual C++ Redistributable (x64)" usually fixes this.');
    }
    const save = path.join(this.savesDir, 'PS2', game.saveDir);
    const folders = { MemoryCards: path.join(save, 'memcards'), Savestates: path.join(save, 'sstates'), Bios: this.biosDir() };
    for (const d of Object.values(folders)) fs.mkdirSync(d, { recursive: true });
    writeAtomic(ini, this.patchPcsx2(fs.readFileSync(ini, 'utf8'), folders));

    const args = ['-batch', '-fullscreen'];
    const resume = this.resumeState(folders.Savestates);
    if (resume && !game.fresh) args.push('-statefile', resume);
    return this.spawn(engine.exe, [...args, '--', game.path], env);
  }

  patchPcsx2(text, folders) {
    text = iniSet(text, 'Folders', folders);
    text = iniSet(text, 'UI', { SetupWizardIncomplete: 'false', ConfirmShutdown: 'false' });
    text = iniSet(text, 'EmuCore', { SaveStateOnShutdown: 'true' });
    const pad = {};
    for (const [key, sdl] of Object.entries(PAD)) {
      const now = iniGet(text, 'Pad1', key);
      // Only extend untouched keyboard defaults: never fight a mapping the player made.
      if (now.length === 1 && now[0].startsWith('Keyboard/')) {
        pad[key] = [now[0], `SDL-0/${sdl}`];
      }
    }
    return Object.keys(pad).length ? iniSet(text, 'Pad1', pad) : text;
  }

  resumeState(dir) {
    try {
      return fs.readdirSync(dir).filter((f) => f.endsWith('.resume.p2s')).map((f) => path.join(dir, f))
        .sort((a, b) => fs.statSync(b).mtimeMs - fs.statSync(a).mtimeMs)[0] || null;
    } catch { return null; }
  }

  async dolphin(game) {
    const engine = await this.locate('dolphin');
    if (!engine) return null;
    const user = path.join(this.savesDir, 'GameCube-Wii');
    fs.mkdirSync(user, { recursive: true });
    return this.spawn(engine.exe, ['-b', '-u', user, '-e', game.path]);
  }

  spawn(exe, args, env = process.env) {
    return new Promise((resolve, reject) => {
      const child = spawn(exe, args, { cwd: path.dirname(exe), env, stdio: 'ignore' });
      child.once('error', (e) => reject(new Error(`Could not start ${path.basename(exe)}: ${e.message}`)));
      child.once('spawn', () => resolve(child));
    });
  }
}

module.exports = { Engines, PSP_STICK, iniSet, iniGet };
