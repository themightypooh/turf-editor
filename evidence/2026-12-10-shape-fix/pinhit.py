"""Trace Po's pin rays against placed object boxes; print first hits per ray."""
import json, os, struct, glob, sys, math
import zstandard

AC = r"C:\Users\themi\Projects\turf-editor\library\area-cache"
CACHE = r"C:\Users\themi\Projects\turf-editor\build\map\cache"
PINS = os.path.expandvars(r"%APPDATA%\Godot\app_userdata\TURF\map_pins.txt")
names = json.load(open(os.path.join(AC, "names.json")))
models = json.load(open(os.path.join(AC, "model_ids.json")))
dctx = zstandard.ZstdDecompressor()
memo = {}

def members(off):
    if off in memo:
        return memo[off]
    out = {}
    try:
        raw = open(os.path.join(CACHE, off + ".tmc"), "rb").read()
        d = dctx.decompress(raw[8:], max_output_size=struct.unpack_from("<Q", raw)[0])
        at = 4
        nl = struct.unpack_from("<I", d, at)[0]; at += 4
        for _ in range(nl):
            k = struct.unpack_from("<H", d, at)[0]; at += 2 + k + 12
        cnt = struct.unpack_from("<I", d, at)[0]; at += 4
        for _ in range(cnt):
            k = struct.unpack_from("<H", d, at)[0]; at += 2
            name = d[at:at + k].decode(); at += k
            nv, nt = struct.unpack_from("<II", d, at); at += 8
            mn, mx = [], []
            for ax in range(3):
                vals = struct.unpack_from("<%df" % nv, d, at); at += nv * 4
                mn.append(min(vals) if nv else 0); mx.append(max(vals) if nv else 0)
            layers = d[at + nv * 12 + nt * 12: at + nv * 12 + nt * 13]
            at += nv * 4 + nv * 8 + nt * 12 + nt + nt * 2
            out[name] = (nt, mn, mx, sum(1 for l in layers if l == 1))
    except Exception:
        out = None
    memo[off] = out
    return out

def qrot(q, v):
    x, y, z, w = q
    # v' = q v q*
    tx = 2 * (y * v[2] - z * v[1]); ty = 2 * (z * v[0] - x * v[2]); tz = 2 * (x * v[1] - y * v[0])
    return [v[0] + w * tx + (y * tz - z * ty), v[1] + w * ty + (z * tx - x * tz), v[2] + w * tz + (x * ty - y * tx)]

def hit(o, d, mn, mx):
    t0, t1 = -1e9, 1e9
    for i in range(3):
        if abs(d[i]) < 1e-9:
            if o[i] < mn[i] or o[i] > mx[i]:
                return None
            continue
        a, b = (mn[i] - o[i]) / d[i], (mx[i] - o[i]) / d[i]
        t0, t1 = max(t0, min(a, b)), min(t1, max(a, b))
    return t0 if t0 <= t1 and t1 > 0 else None

rays = []
for line in open(PINS):
    p = line.split()
    rays.append((p[0], [float(v) for v in p[2:5]], [float(v) for v in p[6:9]], (float(p[10]), float(p[11]))))
box = [min(r[3][0] for r in rays) - 400, min(r[3][1] for r in rays) - 400, max(r[3][0] for r in rays) + 400, max(r[3][1] for r in rays) + 400]

cands = []
for f in glob.glob(os.path.join(AC, "blocks", "*.jsonl")):
    for line in open(f):
        if '"position"' not in line:
            continue
        r = json.loads(line)
        x, y, z = r["position"]
        if not (box[0] <= x <= box[2] and box[1] <= y <= box[3]):
            continue
        name = names.get(str(r["archetype"]), "?%s" % r["archetype"])
        if name not in models:
            continue
        m = members(models[name].split("#")[0].rsplit("@", 1)[-1])
        if not m:
            continue
        mem = m.get(name) or next(iter(m.values()))
        cands.append((name, r, mem))
print("candidates", len(cands), "box", [round(v) for v in box])

for conj in (False, True):
    print("== rotation", "conjugated" if conj else "as stored")
    for tag, o, d, g in rays:
        hits = []
        for name, r, (nt, mn, mx, glass) in cands:
            q = r["rotation"]
            inv = q if conj else [-q[0], -q[1], -q[2], q[3]]
            s = (abs(r["scale"][0]), abs(r["scale"][0]), abs(r["scale"][1]))
            lo = qrot(inv, [o[i] - r["position"][i] for i in range(3)])
            ld = qrot(inv, d)
            lo = [lo[i] / s[i] for i in range(3)]; ld = [ld[i] / s[i] for i in range(3)]
            t = hit(lo, ld, mn, mx)
            if t is not None:
                hits.append((t, name, nt, [round(v) for v in r["position"]], [round(mx[i] - mn[i]) for i in range(3)], r.get("flags"), r.get("scope"), r["id"]))
        hits.sort()
        print(tag, "ground", g, "|", " ; ".join("%s nt=%d pos=%s size=%s flags=%s %s" % (h[1], h[2], h[3], h[4], h[5], h[7]) for h in hits[:3]))
