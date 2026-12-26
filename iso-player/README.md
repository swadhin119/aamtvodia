# ISO Player

A Windows laptop app: drop in a game ISO, it recognises the console, starts the game and keeps your saves.

| Console | Files | Runs on | Needs from you |
| --- | --- | --- | --- |
| PSP | `.iso` `.cso` | PPSSPP (included) | nothing |
| PlayStation | `.bin/.cue` `.iso` `.img` | built-in PCSX-ReARMed | nothing |
| PlayStation 2 | `.iso` `.cso` | PCSX2 (included) | a BIOS file from your own PS2, chosen once |
| GameCube, Wii | `.iso` `.gcm` | Dolphin | [download Dolphin](https://dolphin-emu.org/download/), point the app at it once |
| PC game disc | `.iso` | Windows | opens the disc so you can run Setup |

PS3 and Xbox discs, `.chd` files and multi-disc PlayStation sets are not supported. Use games you own.

## Saves

Everything is under `Documents\ISO Player\Saves`; the **Saves folder** button opens it.

- **In-game saves** (memory card / memory stick) are kept for every console. On PS2 each game gets its own
  memory card, and the game offers to format it the first time.
- **Continue where you left off**: PlayStation and PS2 games snapshot themselves when you close them.
  PPSSPP does not, so on PSP save in the game or press F2 before leaving.
- Games are identified by their contents, so moving or renaming an ISO does not lose its saves.

## Development

    npm install
    npm start          # on Linux/macOS, PSP games use the built-in core
    npm test
    npm run dist:win   # downloads pinned PPSSPP and PCSX2 builds, then writes dist/ISO-Player-Setup-*.exe

`src/lib/iso.js` detects the disc, `src/lib/engines.js` configures and starts the native emulators, and
`src/player/` hosts the built-in ones. Set `ISO_PLAYER_HOME` to a folder to keep all data there while testing.

The installer is not code-signed, so Windows SmartScreen asks for confirmation the first time.

GPL-3.0-or-later; see `THIRD_PARTY.md` for the emulators it bundles.
