# Ultimate Bus Simulator

Godot 4.8 (Standard) + GDScript, Android ke liye.

## Game
- 4.8 x 4.8 km open map, 38 km se zyada sadak: temple city, harbour city, samudra kinara, bay bridge, highway aur alpine pahad
- Sirf bus ke aas-paas ka map load rehta hai. Aage badhne par peeche ka hissa hat jata hai, wapas aane par phir ban jata hai
- 4 missions + Free Drive (din, shaam, raat, baarish, ya chalta hua din-raat)
- Hare bay mein ruko, passengers chadhao, phir time ke andar destination pahuncho. Takkar par ₹100 fine
- Full map par stop dabao to GPS route ban jata hai; minimap aur cockpit screen par bhi dikhta hai
- Garage: 2 buses, apna rang aur metallic paint. Kamai se `High Torque Coach` lo, usse Alpine mission khulta hai
- English / Hindi, graphics Low / Medium / High / Ultra, FPS counter

## Controls
| Phone | PC |
|---|---|
| Arrow buttons | A / D ya Left / Right |
| GO | W / Up |
| BRAKE (rukne ke baad reverse) | S / Down |
| View / Reset / Lights / Pause | C / R / L / Esc |
| Minimap dabao = full map | M |
| Screen par ungli ghumao = idhar-udhar dekho | |

## Chalana
Godot 4.8 mein `project.godot` import karo aur F5 dabao.

## APK banana
1. Editor > Manage Export Templates se 4.8 templates install karo.
2. Editor Settings > Export > Android mein Java SDK aur Android SDK (build-tools 36.1.0) set karo.
3. Project > Export > Android > Export Project.

Play Store ke liye apna release keystore banao aur sambhal ke rakho.

## Files
- `data/`: missions aur buses yahin se badlo
- `scripts/world.gd`: map streaming, sadak, GPS route
- `scripts/mats.gd`, `scripts/sky.gd`: PBR materials, mausam, graphics levels
- `scripts/bus_controller.gd`: driving, suspension, lights
- `scripts/main.gd`: missions, HUD, menu
- `tools/`: models (Blender 4), textures aur map banane wali scripts; `coach_high_poly.blend` source model hai
- `tests/`: touch input se poora game khelne wale tests

      godot --headless --fixed-fps 60 --path . res://tests/drive_test.tscn -- ui   # ya stream, 0, 1, 2, 3

Gaadiyan aur buildings code se bante hain. Sadak, zameen, deewar, asmaan, ped aur zyada tar engine/ambience sounds asli CC0 scans aur recordings hain: list aur missing assets `assets/CREDITS.md` mein. Font Rajdhani hai (SIL Open Font License, `assets/fonts/OFL.txt`).
