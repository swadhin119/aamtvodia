'use strict';
// Downloads the official Windows builds of PPSSPP and PCSX2 that ship inside the installer.
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { execFileSync } = require('child_process');
const { path7za } = require('7zip-bin');

const ENGINES = [
  {
    name: 'ppsspp', version: '1.20.3', exe: 'PPSSPPWindows64.exe', file: 'ppsspp.zip',
    url: 'https://github.com/hrydgard/ppsspp/releases/download/v1.20.3/PPSSPP-v1.20.3-Windows-x64.zip',
    sha256: '4748c8f24f4e8b31e2b4371812eb65434b1aa45228be28d35f895e6e7581180d',
  },
  {
    name: 'pcsx2', version: '2.4.0', exe: 'pcsx2-qt.exe', file: 'pcsx2.7z',
    url: 'https://github.com/PCSX2/pcsx2/releases/download/v2.4.0/pcsx2-v2.4.0-windows-x64-Qt.7z',
    sha256: '0e62e7ebc8c96e9a98573c83950086ac83d6364cf4cfc5643a30ace0d048730d',
  },
];

const root = path.join(__dirname, '..', 'vendor');

async function fetchEngine(e) {
  const dir = path.join(root, 'win', e.name);
  const stamp = path.join(dir, 'VERSION');
  if (fs.existsSync(stamp) && fs.readFileSync(stamp, 'utf8') === e.version) return console.log(`${e.name} ${e.version} is ready`);
  console.log(`Downloading ${e.name} ${e.version}`);
  const res = await fetch(e.url);
  if (!res.ok) throw new Error(`${e.url}: HTTP ${res.status}`);
  const data = Buffer.from(await res.arrayBuffer());
  const sum = crypto.createHash('sha256').update(data).digest('hex');
  if (sum !== e.sha256) throw new Error(`${e.name}: checksum mismatch, got ${sum}`);
  const archive = path.join(root, e.file);
  fs.mkdirSync(root, { recursive: true });
  fs.writeFileSync(archive, data);
  fs.rmSync(dir, { recursive: true, force: true });
  if (process.platform !== 'win32') fs.chmodSync(path7za, 0o755);
  execFileSync(path7za, ['x', '-y', `-o${dir}`, archive], { stdio: ['ignore', 'ignore', 'inherit'] });
  fs.rmSync(archive);
  if (!fs.existsSync(path.join(dir, e.exe))) throw new Error(`${e.name}: ${e.exe} is missing from the download`);
  fs.writeFileSync(stamp, e.version);
}

Promise.all(ENGINES.map(fetchEngine)).catch((err) => { console.error(err.message); process.exitCode = 1; });
