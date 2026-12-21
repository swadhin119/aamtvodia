const { app, BrowserWindow, ipcMain, dialog, safeStorage, shell, Menu } = require('electron');
const path = require('path');
const fs = require('fs');
const gemini = require('./src/gemini');

const DEFAULTS = { textModel: 'gemini-2.5-flash', imageModel: 'gemini-2.5-flash-image' };
const configFile = () => path.join(app.getPath('userData'), 'config.json');

function readConfig() {
  try { return { ...DEFAULTS, ...JSON.parse(fs.readFileSync(configFile(), 'utf8')) }; }
  catch { return { ...DEFAULTS }; }
}
function writeConfig(cfg) {
  fs.mkdirSync(path.dirname(configFile()), { recursive: true });
  fs.writeFileSync(configFile(), JSON.stringify(cfg, null, 2));
}
function getApiKey() {
  const cfg = readConfig();
  if (cfg.apiKeyEnc && safeStorage.isEncryptionAvailable()) {
    try { return safeStorage.decryptString(Buffer.from(cfg.apiKeyEnc, 'base64')); } catch { /* fallthrough */ }
  }
  return cfg.apiKey || process.env.GEMINI_API_KEY || '';
}

function createWindow() {
  const win = new BrowserWindow({
    width: 1400,
    height: 880,
    minWidth: 1000,
    minHeight: 640,
    title: 'Photo to 3D — Gemini',
    backgroundColor: '#0f1115',
    icon: path.join(__dirname, 'build', 'icon.png'),
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true
    }
  });
  win.loadFile(path.join(__dirname, 'renderer', 'index.html'));
  win.webContents.setWindowOpenHandler(({ url }) => {
    if (url.startsWith('https://')) shell.openExternal(url);
    return { action: 'deny' };
  });
}

ipcMain.handle('config:get', () => {
  const cfg = readConfig();
  return { hasKey: !!getApiKey(), textModel: cfg.textModel, imageModel: cfg.imageModel };
});

ipcMain.handle('config:set', (_e, { apiKey, textModel, imageModel }) => {
  const cfg = readConfig();
  if (textModel) cfg.textModel = textModel.trim();
  if (imageModel) cfg.imageModel = imageModel.trim();
  if (typeof apiKey === 'string' && apiKey.trim()) {
    delete cfg.apiKey; delete cfg.apiKeyEnc;
    if (safeStorage.isEncryptionAvailable()) {
      cfg.apiKeyEnc = safeStorage.encryptString(apiKey.trim()).toString('base64');
    } else {
      cfg.apiKey = apiKey.trim();
    }
  }
  writeConfig(cfg);
  return { hasKey: !!getApiKey(), textModel: cfg.textModel, imageModel: cfg.imageModel };
});

ipcMain.handle('gemini:depth', (_e, img) => gemini.generateDepthMap(getApiKey(), readConfig().imageModel, img));
ipcMain.handle('gemini:shape', (_e, img) => gemini.generateShape(getApiKey(), readConfig().textModel, img));

ipcMain.handle('file:save', async (e, { defaultName, filters, data }) => {
  const win = BrowserWindow.fromWebContents(e.sender);
  const { canceled, filePath } = await dialog.showSaveDialog(win, { defaultPath: defaultName, filters });
  if (canceled || !filePath) return null;
  const buf = typeof data === 'string' ? Buffer.from(data, 'utf8') : Buffer.from(data);
  fs.writeFileSync(filePath, buf);
  return filePath;
});

app.whenReady().then(() => {
  Menu.setApplicationMenu(null);
  createWindow();
  app.on('activate', () => { if (BrowserWindow.getAllWindows().length === 0) createWindow(); });
});
app.on('window-all-closed', () => { if (process.platform !== 'darwin') app.quit(); });
