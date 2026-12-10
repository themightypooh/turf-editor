"""Build the lightweight night-light index from SixNG world and distant lights."""
import argparse
import json
import math
from collections import defaultdict
from pathlib import Path


WEST, SOUTH, EAST, NORTH = -10240, -8704, 3584, 10240
TILE = 256


def clamp(value, low, high):
    return min(max(value, low), high)


def tile_at(x, y):
    return math.floor((x - WEST) / TILE), math.floor((NORTH - y) / TILE)


def read_lights(path, distant, cells):
    for line in path.open("rb"):
        if not distant and b'"space":"world"' not in line:
            continue
        row = json.loads(line)
        position = row["p"]
        x, y, z = position
        if not (WEST <= x < EAST and SOUTH < y <= NORTH and -2 < z < 570):
            continue
        if 1024 <= x < 2048 and -7680 <= y < -6656:
            continue
        power, radius = row.get("intensity", 0), row.get("range", 0)
        if power < 9 or radius < 1.5 or row["type"] not in (1, 2, 4):
            continue
        if distant and row.get("time_multiplier", 0) <= 0:
            continue
        color = tuple(bytes.fromhex(row.get("colour", "ffffff")))
        saturated = max(color) - sorted(color)[1] > 46 or max(color) - min(color) > 115
        if radius < 3.5 and not saturated:
            continue
        # For map scale, keep the original hue and origin. Compress the
        # original range and photometric scale into a bounded local wash.
        reach = clamp(radius * (1.45 if saturated else 1.23), 7.5 if saturated else 5.0, 29.0)
        energy = clamp(math.log1p(power) / 5.5, 0.24, 1.50) * (1.25 if saturated else 0.8)
        priority = energy * math.sqrt(reach) * (1.22 if saturated else 1.0)
        # Distant and local exports overlap. Combine only nearby fixtures of
        # a similar hue, preserving separate colours on the same building.
        cell = (round(x / 6), round(y / 6), round(z / 5), tuple(v // 85 for v in color))
        tile = cells[tile_at(x,y)]
        if cell not in tile or priority > tile[cell][0]:
            tile[cell] = (priority, position, color, reach, energy, 0.0, 0.0)


def add_signs(cache, cells):
    names = json.loads((cache / "names.json").read_text())
    sizes = json.loads((cache / "archetypes.json").read_text())
    sign_names = {
        key: name for key, name in names.items()
        if (name.startswith("prop_am_sign_neon_") or name.startswith(("sb_", "wb_", "dn_")) and "neon" in name
            or "seashellhotel_branding3" in name)
    }
    for file in sorted((cache / "blocks").glob("*.jsonl")):
        for line in file.open("rb"):
            archetype = line.split(b'"archetype":', 1)[-1].split(b",", 1)[0]
            key = archetype.decode()
            if key not in sign_names:
                continue
            row = json.loads(line)
            x, y, z = row["position"]
            t = tile_at(x,y)
            tile = cells.get(t)
            if not tile or row.get("scope") != "instance":
                continue
            extents = [v for v in tile.values()
                       if max(v[2]) - min(v[2]) > 88 and math.dist(v[1], (x,y,z)) < 13.0]
            if not extents:
                continue
            color = min(extents, key=lambda v: math.dist(v[1], (x,y,z)))[2]
            qx,qy,qz,qw = row["rotation"]
            yaw = math.atan2(2 * (qw*qz + qx*qy), 1 - 2 * (qy*qy + qz*qz))
            length = clamp(sizes.get(key, 0.8) * 1.05, 0.65, 18.0)
            tile[(x,y,z,"sign")] = (14.0, (x,y,z), color, 9.0, 0.77, length, yaw)


def compact(sources, cache, outputs):
    cells = defaultdict(dict)
    for name in ("world.jsonl", "distant.jsonl"):
        read_lights(sources / name, name.startswith("distant"), cells)
    add_signs(cache, cells)
    tiles = {}
    for (tx,ty), cell in sorted(cells.items()):
        rows = []
        for _, (x,y,z), color, radius, energy, length, yaw in sorted(cell.values(), reverse=True)[:100]:
            rows.append([round(x - WEST - tx*TILE,2), round(z,2), round(NORTH - y - ty*TILE,2),
                         *color, round(radius,2), round(energy,3), round(length,2), round(yaw,4)])
        tiles[f"{tx}_{ty}"] = rows
    print(f"{sum(map(len, tiles.values())):,} selected light and sign placements in {len(tiles):,} tiles")
    encoded = json.dumps({"version": 1, "tiles": tiles}, separators=(",", ":"))
    for path in outputs:
        path.write_text(encoded, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources", type=Path, help="SixNG output under lights/levels")
    parser.add_argument("area_cache", type=Path)
    parser.add_argument("outputs", type=Path, nargs="+")
    args = parser.parse_args()
    compact(args.sources, args.area_cache, args.outputs)
