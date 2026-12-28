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
	"Uses a free public server. Only your player name and the position of your bus are sent, but anyone with the code can see them.": "मुफ्त सार्वजनिक सर्वर का उपयोग। सिर्फ आपका खिलाड़ी नाम और बस की जगह भेजी जाती है, पर कोड जानने वाला कोई भी इन्हें देख सकता है।",
	"Temple City Passenger Run": "टेंपल सिटी यात्रा", "Alpine Scenic Coach Route": "अल्पाइन सफर", "Sea Bridge Express": "सी ब्रिज एक्सप्रेस", "Night Rain Shift": "बारिश की नाइट शिफ्ट",
}

static func install() -> void:
	var t := Translation.new()
	t.locale = "hi"
	for k: String in HI:
		t.add_message(k, HI[k])
	TranslationServer.add_translation(t)
