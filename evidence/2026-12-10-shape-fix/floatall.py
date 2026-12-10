import sys, math
sys.argv=[sys.argv[0]]
src = open("pinhit.py").read()
exec(src.split("rays = []")[0])
recs = []
for f in glob.glob(os.path.join(AC, "blocks", "*.jsonl")):
    for line in open(f):
        if '"position"' not in line: continue
        r = json.loads(line)
        n = names.get(str(r["archetype"]), "")
        if n in models and not n.startswith(("prop_", "prefab_")): recs.append((n, r))
print("recs", len(recs))
def wbox(n, r):
    m = members(models[n].split("#")[0].rsplit("@", 1)[-1])
    if not m: return None
    nt, mn, mx, g = m.get(n) or next(iter(m.values()))
    q = r["rotation"]; s = (abs(r["scale"][0]),)*2 + (abs(r["scale"][1]),)
    pts = [qrot(q, [(mx if (c>>i)&1 else mn)[i]*s[i] for i in range(3)]) for c in range(8)]
    return nt, [min(p[i] for p in pts) + r["position"][i] for i in range(3)], [max(p[i] for p in pts) + r["position"][i] for i in range(3)]
high = [(n, r) for n, r in recs if r["position"][2] > 25]
print("high origins", len(high))
grid = {}
for n, r in recs:
    grid.setdefault((int(r["position"][0]//128), int(r["position"][1]//128)), []).append((n, r))
out = []
for n, r in high:
    b = wbox(n, r)
    if not b: continue
    nt, lo, hi = b
    if lo[2] < 20 or nt < 500 or max(hi[0]-lo[0], hi[1]-lo[1]) < 10: continue
    gx, gy = int(r["position"][0]//128), int(r["position"][1]//128)
    sup = False
    for dx in (-1,0,1):
        for dy in (-1,0,1):
            for n2, r2 in grid.get((gx+dx, gy+dy), []):
                if r2 is r: continue
                b2 = wbox(n2, r2)
                if b2 and b2[1][0] < hi[0] and b2[2][0] > lo[0] and b2[1][1] < hi[1] and b2[2][1] > lo[1] and b2[2][2] >= lo[2]-3 and b2[1][2] < lo[2]:
                    sup = True; break
            if sup: break
        if sup: break
    if not sup: out.append((round(lo[2]), n, nt, [round(v) for v in r["position"][:2]], [round(hi[i]-lo[i]) for i in range(3)], r["id"], r.get("flags")))
out.sort(reverse=True)
print("floating", len(out))
for o in out: print(o)
