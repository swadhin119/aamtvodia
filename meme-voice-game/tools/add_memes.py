#!/usr/bin/env python3
"""Appends more memes to an existing assets/www/memes set (keeps the old ids).

usage: add_memes.py <assets/www/memes> <folder> [<folder> ...]
Videos (.mp4) are trimmed like prepare_memes.py. Audio-only memes (.mp3/.m4a/.wav/.ogg) get a stage-screen
video: title card + live waveform, so the game can show them on the LED screen.
Duplicates (same title as an existing meme) are skipped.
"""
import difflib, json, os, re, subprocess, sys, tempfile, textwrap

DST, SRCS = sys.argv[1], sys.argv[2:]
MAX_SEC = 8.0
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
AUDIO = (".mp3", ".m4a", ".wav", ".ogg", ".aac")
RENAME = {
    "wm_6c3c6f74.mp4": "Mystery Meme 2",
    "wm_6caa91ad.mp4": "Mystery Meme 3",
    "wm_Carryminati_Memes_Download.mp4": "CarryMinati Special",
    "Voicy_l Gibberish l.mp3": "Gibberish",
    "Voicy_WHAT THE [...]  IS A KILOMETER.mp3": "What The ... Is A Kilometer",
    "Voicy_WO BULATI HAI MAGAR _ Ft. MODIJI.mp3": "Wo Bulati Hai Magar (Modi Ji)",
    "Voicy_Who do I trust_ Me.mp3": "Who Do I Trust? Me",
    "Voicy_So Beatiful.mp3": "So Beautiful",
}
NOISE = re.compile(r"(^wm_|^voicy_|meme[s]?[ _-]?template[s]?|video[ _]?download|download|\bmeme[s]?\b|\btemplate\b)", re.I)


def title_of(fname):
    if fname in RENAME:
        return RENAME[fname]
    t = os.path.splitext(fname)[0]
    t = NOISE.sub(" ", t)
    t = re.sub(r"[_\-|]+", " ", t)
    t = re.sub(r"\s+", " ", t).strip(" -_.")
    return " ".join(w if w.isupper() and len(w) > 1 else w[:1].upper() + w[1:] for w in t.split())


def norm(t):
    return re.sub(r"[^a-z0-9]", "", t.lower())


def dur(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path],
                         capture_output=True, text=True).stdout.strip()
    return float(out or 0)


def run(args):
    subprocess.run(["ffmpeg", "-y", "-v", "error"] + args, check=True)


with open(os.path.join(DST, "memes.json"), encoding="utf-8") as fh:
    memes = json.load(fh)
seen = [norm(m["title"]) for m in memes]
nxt = max(int(m["id"]) for m in memes) + 1

files = []
for src in SRCS:
    for root, _, fs in os.walk(src):
        files += [os.path.join(root, f) for f in fs if f.lower().endswith((".mp4",) + AUDIO)]
files.sort(key=lambda p: (not p.lower().endswith(".mp4"), os.path.basename(p).lower()))

for src in files:
    f = os.path.basename(src)
    title = title_of(f)
    n = norm(title)
    digits = re.sub(r"\D", "", n)
    if any(difflib.SequenceMatcher(None, n, s).ratio() > 0.85 and re.sub(r"\D", "", s) == digits for s in seen):
        print("skip duplicate:", f)
        continue
    mid = f"{nxt:03d}"
    vout, jout, wout = (os.path.join(DST, mid + e) for e in (".mp4", ".jpg", ".wav"))
    if f.lower().endswith(".mp4"):
        run(["-i", src, "-t", str(MAX_SEC), "-vf", "scale='min(480,iw)':-2,fps=24", "-c:v", "libx264", "-preset", "slow",
             "-crf", "31", "-pix_fmt", "yuv420p", "-profile:v", "main",
             "-c:a", "aac", "-b:a", "64k", "-ac", "1", "-ar", "44100", "-movflags", "+faststart", vout])
    else:
        # audio-only meme: purple stage card with the title and a moving waveform
        with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False, encoding="utf-8") as tf:
            tf.write("\n".join(textwrap.wrap(title, 22)[:3]))
            tfile = tf.name
        fc = ("color=c=0x2a0b4d:s=480x360:r=24[bg];"
              "[0:a]aformat=channel_layouts=mono,dynaudnorm,showwaves=s=440x150:mode=cline:scale=cbrt:draw=full:rate=24:colors=0xffd84d[w];"
              "[bg]drawbox=x=0:y=0:w=iw:h=ih:color=0xff4d6d@0.9:t=6[bg2];[bg2][w]overlay=20:185:shortest=1,"
              f"drawtext=fontfile={FONT}:text='AUDIO MEME':fontcolor=0x5dff8f:fontsize=20:x=(w-tw)/2:y=22,"
              f"drawtext=fontfile={FONT}:textfile={tfile}:fontcolor=white:fontsize=30:line_spacing=8:"
              "x=(w-tw)/2:y=62:box=0,format=yuv420p[v]")
        run(["-i", src, "-t", str(MAX_SEC), "-filter_complex", fc, "-map", "[v]", "-map", "0:a",
             "-c:v", "libx264", "-preset", "slow", "-crf", "30", "-profile:v", "main",
             "-c:a", "aac", "-b:a", "64k", "-ac", "1", "-ar", "44100", "-movflags", "+faststart", "-shortest", vout])
        os.unlink(tfile)
    d = dur(vout)
    if d < 0.4:
        print("skip too short:", f)
        for p in (vout,):
            os.unlink(p)
        continue
    run(["-ss", str(min(1.0, d / 2)), "-i", vout, "-frames:v", "1", "-q:v", "6", jout])
    run(["-i", vout, "-vn", "-ac", "1", "-ar", "16000", "-c:a", "pcm_mulaw", wout])
    memes.append({"id": mid, "title": title, "dur": round(d, 2)})
    seen.append(n)
    nxt += 1
    print(mid, title, round(d, 2))

with open(os.path.join(DST, "memes.json"), "w", encoding="utf-8") as fh:
    json.dump(memes, fh, ensure_ascii=False, indent=1)
print(len(memes), "memes")
