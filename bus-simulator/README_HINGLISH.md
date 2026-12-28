# Ultimate Bus Simulator

Godot 4.8 (Standard) + GDScript, Android ke liye.

## Game
- Missions: `Temple City Passenger Run` (left-side traffic) aur `Alpine Scenic Coach Route` (fog, right-side traffic), plus Free Drive
- Green box mein ruko, passengers chadhao, phir amber box wale stop tak time ke andar pahuncho
- Crash par ₹100 fine. Kamai se `High Torque Coach` kharido, usse Alpine mission khulta hai
- Traffic, minimap, 3 camera views, automatic gears, brake lights, engine aur horn sound, auto-save

## Controls
| Phone | PC |
|---|---|
| Arrow buttons | A / D ya Left / Right |
| GO | W / Up |
| BRAKE (rukne ke baad reverse) | S / Down |
| View / Reset / Pause | C / R / Esc |

## Chalana
Godot 4.8 mein `project.godot` import karo aur F5 dabao.

## APK banana
1. Editor > Manage Export Templates se 4.8 templates install karo.
2. Editor Settings > Export > Android mein Java SDK aur Android SDK (build-tools 36.1.0) set karo.
3. Project > Export > Android > Export Project.

Play Store ke liye apna release keystore banao aur sambhal ke rakho.

## Files
- `data/missions.json`, `data/buses.json`: missions aur buses yahin se badlo
- `scripts/world.gd`: road, scenery, stops
- `scripts/bus_controller.gd`: driving aur bus model
- `scripts/main.gd`: missions, HUD, menu
- `tests/`: touch input se poora game khelne wale tests

      godot --headless --fixed-fps 60 --path . res://tests/drive_test.tscn -- ui   # ya 0, 1

Saare models, textures aur sounds code se bante hain, isliye koi third-party asset licence nahi lagta.
