const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('api', {
  getConfig: () => ipcRenderer.invoke('config:get'),
  setConfig: (cfg) => ipcRenderer.invoke('config:set', cfg),
  depthMap: (img) => ipcRenderer.invoke('gemini:depth', img),
  shape: (img) => ipcRenderer.invoke('gemini:shape', img),
  detectModels: () => ipcRenderer.invoke('gemini:models'),
  saveFile: (opts) => ipcRenderer.invoke('file:save', opts)
});
