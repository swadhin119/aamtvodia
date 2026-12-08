// NeoTube companion — an original, procedurally built chibi anime swordsman/swordswoman
// rendered with toon shading, sitting on the app's title bar. Fully recolourable,
// reacts to music, follows the cursor, performs sword skills with elemental particles,
// and can be swapped for any user-supplied .glb/.gltf/.vrm model.
import * as THREE from 'three';
import { GLTFLoader } from './vendor/GLTFLoader.js';

const neo = window.neo;
let S = (await neo.getSettings()).character;

// ---------------- renderer / camera ----------------
const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true, premultipliedAlpha: false });
renderer.setPixelRatio(Math.min(2, devicePixelRatio || 1));
renderer.setClearColor(0x000000, 0);
renderer.outputColorSpace = THREE.SRGBColorSpace;
document.body.appendChild(renderer.domElement);

const scene = new THREE.Scene();
// Layout from the main process:
//  tall    — body above the app window, legs hanging over the title bar; the window ends at the bar's bottom edge
//  compact — no room above (maximized etc.): the whole companion fits inside the 46px title bar
//  free    — detached, anywhere on screen
let layout = (await neo.charLayout()) || { mode: 'tall', seatPx: null };
const camera = new THREE.PerspectiveCamera(22, 1, 0.1, 50);
const camDist = 9.3;
function updateCamera() {
  const w = innerWidth, h = innerHeight;
  let viewH, centerY, tilt;
  if (layout.mode === 'compact') { viewH = 2.55; centerY = 1.05; tilt = 0; }
  else {
    const upp = 3.6 / (300 * (S.size || 1));           // world units per CSS pixel
    viewH = h * upp;
    const seatPx = layout.seatPx != null ? layout.seatPx : h * 0.86; // seat line, px from the top
    centerY = seatPx * upp - viewH / 2;
    tilt = 0.25;
  }
  camera.fov = THREE.MathUtils.radToDeg(2 * Math.atan((viewH / 2) / camDist));
  camera.aspect = w / h;
  camera.position.set(0, centerY + tilt, camDist); camera.lookAt(0, centerY, 0);
  camera.updateProjectionMatrix();
  document.body.classList.toggle('compact', layout.mode === 'compact');
}
function resize() {
  renderer.setSize(innerWidth, innerHeight, false); updateCamera();
}
addEventListener('resize', resize); resize();

scene.add(new THREE.HemisphereLight(0xffffff, 0x445066, 1.6));
const key = new THREE.DirectionalLight(0xffffff, 2.2); key.position.set(2, 4, 5); scene.add(key);
const rim = new THREE.DirectionalLight(0x00f0ff, 2.5); rim.position.set(-3, 2, -3); scene.add(rim);

// Toon ramp
const ramp = new THREE.DataTexture(new Uint8Array([90, 90, 90, 255, 170, 170, 170, 255, 255, 255, 255, 255]), 3, 1, THREE.RGBAFormat);
ramp.minFilter = ramp.magFilter = THREE.NearestFilter; ramp.needsUpdate = true;
const toon = (color, extra = {}) => new THREE.MeshToonMaterial({ color, gradientMap: ramp, ...extra });
const OUTLINE = new THREE.MeshBasicMaterial({ color: 0x0b0b16, side: THREE.BackSide });

// ---------------- helpers ----------------
const disposables = [];
function mesh(geo, mat, { outline = true, thick = 0.018 } = {}) {
  const m = new THREE.Mesh(geo, mat); disposables.push(geo, mat);
  if (outline) {
    const o = new THREE.Mesh(geo, OUTLINE);
    // inverted hull: expand along normals via scale about the centre
    geo.computeBoundingSphere(); const r = geo.boundingSphere.radius || 1;
    o.scale.setScalar(1 + thick / r); o.position.copy(geo.boundingSphere.center).multiplyScalar(-thick / r);
    m.add(o);
  }
  pickables.push(m);
  return m;
}
function canvasTex(w, h, draw, repeat) {
  const c = document.createElement('canvas'); c.width = w; c.height = h; draw(c.getContext('2d'), w, h);
  const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4;
  if (repeat) { t.wrapS = t.wrapT = THREE.RepeatWrapping; t.repeat.set(...repeat); }
  disposables.push(t); return t;
}
const shade = (hex, f) => { const c = new THREE.Color(hex); c.offsetHSL(0, 0, f); return '#' + c.getHexString(); };

// ---------------- textures ----------------
function patternTex(kind, a, b) {
  return canvasTex(256, 256, (g, W, H) => {
    g.fillStyle = a; g.fillRect(0, 0, W, H);
    const light = shade(a, 0.22), dark = shade(a, -0.25);
    if (kind === 'wave') {
      g.lineWidth = 5;
      for (let row = 0; row < 7; row++) for (let col = -1; col < 6; col++) {
        const x = col * 64 + (row % 2 ? 32 : 0), y = row * 40 + 30;
        for (let r = 30; r > 4; r -= 9) { g.beginPath(); g.arc(x, y, r, Math.PI, 0); g.strokeStyle = r % 2 ? light : '#ffffff'; g.stroke(); g.fillStyle = a; }
      }
    } else if (kind === 'flame') {
      g.fillStyle = b; g.fillRect(0, 0, W, H);
      for (let i = 0; i < 9; i++) {
        const x = i * 32; const grd = g.createLinearGradient(0, H, 0, H * 0.25);
        grd.addColorStop(0, '#ffe066'); grd.addColorStop(0.5, a); grd.addColorStop(1, a + '00');
        g.fillStyle = grd; g.beginPath(); g.moveTo(x - 20, H); g.quadraticCurveTo(x - 10, H * 0.6, x + 4, H * (0.2 + (i % 3) * 0.1)); g.quadraticCurveTo(x + 2, H * 0.62, x + 24, H); g.fill();
      }
    } else if (kind === 'checker') {
      const n = 8, s = W / n; for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) if ((x + y) % 2) { g.fillStyle = b; g.fillRect(x * s, y * s, s, s); }
    } else if (kind === 'hex') {
      g.strokeStyle = dark; g.lineWidth = 5;
      const r = 26, hgt = Math.sqrt(3) * r;
      for (let y = -1; y < 7; y++) for (let x = -1; x < 7; x++) {
        const cx = x * r * 1.5, cy = y * hgt + (x % 2 ? hgt / 2 : 0);
        g.beginPath(); for (let k = 0; k < 6; k++) { const an = Math.PI / 3 * k; g.lineTo(cx + r * Math.cos(an), cy + r * Math.sin(an)); } g.closePath(); g.stroke();
      }
    } else if (kind === 'sakura') {
      for (let i = 0; i < 26; i++) {
        const x = (i * 97) % W, y = (i * 61) % H, s = 9 + (i % 3) * 4;
        g.save(); g.translate(x, y); g.rotate(i);
        for (let k = 0; k < 5; k++) { g.rotate(Math.PI * 2 / 5); g.fillStyle = k % 2 ? '#ffffff' : light; g.beginPath(); g.ellipse(0, -s, s * 0.55, s, 0, 0, Math.PI * 2); g.fill(); }
        g.fillStyle = '#ffd34d'; g.beginPath(); g.arc(0, 0, 3, 0, 7); g.fill(); g.restore();
      }
    } else if (kind === 'bolt') {
      g.fillStyle = '#ffffff';
      for (let row = 0; row < 4; row++) { const y = row * 64 + 10; g.beginPath(); for (let x = 0; x <= W; x += 32) { g.lineTo(x, y); g.lineTo(x + 16, y + 26); } g.lineTo(W, y + 40); g.lineTo(0, y + 40); g.closePath(); g.fillStyle = row % 2 ? '#ffffff' : light; g.fill(); }
    }
  }, [2, 1]);
}
function eyeTex(color, mode) {
  return canvasTex(128, 128, (g) => {
    g.clearRect(0, 0, 128, 128);
    g.lineCap = 'round';
    if (mode === 'closed') { g.strokeStyle = '#1a1020'; g.lineWidth = 9; g.beginPath(); g.arc(64, 54, 36, 0.15 * Math.PI, 0.85 * Math.PI); g.stroke(); return; }
    if (mode === 'happy') { g.strokeStyle = '#1a1020'; g.lineWidth = 10; g.beginPath(); g.arc(64, 92, 38, 1.15 * Math.PI, 1.85 * Math.PI); g.stroke(); return; }
    g.fillStyle = '#ffffff'; g.beginPath(); g.ellipse(64, 70, 40, 50, 0, 0, Math.PI * 2); g.fill();
    const grd = g.createRadialGradient(64, 82, 4, 64, 72, 42); grd.addColorStop(0, shade(color, 0.25)); grd.addColorStop(0.6, color); grd.addColorStop(1, shade(color, -0.3));
    g.fillStyle = grd; g.beginPath(); g.ellipse(64, 74, 31, 43, 0, 0, Math.PI * 2); g.fill();
    g.fillStyle = shade(color, -0.42); g.beginPath(); g.ellipse(64, 70, 14, 22, 0, 0, Math.PI * 2); g.fill();
    g.fillStyle = '#fff'; g.beginPath(); g.ellipse(50, 54, 11, 14, -0.4, 0, Math.PI * 2); g.fill();
    g.globalAlpha = 0.8; g.beginPath(); g.arc(76, 92, 6, 0, 7); g.fill(); g.globalAlpha = 1;
    g.strokeStyle = '#1a1020'; g.lineWidth = 10; g.beginPath(); g.ellipse(64, 70, 42, 52, 0, 1.08 * Math.PI, 1.92 * Math.PI); g.stroke();
    g.lineWidth = 4; g.beginPath(); g.moveTo(104, 40); g.lineTo(118, 30); g.stroke();
  });
}
function mouthTex(mode) {
  return canvasTex(64, 64, (g) => {
    g.strokeStyle = '#3a1020'; g.lineWidth = 4; g.lineCap = 'round';
    if (mode === 'open' || mode === 'o') {
      g.fillStyle = '#7a1630'; g.beginPath(); mode === 'o' ? g.ellipse(32, 32, 9, 11, 0, 0, 7) : g.arc(32, 26, 14, 0, Math.PI); g.fill();
      g.fillStyle = '#ff8aa0'; g.beginPath(); g.ellipse(32, mode === 'o' ? 38 : 34, 7, 4, 0, 0, 7); g.fill();
    } else if (mode === 'flat') { g.beginPath(); g.moveTo(24, 32); g.lineTo(40, 32); g.stroke(); }
    else { g.beginPath(); g.arc(32, 22, 12, 0.2 * Math.PI, 0.8 * Math.PI); g.stroke(); }
  });
}
function softDot(color) {
  return canvasTex(64, 64, (g) => { const r = g.createRadialGradient(32, 32, 0, 32, 32, 32); r.addColorStop(0, '#ffffff'); r.addColorStop(0.25, color); r.addColorStop(1, color + '00'); g.fillStyle = r; g.fillRect(0, 0, 64, 64); });
}
function petalTex() { return canvasTex(64, 64, g => { g.fillStyle = '#ffc2dd'; g.beginPath(); g.ellipse(32, 32, 14, 26, 0.5, 0, 7); g.fill(); g.fillStyle = '#ff8fc0'; g.beginPath(); g.ellipse(32, 36, 5, 14, 0.5, 0, 7); g.fill(); }); }
function noteTex(color) { return canvasTex(64, 64, g => { g.fillStyle = color; g.font = 'bold 50px Segoe UI Symbol, sans-serif'; g.textAlign = 'center'; g.shadowColor = color; g.shadowBlur = 10; g.fillText('♪', 32, 50); }); }

// ---------------- character build ----------------
let pickables = [];
let rig = null;          // built-in model parts
let custom = null;       // { root, mixer }
const root = new THREE.Group(); root.scale.setScalar(1.2); scene.add(root);

function clearModel() {
  root.clear(); pickables = [];
  disposables.splice(0).forEach(d => d.dispose && d.dispose());
  rig = null; custom = null;
}

function build(c) {
  clearModel();
  const skin = toon(c.skin), hairM = toon(c.hair), outfitM = toon(c.outfit);
  const haoriTex = c.pattern === 'plain' ? null : patternTex(c.pattern, c.outfit2, c.outfit);
  const haoriM = toon(haoriTex ? 0xffffff : c.outfit2, { map: haoriTex, side: THREE.DoubleSide });
  const accentM = toon(c.outfit2);
  const R = {};
  const body = new THREE.Group(); root.add(body); R.body = body;

  // Torso & clothes
  const torso = mesh(new THREE.CylinderGeometry(0.2, 0.27, 0.62, 20), outfitM); torso.position.y = 0.38; body.add(torso); R.torso = torso;
  const collar = mesh(new THREE.TorusGeometry(0.14, 0.04, 8, 20), accentM, { outline: false }); collar.rotation.x = Math.PI / 2; collar.position.y = 0.69; body.add(collar);
  const haori = mesh(new THREE.CylinderGeometry(0.235, 0.36, 0.66, 28, 1, true, Math.PI * 0.12, Math.PI * 1.76), haoriM, { thick: 0.012 });
  haori.position.y = 0.36; body.add(haori);
  const belt = mesh(new THREE.CylinderGeometry(0.255, 0.265, 0.08, 20), toon('#f2f2f2'), { outline: false }); belt.position.y = 0.16; body.add(belt);
  // Legs (sitting: thighs forward, shins dangling)
  R.legs = [];
  for (const s of [-1, 1]) {
    const hip = new THREE.Group(); hip.position.set(0.12 * s, 0.06, 0.02); body.add(hip);
    const thigh = mesh(new THREE.CylinderGeometry(0.1, 0.11, 0.32, 12), outfitM); thigh.rotation.x = Math.PI / 2; thigh.position.z = 0.16; hip.add(thigh);
    const knee = new THREE.Group(); knee.position.set(0, 0, 0.32); hip.add(knee);
    const shin = mesh(new THREE.CylinderGeometry(0.08, 0.095, 0.34, 12), outfitM); shin.position.y = -0.17; knee.add(shin);
    const wrap = mesh(new THREE.CylinderGeometry(0.083, 0.083, 0.14, 12), toon('#f4f4f4'), { outline: false }); wrap.position.y = -0.26; knee.add(wrap);
    const foot = mesh(new THREE.SphereGeometry(0.085, 12, 10), toon(shade(c.outfit, -0.1))); foot.scale.set(1, 0.7, 1.5); foot.position.set(0, -0.36, 0.05); knee.add(foot);
    R.legs.push({ hip, knee, s });
  }
  // Arms with wide haori sleeves
  R.arms = [];
  for (const s of [-1, 1]) {
    const sh = new THREE.Group(); sh.position.set(0.27 * s, 0.62, 0); body.add(sh);
    const sleeve = mesh(new THREE.CylinderGeometry(0.09, 0.15, 0.36, 14, 1, true), haoriM, { thick: 0.01 }); sleeve.position.y = -0.18; sh.add(sleeve);
    const elbow = new THREE.Group(); elbow.position.y = -0.34; sh.add(elbow);
    const fore = mesh(new THREE.CylinderGeometry(0.055, 0.06, 0.18, 10), skin); fore.position.y = -0.08; elbow.add(fore);
    const hand = mesh(new THREE.SphereGeometry(0.07, 12, 10), skin); hand.position.y = -0.2; elbow.add(hand);
    sh.rotation.z = 0.25 * s; sh.rotation.x = -0.35; elbow.rotation.x = -0.6;
    R.arms.push({ sh, elbow, hand, s });
  }
  // Katana on the left hip + a drawable blade for skills
  const saya = new THREE.Group(); saya.position.set(-0.29, 0.2, 0.05); saya.rotation.set(0.25, 0, 1.25); body.add(saya); R.saya = saya;
  saya.add(mesh(new THREE.CylinderGeometry(0.03, 0.03, 0.78, 8), toon('#15131c')));
  const tsuba = mesh(new THREE.CylinderGeometry(0.07, 0.07, 0.02, 16), toon(c.blade), { outline: false }); tsuba.position.y = 0.4; saya.add(tsuba);
  const tsuka = mesh(new THREE.CylinderGeometry(0.026, 0.026, 0.22, 8), toon('#2b2b35')); tsuka.position.y = 0.52; saya.add(tsuka); R.tsuka = tsuka;
  const blade = new THREE.Group(); blade.visible = false; R.arms[1].hand.add(blade); R.blade = blade;
  const bladeMesh = new THREE.Mesh(new THREE.BoxGeometry(0.035, 0.85, 0.012), new THREE.MeshBasicMaterial({ color: c.blade })); bladeMesh.position.y = -0.5; blade.add(bladeMesh);
  const glow = new THREE.Sprite(new THREE.SpriteMaterial({ map: softDot(c.blade), blending: THREE.AdditiveBlending, depthWrite: false, transparent: true }));
  glow.scale.set(0.35, 1.2, 1); glow.position.y = -0.5; blade.add(glow);
  const hilt = mesh(new THREE.CylinderGeometry(0.026, 0.026, 0.2, 8), toon('#2b2b35')); hilt.position.y = 0.02; blade.add(hilt);
  blade.rotation.x = -Math.PI / 2; // blade points forward out of the fist
  disposables.push(bladeMesh.geometry, bladeMesh.material);

  // Head
  const neck = new THREE.Group(); neck.position.y = 0.72; body.add(neck); R.neck = neck;
  neck.add(mesh(new THREE.CylinderGeometry(0.06, 0.07, 0.1, 10), skin, { outline: false }));
  const head = new THREE.Group(); head.position.y = 0.06; neck.add(head); R.head = head;
  const HR = 0.42, HC = new THREE.Vector3(0, 0.4, 0);
  const skull = mesh(new THREE.SphereGeometry(HR, 32, 24), skin); skull.scale.set(1, 0.95, 0.92); skull.position.copy(HC); head.add(skull);
  // Face parts sit on the sphere surface
  const face = new THREE.Group(); face.position.copy(HC); head.add(face); R.face = face;
  const onFace = (obj, x, y, lift = 0.012) => { const z = 0.92 * Math.sqrt(Math.max(0, HR * HR - x * x - y * y)) + lift; obj.position.set(x, y, z); obj.rotation.y = Math.atan2(x, z) * 0.9; obj.rotation.x = -Math.atan2(y, z) * 0.6; face.add(obj); return obj; };
  R.eyeTex = { open: eyeTex(c.eyes, 'open'), closed: eyeTex(c.eyes, 'closed'), happy: eyeTex(c.eyes, 'happy') };
  R.eyes = [-1, 1].map(s => {
    const m = new THREE.Mesh(new THREE.PlaneGeometry(0.19, 0.22), new THREE.MeshBasicMaterial({ map: R.eyeTex.open, transparent: true, depthWrite: false }));
    disposables.push(m.geometry, m.material);
    onFace(m, 0.155 * s, -0.04, 0.02); if (s < 0) m.scale.x = -1; m.userData.base = m.position.clone(); return m;
  });
  R.mouthTex = { smile: mouthTex('smile'), open: mouthTex('open'), o: mouthTex('o'), flat: mouthTex('flat') };
  R.mouth = new THREE.Mesh(new THREE.PlaneGeometry(0.09, 0.09), new THREE.MeshBasicMaterial({ map: R.mouthTex.smile, transparent: true, depthWrite: false }));
  disposables.push(R.mouth.geometry, R.mouth.material); onFace(R.mouth, 0, -0.24, 0.02);
  const blushM = new THREE.MeshBasicMaterial({ map: softDot('#ff7a9a'), transparent: true, opacity: 0.55, depthWrite: false });
  for (const s of [-1, 1]) { const b = new THREE.Mesh(new THREE.PlaneGeometry(0.11, 0.06), blushM); onFace(b, 0.22 * s, -0.17, 0.016); }
  for (const s of [-1, 1]) { const br = mesh(new THREE.BoxGeometry(0.1, 0.018, 0.01), toon(shade(c.hair, -0.15)), { outline: false }); onFace(br, 0.155 * s, 0.11, 0.022); br.rotation.z = -0.12 * s; }

  // Hair
  const hairG = new THREE.Group(); hairG.position.copy(HC); head.add(hairG); R.hair = hairG;
  const cap = mesh(new THREE.SphereGeometry(HR + 0.035, 32, 16, 0, Math.PI * 2, 0, Math.PI * 0.37), hairM); cap.scale.set(1, 0.98, 0.95); hairG.add(cap);
  const back = mesh(new THREE.SphereGeometry(HR + 0.03, 32, 16, Math.PI * 0.92, Math.PI * 1.16, 0, Math.PI * 0.78), hairM); back.scale.set(1, 0.98, 0.95); hairG.add(back);
  const spike = (len, rad, pos, rot) => { const m = mesh(new THREE.ConeGeometry(rad, len, 8), hairM, { thick: 0.012 }); m.position.copy(pos); m.rotation.set(...rot); hairG.add(m); return m; };
  // fringe (bangs)
  for (let i = -2; i <= 2; i++) spike(0.22 - Math.abs(i) * 0.01, 0.085, new THREE.Vector3(i * 0.1, 0.2 - Math.abs(i) * 0.02, 0.37 - Math.abs(i) * 0.05), [Math.PI + 0.5, 0, i * 0.25]);
  const style = c.hairStyle || 'spiky';
  if (style === 'spiky' || style === 'flame') {
    const up = style === 'flame';
    for (let i = 0; i < 9; i++) {
      const a = -Math.PI * 0.85 + i * (Math.PI * 1.7 / 8);
      const dir = new THREE.Vector3(Math.sin(a) * 0.9, up ? 0.9 : 0.45, -Math.cos(a) * 0.7).normalize();
      const p = dir.clone().multiplyScalar(HR * 0.95);
      const m = spike(up ? 0.42 : 0.36, 0.11, p, [0, 0, 0]); m.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), dir);
      m.position.add(dir.clone().multiplyScalar(0.12));
      if (up) { const tip = spike(0.2, 0.06, m.position.clone().add(dir.clone().multiplyScalar(0.2)), [0, 0, 0]); tip.quaternion.copy(m.quaternion); tip.material = toon(c.outfit2); }
    }
  } else if (style === 'long') {
    const lg = mesh(new THREE.CylinderGeometry(0.34, 0.26, 0.75, 20, 1, true, Math.PI * 0.25, Math.PI * 1.5), toon(c.hair, { side: THREE.DoubleSide })); lg.position.set(0, -0.35, -0.04); hairG.add(lg);
    for (const s of [-1, 1]) spike(0.55, 0.09, new THREE.Vector3(0.33 * s, -0.25, 0.12), [Math.PI, 0, -0.1 * s]);
  } else if (style === 'twin') {
    for (const s of [-1, 1]) {
      const tail = mesh(new THREE.ConeGeometry(0.15, 0.8, 12), hairM); tail.position.set(0.5 * s, -0.25, -0.12); tail.rotation.set(Math.PI, 0, -0.35 * s); hairG.add(tail);
      const tie = mesh(new THREE.SphereGeometry(0.07, 10, 8), toon(c.outfit2)); tie.position.set(0.42 * s, 0.1, -0.12); hairG.add(tie);
      R['tail' + s] = tail;
    }
  } else if (style === 'bob') {
    const bob = mesh(new THREE.SphereGeometry(HR + 0.06, 32, 16, Math.PI * 0.72, Math.PI * 1.56, Math.PI * 0.2, Math.PI * 0.5), hairM); bob.scale.set(1.04, 1.05, 0.98); hairG.add(bob);
    for (const s of [-1, 1]) spike(0.34, 0.1, new THREE.Vector3(0.36 * s, -0.12, 0.16), [Math.PI, 0, -0.18 * s]);
  }

  // Accessory
  const acc = c.accessory;
  if (acc === 'mask') {
    const maskTex = canvasTex(128, 128, g => {
      g.fillStyle = '#fbfbff'; g.fillRect(0, 0, 128, 128); g.strokeStyle = '#d4223a'; g.lineWidth = 6; g.lineCap = 'round';
      g.beginPath(); g.moveTo(30, 52); g.quadraticCurveTo(44, 40, 54, 58); g.moveTo(98, 52); g.quadraticCurveTo(84, 40, 74, 58); g.stroke();
      g.fillStyle = '#d4223a'; g.beginPath(); g.arc(64, 30, 7, 0, 7); g.fill(); g.lineWidth = 4; g.beginPath(); g.moveTo(54, 92); g.quadraticCurveTo(64, 100, 74, 92); g.stroke();
    });
    const mask = new THREE.Group(); mask.position.set(0.34, 0.12, 0.12); mask.rotation.set(0, 1.0, 0.25); hairG.add(mask);
    const mm = mesh(new THREE.SphereGeometry(0.16, 20, 14), toon(0xffffff, { map: maskTex })); mm.scale.set(1, 1.05, 0.45); mask.add(mm);
    for (const s of [-1, 1]) { const ear = mesh(new THREE.ConeGeometry(0.05, 0.12, 6), toon('#fbfbff')); ear.position.set(0.09 * s, 0.17, 0); ear.rotation.z = -0.3 * s; mask.add(ear); }
  } else if (acc === 'headband') {
    const hb = mesh(new THREE.TorusGeometry(HR + 0.045, 0.035, 8, 40), accentM, { outline: false }); hb.rotation.x = Math.PI / 2 + 0.2; hb.position.y = 0.14; hb.scale.set(1, 0.95, 1); hairG.add(hb);
    for (const s of [-1, 1]) { const t = mesh(new THREE.BoxGeometry(0.06, 0.32, 0.015), accentM, { outline: false }); t.position.set(0.06 * s, -0.02, -0.46); t.rotation.set(0.3, 0, 0.3 * s); hairG.add(t); R['band' + s] = t; }
  } else if (acc === 'ribbon') {
    for (const s of [-1, 1]) { const w = mesh(new THREE.ConeGeometry(0.12, 0.24, 4), accentM); w.position.set(0.13 * s, 0.32, -0.3); w.rotation.set(0, 0, Math.PI / 2 * s); w.scale.z = 0.4; hairG.add(w); }
    const knot = mesh(new THREE.SphereGeometry(0.05, 8, 8), accentM); knot.position.set(0, 0.32, -0.32); hairG.add(knot);
  } else if (acc === 'ears') {
    for (const s of [-1, 1]) {
      const e = mesh(new THREE.ConeGeometry(0.12, 0.24, 4), hairM); e.position.set(0.25 * s, 0.4, -0.02); e.rotation.set(0, Math.PI / 4, -0.35 * s); hairG.add(e);
      const inner = new THREE.Mesh(new THREE.ConeGeometry(0.07, 0.15, 4), toon('#ffb3c8')); inner.position.set(0, -0.03, 0.04); e.add(inner); R['ear' + s] = e;
    }
  } else if (acc === 'horns') {
    for (const s of [-1, 1]) {
      const h = mesh(new THREE.ConeGeometry(0.055, 0.28, 10), toon('#f3ead6')); h.position.set(0.2 * s, 0.42, 0.08); h.rotation.set(-0.2, 0, -0.35 * s); hairG.add(h);
      const tip = new THREE.Mesh(new THREE.ConeGeometry(0.03, 0.1, 8), toon(c.outfit2)); tip.position.y = 0.1; h.add(tip);
    }
  }

  // Seat shadow / glow line on the title bar
  const seatGlow = new THREE.Sprite(new THREE.SpriteMaterial({ map: softDot(c.outfit2), transparent: true, opacity: 0.6, depthWrite: false, blending: THREE.AdditiveBlending }));
  seatGlow.scale.set(1.3, 0.18, 1); seatGlow.position.set(0, -0.02, 0.1); root.add(seatGlow); R.seatGlow = seatGlow;

  rim.color.set(c.outfit2);
  document.body.style.setProperty('--c', c.outfit2);
  rig = R;
  setupParticles(c);
}

// ---------------- custom model ----------------
async function loadCustom(path) {
  clearModel();
  const buf = await neo.readModel(path);
  if (!buf) { say('Could not read that model file 😢'); build(S); return; }
  const ab = buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.byteLength);
  new GLTFLoader().parse(ab, '', gltf => {
    const model = gltf.scene || gltf.scenes[0];
    const box = new THREE.Box3().setFromObject(model); const size = box.getSize(new THREE.Vector3());
    const scale = 2.0 / Math.max(0.001, size.y);
    model.scale.setScalar(scale);
    const b2 = new THREE.Box3().setFromObject(model); const ctr = b2.getCenter(new THREE.Vector3());
    model.position.x -= ctr.x; model.position.z -= ctr.z; model.position.y -= b2.min.y + 0.38;
    if (/\.vrm$/i.test(path)) model.rotation.y = Math.PI;
    model.traverse(o => { if (o.isMesh) { pickables.push(o); o.frustumCulled = false; } });
    const holder = new THREE.Group(); holder.add(model); root.add(holder);
    let mixer = null;
    if (gltf.animations && gltf.animations.length) { mixer = new THREE.AnimationMixer(model); mixer.clipAction(gltf.animations[0]).play(); }
    custom = { root: holder, model, mixer };
    setupParticles(S);
    say('New look loaded! ✨');
  }, err => { console.error(err); say('That model failed to load'); build(S); });
}

// ---------------- particles ----------------
let parts = [], partGroup = new THREE.Group(); scene.add(partGroup);
let elemMat = null, noteMat = null;
function setupParticles(c) {
  partGroup.clear(); parts = [];
  const col = { water: '#3fc8ff', flame: '#ff6a1a', thunder: '#ffe14d', mist: '#e6ecff', sakura: '#ff9cc8' }[c.element] || c.blade;
  elemMat = new THREE.SpriteMaterial({ map: c.element === 'sakura' ? petalTex() : softDot(col), transparent: true, depthWrite: false, blending: c.element === 'sakura' ? THREE.NormalBlending : THREE.AdditiveBlending });
  noteMat = new THREE.SpriteMaterial({ map: noteTex(c.outfit2 || '#00f0ff'), transparent: true, depthWrite: false });
}
function emit(n, origin, kind = 'elem') {
  for (let i = 0; i < n; i++) {
    const sp = new THREE.Sprite((kind === 'note' ? noteMat : elemMat).clone());
    sp.position.copy(origin);
    const a = Math.random() * Math.PI * 2, el = S.element;
    const v = kind === 'note' ? new THREE.Vector3((Math.random() - 0.5) * 0.4, 0.5 + Math.random() * 0.3, 0)
      : el === 'flame' ? new THREE.Vector3(Math.cos(a) * 0.6, 0.8 + Math.random(), Math.sin(a) * 0.3)
      : el === 'sakura' ? new THREE.Vector3(Math.cos(a) * 0.9, Math.random() * 0.6, Math.sin(a) * 0.4)
      : el === 'mist' ? new THREE.Vector3(Math.cos(a) * 0.5, Math.random() * 0.3, Math.sin(a) * 0.5)
      : new THREE.Vector3(Math.cos(a) * 1.4, Math.sin(a) * 1.4, Math.random() * 0.4);
    const s = kind === 'note' ? 0.22 : el === 'mist' ? 0.4 : el === 'sakura' ? 0.12 : 0.14 + Math.random() * 0.1;
    sp.scale.setScalar(s);
    parts.push({ sp, v, life: 0, max: kind === 'note' ? 1.6 : 0.9 + Math.random() * 0.6, s, kind, spin: (Math.random() - 0.5) * 6 });
    partGroup.add(sp);
  }
}
function updateParticles(dt) {
  for (const p of parts) {
    p.life += dt; const k = p.life / p.max;
    p.sp.position.addScaledVector(p.v, dt);
    if (p.kind !== 'note') { if (S.element === 'sakura') { p.v.y -= dt * 0.8; p.sp.material.rotation += p.spin * dt; } else p.v.multiplyScalar(1 - dt * 1.8); }
    else p.sp.position.x += Math.sin(p.life * 5) * dt * 0.2;
    p.sp.material.opacity = Math.max(0, 1 - k);
    if (S.element === 'mist' && p.kind !== 'note') p.sp.scale.setScalar(p.s * (1 + k * 2));
  }
  parts = parts.filter(p => { if (p.life < p.max) return true; partGroup.remove(p.sp); p.sp.material.dispose(); return false; });
}

// ---------------- speech bubble ----------------
const bubble = document.getElementById('bubble'); let bubbleT;
function say(text, ms = 3800) {
  if (!S.speech || !text) return;
  if (layout.mode === 'compact') { neo.charBubble(text); talkUntil = performance.now() + Math.min(ms, 1800); return; }
  bubble.textContent = text; bubble.classList.add('show');
  clearTimeout(bubbleT); bubbleT = setTimeout(() => bubble.classList.remove('show'), ms);
  talkUntil = performance.now() + Math.min(ms, 1800);
}
const IDLE_LINES = [
  'Ready to slay some videos! ⚔', 'Try the piano (Ctrl+P) — I\'ll show you which keys to press 🎹', 'Drink some water~ 💧',
  'Ctrl+K to search anything!', 'Drag me along the bar if I\'m in the way 😅', 'Click me for a sword skill!', 'Focus mode hides Shorts — stay strong 💪',
  'Need sleep? Set the sleep timer 🌙', 'Bass Boost in Audio FX hits different 🔊'
];

// ---------------- state & animation ----------------
let action = null; // { name, t, dur }
let audio = { beat: false, energy: 0, playing: false };
let playing = false, pausedSince = performance.now(), sleeping = false;
let cursor = { x: 0, y: 0 }, hover = false;
let bounce = 0, nod = 0, nextBlink = 2, blinkT = -1, talkUntil = 0, noteCooldown = 0, yaw = 0, lastIdleLine = performance.now();
const clock = new THREE.Clock();

function setAction(name) {
  if (name === 'turn') { yaw += Math.PI / 2; return; }
  if (name === 'idle') { return; }
  if (name === 'listen') { sleeping = false; if (S.reactMusic && Math.random() < 0.35) say(['Ooh I love this one 🎶', 'Vibing~', 'Turn it up! 🔊'][Math.floor(Math.random() * 3)]); return; }
  if (name === 'sleep') { sleeping = true; say('Zzz… 💤', 3000); return; }
  sleeping = false;
  const dur = { slash: 1.7, wave: 1.8, dance: 4, cheer: 1.6 }[name] || 1.5;
  action = { name, t: 0, dur };
  if (name === 'slash') say({ water: 'Water Form — Ripple Cut! 🌊', flame: 'Flame Form — Rising Blaze! 🔥', thunder: 'Thunder Form — Flash Step! ⚡', mist: 'Mist Form — Veil Slash! 🌫', sakura: 'Sakura Form — Petal Storm! 🌸' }[S.element], 2200);
  if (name === 'wave') say(['Hi hi! 👋', 'Yo! Nice to see you!', 'Hello, senpai~'][Math.floor(Math.random() * 3)], 2200);
  if (name === 'cheer') say('Yatta! ✨', 1800);
  if (name === 'dance') say('Let\'s dance! 💃', 2000);
}

function setEyes(mode) { if (!rig) return; rig.eyes.forEach(e => { if (e.material.map !== rig.eyeTex[mode]) { e.material.map = rig.eyeTex[mode]; e.material.needsUpdate = true; } }); }
function setMouth(mode) { if (!rig) return; if (rig.mouth.material.map !== rig.mouthTex[mode]) { rig.mouth.material.map = rig.mouthTex[mode]; rig.mouth.material.needsUpdate = true; } }
const ease = t => t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2;

function animate() {
  requestAnimationFrame(animate);
  const dt = Math.min(0.05, clock.getDelta());
  const sp = S.animSpeed || 1;
  const t = clock.elapsedTime * sp;
  const now = performance.now();
  if (audio.beat && S.reactMusic && playing) { bounce = 1; nod = 1; if (noteCooldown <= 0 && Math.random() < 0.25) { emit(1, new THREE.Vector3((Math.random() - 0.5) * 0.8, 1.8, 0.2), 'note'); noteCooldown = 0.6; } }
  audio.beat = false;
  bounce *= Math.pow(0.02, dt); nod *= Math.pow(0.04, dt); noteCooldown -= dt;
  if (!playing && !sleeping && now - pausedSince > 90000) setAction('sleep');
  if (S.speech && !sleeping && now - lastIdleLine > 75000) { lastIdleLine = now; say(IDLE_LINES[Math.floor(Math.random() * IDLE_LINES.length)], 4500); }

  const groove = S.reactMusic && playing ? 0.4 + audio.energy : 0;
  root.rotation.y += ((yaw + (S.followCursor ? THREE.MathUtils.clamp(cursor.x * 0.2, -0.15, 0.15) : 0)) - root.rotation.y) * Math.min(1, dt * 6);

  if (custom) {
    custom.mixer && custom.mixer.update(dt * sp);
    const s = 1 + bounce * 0.05 + Math.sin(t * 2) * 0.01;
    custom.root.scale.set(1 / Math.sqrt(s), s, 1 / Math.sqrt(s));
    custom.root.position.y = Math.abs(Math.sin(t * 4)) * 0.05 * groove;
    custom.root.rotation.z = Math.sin(t * 2) * 0.04 * (groove ? 1.5 : 0.5);
    if (action) { action.t += dt * sp; const k = action.t / action.dur; custom.root.rotation.y = k * Math.PI * 2; custom.root.position.y += Math.sin(k * Math.PI) * 0.3; if (action.name === 'slash' && Math.random() < 0.5) emit(2, new THREE.Vector3(0, 0.8, 0.2)); if (k >= 1) { custom.root.rotation.y = 0; action = null; } }
    updateParticles(dt); renderer.render(scene, camera); return;
  }
  if (!rig) { renderer.render(scene, camera); return; }
  const R = rig;

  // breathing + groove
  const breathe = Math.sin(t * 2.2) * 0.012;
  R.body.position.y = bounce * 0.05 + (groove ? Math.abs(Math.sin(t * 4.2)) * 0.03 * groove : 0);
  R.body.rotation.z = Math.sin(t * (groove ? 2.1 : 0.9)) * (groove ? 0.06 : 0.02);
  R.torso.scale.set(1 + breathe, 1 - breathe, 1 + breathe);

  // head: follow cursor, nod on beat, sleepy tilt
  let hx = S.followCursor ? THREE.MathUtils.clamp(cursor.y * 0.5, -0.18, 0.3) : 0;
  let hy = S.followCursor ? THREE.MathUtils.clamp(cursor.x * 0.8, -0.38, 0.38) : 0;
  let hz = Math.sin(t * 1.3) * 0.04;
  if (sleeping) { hx = 0.35; hy = 0; hz = 0.3 + Math.sin(t) * 0.03; }
  hx += nod * 0.12;
  R.head.rotation.x += (hx - R.head.rotation.x) * Math.min(1, dt * 8);
  R.head.rotation.y += (hy - R.head.rotation.y) * Math.min(1, dt * 8);
  R.head.rotation.z += (hz - R.head.rotation.z) * Math.min(1, dt * 5);
  R.eyes.forEach(e => { e.position.x = e.userData.base.x + (S.followCursor ? THREE.MathUtils.clamp(cursor.x * 0.015, -0.012, 0.012) : 0); });

  // legs swing
  R.legs.forEach(({ knee, s }) => { const sw = groove ? 0.45 : 0.18; knee.rotation.x = Math.sin(t * (groove ? 5 : 2.2) + (s > 0 ? Math.PI : 0)) * sw + 0.05; });

  // hair / accessory physics-ish sway
  if (R['tail-1']) { R['tail-1'].rotation.z = 0.35 + Math.sin(t * 3) * 0.08 + bounce * 0.15; R['tail1'].rotation.z = -0.35 - Math.sin(t * 3) * 0.08 - bounce * 0.15; }
  if (R['band-1']) { R['band-1'].rotation.x = 0.3 + Math.sin(t * 4) * 0.15; R['band1'].rotation.x = 0.3 + Math.sin(t * 4 + 1) * 0.15; }
  if (R['ear-1']) { const tw = Math.sin(t * 7) > 0.97 ? 0.3 : 0; R['ear-1'].rotation.z = 0.35 + tw; R['ear1'].rotation.z = -0.35 - tw; }

  // default arm pose
  const [L, Rr] = R.arms;
  let la = { x: -0.35, z: -0.25, e: -0.6 }, ra = { x: -0.35, z: 0.25, e: -0.6 };
  if (groove && !action) { la = { x: -0.5 + Math.sin(t * 4.2) * 0.25, z: -0.3, e: -0.9 }; ra = { x: -0.5 - Math.sin(t * 4.2) * 0.25, z: 0.3, e: -0.9 }; }
  R.blade.visible = false; R.tsuka.visible = true;

  // actions
  let eyes = 'open', mouth = 'smile';
  if (action) {
    action.t += dt * sp; const k = Math.min(1, action.t / action.dur);
    if (action.name === 'wave') { ra = { x: -0.2, z: 2.6, e: -0.4 + Math.sin(action.t * 14) * 0.5 }; eyes = 'happy'; mouth = 'open'; }
    else if (action.name === 'cheer') { const j = Math.sin(k * Math.PI); R.body.position.y += j * 0.25; la = { x: -0.2, z: -2.7, e: -0.2 }; ra = { x: -0.2, z: 2.7, e: -0.2 }; eyes = 'happy'; mouth = 'open'; if (Math.random() < 0.4) emit(1, new THREE.Vector3((Math.random() - .5), 1.6, 0.2)); }
    else if (action.name === 'dance') { const b = Math.sin(action.t * 9); R.body.rotation.z = b * 0.15; R.body.position.y += Math.abs(b) * 0.08; la = { x: -1.2 - b * 0.6, z: -1.2, e: -1.2 }; ra = { x: -1.2 + b * 0.6, z: 1.2, e: -1.2 }; R.head.rotation.z = b * 0.2; eyes = 'happy'; mouth = action.t % 0.6 < 0.3 ? 'o' : 'open'; if (Math.random() < 0.08) emit(1, new THREE.Vector3((Math.random() - .5) * .8, 1.7, .2), 'note'); }
    else if (action.name === 'slash') {
      R.blade.visible = k > 0.15; R.tsuka.visible = k <= 0.15;
      if (k < 0.15) { ra = { x: -0.6, z: -0.6, e: -1.4 }; }
      else if (k < 0.45) { const q = ease((k - 0.15) / 0.3); ra = { x: -0.4 - q * 2.4, z: 0.6 + q * 1.6, e: -0.2 }; R.body.rotation.y = -q * 0.4; mouth = 'flat'; }
      else if (k < 0.7) { const q = ease((k - 0.45) / 0.25); ra = { x: -2.8 + q * 2.6, z: 2.2 - q * 2.8, e: -0.1 }; R.body.rotation.y = -0.4 + q * 1.2; mouth = 'open';
        const hp = new THREE.Vector3(); R.arms[1].hand.getWorldPosition(hp); emit(4, hp.add(new THREE.Vector3(0, 0, 0.3))); }
      else { const q = ease((k - 0.7) / 0.3); ra = { x: -0.2 - (1 - q) * 0.2, z: -0.6 * (1 - q) + 0.25 * q, e: -0.6 * q }; R.body.rotation.y = 0.8 * (1 - q); eyes = q < 0.5 ? 'happy' : 'open'; }
    }
    if (k >= 1) { action = null; R.body.rotation.y = 0; }
  } else { R.body.rotation.y += (0 - R.body.rotation.y) * Math.min(1, dt * 5); }
  const lerpArm = (arm, p) => { arm.sh.rotation.x += (p.x - arm.sh.rotation.x) * Math.min(1, dt * 12); arm.sh.rotation.z += (p.z - arm.sh.rotation.z) * Math.min(1, dt * 12); arm.elbow.rotation.x += (p.e - arm.elbow.rotation.x) * Math.min(1, dt * 12); };
  lerpArm(L, la); lerpArm(Rr, ra);

  // face
  if (sleeping) { eyes = 'closed'; mouth = 'o'; if (Math.random() < dt * 0.8) emit(1, new THREE.Vector3(0.3, 1.9, 0.2), 'note'); }
  else if (hover && !action) { eyes = 'happy'; }
  nextBlink -= dt;
  if (nextBlink <= 0 && blinkT < 0) { blinkT = 0; }
  if (blinkT >= 0) { blinkT += dt; if (eyes === 'open') eyes = 'closed'; if (blinkT > 0.12) { blinkT = -1; nextBlink = 2 + Math.random() * 4; } }
  if (now < talkUntil && !action && !sleeping) mouth = Math.floor(now / 120) % 2 ? 'open' : 'smile';
  else if (playing && S.reactMusic && audio.energy > 0.25 && !action && !sleeping) mouth = Math.floor(now / 200) % 3 === 0 ? 'o' : 'smile';
  setEyes(eyes); setMouth(mouth);
  R.seatGlow.material.opacity = 0.35 + bounce * 0.5 + (groove ? 0.2 : 0);

  updateParticles(dt);
  renderer.render(scene, camera);
}

// ---------------- input: hover, click, drag ----------------
const ray = new THREE.Raycaster(), ndc = new THREE.Vector2();
let down = null, lastHover = false;
function overCharacter(e) {
  ndc.set((e.clientX / innerWidth) * 2 - 1, -(e.clientY / innerHeight) * 2 + 1);
  ray.setFromCamera(ndc, camera);
  return ray.intersectObjects(pickables, false).length > 0;
}
addEventListener('mousemove', e => {
  if (down) { if (Math.abs(e.screenX - down.x) + Math.abs(e.screenY - down.y) > 3) { down.moved = true; neo.charDrag('move'); } return; }
  hover = overCharacter(e);
  if (hover !== lastHover) { lastHover = hover; neo.charHover(hover); document.body.style.cursor = hover ? 'grab' : ''; }
});
addEventListener('mouseleave', () => { if (!down && lastHover) { lastHover = hover = false; neo.charHover(false); } });
addEventListener('mousedown', e => { if (!hover) return; down = { x: e.screenX, y: e.screenY, moved: false }; neo.charDrag('start'); document.body.style.cursor = 'grabbing'; });
addEventListener('mouseup', () => {
  if (!down) return; const moved = down.moved; down = null; neo.charDrag('end'); document.body.style.cursor = hover ? 'grab' : '';
  if (!moved) { sleeping = false; setAction(['slash', 'wave', 'cheer', 'slash', 'dance'][Math.floor(Math.random() * 5)]); }
});
addEventListener('dblclick', () => setAction('slash'));

// ---------------- IPC ----------------
neo.on('char-settings', c => { const rebuild = JSON.stringify({ ...c, size: 0, xPercent: 0, attach: 0 }) !== JSON.stringify({ ...S, size: 0, xPercent: 0, attach: 0 }); S = c; updateCamera(); if (rebuild) apply(); });
neo.on('audio', f => { audio.energy = audio.energy * 0.7 + f.energy * 0.3; if (f.beat) audio.beat = true; });
neo.on('player', p => { const was = playing; playing = !p.paused; if (!playing && was) pausedSince = performance.now(); if (playing) sleeping = false; });
neo.on('say', t => say(t));
neo.on('action', a => setAction(a));
neo.on('cursor', c => { cursor = c; });
neo.on('layout', l => { layout = l; bubble.classList.remove('show'); resize(); });

let lastModelKey = null;
function apply() {
  if (S.customModel) { if (lastModelKey !== S.customModel) { lastModelKey = S.customModel; loadCustom(S.customModel); } return; }
  lastModelKey = null; build(S);
}
apply();
animate();
setTimeout(() => say('Konnichiwa! I\'m your NeoTube companion ✨ Click me!', 4500), 1200);
