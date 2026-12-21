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
    throw new Error(json?.error?.message || `Gemini API error: HTTP ${res.status}`);
  }
  const cand = json.candidates?.[0];
  if (!cand) {
    const reason = json.promptFeedback?.blockReason;
    throw new Error(reason ? `Request blocked: ${reason}` : 'Gemini ne koi response nahi diya.');
  }
  return cand.content?.parts || [];
}

function imagePart(img) {
  return { inlineData: { mimeType: img.mimeType, data: img.data } };
}

async function generateDepthMap(apiKey, model, img) {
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

async function generateShape(apiKey, model, img) {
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

module.exports = { generateDepthMap, generateShape };
