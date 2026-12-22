const { app, BrowserWindow, ipcMain, dialog, safeStorage, shell, Menu } = require('electron');
const path = require('path');
const fs = require('fs');
const gemini = require('./src/gemini');

// Defaults only; if Google retires a model the app auto-switches (see src/gemini.js).
const DEFAULTS = { textModel: 'gemini-3.5-flash-lite', imageModel: 'gemini-3.1-flash-image' };
const RETIRED = ['gemini-2.5-flash', 'gemini-2.5-flash-image'];
const configFile = () => path.join(app.getPath('userData'), 'config.json');

function readConfig() {
  let cfg;
  try { cfg = { ...DEFAULTS, ...JSON.parse(fs.readFileSync(configFile(), 'utf8')) }; }
  catch { cfg = { ...DEFAULTS }; }
  if (RETIRED.includes(cfg.textModel)) cfg.textModel = DEFAULTS.textModel;
  if (RETIRED.includes(cfg.imageModel)) cfg.imageModel = DEFAULTS.imageModel;
  return cfg;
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
  delete cfg.imageBlockedUntil; // re-try the image model after settings are saved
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

// Remember a model the app had to switch to, so the next call uses it directly.
function remember(field, { result, model }) {
  const cfg = readConfig();
  const switched = cfg[field] !== model;
  if (switched) { cfg[field] = model; writeConfig(cfg); }
  return { ...result, model, switched };
}
// Turn API errors into short, actionable messages for the UI.
const friendly = (fn) => async (...args) => {
  try { return await fn(...args); } catch (e) { throw gemini.friendlyError(e); }
};

// Depth: try the image model; if it has no quota (free tier), fall back to a
// depth grid from the free text model and skip the image model for 12h.
ipcMain.handle('gemini:depth', friendly(async (_e, { img, cols, rows }) => {
  const key = getApiKey();
  const cfg = readConfig();
  let reason = null;
  if (!cfg.imageBlockedUntil || Date.now() > cfg.imageBlockedUntil) {
    try {
      return { kind: 'image', ...remember('imageModel', await gemini.generateDepthMap(key, cfg.imageModel, img)) };
    } catch (e) {
      if (!gemini.isQuota(e)) throw e;
      const c = readConfig(); c.imageBlockedUntil = Date.now() + 12 * 3600e3; writeConfig(c);
      reason = gemini.friendlyError(e).message;
    }
  } else {
    reason = 'Image model ka free quota nahi hai';
  }
  const out = remember('textModel', await gemini.generateDepthGrid(key, readConfig().textModel, img, cols, rows));
  return { kind: 'grid', reason, ...out };
}));
ipcMain.handle('gemini:shape', friendly(async (_e, img) =>
  remember('textModel', await gemini.generateShape(getApiKey(), readConfig().textModel, img))));
ipcMain.handle('gemini:models', () => gemini.detectModels(getApiKey()));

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
