# Photo → 3D (Gemini) — Windows App

Ek photo do, aur **Google Gemini API** ki madad se uska 3D model banao. Model ko
GLB / OBJ / STL mein export karo (Blender, Windows 3D Viewer, Unity, 3D printing ke liye).

## Features

| Mode | Kya karta hai | Kab use karo |
|------|---------------|--------------|
| **Depth Relief** | Gemini image model (`gemini-3.1-flash-image`) photo ka depth map banata hai → photo-textured 3D relief mesh | Face, statue, product, scene — sabse detailed result |
| **AI Shape** | Gemini vision model (`gemini-3.5-flash-lite`) object ko samajh ke primitives (box, sphere, cylinder, cone, torus, capsule) se poora 360° model banata hai | Simple objects: mug, chair, table, toy, building |
| **Offline** | Bina API ke brightness se rough depth estimate | Testing / internet nahi hai |

- Live sliders: depth strength, resolution, smoothing, background cut, base thickness, invert
- **Solid (3D-print ready)** option: watertight mesh (back + side walls) — seedha STL print karo
- Drag & drop, ya `Ctrl+V` se clipboard image paste
- Wireframe / auto-rotate / texture toggle
- API key Windows DPAPI (Electron `safeStorage`) se encrypted save hoti hai; key sirf main process mein rehti hai

## Windows pe install

### Option A — Ready-made .exe (GitHub Actions)
1. GitHub repo → **Actions** → **Build Photo-to-3D (Windows)** → latest run.
2. **PhotoTo3D-Windows** artifact download karo. Usme do files hain:
   - `Photo to 3D Setup 1.0.2.exe` — installer (Start menu + desktop shortcut)
   - `PhotoTo3D-Portable-1.0.2.exe` — bina install ke chalao
3. Exe unsigned hai, isliye Windows SmartScreen aaye to **More info → Run anyway**.

### Option B — Source se chalao
[Node.js 20+](https://nodejs.org) install karo, phir:
```bat
cd photo-to-3d
npm install
npm start
```
Khud ka installer: `npm run dist:win` (Windows pe chalao) → `dist\` folder mein .exe.

## Gemini API key
1. https://aistudio.google.com/apikey pe free key banao.
2. App mein **⚙ Settings / API key** → key paste → Save.
   (Ya `GEMINI_API_KEY` environment variable set karo.)
3. Google purane models band karta rehta hai. Aisa hone par app khud naya model dhoond ke
   switch kar leta hai aur save kar leta hai. Settings mein **🔍 Auto-detect latest models**
   se bhi aapki key ke liye available best models chun sakte ho.

## Use kaise karein
1. Photo drop karo (subject clear ho, plain background best hai).
2. Mode choose karo → **Generate 3D Model**.
3. Relief mode mein sliders se adjust karo (API dobara call nahi hoti).
4. **GLB** (texture ke saath, best), **OBJ**, ya **STL** (3D printing) export karo.

## Note / limitations
- Gemini direct 3D mesh nahi banata — yeh app Gemini se depth map ya structured
  shape description leta hai aur khud mesh banata hai.
- Depth Relief front-facing hota hai (2.5D); peeche ka hissa photo mein nahi hai to
  model mein bhi nahi aayega. Full 360° ke liye AI Shape mode use karo.
- Har Generate pe ek Gemini API call hoti hai (free tier limits apply).
- **Free tier:** Google image-output models (jaise `gemini-*-flash-image`) ka free quota 0 hota hai.
  Aisa hone par Depth Relief apne aap **free mode** mein chala jaata hai: free text model se depth
  grid leta hai aur photo se detail add karta hai (12 ghante tak image model skip hota hai).
  Image model wala detailed result chahiye to AI Studio mein billing enable karo, phir Settings save karo.
- Quota khatam hone par app batata hai kitni der baad dobara try karna hai.

## Development
```
photo-to-3d/
├─ main.js            Electron main: window, settings, IPC, file save
├─ preload.js         Safe bridge (contextIsolation)
├─ src/gemini.js      Gemini REST calls (depth map + JSON shape schema)
├─ renderer/          UI + three.js viewer
│  ├─ app.js          Scene, UI logic, export
│  └─ mesh.js         Depth → mesh, primitives → model
├─ scripts/vendor.js  three.js files ko renderer/vendor mein copy karta hai
└─ test/smoke.mjs     Mock Gemini server ke saath end-to-end test (Playwright)
```
Test: `npm test` (Linux pe `xvfb-run npm test`).
