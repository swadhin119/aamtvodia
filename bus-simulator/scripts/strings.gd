class_name Strings
extends RefCounted
## Hindi translations; the keys are the English text shown in the game.

const HI := {
	"Play": "खेलें", "Garage": "गैराज", "Settings": "सेटिंग", "Language": "भाषा", "Back": "वापस", "Map": "नक्शा", "Start": "शुरू करें", "Drive": "चलाएं",
	"Choose a mission": "मिशन चुनें", "Free Drive": "फ्री ड्राइव", "Reward": "इनाम", "Time": "समय", "passengers": "यात्री", "No timer, no fines": "न समय सीमा, न जुर्माना",
	"Explore the whole map": "पूरा नक्शा घूमें", "Selected": "चुनी गई", "Select": "चुनें", "Buy": "खरीदें", "Paint": "रंग", "Colour": "रंग", "Shade": "गहराई", "Brightness": "चमक", "Metallic": "मेटैलिक",
	"Top speed": "अधिकतम गति", "Graphics": "ग्राफिक्स", "Low": "कम", "Medium": "मध्यम", "High": "अच्छा", "Ultra": "अल्ट्रा", "Sound": "आवाज़", "Show FPS": "FPS दिखाएं", "On": "चालू", "Off": "बंद",
	"Pause": "रोकें", "View": "कैमरा", "Reset": "रीसेट", "Lights": "लाइट", "GO": "चलो", "BRAKE": "ब्रेक", "HORN": "हॉर्न", "Horn": "हॉर्न", "Day and night": "दिन और रात", "Air": "एयर", "Electric": "इलेक्ट्रिक", "Musical": "म्यूज़िकल", "Gear": "गियर", "Paused": "रुका हुआ", "Resume": "जारी रखें", "Restart": "फिर से", "Menu": "मेन्यू",
	"Play again": "फिर खेलें", "Mission complete!": "मिशन पूरा!", "Mission failed": "मिशन असफल", "Time left": "बचा समय", "Crashes": "टक्कर", "Earned": "कमाई", "Time ran out.": "समय समाप्त हो गया।",
	"Pick up at": "यहां से यात्री लें", "Boarding": "चढ़ रहे हैं", "Getting off": "उतर रहे हैं", "Drive to": "यहां जाएं", "Stop inside the marked bay": "निशान वाली जगह पर रुकें", "All aboard!": "सब बैठ गए!",
	"Crash! Fine:": "टक्कर! जुर्माना:", "Crash!": "टक्कर!", "Back on the road": "सड़क पर वापस", "Arrived!": "पहुंच गए!", "Tap a stop to set a route": "रास्ता चुनने के लिए स्टॉप दबाएं", "Needs": "चाहिए", "Loading": "लोड हो रहा है",
	"Easy": "आसान", "Hard": "कठिन", "Day": "दिन", "Sunset": "शाम", "Night": "रात", "Rain": "बारिश", "Fog": "कोहरा", "Clear": "साफ", "Night rain": "रात की बारिश", "Weather": "मौसम",
	"City Coach": "सिटी कोच", "High Torque Coach": "हाई टॉर्क कोच", "Bhubaneswar Bus Terminal": "भुवनेश्वर बस टर्मिनल", "Puri Bus Stand": "पुरी बस स्टैंड", "Mountain Depot": "माउंटेन डिपो", "Alpine Village": "अल्पाइन गांव",
	"Harbour Depot": "हार्बर डिपो", "Harbour City Centre": "हार्बर सिटी सेंटर", "Sandstone Market": "सैंडस्टोन मार्केट", "West Gate": "वेस्ट गेट", "Sea Beach": "समुद्र तट", "Lake View Point": "लेक व्यू पॉइंट", "Highway Dhaba": "हाईवे ढाबा", "Green Valley": "ग्रीन वैली",
	"Bank": "बैंक", "Bus market": "बस बाज़ार", "Loan": "लोन", "Insurance": "बीमा", "Every shift": "हर शिफ्ट", "Your drivers": "आपके ड्राइवर", "Total": "कुल", "shifts at": "शिफ्ट, हर बार", "Your limit is": "आपकी सीमा है", "It grows with rank and rating.": "रैंक और रेटिंग के साथ बढ़ती है।",
	"Still to pay": "बाकी रकम", "Shifts left": "बाकी शिफ्ट", "Missed": "चूकी किस्तें", "Pay off now": "अभी पूरा चुकाएं", "The instalment is taken after every shift. If it is missed three times in a row, the bank sells one of your buses.": "हर शिफ्ट के बाद किस्त कटती है। लगातार तीन किस्तें चूकीं तो बैंक आपकी एक बस बेच देगा।",
	"Pays 75% of crash fines and of the damage. Counts from the next shift.": "टक्कर के जुर्माने और नुकसान का 75% देता है। अगली शिफ्ट से लागू।", "The fares of your own shift come on top.": "आपकी अपनी शिफ्ट का किराया इसके ऊपर है।",
	"Shifts until new offers:": "नई बसें इतनी शिफ्ट बाद:", "A driver with one of your spare buses earns more.": "जिस ड्राइवर के पास आपकी खाली बस हो वह ज़्यादा कमाता है।", "Second-hand": "सेकंड हैंड", "years old": "साल पुरानी", "New": "नई", "In use": "चल रही है", "Yours": "आपकी", "Drive this bus": "यह बस चलाएं", "Sell": "बेचें", "Tap again to sell": "बेचने को फिर दबाएं",
	"On loan": "लोन पर", "One loan at a time": "एक समय में एक लोन", "Over your loan limit": "लोन सीमा से ज़्यादा", "(not paid in full!)": "(पूरी नहीं चुकी!)", "The bank took and sold a bus:": "बैंक ने बस लेकर बेच दी:", "The loan is paid off!": "लोन चुक गया!", "Breakdown! The mechanic got the bus going again:": "बस खराब! मैकेनिक ने चालू कर दी:",
	"Express Coach": "एक्सप्रेस कोच", "Grand Tourer": "ग्रैंड टूरर",
	"Career": "करियर", "Mode": "मोड", "Start shift": "शिफ्ट शुरू करें", "Next shift": "अगली शिफ्ट", "Drive on": "घूमते रहें", "Shift complete!": "शिफ्ट पूरी!", "Choose a line": "लाइन चुनें", "Still driving": "अभी चला रहे हैं",
	"Rating": "रेटिंग", "Passengers": "यात्री", "Fares": "किराया", "Tips": "टिप", "Fines": "जुर्माना", "Your drivers earned": "आपके ड्राइवरों की कमाई", "Promoted!": "प्रमोशन!", "Diesel": "डीज़ल", "Fill up": "टंकी भरें", "Bus condition": "बस की हालत", "Repair": "मरम्मत",
	"Hire a driver": "ड्राइवर रखें", "All drivers hired": "सभी ड्राइवर रखे गए", "Drivers": "ड्राइवर", "per shift": "प्रति शिफ्ट", "Shift no.": "शिफ्ट नं.", "stops": "स्टॉप", "on board": "सवार", "done": "पूरा",
	"On time!": "समय पर!", "Late. Half a star lost": "देर हो गई। आधा स्टार कटा", "Tank empty! The service van brought diesel:": "टंकी खाली! सर्विस वैन डीज़ल लाई:", "Team bonus": "टीम बोनस", "Team level": "टीम लेवल", "Carried together": "साथ मिलकर ले गए", "Team bonus when everybody has finished": "सबके पहुंचने पर टीम बोनस",
	"Tap Start shift when everybody is here": "सब आ जाएं तो शिफ्ट शुरू करें दबाएं", "The host starts the shift": "शिफ्ट होस्ट शुरू करेगा",
	"Career: the host starts a shift, everybody drives the same line and earns for their own career. If all finish, there is a team bonus.": "करियर: होस्ट शिफ्ट शुरू करता है, सब एक ही लाइन चलाते हैं और अपने करियर के लिए कमाते हैं। सब पहुंचें तो टीम बोनस मिलता है।",
	"Trainee Driver": "ट्रेनी ड्राइवर", "City Driver": "सिटी ड्राइवर", "Route Driver": "रूट ड्राइवर", "Senior Driver": "सीनियर ड्राइवर", "Express Driver": "एक्सप्रेस ड्राइवर", "Route Captain": "रूट कैप्टन", "Fleet Owner": "बस मालिक",
	"City Circle": "सिटी सर्कल", "Temple Line": "टेंपल लाइन", "Harbour Shuttle": "हार्बर शटल", "Coast Line": "तटीय लाइन", "West Highway": "वेस्ट हाईवे", "Forest Line": "वन लाइन", "Hill Express": "हिल एक्सप्रेस", "Odisha Grand Tour": "ओडिशा ग्रैंड टूर",
	"KEY": "चाबी", "START": "स्टार्ट", "STOP": "बंद", "Key": "चाबी", "Auto": "अपने आप", "Starting": "स्टार्ट", "Gloss": "चमकदार परत",
	"Turn the key: tap KEY": "चाबी घुमाएं: चाबी दबाएं", "Hold START until the engine runs": "इंजन चालू होने तक स्टार्ट दबाए रखें", "Release the handbrake: tap P": "हैंडब्रेक छोड़ें: P दबाएं", "Ready. Have a safe trip!": "तैयार। शुभ यात्रा!",
	"Start the engine first": "पहले इंजन चालू करें", "Release the handbrake (P)": "हैंडब्रेक छोड़ें (P)", "Wait until the door is closed": "दरवाज़ा बंद होने तक रुकें", "Stop the bus first": "पहले बस रोकें",
	"Sambalpur Bus Stand": "संबलपुर बस स्टैंड", "Konark Bus Stand": "कोणार्क बस स्टैंड", "Konark Beach": "कोणार्क तट", "Island Market": "द्वीप बाज़ार", "Island Lighthouse": "द्वीप लाइटहाउस", "Daringbadi": "दारिंगबाड़ी", "Forest Checkpost": "वन चेकपोस्ट", "Coast Road": "तटीय सड़क", "Riverside Dhaba": "रिवरसाइड ढाबा",
	"Island Sea Bridge Run": "द्वीप समुद्री पुल यात्रा", "Konark Coast Special": "कोणार्क तटीय स्पेशल", "Daringbadi Hill Service": "दारिंगबाड़ी पहाड़ी सेवा",
	"Steering": "स्टीयरिंग", "Wheel": "पहिया", "Buttons": "बटन", "Tilt": "फोन झुकाकर", "Sensitivity": "संवेदनशीलता",
	"Multiplayer": "मल्टीप्लेयर", "Your name": "आपका नाम", "Same Wi-Fi or hotspot": "एक ही Wi-Fi या हॉटस्पॉट", "Internet": "इंटरनेट", "Host a game": "गेम होस्ट करें", "Create a room": "रूम बनाएं", "Join room": "रूम में जाएं", "Join by address": "पते से जुड़ें", "Room code": "रूम कोड",
	"Looking for games nearby...": "आस-पास के गेम खोज रहे हैं...", "Connecting...": "जुड़ रहे हैं...", "Room": "रूम", "players": "खिलाड़ी", "you": "आप", "Leave room": "रूम छोड़ें", "Joined": "आ गए", "Left": "चले गए", "New destination": "नई मंज़िल", "arrived": "पहुंच गए", "arrived first!": "सबसे पहले पहुंचे!", "You arrived first!": "आप सबसे पहले पहुंचे!",
	"The host sets the destination": "मंज़िल होस्ट चुनता है", "Room not found": "रूम नहीं मिला", "The room is full": "रूम भरा हुआ है", "The host closed the room": "होस्ट ने रूम बंद कर दिया", "Connection lost": "कनेक्शन टूट गया", "No internet connection": "इंटरनेट कनेक्शन नहीं है", "Could not open the room": "रूम नहीं खुल सका", "A room code has 6 letters": "रूम कोड में 6 अक्षर होते हैं", "This is not a valid address": "यह पता सही नहीं है",
	"Up to 8 players drive on the same map. The host picks weather and destination. Other traffic is different on every phone.": "एक ही नक्शे पर 8 खिलाड़ी तक। मौसम और मंज़िल होस्ट चुनता है। बाकी ट्रैफिक हर फोन पर अलग होता है।",
	"Uses a free public server. Only your player name, your bus and your shift results are sent, but anyone with the code can see them.": "मुफ्त सार्वजनिक सर्वर का उपयोग। सिर्फ आपका खिलाड़ी नाम, बस और शिफ्ट का हिसाब भेजा जाता है, पर कोड जानने वाला कोई भी इन्हें देख सकता है।",
	"What's new": "नया क्या है", "Show": "देखें", "Open": "खोलें", "Drive there": "वहां चलें", "Fuel station": "पेट्रोल पंप", "Nearest fuel station": "पास का पंप", "Test drive (free)": "टेस्ट ड्राइव (मुफ्त)", "Still needed:": "और चाहिए:", "Or on a loan: Career > Bus market": "या लोन पर: करियर > बस बाज़ार",
	"Fuel stations are red on the map.": "नक्शे पर लाल निशान पेट्रोल पंप हैं।",
	"A small bus with 25 seats and a roof carrier. The test drive is free.": "25 सीट और छत के कैरियर वाली छोटी बस। टेस्ट ड्राइव मुफ्त है।",
	"30 berths in two decks and a luggage bay. The test drive is free.": "दो मंज़िल में 30 बर्थ और सामान की डिक्की। टेस्ट ड्राइव मुफ्त है।",
	"Eight on the map. Stop in the bay for diesel, oil, tyres, brakes, repairs and a wash.": "नक्शे पर आठ पंप। डीज़ल, ऑयल, टायर, ब्रेक, मरम्मत और धुलाई के लिए निशान में रुकें।",
	"A porter loads parcels at the stops, in missions and in the career. They pay extra.": "मिशन और करियर में स्टॉप पर कुली पार्सल चढ़ाता है। इसका अलग पैसा मिलता है।",
	"Oil, engine, tyres, brakes and washing for your bus.": "आपकी बस का ऑयल, इंजन, टायर, ब्रेक और धुलाई।",
	"Mini Bus": "मिनी बस", "Sleeper Coach": "स्लीपर कोच", "Seats": "सीटें", "Parcels": "पार्सल", "Bigger bus": "बड़ी बस",
	"Workshop": "वर्कशॉप", "Engine oil": "इंजन ऑयल", "Change oil": "ऑयल बदलें", "Engine and body": "इंजन और बॉडी", "Tyres": "टायर", "New tyres": "नए टायर", "Brakes": "ब्रेक", "New brakes": "नए ब्रेक", "Clean": "सफाई", "Wash": "धुलाई", "Everything": "सब कुछ",
	"Old oil wears the engine three times as fast. Worn tyres slide, worn brakes stop late, a dirty bus gets fewer tips.": "पुराना ऑयल इंजन को तीन गुना तेज़ी से घिसता है। घिसे टायर फिसलते हैं, घिसे ब्रेक देर से रोकते हैं, गंदी बस को कम टिप मिलती है।",
	"Fuel and workshop": "डीज़ल और वर्कशॉप", "Leave the parcels": "पार्सल छोड़ दें", "Loading parcels": "पार्सल चढ़ रहे हैं", "Unloading parcels": "पार्सल उतर रहे हैं", "Parcel delivered": "पार्सल पहुंचा", "Parcels delivered": "पार्सल पहुंचाए", "some were damaged": "कुछ टूट गए", "Puncture! A tyre was changed:": "पंचर! टायर बदला गया:",
	"Diesel is low. Fuel stations are red on the map.": "डीज़ल कम है। नक्शे पर लाल निशान पेट्रोल पंप हैं।", "The engine needs oil. Stop at a fuel station.": "इंजन को ऑयल चाहिए। पेट्रोल पंप पर रुकें।", "The tyres are worn out.": "टायर घिस गए हैं।", "The brakes are worn out.": "ब्रेक घिस गए हैं।",
	"City Fuel Pump": "सिटी पेट्रोल पंप", "Highway Fuel Pump": "हाईवे पेट्रोल पंप", "Harbour Fuel Pump": "हार्बर पेट्रोल पंप", "Mountain Fuel Pump": "पहाड़ी पेट्रोल पंप", "Sambalpur Fuel Pump": "संबलपुर पेट्रोल पंप", "Konark Fuel Pump": "कोणार्क पेट्रोल पंप", "Island Fuel Pump": "द्वीप पेट्रोल पंप", "Forest Fuel Pump": "वन पेट्रोल पंप",
	"Temple City Passenger Run": "टेंपल सिटी यात्रा", "Alpine Scenic Coach Route": "अल्पाइन सफर", "Sea Bridge Express": "सी ब्रिज एक्सप्रेस", "Night Rain Shift": "बारिश की नाइट शिफ्ट",
}

static func install() -> void:
	var t := Translation.new()
	t.locale = "hi"
	for k: String in HI:
		t.add_message(k, HI[k])
	TranslationServer.add_translation(t)
