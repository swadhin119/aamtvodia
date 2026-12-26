'use strict';
const fs = require('fs');
const path = require('path');
const { writeAtomic } = require('./library');

/** Mirror of the built-in emulator's save directory in a normal folder on disk. */
class SaveFolder {
  /** `only`: restrict loading to this sub-folder (the PSP memory stick is shared with PPSSPP's own files). */
  constructor(root, only = '') {
    this.root = path.resolve(root);
    this.only = only;
    fs.mkdirSync(this.root, { recursive: true });
  }

  resolve(rel) {
    const full = path.resolve(this.root, rel);
    if (!full.startsWith(this.root + path.sep)) throw new Error(`Bad save path: ${rel}`);
    return full;
  }

  loadAll() {
    const out = [];
    const walk = (rel) => {
      for (const e of fs.readdirSync(path.join(this.root, rel), { withFileTypes: true })) {
        const child = rel ? `${rel}/${e.name}` : e.name;
        if (e.isDirectory()) walk(child);
        else if (e.isFile() && !e.name.endsWith('.tmp~')) out.push({ path: child, data: fs.readFileSync(path.join(this.root, child)) });
      }
    };
    if (fs.existsSync(path.join(this.root, this.only))) walk(this.only);
    return out;
  }

  write(rel, data) { writeAtomic(this.resolve(rel), data); }

  remove(rel) {
    const full = this.resolve(rel);
    fs.rmSync(full, { force: true });
    for (let dir = path.dirname(full); dir !== this.root; dir = path.dirname(dir)) {
      try { fs.rmdirSync(dir); } catch { break; }
    }
  }
}

module.exports = { SaveFolder };
