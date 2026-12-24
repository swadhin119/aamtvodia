# Meme Nakal Star 🎤

Android meme voice-imitation party game. A random meme plays on the stage's big screen;
each player imitates it into the mic, the recording plays on stage for everyone, and the
game scores how close the imitation is (dialogue, tone, rhythm, timing). Score below 40% = 0 points.

## Modes
- **Solo** – one player.
- **Ek Phone (Pass & Play)** – 2–4 players share one phone.
- **Party (Wi-Fi / hotspot)** – one phone hosts, up to 3 more join (max 4). Every phone hears every imitation.
  Hosts are found automatically on the same network, or join by typing the host IP.
- **Online Party (internet)** – one player creates a room and shares the 6-letter room code; up to 3 others join
  from anywhere. Traffic goes through free public MQTT relays (EMQX, HiveMQ, Mosquitto as fallbacks, WSS ports
  8084/8884/8081). Messages are AES-GCM encrypted with a key derived from the room code, and the topic is a hash
  of the code, so others on the public relay cannot find or read a room. Audio is sent as 8-bit mu-law WAV.

## v1.7
- Voice chat fix for real phones:
  - The relay is now always the baseline. A direct (WebRTC) link is used for a player only after sound
    arriving on it has actually been measured, and only while its packets keep coming.
  - Each listener tells the speaker "I hear you directly" every second. The speaker stops relaying only
    when every listener has said so.
  - Direct audio is played through the game's WebAudio engine (the same path as game sound).
  - Earlier versions trusted "ICE connected" alone. When the WebView didn't play the direct audio, or
    the phone's native mic was in use (no direct track), nobody heard anything.
- Removed the phone-call audio mode. On some Android 12+ phones it moved all sound to the earpiece.
- Tap the call bar for a status report (mic, packets, relay counts) to screenshot when something is wrong.

## v1.6
- Online mode is built for bad mobile networks:
  - connects to all relay brokers at once, and each one reconnects in the background (half-open sockets
    are detected);
  - game messages are numbered, acknowledged, re-sent until they arrive, and delivered in order;
  - live voice is best-effort;
  - a player is dropped only after 60 s without contact, and a "Net kamzor" badge shows meanwhile;
  - payloads are deflate-compressed before encryption.
  Test: with 30% packet loss and a socket killed every 6 s, a 3-player, 2-round online game finished with
  the same scores on every phone. A 25 s full outage on a client recovered without leaving the room.
- One mic button for voice chat:
  - everyone in a party hears everyone automatically (WebRTC listen-only links, no mic needed);
  - tap 🎙 to turn your mic on or off, or hold it to talk only while held;
  - 🔊 mutes other players;
  - the call bar shows each player's mic state and connection.
  If you turn your mic on during your own recording turn, it turns on after the turn.

## v1.5
- 97 more memes from a second Drive folder (198 in total): 47 videos and 50 audio-only clips.
  Audio-only memes get a stage-screen card (title plus a moving waveform). They are added with
  `tools/add_memes.py`, which keeps existing ids and skips duplicates.

## v1.4
- 📞 The call now works like a normal phone call: players connect directly with WebRTC (Opus codec,
  echo cancellation, low delay). Signaling goes over the existing Wi-Fi/online channel, with the host passing
  messages on.
- If a direct link can't be made within 12 s, or a phone doesn't support WebRTC, that player's voice
  falls back to the relay. The relay now has:
  - an adaptive voice gate that follows background noise, so normal speech is no longer cut off;
  - receiver-side auto volume with a limiter;
  - a smaller jitter buffer.
  The relay sends nothing while everyone is directly connected.
- Android puts audio in communication mode with the loudspeaker on during a call (unless a headset is
  connected). Remote voices are muted while you record your turn.
- A call bar at the top shows who is in the call, who is speaking, and each player's connection:
  🔗 direct, ☁️ relay, ⏳ connecting.

## v1.3
- 📞 Group voice call for all players (Wi-Fi party or online): open mic with voice-activity gating,
  IMA ADPCM 8 kHz (~32 kbit/s per speaker), echo handling (browser AEC on the WebView mic, Android
  AcousticEchoCanceler on VOICE_COMMUNICATION natively, stricter gate while others are heard, outgoing
  audio held while meme/imitation audio plays). The call pauses during your recording turn and resumes after.
  Speaking players are highlighted; 📞 marks who is in the call; separate mic-mute button.

## v1.2
- Two recording engines: native AudioRecord (now tries 5 sources x 5 sample rates, resampled to 16 kHz,
  reports Android's "silenced" state) and the WebView's getUserMedia (granted via onPermissionRequest).
  If a take comes back silent the game switches engine automatically and remembers the one that works.
- 🎤 Mic Test screen: record 3 s, see the live level, play it back, auto-fix, and on-screen diagnostics.

## v1.1
- Recording fix: meme audio ships as WAV and is parsed in JS (no reliance on the WebView's audio decoder),
  failed/silent takes show the reason and a retry instead of silently scoring 0, quiet mics are auto-boosted,
  native recorder falls back across mic sources when one returns silence.
- Live voice: in party modes your imitation streams live to everyone while you speak, plus a hold-to-talk 🎙
  voice-chat button.
- All-time leaderboard (champions + best imitations), saved on the phone.
- More sound: background music, fanfare, airhorn, laugh track, sad trombone, ticks, crowd; 🔊 toggle.

## Layout
- `assets/www/online.js` – minimal MQTT-over-WebSocket client + encrypted room transport.
- `src/` – native shell: WebView, mic recorder (16 kHz WAV), local TCP/UDP multiplayer bridge.
- `assets/www/` – stage graphics, game logic (`game.js`), voice scorer (`scorer.js`), memes.
- `tools/prepare_memes.py` – converts source meme videos into `assets/www/memes` (≤8 s, 360p).

## Build
Needs JDK 17+ and an Android SDK with `platforms;android-34` and `build-tools;35.0.0`:

    ANDROID_HOME=/path/to/sdk ./build.sh

Output: `MemeNakalStar.apk`. A signing key `release.keystore` is created on first build (not committed);
keep it to ship updates that install over the old version.
