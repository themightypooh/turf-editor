import json, os, glob, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
AC = r"C:\Users\themi\Projects\turf-editor\library\area-cache"
names = json.load(open(os.path.join(AC, "names.json")))
models = json.load(open(os.path.join(AC, "model_ids.json")))
pat = re.compile(r"_exterior", re.I)
rows = {}
for f in glob.glob(os.path.join(AC, "blocks", "*.jsonl")):
    for line in open(f):
        if '"position"' not in line: continue
        r = json.loads(line)
        n = names.get(str(r["archetype"]), "")
        if not pat.search(n) or n not in models: continue
        rows.setdefault(n, []).append((round(r["position"][2]), r.get("flags"), r.get("scope"), r["id"], [round(v) for v in r["position"][:2]]))
print("names", len(rows), "placements", sum(len(v) for v in rows.values()))
for n, v in sorted(rows.items(), key=lambda kv: -max(x[0] for x in kv[1]))[:80]:
    if not n.startswith("prop_"): print(n, len(v), [(x[0], x[4]) for x in v[:3]])
