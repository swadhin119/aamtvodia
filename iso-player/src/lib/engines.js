'use strict';
// Launching the native emulators (PPSSPP, PCSX2, RPCS3, shadPS4, Dolphin) already configured, with saves in our folder.
const fs = require('fs');
const path = require('path');
const { spawn, execFile } = require('child_process');
const { writeAtomic, readJson } = require('./library');

const EXE = { ppsspp: 'PPSSPPWindows64.exe', pcsx2: 'pcsx2-qt.exe', rpcs3: 'rpcs3.exe', shadps4: 'shadPS4.exe', dolphin: 'Dolphin.exe' };

// Windows' exit code when a program could not start because a .dll is missing.
const DLL_MISSING = 0xc0000135;
const DLL_HELP = 'Windows is missing something this emulator needs. Install the newest driver for your graphics card (it brings Vulkan) and the "Microsoft Visual C++ Redistributable (x64)", then try again.';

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

// RPCS3 only gives player 1 a keyboard. Its "copilot" device types (0xa004 = helps player 1) let every
// kind of controller act as player 1 as well, so nothing has to be chosen.
const PS3_PADS = [['Keyboard', 'Keyboard'], ['XInput', 'XInput Pad #1'], ['DualShock 4', 'DS4 Pad #1'], ['DualSense', 'DualSense Pad #1']];
const ps3Input = (pads) => pads.map(([handler, device], i) => `Player ${i + 1} Input:
  Handler: ${handler}
  Device: "${device}"
  Buddy Device: ""
${i ? '  Config:\n    Device Class Type: 40964\n' : ''}`).join('');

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
    return this.spawn(engine.exe, [...args, '--', game.path], { env });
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

  /** RPCS3's own data (firmware, caches, settings) stays outside the program folder, so updates keep it. */
  rpcs3Home() {
    const base = path.join(this.dataDir, 'engines', 'rpcs3-data');
    if (process.platform === 'win32') return { root: base, config: path.join(base, 'config'), env: { ...process.env, RPCS3_CONFIG_DIR: base + path.sep } };
    const root = path.join(base, 'rpcs3');
    return { root, config: root, env: { ...process.env, XDG_CONFIG_HOME: base, XDG_CACHE_HOME: path.join(base, 'cache') } };
  }

  hasFirmware() {
    const flash = path.join(this.rpcs3Home().root, 'dev_flash');
    return ['vsh/etc/version.txt', 'sys/external/liblv2.sprx'].every((f) => fs.existsSync(path.join(flash, f)));
  }

  setupRpcs3() {
    const { root, config, env } = this.rpcs3Home();
    const create = (file, text) => { if (!fs.existsSync(file)) writeAtomic(file, text); };
    create(path.join(root, 'GuiConfigs', 'CurrentSettings.ini'), '[main_window]\ninfoBoxEnabledWelcome=false\n\n[Meta]\ncheckUpdateStart=false\n');
    create(path.join(config, 'config.yml'), 'Miscellaneous:\n  Exit RPCS3 when process finishes: true\n');
    create(path.join(config, 'input_configs', 'global', 'Default.yml'), ps3Input(process.platform === 'win32' ? PS3_PADS : PS3_PADS.slice(0, 1)));

    fs.mkdirSync(path.join(root, 'log'), { recursive: true }); // RPCS3 skips its log on the first run without it

    // Only the saves go to our folder: the virtual hard disk next to them can grow to many gigabytes.
    const link = path.join(root, 'dev_hdd0', 'home', '00000001', 'savedata');
    const target = path.join(this.savesDir, 'PS3');
    fs.mkdirSync(target, { recursive: true });
    fs.mkdirSync(path.dirname(link), { recursive: true });
    const now = fs.lstatSync(link, { throwIfNoEntry: false });
    if (now?.isSymbolicLink()) fs.unlinkSync(link);
    else if (now) fs.rmdirSync(link); // only ever removes an empty folder
    fs.symlinkSync(target, link, 'junction');
    return env;
  }

  /** Installs PS3UPDAT.PUP without showing any RPCS3 window. Returns false when RPCS3 is not available. */
  async installFirmware(file) {
    const engine = await this.locate('rpcs3');
    if (!engine) return false;
    const fd = fs.openSync(file, 'r');
    const magic = Buffer.alloc(8);
    try { fs.readSync(fd, magic, 0, 8, 0); } finally { fs.closeSync(fd); }
    if (magic.toString('latin1') !== 'SCEUF\0\0\0') throw new Error('This is not the PS3 system software. The file from the PlayStation site is called PS3UPDAT.PUP.');
    const child = await this.spawn(engine.exe, ['--headless', '--installfw', file], { env: this.setupRpcs3() });
    const timer = setTimeout(() => child.kill(), 15 * 60000);
    const code = await new Promise((resolve) => child.once('exit', resolve));
    clearTimeout(timer);
    if (code === DLL_MISSING) throw new Error(DLL_HELP);
    if (!this.hasFirmware()) throw new Error('The PS3 system software could not be installed. Download the file again; if that does not help, let ISO Player through your antivirus.');
    return true;
  }

  async rpcs3(game) {
    const engine = await this.locate('rpcs3');
    if (!engine) return null;
    return this.spawn(engine.exe, ['--no-gui', '--fullscreen', game.path], { env: this.setupRpcs3() });
  }

  async shadps4(game) {
    const engine = await this.locate('shadps4');
    if (!engine) return null;
    // shadPS4 keeps everything in a "user" folder below the directory it is started from.
    const cwd = path.join(this.dataDir, 'engines', 'shadps4-data');
    const file = path.join(cwd, 'user', 'config.json');
    const home = path.join(this.savesDir, 'PS4');
    // Without these folders shadPS4 asks about moving saves from an older version, even on a first start.
    for (const d of ['savedata', 'trophy', 'inputs']) fs.mkdirSync(path.join(home, '1000', d), { recursive: true });
    const config = readJson(file, {});
    writeAtomic(file, JSON.stringify({ ...config, General: { ...config.General, home_dir: home } }, null, 2));
    return this.spawn(engine.exe, ['--fullscreen', 'true', '--game', path.join(game.path, 'eboot.bin')], { cwd });
  }

  async dolphin(game) {
    const engine = await this.locate('dolphin');
    if (!engine) return null;
    const user = path.join(this.savesDir, 'GameCube-Wii');
    fs.mkdirSync(user, { recursive: true });
    return this.spawn(engine.exe, ['-b', '-u', user, '-e', game.path]);
  }

  spawn(exe, args, { env = process.env, cwd = path.dirname(exe) } = {}) {
    return new Promise((resolve, reject) => {
      const child = spawn(exe, args, { cwd, env, stdio: 'ignore' });
      child.once('error', (e) => reject(new Error(`Could not start ${path.basename(exe)}: ${e.message}`)));
      child.once('spawn', () => resolve(child));
    });
  }
}

module.exports = { Engines, DLL_MISSING, DLL_HELP, PSP_STICK, iniSet, iniGet };
