"""List kept placements whose cached mesh is a big, near-box shape (few tris)."""
import json, os, struct, sys, glob, re
import zstandard

AC = r"C:\Users\themi\Projects\turf-editor\library\area-cache"
CACHE = r"C:\Users\themi\Projects\turf-editor\build\map\cache"
names = json.load(open(os.path.join(AC, "names.json")))
models = json.load(open(os.path.join(AC, "model_ids.json")))
SKIP = re.compile(r"_slod|_lod|_proxy|fakeint|^veh_|^light_|^vfx_|^veg_|tree|palm|bush|grass|shrub")
dctx = zstandard.ZstdDecompressor()
memo = {}

def members(off):
    if off in memo:
        return memo[off]
    out = {}
    p = os.path.join(CACHE, off + ".tmc")
    try:
        raw = open(p, "rb").read()
        n = struct.unpack_from("<Q", raw)[0]
        d = dctx.decompress(raw[8:], max_output_size=n)
        at = 4
        nl = struct.unpack_from("<I", d, at)[0]; at += 4
        for _ in range(nl):
            k = struct.unpack_from("<H", d, at)[0]; at += 2 + k + 12
        cnt = struct.unpack_from("<I", d, at)[0]; at += 4
        for _ in range(cnt):
            k = struct.unpack_from("<H", d, at)[0]; at += 2
            name = d[at:at + k].decode(); at += k
            nv, nt = struct.unpack_from("<II", d, at); at += 8
            mins, maxs = [], []
            for ax in range(3):
                vals = struct.unpack_from("<%df" % nv, d, at); at += nv * 4
                mins.append(min(vals) if nv else 0); maxs.append(max(vals) if nv else 0)
            at += nv * 4 + nv * 8 + nt * 12 + nt + nt * 2
            out[name] = (nt, [maxs[i] - mins[i] for i in range(3)], mins[2])
    except Exception as e:
        out = None
    memo[off] = out
    return out

rows = []
for f in glob.glob(os.path.join(AC, "blocks", "*.jsonl")):
    for line in open(f):
        if not line.strip():
            continue
        r = json.loads(line)
        if r.get("kind", "entity") not in ("", "entity"):
            continue
        name = names.get(str(r["archetype"]))
        if not name or SKIP.search(name) or name not in models:
            continue
        res = models[name].split("#")[0]
        off = res.rsplit("@", 1)[-1]
        m = members(off)
        if not m:
            continue
        mem = m.get(name) or next(iter(m.values()), None)
        if not mem:
            continue
        nt, size, zmin = mem
        s = max(abs(r["scale"][0]), abs(r["scale"][1]))
        big = max(size[0], size[1]) * s
        if nt <= int(sys.argv[1]) and big >= float(sys.argv[2]):
            rows.append((name, nt, [round(v * s, 1) for v in size], [round(v, 1) for v in r["position"]], r.get("flags"), r.get("scope"), r["id"]))
rows.sort(key=lambda x: x[3])
print(len(rows))
for x in rows:
    print(*x)
