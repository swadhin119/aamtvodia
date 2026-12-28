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
	"Temple City Passenger Run": "टेंपल सिटी यात्रा", "Alpine Scenic Coach Route": "अल्पाइन सफर", "Sea Bridge Express": "सी ब्रिज एक्सप्रेस", "Night Rain Shift": "बारिश की नाइट शिफ्ट",
}

static func install() -> void:
	var t := Translation.new()
	t.locale = "hi"
	for k: String in HI:
		t.add_message(k, HI[k])
	TranslationServer.add_translation(t)
