#!/usr/bin/env python3
"""Converts the meme videos from the Drive folder into small game assets.

usage: prepare_memes.py <folder-with-mp4s> <assets/www/memes>
Writes NNN.mp4 (<=8 s, 360p, mono AAC), NNN.wav (scorer audio), NNN.jpg (poster) and memes.json.
"""
import json, os, re, subprocess, sys

SRC, DST = sys.argv[1], sys.argv[2]
MAX_SEC = 8.0
SKIP = {"Purple_canyon_YouTube_intro_-_Made_with_Clipchamp_3_EyDxEI8.mp4", "Clapping.mp4"}
RENAME = {
    "c159ebfb.mp4": "Mystery Meme",
    "YTDown.com_YouTube_Funny-arab-idol-funny-meme-arabidol-boy_Media_9KWyUwQs12I_001_1080p.mp4": "Arab Idol Boy",
    "SSYouTube.online_sabas sabash carry minati meme template download link in description_720p.mp4": "Shabash Shabash (CarryMinati)",
    "(Ahhh....🤣) Funny laughing Meme .mp4": "Ahhh... Funny Laugh",
    "Aaj_Mood_Nahi_Karraha_Kaal_Dekhte_Hai_Is_Kaam_Ko.._Dhruv_Rathee_Green_Screen_Meme_Vfx_Noob_720p.mp4": "Aaj Mood Nahi Kar Raha, Kal Dekhte Hai",
    "aaj mood nhi dhruv.mp4": "Aaj Mood Nahi (Dhruv)",
    "Tere_pichwade_se_dhua_nikal_jaga_Raja_gujjar_meme_template_Re_betich_d_ke_memetemps_20lakh_chain_720p.mp4": "Dhua Nikal Jayega (Raja Gujjar)",
    "maa_chud_gayi_hindustani_bhau_memes_template_template_meme_template_MEMES_OFFICIAL_001_720p.mp4": "Hindustani Bhau Classic",
    "Abhi_batata_hu_memes_l_Ruk_tere_ko_abhi_batata_hu_memes_template_hindustani_bhau_memes_template_720p.mp4": "Ruk Tere Ko Abhi Batata Hu",
    "lekin_1second_Carry_Minati_meme_Carryminati_1_second_meme_l_carry_no_copyright_memes_360p.mp4": "Lekin 1 Second (CarryMinati)",
    "Mahatma_Gandhi_meme_template_jis_rah_pe_tum_chal_rahe_ho_beta_Lage_rahe_munna_bhai_720p_1080p_720P.mp4": "Jis Raah Pe Tum Chal Rahe Ho Beta",
    "Dimag_Kharab_Ho_Jayega_Meme_Template_Amma_Behen_Pe_Aa_Jaunga_Full_Video_indian_Meme_Templates_480p.mp4": "Dimag Kharab Ho Jayega",
    "Saanp_ko_dekha_or_tere_ko_dekha_to_phela_saanp_ko_chor_kar_tere_ko_marna_padega_-_meme_480p.mp4": "Saanp Ko Dekha Aur Tere Ko Dekha",
    "Mere Sath Aanyay Hua Hai   Rajiv Talwar Meme Template   Trending Meme Templates Indian Meme Temp.mp4": "Mere Saath Anyay Hua Hai",
    "Yeh_Toh_Latest_News_Hai_Funny_Meme_Template_4k_Taarzan_The_Wonder_Car_Movie_720p60.mp4": "Yeh Toh Latest News Hai",
    "Ab_Dekh_Tu_Meme_Template_Puneet_Superstar_Ab_Tu_Gaya_Beta_Meme_720p.mp4": "Ab Tu Gaya Beta (Puneet Superstar)",
    "Ha_Malum_Hai_Chal_Apne_Baap_Ko_Mat_Sikha_Meme_Template_Akshay_Kumar_720p_1.mp4": "Haan Maloom Hai, Baap Ko Mat Sikha",
    "Raja_Ji_Apni_Shaktiyo_Ka_Pura_Istemaal_Kar_Rahe_Ho_-_CarryMinati_Meme_Template_720p.mp4": "Raja Ji Apni Shaktiyon Ka Istemaal",
    "Lekin_Ye_Sala_Kar_Kya_raha_hai_yaha_par_akshay_kumar_Memes_720P_1.mp4": "Ye Kar Kya Raha Hai Yaha Par",
    "Aamir_Liaquat_Ahh_Ha_Wah_Wah_Wah_Wah_Meme_Template_Full_HD_720p.mp4": "Ahh Ha Wah Wah Wah",
    "Aaj_ke_liye_filhal_itna_hi_-_Munmun_Srivastava_meme_template_1080P.mp4": "Aaj Ke Liye Filhal Itna Hi",
    "Tera_Toh_Game_Bajana_Padega_Babu_Bhaiya_Meme_Meme_Templates_720p.mp4": "Tera Toh Game Bajana Padega",
}
NOISE = re.compile(
    r"(meme[s]?[ _-]?template[s]?|meme[ _]?video|video[ _]?download|download|creator ?ne+d|"
    r"no[ _]copyright|full[ _]?hd|\(?\d{3,4}p(60)?\)?|_?hd\)?|\bmeme[s]?\b|\btemplate\b|[-_]\d\b)",
    re.I)


def title_of(fname):
    if fname in RENAME:
        return RENAME[fname]
    t = os.path.splitext(fname)[0]
    t = NOISE.sub(" ", t)
    t = re.sub(r"[_\-|.]+", " ", t)
    t = re.sub(r"\(\s*\)", " ", t)
    t = re.sub(r"\s+", " ", t).strip(" -_")
    return " ".join(w if w.isupper() and len(w) > 1 else w.capitalize() for w in t.split())


def dur(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path],
                         capture_output=True, text=True).stdout.strip()
    return float(out or 0)


os.makedirs(DST, exist_ok=True)
memes = []
for i, f in enumerate(sorted(x for x in os.listdir(SRC) if x.lower().endswith(".mp4") and x not in SKIP)):
    src = os.path.join(SRC, f)
    mid = f"{len(memes) + 1:03d}"
    d = min(dur(src), MAX_SEC)
    vout, jout = os.path.join(DST, mid + ".mp4"), os.path.join(DST, mid + ".jpg")
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", src, "-t", str(MAX_SEC),
                    "-vf", "scale='min(480,iw)':-2,fps=24", "-c:v", "libx264", "-preset", "slow", "-crf", "31",
                    "-pix_fmt", "yuv420p", "-profile:v", "main",
                    "-c:a", "aac", "-b:a", "64k", "-ac", "1", "-ar", "44100", "-movflags", "+faststart", vout],
                   check=True)
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-ss", str(min(1.0, d / 2)), "-i", vout, "-frames:v", "1",
                    "-q:v", "6", jout], check=True)
    # separate 16 kHz mu-law WAV for the scorer (parsed in JS, no platform decoder needed)
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", vout, "-vn", "-ac", "1", "-ar", "16000", "-c:a", "pcm_mulaw",
                    os.path.join(DST, mid + ".wav")], check=True)
    memes.append({"id": mid, "title": title_of(f), "dur": round(dur(vout), 2)})
    print(mid, memes[-1]["title"], memes[-1]["dur"])

with open(os.path.join(DST, "memes.json"), "w", encoding="utf-8") as fh:
    json.dump(memes, fh, ensure_ascii=False, indent=1)
print(len(memes), "memes")
