import sys, os
sys.argv=[sys.argv[0]]
exec(open("pinhit.py").read().split("rays = []")[0])
for n in ["dn_31_jason_exterior","dn_20_int_hse_14_exterior"]:
    off = models[n].split("#")[0].rsplit("@",1)[-1]
    print(n, models[n])
    for k,(nt,mn,mx,g) in members(off).items():
        print("  ", k, nt, "local z %.1f..%.1f" % (mn[2], mx[2]), "x %.0f..%.0f y %.0f..%.0f" % (mn[0],mx[0],mn[1],mx[1]))
