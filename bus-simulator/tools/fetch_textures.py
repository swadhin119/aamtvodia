"""ph.py <outdir> <res> name:map,map ...   Downloads Poly Haven textures (CC0) in parallel."""
import sys, json, subprocess, concurrent.futures as cf, os
out, res = sys.argv[1:3]
def get(u, p): subprocess.run(["curl", "-s", "-f", "-m", "80", "--retry", "2", "-A", "asset-fetch/1.0", u, "-o", p], check=True)
def one(a):
    n, _, maps = a.partition(":"); d = f"{out}/{n}"; os.makedirs(d, exist_ok=True)
    try:
        get(f"https://api.polyhaven.com/files/{n}", d + "/files.json"); F = json.load(open(d + "/files.json")); r = []
        for m in maps.split(","):
            e = F.get(m) or {}; e = e.get(res) or {}; e = e.get("jpg") or e.get("png") or {}
            if not e: r.append(f"no {m} ({list(F)[:12]})"); continue
            p = f"{d}/{m}.{e['url'].rsplit('.', 1)[1]}"; os.path.exists(p) or get(e["url"], p); r.append(m)
        return n, r
    except Exception as x: return n, repr(x)[:120]
with cf.ThreadPoolExecutor(8) as ex:
    for r in ex.map(one, sys.argv[3:]): print(*r)
