// Copies the three.js files the renderer needs into renderer/vendor/three,
// so the packaged app does not depend on node_modules (electron-builder
// strips "examples" folders from dependencies).
const fs = require('fs');
const path = require('path');

const src = path.join(__dirname, '..', 'node_modules', 'three');
const dst = path.join(__dirname, '..', 'renderer', 'vendor', 'three');
const files = [
  'build/three.module.js',
  'build/three.core.js',
  'examples/jsm/controls/OrbitControls.js',
  'examples/jsm/environments/RoomEnvironment.js',
  'examples/jsm/exporters/GLTFExporter.js',
  'examples/jsm/exporters/OBJExporter.js',
  'examples/jsm/exporters/STLExporter.js',
  'LICENSE'
];
fs.rmSync(dst, { recursive: true, force: true });
for (const f of files) {
  const out = path.join(dst, f.replace('examples/jsm/', 'addons/'));
  fs.mkdirSync(path.dirname(out), { recursive: true });
  fs.copyFileSync(path.join(src, f), out);
}
console.log(`three.js vendored → ${path.relative(process.cwd(), dst)}`);
