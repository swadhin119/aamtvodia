'use strict';
const { contextBridge, ipcRenderer, webUtils } = require('electron');
const call = (channel) => (...args) => ipcRenderer.invoke(channel, ...args);
const on = (channel) => (fn) => { ipcRenderer.on(channel, (_e, ...args) => fn(...args)); };

contextBridge.exposeInMainWorld('isoPlayer', {
  games: call('games'),
  addDropped: (files) => ipcRenderer.invoke('add-files', files.map((f) => webUtils.getPathForFile(f))),
  browse: call('browse'),
  browseFolder: call('browse-folder'),
  play: call('play'),
  remove: call('remove'),
  relocate: call('relocate'),
  showFile: call('show-file'),
  openSaves: call('open-saves'),
  chooseBios: call('choose-bios'),
  chooseEngine: call('choose-engine'),
  chooseFirmware: call('choose-firmware'),
  openSite: call('open-site'),
  onChanged: on('games-changed'),
  onNotice: on('notice'),
  onPlayRequest: on('play-request'),
});
