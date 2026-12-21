# AAMTV Odia — Windows App

This folder turns the website in the repo root into a Windows desktop app built with Electron.

- `npm install`, then `npm start`: runs the app on your computer
- `npm run dist:win`: builds `dist/AAMTV-Odia-Setup-x.y.z.exe` (installer) and `dist/AAMTV-Odia-Portable-x.y.z.exe`
  (the installer must be built on Windows, or by the GitHub Action)
- GitHub: Actions → "Build Windows App" → Run workflow. When it finishes, download the `.exe` files from the run's Artifacts.

`scripts/prepare-site.js` copies the latest `index.html`, `style.css`, `script.js`, `animations.js` and `favicon.png`
into `app/`, and swaps Bootstrap, AOS, GSAP and Font Awesome for local copies, so the layout works offline.
YouTube, Facebook and other links open in the default browser.
