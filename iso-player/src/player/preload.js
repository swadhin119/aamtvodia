'use strict';
const { contextBridge, ipcRenderer } = require('electron');
const fs = require('fs');

function call(channel, ...args) {
  const r = ipcRenderer.sendSync(channel, ...args);
  if (r.error) throw new Error(r.error);
  return r.ok;
}

const { paths, ...info } = call('player-info');
const fds = paths.map((p) => fs.openSync(p, 'r'));

contextBridge.exposeInMainWorld('host', {
  info,
  /** Synchronous on purpose: the emulator's file reads are synchronous. */
  readDisc(file, pos, len) {
    const buf = new Uint8Array(len);
    return buf.subarray(0, fs.readSync(fds[file], buf, 0, len, pos));
  },
  loadSaves: () => call('player-load-saves'),
  writeSave: (rel, data) => call('player-write-save', rel, data),
  removeSave: (rel) => call('player-remove-save', rel),
  loadState: (name) => call('player-load-state', name),
  writeState: (name, data) => call('player-write-state', name, data),
  toggleFullscreen: () => ipcRenderer.send('player-fullscreen'),
  done: () => ipcRenderer.send('player-done'),
  onExit: (fn) => { ipcRenderer.on('player-exit', () => fn()); },
});
