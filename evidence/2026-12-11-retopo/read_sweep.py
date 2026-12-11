#!/usr/bin/env python3
"""Reads sweep.json from the retopo round and applies the pass rule.

Pass rule per tile and setting: worst drift (lost_max) no worse than grid
snap on that tile, and no more parts gone than grid snap. A failing tile
falls back to grid snap. Prints totals per setting (all tiles, and with
fallback) and the tiles that fail.

Usage: python3 read_sweep.py sweep.json
"""
import json
import sys
from collections import defaultdict

EPS = 1e-3  # metres; drift equal to grid's within a millimetre counts as no worse


def main(path):
    rows = json.load(open(path))
    tiles = defaultdict(dict)
    for r in rows:
        tiles[r["id"]][round(r["ratio"], 3)] = r
    ratios = sorted({round(r["ratio"], 3) for r in rows})
    grid = {t: v[0.0] for t, v in tiles.items() if 0.0 in v}
    print(f"{len(tiles)} tiles, settings {ratios}")

    def tot(key, pick):
        return sum(pick(t)[key] for t in grid)

    base = {k: tot(k, lambda t: grid[t]) for k in ("triangles", "t3_bytes", "mesh_s")}
    print(f"grid snap: {base['triangles']:,} tris, {base['t3_bytes']/1e6:.1f} MB, {base['mesh_s']:.0f} s mesh")
    for ratio in ratios:
        if ratio == 0.0:
            continue
        fails = []
        for t, g in grid.items():
            d = tiles[t].get(ratio)
            if d is None:
                fails.append((t, "missing"))
            elif d["lost_max_m"] > g["lost_max_m"] + EPS:
                fails.append((t, f"drift {d['lost_max_m']:.3f} > grid {g['lost_max_m']:.3f}"))
            elif d["gone"] > g["gone"]:
                fails.append((t, f"gone {d['gone']} > grid {g['gone']}"))
        failed = {t for t, _ in fails}
        raw = {k: tot(k, lambda t: tiles[t].get(ratio, grid[t])) for k in base}
        mix = {k: tot(k, lambda t: grid[t] if t in failed else tiles[t][ratio]) for k in base}
        print(f"\nratio {ratio}: {len(grid) - len(failed)}/{len(grid)} tiles pass")
        print(f"  all tiles:     {raw['triangles']:,} tris ({raw['triangles']/base['triangles']:.0%}), "
              f"{raw['t3_bytes']/1e6:.1f} MB ({raw['t3_bytes']/base['t3_bytes']:.0%}), {raw['mesh_s']:.0f} s mesh")
        print(f"  with fallback: {mix['triangles']:,} tris ({mix['triangles']/base['triangles']:.0%}), "
              f"{mix['t3_bytes']/1e6:.1f} MB ({mix['t3_bytes']/base['t3_bytes']:.0%}), {mix['mesh_s']:.0f} s mesh")
        for t, why in sorted(fails):
            src = tiles[t].get(ratio, grid[t]).get("from", "")
            print(f"  FAIL {t} ({src}): {why}")
            for member, worst in (tiles[t].get(ratio) or {}).get("worst", [])[:3]:
                print(f"       worst {member} {worst:.3f} m")

    print("\nper area (best passing setting):")
    by_from = defaultdict(list)
    for t in grid:
        by_from[grid[t].get("from", t)].append(t)
    for src, ts in sorted(by_from.items()):
        cells = []
        for t in ts:
            g = grid[t]
            best = 0.0
            for ratio in ratios[1:]:
                d = tiles[t].get(ratio)
                if d and d["lost_max_m"] <= g["lost_max_m"] + EPS and d["gone"] <= g["gone"]:
                    best = ratio
            b = tiles[t][best]
            cells.append(f"{t} {best:g} {g['triangles']:,}->{b['triangles']:,}")
        print(f"  {src:>8}: " + "; ".join(cells))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "sweep.json")
