// End-to-end smoke test: launches the Electron app against a mock Gemini server.
// Run: npm test   (on Linux CI wrap with xvfb-run)
import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { _electron: electron } = require('playwright');
const dir = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(dir, '..');
const outDir = process.env.SHOT_DIR || path.join(os.tmpdir(), 'photo-to-3d-shots');
fs.mkdirSync(outDir, { recursive: true });

const depthB64 = fs.readFileSync(path.join(dir, 'depth.png')).toString('base64');
const shape = {
  name: 'Test mug',
  parts: [
    { name: 'body', type: 'cylinder', position: [0, 0.5, 0], size: [0.8, 1, 0.8], color: '#d24b3c' },
    { name: 'handle', type: 'torus', position: [0.5, 0.5, 0], rotation: [0, 0, 90], size: [0.5, 0.5, 0.5], color: '#d24b3c' },
    { name: 'coffee', type: 'cylinder', position: [0, 0.97, 0], size: [0.72, 0.04, 0.72], color: '#3b2416' }
  ]
};
let seen = [];
let quotaMode = false;
const LIST = ['gemini-2.5-flash', 'gemini-4-flash', 'gemini-4-flash-preview', 'gemini-4-flash-image', 'imagen-5', 'gemini-embedding-2']
  .map((n) => ({ name: 'models/' + n, supportedGenerationMethods: ['generateContent'] }));
const fail = (res, msg) => { res.statusCode = 404; res.setHeader('Content-Type', 'application/json'); res.end(JSON.stringify({ error: { code: 404, message: msg } })); };
const server = http.createServer((req, res) => {
  let body = '';
  req.on('data', (c) => (body += c));
  req.on('end', () => {
    if (req.method === 'GET') { res.setHeader('Content-Type', 'application/json'); return res.end(JSON.stringify({ models: LIST })); }
    seen.push({ url: req.url, key: req.headers['x-goog-api-key'], body: JSON.parse(body) });
    const quotaErr = (model, limit) => { res.statusCode = 429; res.setHeader('Content-Type', 'application/json'); res.end(JSON.stringify({ error: { code: 429, status: 'RESOURCE_EXHAUSTED', message:
      `You exceeded your current quota. * Quota exceeded for metric: generate_content_free_tier_requests, limit: ${limit}, model: ${model}. Please retry in 13h32m37.875610233s.` } })); };
    if (quotaMode && req.url.includes('image')) return quotaErr('gemini-4-flash-image', 0);
    if (quotaMode === 'all') return quotaErr('gemini-4-flash', 20);
    const parsed = JSON.parse(body);
    if (parsed.generationConfig?.responseSchema?.properties?.depth) {
      const g = []; for (let y = 0; y < 27; y++) { const r = []; for (let x = 0; x < 36; x++) { const dx = (x - 18) / 9, dy = (y - 14) / 9; r.push(Math.round(Math.max(0, 1 - dx * dx - dy * dy) * 100)); } g.push(r); }
      res.setHeader('Content-Type', 'application/json');
      return res.end(JSON.stringify({ candidates: [{ content: { parts: [{ text: JSON.stringify({ depth: g }) }] } }] }));
    }
    // Simulate Google retiring the default models.
    if (req.url.includes('gemini-3.5-flash-lite:')) return fail(res, 'This model models/gemini-3.5-flash-lite is no longer available to new users. Please update your code to use models/gemini-4-flash for the latest features.');
    if (req.url.includes('gemini-3.1-flash-image:')) return fail(res, 'models/gemini-3.1-flash-image is not found for API version v1beta.');
    const parts = req.url.includes('image')
      ? [{ inlineData: { mimeType: 'image/png', data: depthB64 } }]
      : [{ text: JSON.stringify(shape) }];
    res.setHeader('Content-Type', 'application/json');
    res.end(JSON.stringify({ candidates: [{ content: { parts } }] }));
  });
});
await new Promise((r) => server.listen(0, r));
const base = `http://127.0.0.1:${server.address().port}/models/`;

const userData = fs.mkdtempSync(path.join(os.tmpdir(), 'p23d-'));
const app = await electron.launch({
  executablePath: process.env.APP_EXE || require('electron'),
  args: [...(process.env.APP_EXE ? [] : [root]), `--user-data-dir=${userData}`, '--no-sandbox', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'],
  env: { ...process.env, GEMINI_API_BASE: base, GEMINI_API_KEY: 'test-key' }
});
const page = await app.firstWindow();
const errors = [];
page.on('pageerror', (e) => errors.push(String(e)));
page.on('console', (m) => m.type() === 'error' && errors.push(m.text()));
await page.setViewportSize?.({ width: 1400, height: 880 });
await page.waitForFunction(() => window.__app);

const assert = (c, m) => { if (!c) throw new Error('ASSERT: ' + m); console.log('ok -', m); };

await page.setInputFiles('#file', path.join(dir, 'sample.jpg'));
await page.waitForFunction(() => !document.querySelector('#generate').disabled);

// 1. Offline mode
await page.click('[data-mode=local]');
await page.click('#generate');
await page.waitForFunction(() => /triangles/.test(document.querySelector('#stats').textContent));
assert(true, 'offline relief built: ' + (await page.textContent('#stats')));

// 2. Depth relief via (mock) Gemini
await page.click('[data-mode=relief]');
await page.click('#generate');
await page.waitForFunction(() => document.querySelector('#busy').hidden && !document.querySelector('#depthPreview').hidden);
await page.waitForTimeout(500);
const stats = await page.textContent('#stats');
assert(/Relief mesh/.test(stats), 'gemini relief built: ' + stats);
const req = seen.at(-1);
assert(req.url.includes('gemini-4-flash-image:generateContent') && req.key === 'test-key', 'retired image model → auto-switched via model list');
assert(/gemini-4-flash-image/.test(await page.textContent('#toast')), 'user told about model switch');
assert(req.body.contents[0].parts[0].inlineData.mimeType === 'image/jpeg', 'photo sent as jpeg');
await page.evaluate(() => { document.querySelector('#rotate').checked = false; });
await page.evaluate(() => { const c = window.__app; });
await page.screenshot({ path: path.join(outDir, 'relief.png') });

// Watertight check on the solid relief mesh
const water = await page.evaluate(() => {
  const m = window.__app.state.model;
  const idx = m.geometry.index.array;
  const cnt = new Map();
  for (let t = 0; t < idx.length; t += 3) for (let s = 0; s < 3; s++) {
    const a = idx[t + s], b = idx[t + (s + 1) % 3]; const k = a < b ? a + ',' + b : b + ',' + a;
    cnt.set(k, (cnt.get(k) || 0) + 1);
  }
  let bad = 0; for (const v of cnt.values()) if (v !== 2) bad++;
  return { tris: idx.length / 3, bad };
});
assert(water.tris > 1000 && water.bad === 0, `solid relief is watertight (${water.tris} tris, ${water.bad} open edges)`);

// 3. AI Shape mode
await page.click('[data-mode=shape]');
await page.click('#generate');
await page.waitForFunction(() => /AI Shape/.test(document.querySelector('#stats').textContent));
assert(seen.at(-1).url.includes('/gemini-4-flash:generateContent'), 'retired text model → auto-switched via error hint');
const cfg = await page.evaluate(() => window.api.getConfig());
assert(cfg.textModel === 'gemini-4-flash' && cfg.imageModel === 'gemini-4-flash-image', 'new models saved to settings');
const det = await page.evaluate(() => window.api.detectModels());
assert(det.text === 'gemini-4-flash' && det.image === 'gemini-4-flash-image', 'auto-detect picks stable models');
assert(seen.at(-1).body.generationConfig.responseSchema, 'structured JSON schema sent');
await page.waitForTimeout(500);
await page.screenshot({ path: path.join(outDir, 'shape.png') });

// 4. Exporters produce data
const sizes = await page.evaluate(async () => {
  const { GLTFExporter } = await import('three/addons/exporters/GLTFExporter.js');
  const { STLExporter } = await import('three/addons/exporters/STLExporter.js');
  const m = window.__app.state.model;
  const glb = await new GLTFExporter().parseAsync(m, { binary: true });
  const stl = new STLExporter().parse(m, { binary: true });
  return { glb: glb.byteLength, stl: stl.byteLength };
});
// 5. Free tier: image model has quota 0 → depth grid from the text model
quotaMode = true;
await page.click('[data-mode=relief]');
const before = seen.length;
await page.click('#generate');
await page.waitForFunction(() => document.querySelector('#busy').hidden && /free mode/.test(document.querySelector('#toast').textContent), null, { timeout: 15000 });
assert(/Relief mesh/.test(await page.textContent('#stats')), 'free-tier relief built from depth grid: ' + await page.textContent('#stats'));
const reqs = seen.slice(before).map((r) => r.url);
assert(reqs.some((u) => u.includes('image')) && reqs.at(-1).includes('/gemini-4-flash:'), 'image quota 0 → fell back to text model grid');
await page.waitForTimeout(400);
await page.screenshot({ path: path.join(outDir, 'free-relief.png') });
const before2 = seen.length;
await page.click('#generate');
await page.waitForFunction(() => document.querySelector('#busy').hidden);
assert(seen.slice(before2).every((r) => !r.url.includes('image')), 'blocked image model is skipped next time');

// 6. All quota used → friendly message with wait time
quotaMode = 'all';
await page.click('[data-mode=shape]');
await page.click('#generate');
await page.waitForFunction(() => /quota/.test(document.querySelector('#toast').textContent));
const msg = await page.textContent('#toast');
assert(/\(gemini-4-flash\)\. 13 ghante 32 minute baad/.test(msg) && !/generate_content_free_tier/.test(msg), 'friendly quota message: ' + msg);
quotaMode = false;

assert(sizes.glb > 1000 && sizes.stl > 1000, `exports work (glb ${sizes.glb}B, stl ${sizes.stl}B)`);

const realErrors = errors.filter((e) => !/quota/.test(e));
assert(realErrors.length === 0, 'no renderer errors ' + (realErrors.length ? JSON.stringify(realErrors) : ''));
await app.close();
server.close();
console.log('All good. Screenshots in', outDir);
