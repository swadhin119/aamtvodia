import * as THREE from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';
import { GLTFExporter } from 'three/addons/exporters/GLTFExporter.js';
import { OBJExporter } from 'three/addons/exporters/OBJExporter.js';
import { STLExporter } from 'three/addons/exporters/STLExporter.js';
import { buildReliefGeometry, buildShapeGroup, estimateDepthLocally, depthFromGrid } from './mesh.js';

const $ = (s) => document.querySelector(s);
const state = { mode: 'relief', photo: null, photoPayload: null, depth: null, shapeSpec: null, model: null, photoName: 'model' };

// ---------- three.js scene ----------
const canvas = $('#three');
let renderer;
try {
  renderer = new THREE.WebGLRenderer({ canvas, antialias: true, preserveDrawingBuffer: true });
} catch (e) {
  document.querySelector('#stats').textContent = 'WebGL start nahi hua. Graphics driver update karo.';
  throw e;
}
renderer.setPixelRatio(window.devicePixelRatio);
renderer.outputColorSpace = THREE.SRGBColorSpace;
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.shadowMap.enabled = true;

const scene = new THREE.Scene();
scene.background = new THREE.Color(0x0f1115);
const pmrem = new THREE.PMREMGenerator(renderer);
scene.environment = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;

const camera = new THREE.PerspectiveCamera(40, 1, 0.01, 100);
const controls = new OrbitControls(camera, canvas);
controls.enableDamping = true;

const sun = new THREE.DirectionalLight(0xffffff, 1.6);
sun.position.set(3, 5, 4);
sun.castShadow = true;
sun.shadow.mapSize.set(2048, 2048);
scene.add(sun, new THREE.HemisphereLight(0xbfd4ff, 0x20242c, 0.5));

const grid = new THREE.GridHelper(6, 24, 0x3a4150, 0x232835);
scene.add(grid);
const content = new THREE.Group();
scene.add(content);

function resetView() {
  const sphere = state.model
    ? new THREE.Box3().setFromObject(state.model).getBoundingSphere(new THREE.Sphere())
    : new THREE.Sphere(new THREE.Vector3(), 1.2);
  const dist = (sphere.radius / Math.sin(THREE.MathUtils.degToRad(camera.fov / 2))) * 1.05;
  const dir = new THREE.Vector3(0.55, 0.35, 1).normalize();
  camera.position.copy(sphere.center).addScaledVector(dir, dist);
  controls.target.copy(sphere.center);
  controls.update();
}
resetView();

function resize() {
  const { clientWidth: w, clientHeight: h } = canvas.parentElement;
  renderer.setSize(w, h, false);
  camera.aspect = w / h;
  camera.updateProjectionMatrix();
}
new ResizeObserver(resize).observe(canvas.parentElement);
resize();

renderer.setAnimationLoop(() => {
  controls.autoRotate = $('#rotate').checked;
  controls.update();
  renderer.render(scene, camera);
});

// ---------- UI helpers ----------
let toastTimer;
function toast(msg, kind = '') {
  const t = $('#toast');
  t.textContent = msg; t.className = kind; t.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => (t.hidden = true), kind === 'error' ? 9000 : 4000);
}
function busy(on, text) {
  $('#busy').hidden = !on;
  if (text) $('#busyText').textContent = text;
  $('#generate').disabled = on || !state.photo;
}
const cleanErr = (e) => String(e?.message || e).replace(/^Error invoking remote method '[^']+': (Error: )?/, '');

const HINTS = {
  relief: 'Gemini photo ka depth map banata hai → textured 3D relief mesh. Faces, objects, scenes sab ke liye best.',
  shape: 'Gemini object ko samajh ke primitives (box, sphere, cylinder…) se full 360° 3D model banata hai.',
  local: 'Bina API ke quick estimate (brightness based). Sirf testing / offline ke liye.'
};
function setMode(mode) {
  state.mode = mode;
  document.querySelectorAll('#modeSeg button').forEach((b) => b.classList.toggle('active', b.dataset.mode === mode));
  $('#modeHint').textContent = HINTS[mode];
  $('#reliefOpts').style.display = mode === 'shape' ? 'none' : '';
}
document.querySelectorAll('#modeSeg button').forEach((b) => b.addEventListener('click', () => setMode(b.dataset.mode)));
setMode('relief');

// ---------- Photo input ----------
function loadImage(src) {
  return new Promise((res, rej) => {
    const img = new Image();
    img.onload = () => res(img);
    img.onerror = () => rej(new Error('Image load nahi hui'));
    img.src = src;
  });
}

/** Downscale to max 1024px JPEG for the API request. */
function toPayload(img) {
  const s = Math.min(1, 1024 / Math.max(img.width, img.height));
  const c = document.createElement('canvas');
  c.width = Math.round(img.width * s); c.height = Math.round(img.height * s);
  const ctx = c.getContext('2d');
  ctx.fillStyle = '#fff'; ctx.fillRect(0, 0, c.width, c.height);
  ctx.drawImage(img, 0, 0, c.width, c.height);
  return { mimeType: 'image/jpeg', data: c.toDataURL('image/jpeg', 0.9).split(',')[1] };
}

async function setPhoto(file) {
  if (!file || !file.type.startsWith('image/')) return toast('Sirf image file chalegi.', 'error');
  const url = URL.createObjectURL(file);
  const img = await loadImage(url);
  state.photo = img;
  state.photoPayload = toPayload(img);
  state.photoName = file.name.replace(/\.[^.]+$/, '') || 'model';
  state.depth = null; state.shapeSpec = null; state.lastKind = null;
  $('#photoPreview').src = url; $('#photoPreview').hidden = false; $('#dropText').hidden = true;
  $('#depthPreview').hidden = true;
  $('#generate').disabled = false;
}
$('#file').addEventListener('change', (e) => setPhoto(e.target.files[0]));
const drop = $('#drop');
['dragenter', 'dragover'].forEach((ev) => window.addEventListener(ev, (e) => { e.preventDefault(); drop.classList.add('over'); }));
['dragleave', 'drop'].forEach((ev) => window.addEventListener(ev, (e) => { e.preventDefault(); drop.classList.remove('over'); }));
window.addEventListener('drop', (e) => setPhoto(e.dataTransfer.files[0]));
window.addEventListener('paste', (e) => {
  const item = [...(e.clipboardData?.items || [])].find((i) => i.type.startsWith('image/'));
  if (item) setPhoto(item.getAsFile());
});

// ---------- Model building ----------
const sliders = ['strength', 'resolution', 'smooth', 'cutoff', 'thickness'];
const reliefOpts = () => ({
  strength: +$('#strength').value,
  resolution: +$('#resolution').value,
  smooth: +$('#smooth').value,
  cutoff: +$('#cutoff').value,
  thickness: +$('#thickness').value,
  invert: $('#invert').checked,
  solid: $('#solid').checked
});

function disposeContent() {
  content.traverse((o) => {
    if (o.geometry) o.geometry.dispose();
    if (o.material) [].concat(o.material).forEach((m) => m.dispose()); // photo texture is reused
  });
  content.clear();
  state.model = null;
}

function setModel(obj, statsText) {
  disposeContent();
  content.add(obj);
  state.model = obj;
  applyViewToggles();
  const box = new THREE.Box3().setFromObject(obj);
  grid.position.y = box.min.y - 0.001;
  $('#stats').textContent = statsText;
  if (!state.lastKind || state.lastKind !== obj.userData.kind) resetView();
  state.lastKind = obj.userData.kind;
  document.querySelectorAll('[data-export]').forEach((b) => (b.disabled = false));
}

let photoTexture = null;
function rebuildRelief() {
  if (!state.photo || !state.depth) return;
  const { geometry, triangles, grid: g } = buildReliefGeometry(state.photo, state.depth, reliefOpts());
  if (!photoTexture || photoTexture.image !== state.photo) {
    photoTexture = new THREE.Texture(state.photo);
    photoTexture.colorSpace = THREE.SRGBColorSpace;
    photoTexture.anisotropy = renderer.capabilities.getMaxAnisotropy();
    photoTexture.needsUpdate = true;
  }
  const mat = new THREE.MeshStandardMaterial({ map: photoTexture, roughness: 0.75, metalness: 0, side: THREE.DoubleSide });
  const mesh = new THREE.Mesh(geometry, mat);
  mesh.name = state.photoName;
  mesh.userData.relief = true;
  mesh.userData.kind = 'relief';
  mesh.castShadow = mesh.receiveShadow = true;
  setModel(mesh, `Relief mesh · ${g[0]}×${g[1]} grid · ${triangles.toLocaleString()} triangles`);
  document.querySelectorAll('[data-export]').forEach((b) => (b.disabled = triangles === 0));
}

sliders.forEach((id) => {
  const el = $('#' + id), out = el.nextElementSibling;
  const show = () => (out.textContent = el.value);
  show();
  let raf;
  el.addEventListener('input', () => { show(); cancelAnimationFrame(raf); raf = requestAnimationFrame(rebuildRelief); });
});
['invert', 'solid'].forEach((id) => $('#' + id).addEventListener('change', rebuildRelief));

function applyViewToggles() {
  content.traverse((o) => {
    if (!o.isMesh) return;
    o.material.wireframe = $('#wire').checked;
    if (o.userData.relief && photoTexture) {
      o.material.map = $('#texture').checked ? photoTexture : null;
      o.material.color.set($('#texture').checked ? 0xffffff : 0xb8bfcc);
      o.material.needsUpdate = true;
    }
  });
}
['wire', 'texture'].forEach((id) => $('#' + id).addEventListener('change', applyViewToggles));
$('#resetView').addEventListener('click', resetView);

async function showDepthPreview(src) {
  const el = $('#depthPreview');
  el.src = src instanceof HTMLCanvasElement ? src.toDataURL() : src.src;
  el.hidden = false;
}

// ---------- Generate ----------
$('#generate').addEventListener('click', async () => {
  if (!state.photo) return;
  const mode = state.mode;
  try {
    if (mode === 'local') {
      state.depth = estimateDepthLocally(state.photo);
      await showDepthPreview(state.depth);
      rebuildRelief();
      toast('Offline estimate ready. Better result ke liye "Depth Relief" try karo.', 'ok');
      return;
    }
    const cfg = await window.api.getConfig();
    if (!cfg.hasKey) { openSettings(); return toast('Pehle Gemini API key daalo.', 'error'); }

    if (mode === 'relief') {
      busy(true, `Gemini (${cfg.imageModel}) depth map bana raha hai…`);
      const aspect = state.photo.width / state.photo.height;
      const cols = aspect >= 1 ? 36 : Math.max(8, Math.round(36 * aspect));
      const rows = aspect >= 1 ? Math.max(8, Math.round(36 / aspect)) : 36;
      const res = await window.api.depthMap({ img: state.photoPayload, cols, rows });
      state.depth = res.kind === 'grid'
        ? depthFromGrid(res.grid, state.photo)
        : await loadImage(`data:${res.mimeType};base64,${res.data}`);
      await showDepthPreview(state.depth);
      rebuildRelief();
      const switched = res.switched ? ` Model: "${res.model}".` : '';
      toast(res.kind === 'grid'
        ? `3D relief ready (free mode).${switched} Image model ka free quota nahi hai, isliye "${res.model}" se depth nikali — ` +
          'billing enable karoge to aur detailed result milega.'
        : `3D relief ready! Sliders se adjust karo, phir export karo.${switched}`, 'ok');
    } else {
      busy(true, `Gemini (${cfg.textModel}) object ko analyse kar raha hai…`);
      const spec = await window.api.shape(state.photoPayload);
      state.shapeSpec = spec;
      const group = buildShapeGroup(spec);
      group.userData.kind = 'shape';
      state.lastKind = null;
      setModel(group, `AI Shape · "${spec.name || 'object'}" · ${spec.parts.length} parts`);
      toast(spec.switched
        ? `Model ready: ${spec.parts.length} parts (Purana model band tha — ab "${spec.model}" use ho raha hai)`
        : `Model ready: ${spec.parts.length} parts`, 'ok');
    }
  } catch (e) {
    console.error(e);
    toast('Error: ' + cleanErr(e), 'error');
  } finally {
    busy(false);
  }
});

// ---------- Export ----------
document.querySelectorAll('[data-export]').forEach((btn) => btn.addEventListener('click', async () => {
  if (!state.model) return;
  const fmt = btn.dataset.export;
  const name = `${state.photoName}.${fmt}`;
  try {
    let data;
    if (fmt === 'glb') {
      data = await new GLTFExporter().parseAsync(state.model, { binary: true, onlyVisible: true });
    } else if (fmt === 'obj') {
      data = new OBJExporter().parse(state.model);
    } else {
      data = new STLExporter().parse(state.model, { binary: true }).buffer;
    }
    const saved = await window.api.saveFile({
      defaultName: name,
      filters: [{ name: fmt.toUpperCase(), extensions: [fmt] }],
      data
    });
    if (saved) toast('Saved: ' + saved, 'ok');
  } catch (e) {
    console.error(e);
    toast('Export failed: ' + cleanErr(e), 'error');
  }
}));

// ---------- Settings ----------
const dlg = $('#settings');
async function openSettings() {
  const cfg = await window.api.getConfig();
  $('#apiKey').value = '';
  $('#keyState').textContent = cfg.hasKey ? '✔ saved' : '✖ not set';
  $('#keyState').style.color = cfg.hasKey ? '#3ccf8e' : '#ff5c6c';
  $('#textModel').value = cfg.textModel;
  $('#imageModel').value = cfg.imageModel;
  dlg.showModal();
}
$('#settingsBtn').addEventListener('click', openSettings);

async function detectModels() {
  const st = $('#detectState');
  // Save a freshly typed key first so detection can use it.
  if ($('#apiKey').value.trim()) {
    await window.api.setConfig({ apiKey: $('#apiKey').value });
    $('#apiKey').value = '';
    $('#keyState').textContent = '✔ saved'; $('#keyState').style.color = '#3ccf8e';
  }
  st.textContent = 'Google se model list la raha hoon…';
  try {
    const r = await window.api.detectModels();
    const fill = (id, list) => ($(id).innerHTML = list.map((n) => `<option value="${n}">`).join(''));
    fill('#textModels', r.all.filter((n) => !/image/.test(n)));
    fill('#imageModels', r.all.filter((n) => /image|banana/.test(n)));
    if (r.text) $('#textModel').value = r.text;
    if (r.image) $('#imageModel').value = r.image;
    st.textContent = `✔ ${r.all.length} models mile. Best chune: ${r.text || '—'} / ${r.image || '—'}. Save dabao.`;
  } catch (e) {
    st.textContent = '✖ ' + cleanErr(e);
  }
}
$('#detectModels').addEventListener('click', detectModels);
dlg.addEventListener('close', async () => {
  if (dlg.returnValue !== 'save') return;
  const cfg = await window.api.setConfig({
    apiKey: $('#apiKey').value,
    textModel: $('#textModel').value,
    imageModel: $('#imageModel').value
  });
  toast(cfg.hasKey ? 'Settings saved ✔' : 'Saved, lekin API key abhi bhi missing hai.', cfg.hasKey ? 'ok' : 'error');
});

window.api.getConfig().then((cfg) => { if (!cfg.hasKey) setTimeout(openSettings, 400); });

// Test hook (used by automated UI tests only).
window.__app = { state, setPhoto, setMode, rebuildRelief };
