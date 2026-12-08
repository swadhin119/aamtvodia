# NeoTube X — Futuristic YouTube Desktop App

A futuristic YouTube desktop app for PC with a **3D anime companion** that sits on the window's title bar, a **piano trainer** (**PianoSense**) that tells you which keys to press for the song that's playing, audio FX, themes and more.

![home](docs/home.png)

<img src="docs/phone-tutorial.png" width="260" alt="phone tutorial">

## Features

### 🥷 3D anime companion (sits on the title bar)
- An original chibi swordsman/swordswoman rendered in 3D with toon (cel) shading. It sits on its own glowing **seat in the title bar** and follows the window when you move it.
- It stays **only on the title bar**, never on the page. When there is room above the window, its body is above the window and its legs hang over the bar. When the window is maximized (no room above), it shrinks to fit inside the bar.
- **6 presets:** Kaito (Water), Akane (Flame), Raiko (Thunder), Yuki (Mist), Hana (Sakura), Kurogane (Oni hunter).
- **Customise:** size (0.5×–2.5×), position on the bar, hair / eye / skin / outfit / haori / blade colours, haori pattern (waves, flames, checkers, hex, sakura, lightning), hair style (spiky, flame-up, long, twin tails, bob), accessory (fox mask, headband, ribbon, cat ears, oni horns), sword element, animation speed.
- **Alive:** blinks, breathes, follows the mouse cursor, swings its legs, and nods and dances to the music's beat. Click it for a sword skill with elemental particles. It shows speech bubbles, and it falls asleep (Zzz) when the video stays paused for a while.
- **Drag:** drag it along the bar, or turn off "Sit on the title bar" and drag it anywhere on the screen.
- **Your own model:** load any `.glb`, `.gltf` or `.vrm` model (for example a Demon Slayer fan model you own) and it sits on the bar and dances to the beat the same way. If it faces the wrong way, use the "↻ Turn model" button.

![companions](docs/companions.png)

### 🎹 PianoSense — the song tells you which keys to press
- Analyses the YouTube video's audio live and lights up the notes being played on a 49/61/88-key piano.
- **PRESS:** shows which PC keyboard key plays the main note. Keys are labelled `Z S X D C V…` for the lower octave and `Q 2 W 3 E R…` for the upper octave. Use ← / → to shift the octave.
- **Song key detection:** for example "A minor (Sa=A)". The **Scale** button highlights the notes of that key.
- **Note names:** Western (C D E) and/or Indian Sargam (Sa Re Ga…, with Sa set to the song's key).
- **Tuner:** frequency in Hz and how many cents the note is sharp or flat.
- **Falling-note roll** and a **note sheet**. "Copy notes" copies the melody as text, e.g. `C4(Z) E4(C) G4(B)`.
- **Play-along:** play on the PC keyboard or with the mouse (Grand, E-Piano, Neon synth, Organ). You score points when your note matches the song.

### 📱 Phone remote (control the PC app from your mobile)
- Settings → **Mobile** (or the 📱 button in the title bar) → turn on **Allow phone remote** → scan the QR code with your phone camera. The phone must be on the same Wi-Fi as the PC, and you don't need to install anything on it.
- From the phone: play/pause, previous/next, ±10 s, drag to seek, volume, speed, search and play on the PC, mini player, screenshot.
- A **touch piano** (2 octaves, multi-touch) that plays on the PC's PianoSense. It also counts in 🎓 Learn mode.
- **Companion** actions (sword, wave, dance…) and "make it say something".
- The link contains a secret key. "New link" disconnects old phones. The first time, Windows may ask for network permission: choose **Private networks**.

### 🎼 Songs on the piano — play them without the video
- **🎹 Echo:** the built-in piano plays along with whatever the YouTube song plays.
- **⏺ Rec:** records the song's notes while it plays (and anything you play), then saves it under a name.
- **📚 Songs → ▶ Play:** the piano plays the saved song on its own, with notes falling onto the keys. No YouTube needed.
- **📚 Songs → 🎓 Learn:** waits for you to press each glowing key (any octave), shows the PC key in **PRESS**, and keeps score. Speed 0.5×–1.5×.
- **Name every key:** right-click any key and give it your own name (e.g. "Dil"). The name shows on the key, in the note sheet and in PRESS.
- Share songs: ⧉ copies a song as JSON, **Import** adds it on another PC.

### ⏭ SponsorBlock
- Automatically skips sponsor reads, self-promo and like/subscribe reminders (intro, outro, preview, filler and non-music parts are optional), using the community SponsorBlock database.
- Coloured segments on the progress bar, a toast with **click to undo**, and a "minutes saved" counter.
- Privacy: only the first 4 characters of the video ID's SHA-256 hash are sent.

### 🔑 API-only YouTube (no youtube.com pages)
- The whole app runs on the official **YouTube Data API v3**. On first launch a setup screen asks for your free key. After that you get NeoTube's own interface. YouTube's website is never shown: only its video player is used, full-size inside the watch page.
- **Home:** a hero carousel (trending #1–8), category chips and rails (Trending, Music, Piano covers, Gaming, Film, Tech, Anime OST, Lo-fi, channels you follow…), plus "Continue watching".
- **Search** with infinite scroll, **channel pages** (banner, stats, uploads, follow), and a **watch page** with stats, description, Up next / Comments / More from channel, autoplay, favourite, watch later and copy link.
- **Library** (stored only on your PC): History, Watch later, Favourites, Following, and Piano songs.
- A **floating mini player** keeps playing while you browse other pages.
- Get a key: Google Cloud Console → New project → enable "YouTube Data API v3" → Credentials → Create API key. The free quota allows about 100 searches a day, and the home rails are cached to save quota.

### 🎨 Customization (Settings → Look)
- Card style: **Glass / Neon / Holo / Solid** · Density: Compact / Cozy / Large · Corner radius slider
- Background: **Grid / Aurora / Stars / Off** · Font: Default / Tech / Round
- Hero on/off, stats on cards on/off, which home rails to show and in what order, region, plus the existing themes and accent colour.

### 🎓 Easy piano tutorial (with the phone)
- Press **🎹 Piano tutorial** on any video (or the ✨ Easy button in PianoSense). Easy mode shows only the main melody on two big octaves, with a giant glowing **PRESS Z · C4** hint, combo counter, sparkles, and a dock that pulses to the beat. The companion cheers every 10-hit combo.
- On the phone, open the **🎓 Tutorial** tab and **paste a song link** (or type a song name). The PC opens it with the piano tutorial, and the phone shows the same key to press live, with a glowing touch piano you can play on. Saved songs can be started as **Learn** or **Play** from the phone too.

### More features
- 🎚 **Audio FX:** 5-band equalizer, presets (Bass, Vocal, Anime, Night, Cinema, Lo-fi), volume boost up to 250%.
- 🎨 **Themes:** Cyber, Sakura, Crimson, Matrix, Void, Sunset. Custom accent colour (it also recolours YouTube's progress bar), glass blur, and an **ambient glow** that follows the video's colours.
- 🖼 **Mini player** (always on top, bottom-right corner) and a 📌 **pin on top** button.
- 🎯 **Focus mode:** hide Shorts, comments and the recommendations sidebar.
- 🌙 **Sleep timer:** 15 / 30 / 60 / 90 minutes.
- 📸 **Save a video frame** as a PNG (`Pictures/NeoTube`).
- ⏩ **Speed control** from 0.25× to 4×.
- ⌨ **Global shortcuts and media keys:** work even when the app is in the background.
- 🔊 Live audio spectrum visualiser in the title bar. Tray icon. The app remembers its window size and all settings.

## Shortcuts

| Keys | Action |
|---|---|
| Ctrl+K | Search |
| Ctrl+P | Piano trainer |
| Ctrl+[ / ] | Speed − / + |
| Ctrl+Shift+S | Save video frame |
| Ctrl+Shift+Space | Play/Pause (global) |
| Ctrl+Shift+→ | Next video (global) |
| Ctrl+Shift+M | Mini player (global) |
| Alt+← / → | Back / Forward |

## Install / run

**Option 1 — download the ready-made .exe:** every push to this repo triggers a GitHub Actions build (*Build NeoTube X desktop app*). Open the repo's **Actions** tab, select the latest run, and download the `NeoTube-X-Windows` artifact. It contains the installer (`NeoTube X Setup 1.0.0.exe`) and the portable exe.

**Option 2 — build it yourself (Windows, with Node.js 18+ installed):**
```bash
cd neotube
npm install
npm start            # run the app
npm run dist:win     # creates the installer + portable exe in dist/
```

## Notes
- The app loads the official youtube.com site, so you can sign in, use your subscriptions and history, and get recommendations as usual. It has no ad blocking.
- The built-in characters are original designs inspired by the "demon-hunter swordsman" style. They are not copies of any anime's characters. For a specific character, load your own model with **Load model…**.
- Piano detection works best on piano and solo-instrument music (for example "anime OST piano"). With full songs that have vocals and drums it detects the main melody and chords approximately.
