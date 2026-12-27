'use strict';
const api = window.isoPlayer;
const $ = (id) => document.getElementById(id);
let games = [];
let busy = false;

function el(tag, props = {}, ...children) {
  const node = Object.assign(document.createElement(tag), props);
  node.append(...children);
  return node;
}

let noticeTimer;
function notice(text) {
  $('notice').textContent = text;
  $('notice').hidden = false;
  clearTimeout(noticeTimer);
  noticeTimer = setTimeout(() => { $('notice').hidden = true; }, 4000 + text.length * 40);
}

/** Resolves to the chosen action's value, or null when dismissed. */
function ask(title, body, actions) {
  const d = $('dialog');
  d.querySelector('h2').textContent = title;
  d.querySelector('.body').replaceChildren(...body.map((b) => (typeof b === 'string' ? el('p', { textContent: b }) : b)));
  return new Promise((resolve) => {
    let value = null;
    d.querySelector('.actions').replaceChildren(...actions.map(([label, v, cls]) => el('button', { textContent: label, className: cls || '', onclick: () => { value = v; d.close(); } })));
    d.onclose = () => resolve(value);
    d.showModal();
  });
}

function playedText(g) {
  if (!g.lastPlayed) return 'Not played yet';
  const m = Math.round(g.playSeconds / 60);
  return m < 60 ? `${m} min played` : `${Math.floor(m / 60)} h ${m % 60} min played`;
}

function card(g) {
  const art = el('div', { className: 'art' });
  if (g.cover) art.append(el('img', { src: `/cover/${g.id}.png`, alt: '' }));
  else art.textContent = g.systemName;
  const label = g.playing ? 'Playing' : g.missing ? 'Find file' : g.system === 'pc' ? 'Open disc' : g.canResume ? 'Continue' : 'Play';
  const more = el('button', { className: 'more', textContent: '⋯', ariaLabel: `More options for ${g.title}` });
  more.onclick = (e) => { e.stopPropagation(); openMenu(more, g); };
  return el('article', { className: `card ${g.system}` },
    art,
    el('div', { className: 'info' },
      el('div', { className: 'title', textContent: g.title, title: g.title }),
      el('div', { className: 'meta', textContent: [g.systemName, g.serial].filter(Boolean).join(', ') }),
      el('div', { className: 'meta', textContent: g.missing ? 'File was moved or deleted' : playedText(g) })),
    el('div', { className: 'row' },
      el('button', { className: 'primary', textContent: label, disabled: g.playing, onclick: () => (g.missing ? relocate(g.id) : play(g.id, false)) }),
      more));
}

function render() {
  const q = $('search').value.trim().toLowerCase();
  const shown = games.filter((g) => `${g.title} ${g.systemName} ${g.serial}`.toLowerCase().includes(q));
  $('empty').hidden = games.length > 0;
  $('search').hidden = games.length < 2;
  $('nomatch').hidden = !games.length || shown.length > 0;
  $('grid').replaceChildren(...shown.map(card));
}

async function reload() { games = await api.games(); render(); }

function closeMenu() { document.querySelector('.menu')?.remove(); }
function openMenu(anchor, g) {
  closeMenu();
  const item = (label, fn) => el('button', { textContent: label, onclick: () => { closeMenu(); fn(); } });
  const menu = el('div', { className: 'menu' });
  if (g.canResume && !g.missing) menu.append(item('Start from the beginning', () => play(g.id, true)));
  if (!g.missing) menu.append(item('Show file', () => api.showFile(g.id)));
  menu.append(item('Remove from library', () => remove(g)));
  document.body.append(menu);
  const r = anchor.getBoundingClientRect();
  menu.style.left = `${Math.max(8, r.right - menu.offsetWidth)}px`;
  menu.style.top = `${r.bottom + 6 + menu.offsetHeight > innerHeight ? r.top - 6 - menu.offsetHeight : r.bottom + 6}px`;
  menu.querySelector('button').focus();
}

async function remove(g) {
  const ok = await ask(`Remove ${g.title}?`, ['The game file and your saves stay on your laptop. Add the file again to carry on.'], [['Cancel', null], ['Remove', true, 'primary']]);
  if (ok) await api.remove(g.id);
}

async function relocate(id) {
  const r = await api.relocate(id);
  if (r.error) notice(r.error);
}

async function play(id, fresh) {
  if (busy) return;
  busy = true;
  try {
    const r = await api.play(id, fresh);
    if (r.error || r.notice) notice(r.error || r.notice);
    else if (r.missing) await relocate(id);
    else if (r.needBios) { busy = false; await setupBios(id, fresh); } else if (r.needFirmware) { busy = false; await setupFirmware(id, fresh); } else if (r.needEngine) { busy = false; await setupEngine(r.needEngine, id, fresh); }
  } finally {
    busy = false;
  }
}

async function setupBios(id, fresh) {
  const ok = await ask('PS2 games need a BIOS file', [
    'This is the PlayStation 2’s own system software. It belongs to Sony, so it cannot be included here. You need the copy dumped from your own PS2.',
    'Choose it once and every PS2 game will work from then on.',
  ], [['Not now', null], ['Choose BIOS file', true, 'primary']]);
  if (!ok) return;
  const r = await api.chooseBios();
  if (r.error) notice(r.error);
  if (r.ok) await play(id, fresh);
}

async function setupFirmware(id, fresh) {
  const pick = await ask('PS3 games need the PS3 system software', [
    'Sony offers it as a free download. On the PlayStation site, choose the download for a computer; you get a file called PS3UPDAT.PUP.',
    'Choose that file here once and every PS3 game will use it from then on.',
  ], [['Not now', null], ['Open PlayStation site', 'site'], ['Choose PS3UPDAT.PUP', 'pick', 'primary']]);
  if (pick === 'site') { await api.openSite('firmware'); return setupFirmware(id, fresh); }
  if (pick !== 'pick') return;
  const r = await api.chooseFirmware();
  if (r.error) notice(r.error);
  if (r.ok) { notice('PS3 system software installed'); await play(id, fresh); }
}

const ENGINE_NAMES = { pcsx2: ['PS2', 'PCSX2'], rpcs3: ['PS3', 'RPCS3'], shadps4: ['PS4', 'shadPS4'] };
async function setupEngine(name, id, fresh) {
  const dolphin = name === 'dolphin';
  const pick = await ask(dolphin ? 'GameCube and Wii games need Dolphin' : `${ENGINE_NAMES[name][0]} games need ${ENGINE_NAMES[name][1]}`,
    [dolphin ? 'Download Dolphin (free) from its official site, extract it, then choose Dolphin.exe here. You only do this once.' : `Install ${ENGINE_NAMES[name][1]}, then choose the program here. You only do this once.`],
    [['Not now', null], ...(dolphin ? [['Open Dolphin site', 'site']] : []), ['Choose program', 'pick', 'primary']]);
  if (pick === 'site') await api.openSite('dolphin');
  if (pick === 'pick' && (await api.chooseEngine(name)).ok) await play(id, fresh);
}

async function added(result) {
  if (result.errors.length) notice(result.errors.join('\n'));
  else if (result.added.length > 1) notice(`${result.added.length} games added`);
  await reload();
  if (result.added.length === 1) await play(result.added[0], false); // one ISO dropped: just play it
}

function showControls() {
  const rows = [
    ['D-pad', ...Array(5).fill('Arrow keys')],
    ['Cross', 'Z', 'X', 'K', 'X', 'N'], ['Circle', 'X', 'Z', 'L', 'C', 'B'], ['Square', 'A', 'S', 'J', 'Z', 'V'], ['Triangle', 'S', 'A', 'I', 'V', 'C'],
    ['Start / Options', 'Space', 'Enter', 'Enter', 'Enter', 'Enter'], ['Select / Touchpad', 'V', 'V', 'Backspace', 'Space', 'Space'],
    ['L1 / R1', 'Q / W', 'Q / E', 'Q / E', 'Q / E', 'Q / U'], ['L2 / R2', '', 'Tab / R', '1 / 3', 'R / T', 'E / O'],
    ['Left stick', 'I J K L', 'T F G H', 'W A S D', 'W A S D', 'W A S D'],
    ['Quick save', 'F2', 'F5', 'F1', '', ''], ['Quick load', 'F4', 'F8', 'F3', '', ''], ['Menu / exit', 'Esc', 'Close window', 'Esc', 'Alt+F4', 'Alt+F4'],
  ];
  const table = el('table', {}, el('tr', {}, ...['', 'PSP', 'PS1', 'PS2', 'PS3', 'PS4'].map((t) => el('th', { textContent: t }))),
    ...rows.map((r) => el('tr', {}, ...r.map((t) => el('td', { textContent: t })))));
  ask('Keyboard controls', ['Xbox and PlayStation controllers work without any setup. Connect them before starting the game.', table], [['Close', null, 'primary']]);
}

let depth = 0;
const hasFiles = (e) => e.dataTransfer?.types.includes('Files');
addEventListener('dragenter', (e) => { if (hasFiles(e)) { depth++; $('overlay').hidden = false; } });
addEventListener('dragleave', (e) => { if (hasFiles(e) && --depth <= 0) { depth = 0; $('overlay').hidden = true; } });
addEventListener('dragover', (e) => e.preventDefault());
addEventListener('drop', async (e) => {
  e.preventDefault();
  depth = 0;
  $('overlay').hidden = true;
  if (e.dataTransfer.files.length) await added(await api.addDropped([...e.dataTransfer.files]));
});

$('add').onclick = $('drop').onclick = async () => added(await api.browse());
$('addfolder').onclick = async () => added(await api.browseFolder());
$('saves').onclick = () => api.openSaves();
$('controls').onclick = showControls;
$('search').oninput = render;
addEventListener('click', closeMenu);
addEventListener('scroll', closeMenu, true);
addEventListener('keydown', (e) => { if (e.key === 'Escape') closeMenu(); });
api.onChanged(reload);
api.onNotice(notice);
api.onPlayRequest(async (id) => { await reload(); await play(id, false); });
reload();
