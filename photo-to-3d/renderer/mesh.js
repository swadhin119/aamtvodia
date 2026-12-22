import * as THREE from 'three';

/** Read an image into a Float32Array of luminance values (0..1) at w x h. */
export function sampleLuminance(img, w, h, blurPasses = 0) {
  const c = document.createElement('canvas');
  c.width = w; c.height = h;
  const ctx = c.getContext('2d', { willReadFrequently: true });
  ctx.imageSmoothingQuality = 'high';
  ctx.drawImage(img, 0, 0, w, h);
  const px = ctx.getImageData(0, 0, w, h).data;
  let d = new Float32Array(w * h);
  for (let i = 0; i < w * h; i++) {
    d[i] = (0.299 * px[i * 4] + 0.587 * px[i * 4 + 1] + 0.114 * px[i * 4 + 2]) / 255;
  }
  for (let p = 0; p < blurPasses; p++) d = boxBlur(d, w, h);
  return d;
}

function boxBlur(src, w, h) {
  const out = new Float32Array(src.length);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      let s = 0, n = 0;
      for (let dy = -1; dy <= 1; dy++) {
        const yy = y + dy; if (yy < 0 || yy >= h) continue;
        for (let dx = -1; dx <= 1; dx++) {
          const xx = x + dx; if (xx < 0 || xx >= w) continue;
          s += src[yy * w + xx]; n++;
        }
      }
      out[y * w + x] = s / n;
    }
  }
  return out;
}

/**
 * Offline fallback: a rough depth estimate without AI (brightness + center bias),
 * returned as a canvas so it can be used like a Gemini depth map.
 */
export function estimateDepthLocally(img) {
  const w = 256, h = Math.max(1, Math.round(256 * img.height / img.width));
  const lum = sampleLuminance(img, w, h, 6);
  const c = document.createElement('canvas');
  c.width = w; c.height = h;
  const ctx = c.getContext('2d');
  const out = ctx.createImageData(w, h);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const nx = x / w - 0.5, ny = y / h - 0.5;
      const center = 1 - Math.min(1, Math.sqrt(nx * nx + ny * ny) * 1.6);
      const v = Math.max(0, Math.min(1, 0.55 * lum[y * w + x] + 0.45 * center));
      const i = (y * w + x) * 4;
      out.data[i] = out.data[i + 1] = out.data[i + 2] = v * 255;
      out.data[i + 3] = 255;
    }
  }
  ctx.putImageData(out, 0, 0);
  return c;
}

/**
 * Build a textured relief mesh from a photo + depth map.
 * opts: { resolution, strength, cutoff, smooth, invert, solid, thickness }
 */
export function buildReliefGeometry(photo, depthImg, opts) {
  const aspect = photo.width / photo.height;
  const res = opts.resolution;
  const gw = Math.max(2, aspect >= 1 ? res : Math.round(res * aspect));
  const gh = Math.max(2, aspect >= 1 ? Math.round(res / aspect) : res);
  const W = aspect >= 1 ? 2 : 2 * aspect;
  const H = aspect >= 1 ? 2 / aspect : 2;

  const d = sampleLuminance(depthImg, gw, gh, opts.smooth);
  if (opts.invert) for (let i = 0; i < d.length; i++) d[i] = 1 - d[i];

  const n = gw * gh;
  const solid = opts.solid;
  const pos = new Float32Array((solid ? 2 : 1) * n * 3);
  const uv = new Float32Array((solid ? 2 : 1) * n * 2);
  for (let j = 0; j < gh; j++) {
    for (let i = 0; i < gw; i++) {
      const k = j * gw + i;
      const x = (i / (gw - 1) - 0.5) * W;
      const y = (0.5 - j / (gh - 1)) * H;
      pos[k * 3] = x; pos[k * 3 + 1] = y; pos[k * 3 + 2] = d[k] * opts.strength;
      uv[k * 2] = i / (gw - 1); uv[k * 2 + 1] = 1 - j / (gh - 1);
      if (solid) {
        const b = n + k;
        pos[b * 3] = x; pos[b * 3 + 1] = y; pos[b * 3 + 2] = -opts.thickness;
        uv[b * 2] = uv[k * 2]; uv[b * 2 + 1] = uv[k * 2 + 1];
      }
    }
  }

  const keep = (k) => d[k] >= opts.cutoff;
  const front = [];
  for (let j = 0; j < gh - 1; j++) {
    for (let i = 0; i < gw - 1; i++) {
      const a = j * gw + i, b = a + 1, c = a + gw, e = c + 1;
      if (keep(a) && keep(c) && keep(b)) front.push(a, c, b);
      if (keep(b) && keep(c) && keep(e)) front.push(b, c, e);
    }
  }

  const index = front.slice();
  if (solid && front.length) {
    // Back faces (reversed winding).
    for (let t = 0; t < front.length; t += 3) {
      index.push(front[t] + n, front[t + 2] + n, front[t + 1] + n);
    }
    // Side walls along boundary edges → watertight mesh for 3D printing.
    const edges = new Map();
    const key = (u, v) => (u < v ? u * n + v : v * n + u);
    for (let t = 0; t < front.length; t += 3) {
      for (let s = 0; s < 3; s++) {
        const u = front[t + s], v = front[t + (s + 1) % 3];
        const kk = key(u, v);
        const ex = edges.get(kk);
        if (ex) ex.count++; else edges.set(kk, { u, v, count: 1 });
      }
    }
    for (const { u, v, count } of edges.values()) {
      if (count !== 1) continue;
      index.push(u, v + n, v, u, u + n, v + n);
    }
  }

  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.BufferAttribute(pos, 3));
  geo.setAttribute('uv', new THREE.BufferAttribute(uv, 2));
  geo.setIndex(index);
  geo.computeVertexNormals();
  geo.computeBoundingBox();
  return { geometry: geo, triangles: index.length / 3, grid: [gw, gh] };
}

const UNIT = {
  box: () => new THREE.BoxGeometry(1, 1, 1),
  sphere: () => new THREE.SphereGeometry(0.5, 40, 20),
  cylinder: () => new THREE.CylinderGeometry(0.5, 0.5, 1, 40),
  cone: () => new THREE.ConeGeometry(0.5, 1, 40),
  torus: () => new THREE.TorusGeometry(0.375, 0.125, 20, 56),
  capsule: () => new THREE.CapsuleGeometry(0.25, 0.5, 10, 24).scale(2, 1, 2)
};

const num = (v, def) => (Number.isFinite(+v) ? +v : def);
const vec3 = (a, def) => [0, 1, 2].map((i) => num(Array.isArray(a) ? a[i] : undefined, def));

/** Build a THREE.Group from Gemini's primitive JSON. */
export function buildShapeGroup(spec) {
  const group = new THREE.Group();
  group.name = spec.name || 'GeminiModel';
  for (const [idx, p] of spec.parts.entries()) {
    const make = UNIT[p.type] || UNIT.box;
    let color;
    try { color = new THREE.Color(p.color || '#cccccc'); } catch { color = new THREE.Color('#cccccc'); }
    const mat = new THREE.MeshStandardMaterial({
      color,
      metalness: Math.min(1, Math.max(0, num(p.metalness, 0.1))),
      roughness: Math.min(1, Math.max(0, num(p.roughness, 0.6)))
    });
    const mesh = new THREE.Mesh(make(), mat);
    mesh.name = p.name || `${p.type}_${idx}`;
    mesh.position.set(...vec3(p.position, 0));
    const r = vec3(p.rotation, 0).map(THREE.MathUtils.degToRad);
    mesh.rotation.set(r[0], r[1], r[2]);
    mesh.scale.set(...vec3(p.size, 0.2).map((s) => Math.max(0.001, Math.abs(s))));
    mesh.castShadow = true;
    mesh.receiveShadow = true;
    group.add(mesh);
  }
  // Normalize: center horizontally, largest side = 2, sit on y = 0.
  const box = new THREE.Box3().setFromObject(group);
  const size = box.getSize(new THREE.Vector3());
  const s = 2 / Math.max(size.x, size.y, size.z, 1e-6);
  const center = box.getCenter(new THREE.Vector3());
  const wrapper = new THREE.Group();
  wrapper.name = group.name;
  group.position.set(-center.x * s, -box.min.y * s, -center.z * s);
  group.scale.setScalar(s);
  wrapper.add(group);
  return wrapper;
}

/**
 * Turn a coarse depth grid (rows of 0-100 values from Gemini's free text model)
 * into a smooth, full-size depth canvas, adding fine surface detail from the photo.
 */
export function depthFromGrid(grid, photo) {
  const rows = grid.length;
  const cols = Math.max(...grid.map((r) => (Array.isArray(r) ? r.length : 0)));
  const small = document.createElement('canvas');
  small.width = cols; small.height = rows;
  const sctx = small.getContext('2d');
  const sd = sctx.createImageData(cols, rows);
  let max = 1;
  for (const r of grid) for (const v of r || []) if (Number.isFinite(+v)) max = Math.max(max, +v);
  for (let y = 0; y < rows; y++) {
    for (let x = 0; x < cols; x++) {
      const raw = +(grid[y]?.[x] ?? grid[y]?.[grid[y].length - 1] ?? 0);
      const v = Math.max(0, Math.min(1, (Number.isFinite(raw) ? raw : 0) / max));
      const i = (y * cols + x) * 4;
      sd.data[i] = sd.data[i + 1] = sd.data[i + 2] = v * 255;
      sd.data[i + 3] = 255;
    }
  }
  sctx.putImageData(sd, 0, 0);

  const w = 320, h = Math.max(2, Math.round(320 * photo.height / photo.width));
  const coarse = sampleLuminance(small, w, h, 8); // bilinear upscale + blur → smooth surface
  const lum = sampleLuminance(photo, w, h, 0);
  const lumBlur = sampleLuminance(photo, w, h, 4);
  const out = document.createElement('canvas');
  out.width = w; out.height = h;
  const ctx = out.getContext('2d');
  const od = ctx.createImageData(w, h);
  for (let i = 0; i < w * h; i++) {
    const c = coarse[i];
    const detail = c > 0.04 ? (lum[i] - lumBlur[i]) * 0.35 : 0; // photo texture → surface relief
    const v = Math.max(0, Math.min(1, c + detail));
    od.data[i * 4] = od.data[i * 4 + 1] = od.data[i * 4 + 2] = v * 255;
    od.data[i * 4 + 3] = 255;
  }
  ctx.putImageData(od, 0, 0);
  return out;
}
