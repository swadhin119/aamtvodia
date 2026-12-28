# Ultimate Bus Simulator

Godot 4.8 (Standard) + GDScript, Android ke liye.

## Game
- 7.2 x 7.2 km open map, 70 km se zyada sadak, 21 stop: temple city, harbour city, Sambalpur, Puri, Konark, samundar paar ka tapu, sea bridge, highway aur pahadi gaon
- Sirf bus ke aas-paas ka map load rehta hai. Aage badhne par peeche ka hissa hat jata hai, wapas aane par phir ban jata hai
- 7 missions + Free Drive (din, shaam, raat, baarish, ya chalta hua din-raat)
- Hare bay mein ruko, passengers chadhao, phir time ke andar destination pahuncho. Takkar par ₹100 fine
- Chalane se pehle: chabi (KEY) dabao, START dabaye rakho jab tak engine chalu ho, phir handbrake (P) chhodo. Settings > Starting > Auto se ye seedha ho jata hai
- Full map par stop dabao to GPS route ban jata hai; minimap aur cockpit screen par bhi dikhta hai
- Garage: 2 buses, apna rang, metallic aur gloss paint. Kamai se `High Torque Coach` lo, usse Alpine mission khulta hai
- Multiplayer: 8 log tak ek hi map par, ek hi Wi-Fi/hotspot se ya internet room code se
- English / Hindi, graphics Low / Medium / High / Ultra, FPS counter

## Controls
| Phone | PC |
|---|---|
| Steering wheel ghumao (Settings mein Buttons ya Tilt bhi) | A / D ya Left / Right |
| GO | W / Up |
| BRAKE (rukne ke baad reverse) | S / Down |
| KEY / START / STOP (engine) | K |
| P (handbrake) | P |
| View / Reset / Lights / Pause | C / R / L / Esc |
| Minimap dabao = full map | M |
| Screen par ungli ghumao = idhar-udhar dekho | |

## Multiplayer
1. Menu > Multiplayer, apna naam likho.
2. **Same Wi-Fi / hotspot:** ek player `Host a game` dabaye. Baaki phones par game list mein dikhega; na dikhe to host ka address (host ki screen par upar likha hai) type karo. Internet nahi chahiye.
3. **Internet:** ek player `Create a room` dabaye, 6 akshar ka code doston ko do, woh `Join room` karein.
4. Mausam aur destination host chunta hai (full map par stop dabao). Pause karne par baaki log chalte rehte hain.

Dhyan rahe: internet room muft public MQTT servers (EMQX, HiveMQ, Mosquitto) se chalta hai jo testing ke liye hain, uptime ki guarantee nahi. Sirf player ka naam aur bus ki jagah/haalat jati hai, par code jaanne wala dekh sakta hai. Play Store release se pehle apna server lagao: `BROKERS` in `scripts/net.gd`. Baaki traffic har phone par alag hota hai. Missions akele ke liye hain.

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
- `scripts/people.gd`, `scripts/crowd.gd`: log, queue, gaadiyon ke driver
- `scripts/net.gd`, `scripts/remote_bus.gd`: multiplayer
- `scripts/main.gd`: missions, HUD, menu
- `tools/`: models (Blender 4), textures aur map banane wali scripts; `coach_high_poly.blend` source model hai
- `tests/`: touch input se poora game khelne wale tests

      godot --headless --fixed-fps 60 --path . res://tests/drive_test.tscn -- ui   # ya physics, people, stream, 0 se 6; multiplayer test `drive_test.gd` ke upar likha hai

Gaadiyan aur buildings code se bante hain. Sadak, zameen, deewar, asmaan, ped aur zyada tar engine/ambience sounds asli CC0 scans aur recordings hain: list aur missing assets `assets/CREDITS.md` mein. Font Rajdhani hai (SIL Open Font License, `assets/fonts/OFL.txt`).
