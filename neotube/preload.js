// Bridge between the renderer pages (main UI + companion overlay) and the main process.
const { contextBridge, ipcRenderer } = require('electron');

const on = (ch, cb) => { const f = (_e, d) => cb(d); ipcRenderer.on(ch, f); return () => ipcRenderer.removeListener(ch, f); };

contextBridge.exposeInMainWorld('neo', {
  getSettings: () => ipcRenderer.invoke('settings:get'),
  setSettings: (patch) => ipcRenderer.invoke('settings:set', patch),
  resetCharacter: () => ipcRenderer.invoke('settings:reset-character'),
  win: (cmd) => ipcRenderer.send('win', cmd),
  webviewPreload: () => ipcRenderer.invoke('webview-preload'),
  audioFrame: (f) => ipcRenderer.send('audio-frame', f),
  playerState: (s) => ipcRenderer.send('player-state', s),
  charSay: (t) => ipcRenderer.send('char-say', t),
  charAction: (a) => ipcRenderer.send('char-action', a),
  charHover: (over) => ipcRenderer.send('char-hover', over),
  charDrag: (d) => ipcRenderer.send('char-drag', d),
  pickModel: () => ipcRenderer.invoke('pick-model'),
  readModel: (p) => ipcRenderer.invoke('read-model', p),
  saveScreenshot: (dataUrl) => ipcRenderer.invoke('save-screenshot', dataUrl),
  showFile: (f) => ipcRenderer.send('show-file', f),
  ytApi: (endpoint, params) => ipcRenderer.invoke('yt-api', { endpoint, params }),
  sbSegments: (id, categories) => ipcRenderer.invoke('sb-segments', { id, categories }),
  songs: {
    list: () => ipcRenderer.invoke('songs:list'),
    save: (song) => ipcRenderer.invoke('songs:save', song),
    remove: (id) => ipcRenderer.invoke('songs:delete', id)
  },
  perch: (p) => ipcRenderer.send('perch', p),
  charLayout: () => ipcRenderer.invoke('char-layout'),
  charBubble: (t) => ipcRenderer.send('char-bubble', t),
  remote: {
    set: (on) => ipcRenderer.invoke('remote:set', on),
    info: () => ipcRenderer.invoke('remote:info'),
    newLink: () => ipcRenderer.invoke('remote:new-link'),
    state: (st) => ipcRenderer.send('remote-state', st),
    notes: (n) => ipcRenderer.send('remote-notes', n)
  },
  on
});
