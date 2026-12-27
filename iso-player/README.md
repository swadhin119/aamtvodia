# ISO Player

A Windows laptop app: drop in a game ISO, it recognises the console, starts the game and keeps your saves.

| Console | Files | Runs on | Needs from you |
| --- | --- | --- | --- |
| PSP | `.iso` `.cso` | PPSSPP (included) | nothing |
| PlayStation | `.bin/.cue` `.iso` `.img` | built-in PCSX-ReARMed | nothing |
| PlayStation 2 | `.iso` `.cso` | PCSX2 (included) | a BIOS file from your own PS2, chosen once |
| PlayStation 3 | decrypted `.iso` or game folder | RPCS3 (included) | Sony's free `PS3UPDAT.PUP`, chosen once |
| PlayStation 4 | game folder (`eboot.bin`, `sce_sys`) | shadPS4 (included) | a decrypted dump of your own game |
| GameCube, Wii | `.iso` `.gcm` | Dolphin | [download Dolphin](https://dolphin-emu.org/download/), point the app at it once |
| PC game disc | `.iso` | Windows | opens the disc so you can run Setup |

Xbox discs, `.pkg` and `.chd` files and multi-disc PlayStation sets are not supported. Use games you own.

### PS3 and PS4

- **Hardware**: RPCS3 wants a strong processor (6 cores or more is a good start) and shadPS4 also a real graphics
  card. Both need Vulkan and an up-to-date graphics driver. Thin office laptops will not be enough for most games.
- **Which games run**: check the lists at [rpcs3.net/compatibility](https://rpcs3.net/compatibility) and
  [shadps4.net](https://shadps4.net/). PS4 emulation is young, and many games do not start or do not finish yet.
- **First start** of a PS3 game compiles it for your computer and can take several minutes. Later starts are quick.
- PS4 games do not come as ISOs. Drop the dumped folder, or use **Add folder**. A game update goes next to it in a
  folder with the same name plus `-UPDATE`.
- Some PS4 games need system modules from your own console. Put them in
  `%APPDATA%\ISO Player\engines\shadps4-data\user\sys_modules`.

## Saves

Everything is under `Documents\ISO Player\Saves`; the **Saves folder** button opens it.

- **In-game saves** (memory card / memory stick) are kept for every console. On PS2 each game gets its own
  memory card, and the game offers to format it the first time.
- **Continue where you left off**: PlayStation and PS2 games snapshot themselves when you close them.
  PPSSPP, RPCS3 and shadPS4 do not, so save in the game before leaving (on PSP, F2 works too).
- Games are identified by their contents, so moving or renaming an ISO does not lose its saves.

## Development

    npm install
    npm start          # on Linux/macOS, PSP games use the built-in core
    npm test
    npm run dist:win   # downloads the pinned emulator builds, then writes dist/ISO-Player-Setup-*.exe

`src/lib/iso.js` detects the disc, `src/lib/engines.js` configures and starts the native emulators, and
`src/player/` hosts the built-in ones. Set `ISO_PLAYER_HOME` to a folder to keep all data there while testing.

The installer is not code-signed, so Windows SmartScreen asks for confirmation the first time.

GPL-3.0-or-later; see `THIRD_PARTY.md` for the emulators it bundles.
