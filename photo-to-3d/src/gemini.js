// Gemini API calls (run in the Electron main process, so the API key never
// reaches the renderer).
const BASE = process.env.GEMINI_API_BASE || 'https://generativelanguage.googleapis.com/v1beta/models/';

const DEPTH_PROMPT = [
  'Create a high-quality grayscale DEPTH MAP of this exact photo.',
  'Rules:',
  '- Keep exactly the same framing, composition and aspect ratio as the input.',
  '- Pure white = closest to the camera, black = farthest / background.',
  '- Smooth, continuous gradients that follow the 3D shape of every surface.',
  '- Make the background completely black if the main subject is clearly separated from it.',
  '- No colors, no text, no borders, no outlines, no artistic effects. Output only the depth map image.'
].join('\n');

const SHAPE_PROMPT = [
  'You are a 3D modeling assistant. Look at the main object in this photo and rebuild it',
  'as a 3D model made of simple primitive parts.',
  'Coordinate system: Y is up, the object faces +Z, the object is centered on the origin',
  'and its largest dimension is about 2 units.',
  'Every primitive is a UNIT shape that fits exactly in a 1x1x1 box centered on its position;',
  '"size" scales it to [width, height, depth]:',
  '- box: rectangular block',
  '- sphere: ellipsoid',
  '- cylinder: axis along Y',
  '- cone: axis along Y, tip pointing +Y',
  '- torus: ring lying in the XY plane (rotate it to lay it flat)',
  '- capsule: pill shape, axis along Y',
  '"rotation" is Euler XYZ in degrees. "color" is a hex string like "#aa3311" taken from the photo.',
  'Use between 6 and 60 parts. Include hidden but implied parts (back side, legs, etc.) so the',
  'model looks right from every angle. Be precise with proportions.'
].join('\n');

const SHAPE_SCHEMA = {
  type: 'OBJECT',
  properties: {
    name: { type: 'STRING' },
    parts: {
      type: 'ARRAY',
      items: {
        type: 'OBJECT',
        properties: {
          name: { type: 'STRING' },
          type: { type: 'STRING', enum: ['box', 'sphere', 'cylinder', 'cone', 'torus', 'capsule'] },
          position: { type: 'ARRAY', items: { type: 'NUMBER' } },
          rotation: { type: 'ARRAY', items: { type: 'NUMBER' } },
          size: { type: 'ARRAY', items: { type: 'NUMBER' } },
          color: { type: 'STRING' },
          metalness: { type: 'NUMBER' },
          roughness: { type: 'NUMBER' }
        },
        required: ['type', 'position', 'size', 'color']
      }
    }
  },
  required: ['parts']
};

async function callGemini(apiKey, model, body) {
  if (!apiKey) throw new Error('Gemini API key set nahi hai. Settings mein key daalo.');
  const res = await fetch(`${BASE}${encodeURIComponent(model)}:generateContent`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-goog-api-key': apiKey },
    body: JSON.stringify(body)
  });
  const json = await res.json().catch(() => ({}));
  if (!res.ok) {
    const err = new Error(json?.error?.message || `Gemini API error: HTTP ${res.status}`);
    err.status = res.status;
    throw err;
  }
  const cand = json.candidates?.[0];
  if (!cand) {
    const reason = json.promptFeedback?.blockReason;
    throw new Error(reason ? `Request blocked: ${reason}` : 'Gemini ne koi response nahi diya.');
  }
  return cand.content?.parts || [];
}

// ---------- Model discovery / auto-recovery ----------
// Google retires model names regularly, so the app never hard-depends on one.

async function listModels(apiKey) {
  if (!apiKey) throw new Error('Gemini API key set nahi hai. Settings mein key daalo.');
  const res = await fetch(`${BASE.replace(/\/$/, '')}?pageSize=1000`, { headers: { 'x-goog-api-key': apiKey } });
  const json = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(json?.error?.message || `Model list error: HTTP ${res.status}`);
  return (json.models || [])
    .filter((m) => (m.supportedGenerationMethods || []).includes('generateContent'))
    .map((m) => m.name.replace(/^models\//, ''));
}

const version = (n) => parseFloat((n.match(/gemini-(\d+(?:\.\d+)?)/) || [])[1] || '0');
const unstable = (n) => /preview|exp|\d{2}-\d{2}|latest/.test(n);

function pickTextModel(names) {
  const ok = names.filter((n) => /^gemini-[\d.]+-(flash|pro)/.test(n) &&
    !/image|tts|audio|live|embed|robotics|computer|native|thinking/.test(n));
  const score = (n) => version(n) * 10 + (/flash-lite/.test(n) ? 2 : /flash/.test(n) ? 3 : 1) - (unstable(n) ? 5 : 0);
  return ok.sort((a, b) => score(b) - score(a))[0] || null;
}

function pickImageModel(names) {
  const ok = names.filter((n) => (/^gemini.*image/.test(n) || /nano-banana/.test(n)) && !/imagen/.test(n));
  const score = (n) => version(n) * 10 + (/flash/.test(n) ? 3 : /pro/.test(n) ? 2 : 1) - (unstable(n) ? 5 : 0);
  return ok.sort((a, b) => score(b) - score(a))[0] || null;
}

async function detectModels(apiKey) {
  const all = await listModels(apiKey);
  return { all, text: pickTextModel(all), image: pickImageModel(all) };
}

const isModelGone = (e) =>
  e.status === 404 || /no longer available|not found|not supported|deprecated|retired|update your code/i.test(e.message);

/** Run fn(model); if the model was retired, switch to a working one and retry once. */
async function withModelRecovery(apiKey, model, kind, fn) {
  try {
    return { result: await fn(model), model };
  } catch (e) {
    if (!isModelGone(e)) throw e;
    let next = null;
    const hint = (e.message.match(/models\/([\w.-]+[\w])/g) || [])
      .map((m) => m.slice(7))
      .find((m) => m !== model && (kind === 'image' ? /image|banana/.test(m) : !/image/.test(m)));
    if (hint) next = hint;
    if (!next) {
      const all = await listModels(apiKey).catch(() => []);
      next = kind === 'image' ? pickImageModel(all) : pickTextModel(all);
    }
    if (!next || next === model) throw e;
    return { result: await fn(next), model: next };
  }
}

// ---------- Friendly errors ----------
const isQuota = (e) => e.status === 429 || /quota|RESOURCE_EXHAUSTED|rate limit/i.test(e.message);
const isQuotaZero = (e) => isQuota(e) && /limit:\s*0\b/.test(e.message);

function friendlyError(e) {
  if (!isQuota(e)) return e;
  const model = (e.message.match(/model:\s*([\w.-]*\w)/) || [])[1];
  const w = e.message.match(/retry in\s*(?:(\d+)h)?(?:(\d+)m)?(?:([\d.]+)s)?/i);
  const wait = w && (w[1] || w[2] || w[3])
    ? [w[1] && `${w[1]} ghante`, w[2] && `${w[2]} minute`, !w[1] && w[3] && `${Math.ceil(+w[3])} second`].filter(Boolean).join(' ')
    : null;
  const msg = isQuotaZero(e)
    ? `Free tier mein "${model || 'is model'}" ka quota 0 hai — iske liye Google AI Studio mein billing enable karni padegi. ` +
      'Tab tak "AI Shape" ya "Offline" mode use karo.'
    : `Gemini free quota abhi khatam ho gaya${model ? ` (${model})` : ''}.` +
      (wait ? ` ${wait} baad dobara try karo.` : ' Thodi der baad try karo.') +
      ' Limits: aistudio.google.com/rate-limit';
  const out = new Error(msg);
  out.status = e.status;
  out.quota = true;
  return out;
}

function imagePart(img) {
  return { inlineData: { mimeType: img.mimeType, data: img.data } };
}

function generateDepthMap(apiKey, model, img) {
  return withModelRecovery(apiKey, model, 'image', (m) => depthOnce(apiKey, m, img));
}
async function depthOnce(apiKey, model, img) {
  const parts = await callGemini(apiKey, model, {
    contents: [{ role: 'user', parts: [imagePart(img), { text: DEPTH_PROMPT }] }],
    generationConfig: { responseModalities: ['IMAGE', 'TEXT'] }
  });
  const p = parts.find((x) => x.inlineData || x.inline_data);
  if (!p) {
    const text = parts.map((x) => x.text).filter(Boolean).join(' ');
    throw new Error('Depth map image nahi mili. ' + (text ? `Model said: ${text.slice(0, 300)}` : `Check that "${model}" is an image-output model.`));
  }
  const d = p.inlineData || p.inline_data;
  return { data: d.data, mimeType: d.mimeType || d.mime_type || 'image/png' };
}

// Free-tier fallback: a text/vision model returns a coarse depth grid as JSON
// (image-output models have no free quota). The renderer upsamples it and adds
// fine detail from the photo itself.
function depthGridPrompt(cols, rows) {
  return [
    `Estimate a DEPTH MAP for this photo as a grid of exactly ${rows} rows and ${cols} columns.`,
    'The grid covers the whole image, row 0 = top edge, column 0 = left edge.',
    'Each value is an integer 0-100: 100 = closest to the camera, 0 = farthest background.',
    'Follow the real 3D shape: rounded surfaces get smooth gradients, the main subject stands out,',
    'empty background is 0. Think about the shape carefully, then output only the JSON.'
  ].join('\n');
}
const GRID_SCHEMA = {
  type: 'OBJECT',
  properties: {
    depth: { type: 'ARRAY', items: { type: 'ARRAY', items: { type: 'INTEGER' } } }
  },
  required: ['depth']
};
function generateDepthGrid(apiKey, model, img, cols, rows) {
  return withModelRecovery(apiKey, model, 'text', async (m) => {
    const parts = await callGemini(apiKey, m, {
      contents: [{ role: 'user', parts: [imagePart(img), { text: depthGridPrompt(cols, rows) }] }],
      generationConfig: { responseMimeType: 'application/json', responseSchema: GRID_SCHEMA, temperature: 0.2 }
    });
    const text = parts.map((x) => x.text || '').join('');
    let grid;
    try { grid = JSON.parse(text.replace(/^```(?:json)?\s*|\s*```$/g, '')).depth; } catch { grid = null; }
    if (!Array.isArray(grid) || grid.length < 4) throw new Error('Depth grid parse nahi hua: ' + text.slice(0, 160));
    return { grid };
  });
}

function generateShape(apiKey, model, img) {
  return withModelRecovery(apiKey, model, 'text', (m) => shapeOnce(apiKey, m, img));
}
async function shapeOnce(apiKey, model, img) {
  const parts = await callGemini(apiKey, model, {
    contents: [{ role: 'user', parts: [imagePart(img), { text: SHAPE_PROMPT }] }],
    generationConfig: {
      responseMimeType: 'application/json',
      responseSchema: SHAPE_SCHEMA,
      temperature: 0.4
    }
  });
  const text = parts.map((x) => x.text || '').join('');
  let obj;
  try {
    obj = JSON.parse(text.replace(/^```(?:json)?\s*|\s*```$/g, ''));
  } catch {
    throw new Error('Gemini ka JSON parse nahi hua: ' + text.slice(0, 200));
  }
  if (!Array.isArray(obj.parts) || obj.parts.length === 0) throw new Error('Model ne koi parts nahi diye.');
  return obj;
}

module.exports = { generateDepthMap, generateDepthGrid, generateShape, friendlyError, isQuota, detectModels, pickTextModel, pickImageModel };
