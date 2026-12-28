# Ultimate Bus Simulator

Godot 4.8 (Standard) + GDScript, Android ke liye.

## Game
- 7.2 x 7.2 km open map, 70 km se zyada sadak, 21 stop: temple city, harbour city, Sambalpur, Puri, Konark, samundar paar ka tapu, sea bridge, highway aur pahadi gaon
- Sirf bus ke aas-paas ka map load rehta hai. Aage badhne par peeche ka hissa hat jata hai, wapas aane par phir ban jata hai
- Career: 8 bus lines, 7 rank, rating, diesel, repair, driver rakhna; doston ke saath Multiplayer Career bhi
- 7 missions + Free Drive (din, shaam, raat, baarish, ya chalta hua din-raat)
- Hare bay mein ruko, passengers chadhao, phir time ke andar destination pahuncho. Takkar par ₹100 fine
- Chalane se pehle: chabi (KEY) dabao, START dabaye rakho jab tak engine chalu ho, phir handbrake (P) chhodo. Settings > Starting > Auto se ye seedha ho jata hai
- Full map par stop dabao to GPS route ban jata hai; minimap aur cockpit screen par bhi dikhta hai
- Garage: 6 nayi buses (coach, mini bus aur sleeper ke alag 3D model), apna rang, metallic aur gloss paint. Kamai se `High Torque Coach` lo, usse Alpine mission khulta hai
- Multiplayer: 8 log tak ek hi map par, ek hi Wi-Fi/hotspot se ya internet room code se
- English / Hindi, graphics Low / Medium / High / Ultra, FPS counter

## Naya kya hai, kahan milega
- Update ke baad `What's new` page khud khulta hai (home screen par laal button bhi hai): har naye feature ka seedha button.
- Garage mein har bus bina paise ke dekho aur `Test drive (free)` karo. Kharidne ke liye `Buy`, ya loan par Career > Bus market.
- Parcel ab missions mein bhi hain: 3 parcel, ₹30 har ek.
- Free Drive mein full map > `Nearest fuel station` se paas ke pump ka route.
- Version number home screen par upar baayein likha hai.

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

## Career
Menu > Career. Ek shift = ek line par shuru se aakhir tak, har stop par passengers chadhte aur utarte hain.
- **Kamai:** kiraya (passenger aur doori se) + tip (3 star se upar) - takkar ka ₹100 fine. Paisa wahi hai jo Garage mein chalta hai.
- **Rating:** 5 star se shuru. Takkar -1, der se pahunchna (20 s se zyada) -0.5, Reset -0.5.
- **Rank:** XP se badhta hai aur nayi lines kholta hai: City Circle se Odisha Grand Tour tak.
- **Diesel aur haalat:** chalane se diesel ghatta hai, takkar se bus kharab hoti hai aur khinchaav kam hota hai. Tanki khaali ho to service van paise lekar diesel deti hai.
- **Drivers:** Senior Driver rank se 5 tak driver rakho, har shift par ₹180 dete hain.
- **Bank:** rank aur rating ke hisaab se loan. 10 shift (10 % byaaj) ya 20 shift (18 %) mein chukao, kist har shift ke baad katti hai, jaldi chukane par byaaj bachta hai. Lagataar 3 kist chooki to bank ek bus bech deta hai (pehli bus kabhi nahi).
- **Bus market:** har 3 shift par 4 second-hand buses. Umar, km aur haalat ke hisaab se daam. Purani bus sasti hai par jaldi ghisti hai aur poori nayi kabhi nahi hoti. Nayi ya purani, dono cash se ya 20 % down + loan par. Apni bus bech bhi sakte ho (8 tak rakho).
- **Nayi buses:** Mini Bus (25 seat, sasti, kam diesel, sasti service), Sleeper Coach (30 berth, kiraya +60 %), Express Coach (+20 %) aur Grand Tourer (+45 %). Mini aur sleeper ke apne 3D model aur cabin hain; baaki coach ek hi model par hain.
- **Parcel:** stop par rakhe parcel porter khud chadhata aur utarta hai: coach aur sleeper mein side ke luggage bay mein, mini bus mein chhat ke carrier par. Pahunchne par bhada milta hai. Der ho rahi ho to `Leave the parcels`. Har takkar par bhada 20 % kam (40 % se neeche nahi).
- **Workshop** (Career > Workshop): diesel, engine oil, engine aur body, tyre, brake, dhulai. Purana oil engine ko 3 guna tez ghisata hai, ghise tyre fisalte hain, ghise brake der se rokte hain, gandi bus ko kam tip milti hai. Tyre 0 % par puncture.
- **Diesel pump:** map par 8 pump (laal nishaan). Bay mein ruko aur `Fuel and workshop` dabao. Yahan diesel ₹10 per % hai, depot par ₹12. Beech mein chal diye to jitna bhara utna hi paisa.
- **Bima:** ₹60 per shift, takkar ke fine aur nuksaan ka 75 % deta hai.
- Khaali bus wale driver har shift ₹150 zyada late hain.
- Mausam har shift par badalta hai. Beech mein chhodne par us shift ka kiraya nahi milta.

### Multiplayer Career
Menu > Multiplayer > `Mode: Career`, phir room banao. Host `Start shift` dabakar apni khuli hui line chunta hai; sab us line par ek ke peeche ek lagte hain. Har player ke apne passengers aur apni kamai hoti hai, jo uske apne career mein judti hai. Upar baayein live table dikhta hai. Jab sab pahunch jayein to sabko team bonus milta hai (15 %, team level ke saath 35 % tak). Host chala jaye to shift akele poori ho sakti hai. Sabke paas v0.9.1 hona chahiye.

## Multiplayer
1. Menu > Multiplayer, apna naam likho.
2. **Same Wi-Fi / hotspot:** ek player `Host a game` dabaye. Baaki phones par game list mein dikhega; na dikhe to host ka address (host ki screen par upar likha hai) type karo. Internet nahi chahiye.
3. **Internet:** ek player `Create a room` dabaye, 6 akshar ka code doston ko do, woh `Join room` karein.
4. Mausam aur destination host chunta hai (full map par stop dabao). Pause karne par baaki log chalte rehte hain.

Dhyan rahe: internet room muft public MQTT servers (EMQX, HiveMQ, Mosquitto) se chalta hai jo testing ke liye hain, uptime ki guarantee nahi. Sirf player ka naam, bus ki jagah/haalat aur career shift ka hisaab (rank, kamai, passengers) jata hai, par code jaanne wala dekh sakta hai. Play Store release se pehle apna server lagao: `BROKERS` in `scripts/net.gd`. Baaki traffic har phone par alag hota hai. Missions akele ke liye hain; saath mein kaam karne ke liye Multiplayer Career hai.

## Chalana
Godot 4.8 mein `project.godot` import karo aur F5 dabao.

## APK banana
1. Editor > Manage Export Templates se 4.8 templates install karo.
2. Editor Settings > Export > Android mein Java SDK aur Android SDK (build-tools 36.1.0) set karo.
3. Project > Export > Android > Export Project.

Play Store ke liye apna release keystore banao aur sambhal ke rakho.

## Files
- `data/`: missions, buses, career ki lines aur rank yahin se badlo
- `scripts/career.gd`, `scripts/shift.gd`: career ke niyam aur ek shift
- `scripts/world.gd`: map streaming, sadak, GPS route
- `scripts/mats.gd`, `scripts/sky.gd`: PBR materials, mausam, graphics levels
- `scripts/bus_controller.gd`: driving, suspension, lights
- `scripts/people.gd`, `scripts/crowd.gd`: log, queue, gaadiyon ke driver
- `scripts/net.gd`, `scripts/remote_bus.gd`: multiplayer
- `scripts/main.gd`: missions, HUD, menu
- `tools/`: models (Blender 4), textures aur map banane wali scripts; `coach_high_poly.blend` source model hai
- `tests/`: touch input se poora game khelne wale tests

      godot --headless --fixed-fps 60 --path . res://tests/drive_test.tscn -- ui   # ya physics, people, stream, career, 0 se 6, line0 se line7 (lambi line tukdon mein: line7_1_3); multiplayer test `drive_test.gd` ke upar likha hai

Gaadiyan aur buildings code se bante hain. Sadak, zameen, deewar, asmaan, ped aur zyada tar engine/ambience sounds asli CC0 scans aur recordings hain: list aur missing assets `assets/CREDITS.md` mein. Font Rajdhani hai (SIL Open Font License, `assets/fonts/OFL.txt`).
