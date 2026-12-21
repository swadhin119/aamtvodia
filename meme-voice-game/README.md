# Meme Nakal Star 🎤

Android meme voice-imitation party game. A random meme plays on the stage's big screen;
each player imitates it into the mic, the recording plays on stage for everyone, and the
game scores how close the imitation is (dialogue, tone, rhythm, timing). Score below 40% = 0 points.

## Modes
- **Solo** – one player.
- **Ek Phone (Pass & Play)** – 2–4 players share one phone.
- **Party (Wi-Fi / hotspot)** – one phone hosts, up to 3 more join (max 4). Every phone hears every imitation.
  Hosts are found automatically on the same network, or join by typing the host IP.

## Layout
- `src/` – native shell: WebView, mic recorder (16 kHz WAV), local TCP/UDP multiplayer bridge.
- `assets/www/` – stage graphics, game logic (`game.js`), voice scorer (`scorer.js`), memes.
- `tools/prepare_memes.py` – converts source meme videos into `assets/www/memes` (≤8 s, 360p).

## Build
Needs JDK 17+ and an Android SDK with `platforms;android-34` and `build-tools;35.0.0`:

    ANDROID_HOME=/path/to/sdk ./build.sh

Output: `MemeNakalStar.apk`. A signing key `release.keystore` is created on first build (not committed);
keep it to ship updates that install over the old version.
