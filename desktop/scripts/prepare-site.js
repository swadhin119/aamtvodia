// Copies the website from the repo root into desktop/app and swaps the
// CDN libraries for local copies, so the app's layout and animations work offline.
const fs = require('fs');
const path = require('path');

const root = path.resolve(__dirname, '..', '..');
const desk = path.resolve(__dirname, '..');
const out = path.join(desk, 'app');
const nm = path.join(desk, 'node_modules');

fs.rmSync(out, { recursive: true, force: true });
fs.mkdirSync(path.join(out, 'vendor'), { recursive: true });

for (const f of ['index.html', 'style.css', 'script.js', 'animations.js', 'favicon.png']) {
  fs.copyFileSync(path.join(root, f), path.join(out, f));
}

// Copy the site's assets folder if it exists; otherwise use favicon.png as the logo
const assets = path.join(root, 'assets');
const hasLogo = fs.existsSync(path.join(assets, 'images', 'logo.jpg'));
if (fs.existsSync(assets)) fs.cpSync(assets, path.join(out, 'assets'), { recursive: true });

const copy = (from, to) => fs.cpSync(path.join(nm, from), path.join(out, 'vendor', to), { recursive: true });
copy('bootstrap/dist/css/bootstrap.min.css', 'bootstrap.min.css');
copy('bootstrap/dist/js/bootstrap.bundle.min.js', 'bootstrap.bundle.min.js');
copy('aos/dist/aos.css', 'aos.css');
copy('aos/dist/aos.js', 'aos.js');
copy('gsap/dist/gsap.min.js', 'gsap.min.js');
copy('gsap/dist/ScrollTrigger.min.js', 'ScrollTrigger.min.js');
copy('@fortawesome/fontawesome-free/css', 'fontawesome/css');
copy('@fortawesome/fontawesome-free/webfonts', 'fontawesome/webfonts');

const swaps = [
  ['https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css', 'vendor/fontawesome/css/all.min.css'],
  ['https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css', 'vendor/bootstrap.min.css'],
  ['https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/js/bootstrap.bundle.min.js', 'vendor/bootstrap.bundle.min.js'],
  ['https://unpkg.com/aos@2.3.1/dist/aos.css', 'vendor/aos.css'],
  ['https://unpkg.com/aos@2.3.1/dist/aos.js', 'vendor/aos.js'],
  ['https://cdnjs.cloudflare.com/ajax/libs/gsap/3.12.5/gsap.min.js', 'vendor/gsap.min.js'],
  ['https://cdnjs.cloudflare.com/ajax/libs/gsap/3.12.5/ScrollTrigger.min.js', 'vendor/ScrollTrigger.min.js']
];
let html = fs.readFileSync(path.join(out, 'index.html'), 'utf8');
for (const [cdn, local] of swaps) {
  if (!html.includes(cdn)) console.warn('prepare-site: not found in index.html:', cdn);
  html = html.split(cdn).join(local);
}
if (!hasLogo) {
  console.warn('prepare-site: assets/images/logo.jpg missing, using favicon.png as the logo');
  html = html.split('assets/images/logo.jpg').join('favicon.png');
}
fs.writeFileSync(path.join(out, 'index.html'), html);
console.log('prepare-site: website copied to', out);
