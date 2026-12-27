'use strict';
const fs = require('fs');
const path = require('path');

/** Write-then-rename, so a crash or power cut never leaves a half-written save behind. */
function writeAtomic(file, data) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const tmp = `${file}.tmp~`;
  const fd = fs.openSync(tmp, 'w');
  try {
    fs.writeFileSync(fd, data);
    fs.fsyncSync(fd);
  } finally {
    fs.closeSync(fd);
  }
  fs.renameSync(tmp, file);
}

function readJson(file, fallback) {
  let text;
  try {
    text = fs.readFileSync(file, 'utf8');
  } catch (e) {
    if (e.code === 'ENOENT') return fallback;
    throw e;
  }
  try {
    return JSON.parse(text);
  } catch {
    fs.renameSync(file, `${file}.broken-${Date.now()}`);
    return fallback;
  }
}

function safeName(s) {
  const name = s.replace(/[<>:"/\\|?*\0-\x1f]/g, '').replace(/\s+/g, ' ').slice(0, 80).replace(/[. ]+$/, '').trim();
  return name || 'Game';
}

class Library {
  constructor(dataDir) {
    this.file = path.join(dataDir, 'library.json');
    this.covers = path.join(dataDir, 'covers');
    this.games = readJson(this.file, { games: [] }).games;
  }

  save() { writeAtomic(this.file, JSON.stringify({ games: this.games }, null, 2)); }
  get(id) { return this.games.find((g) => g.id === id); }

  add(info) {
    let game = this.get(info.id);
    if (game) {
      Object.assign(game, { path: info.path, folder: info.folder, sectorSize: info.sectorSize });
    } else {
      game = { id: info.id, system: info.system, serial: info.serial, title: info.title, path: info.path, folder: info.folder, sectorSize: info.sectorSize, addedAt: Date.now(), lastPlayed: 0, playSeconds: 0 };
      // The folder name is fixed at first add: later title changes must not orphan the saves.
      game.saveDir = `${safeName(info.title)} [${safeName(info.serial || info.id.split('-').pop())}]`;
      if (this.games.some((g) => g.system === game.system && g.saveDir.toLowerCase() === game.saveDir.toLowerCase())) game.saveDir += ` ${info.id.split('-').pop()}`;
      this.games.push(game);
    }
    if (info.icon) writeAtomic(this.coverFile(game.id), info.icon);
    this.save();
    return game;
  }

  update(id, patch) {
    const game = this.get(id);
    if (game) { Object.assign(game, patch); this.save(); }
    return game;
  }

  remove(id) {
    this.games = this.games.filter((g) => g.id !== id);
    fs.rmSync(this.coverFile(id), { force: true });
    this.save();
  }

  coverFile(id) { return path.join(this.covers, `${id}.png`); }
}

module.exports = { Library, writeAtomic, readJson, safeName };
