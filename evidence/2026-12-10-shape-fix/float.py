import sys
box_arg = [float(v) for v in sys.argv[1].split(",")]
sys.argv=[sys.argv[0]]
src = open("pinhit.py").read()
exec(src.split("rays = []")[0])
box = box_arg
exec("cands = []" + src.split("cands = []")[1].split("print(\"candidates\"")[0])
W = []
for name, r, (nt, mn, mx, g) in cands:
    q = r["rotation"]; s = (abs(r["scale"][0]),)*2 + (abs(r["scale"][1]),)
    pts = [qrot(q, [(mx if (c>>i)&1 else mn)[i]*s[i] for i in range(3)]) for c in range(8)]
    lo = [min(p[i] for p in pts) + r["position"][i] for i in range(3)]
    hi = [max(p[i] for p in pts) + r["position"][i] for i in range(3)]
    W.append((name, r, nt, lo, hi))
print("placements", len(W))
out = []
for a in W:
    n, r, nt, lo, hi = a
    if lo[2] < 15 or nt < 50: continue
    sup = any(b is not a and b[3][0] < hi[0] and b[4][0] > lo[0] and b[3][1] < hi[1] and b[4][1] > lo[1] and b[4][2] >= lo[2] - 2 and b[3][2] < lo[2] for b in W)
    if not sup: out.append((round(lo[2]), n, nt, [round(v) for v in r["position"][:2]], [round(hi[i]-lo[i]) for i in range(3)], r["id"]))
out.sort(reverse=True)
print("floating", len(out))
for o in out[:60]: print(o)
