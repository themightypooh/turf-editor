"""Task 1, step 2: per-node compare of two island bakes (format 4).

Usage:
    python compare_nodes.py <before manifest.json or its folder> <after manifest.json or its folder>

Reads only each bake's manifest.json (the baker writes per-node triangles,
submeshes [opaque, glass, road], weld_m and over_budget there), so it runs in
a second on the ~1.9 GB bake folders. Prints one row per node present in
either bake, level totals, and the task-1 gates. Exit code 1 if a gate fails.
"""
import json
import os
import sys

# Weld each tile may not be coarser than (task 1 "Done when"): the welds
# before glass went exact on detail rungs.
WELD_LIMITS = {"2_39_43": 0.56, "2_38_43": 0.28}


def load(folder):
    path = folder if folder.endswith(".json") else os.path.join(folder, "manifest.json")
    with open(path, encoding="utf-8") as f:
        manifest = json.load(f)
    return manifest, {row["id"]: row for row in manifest["nodes"]}


def cells(row):
    if row is None:
        return None
    opaque, glass, road = row.get("submeshes", [0, 0, 0])
    return {
        "opaque": opaque, "glass": glass, "road": road,
        "total": row.get("triangles", 0), "weld": row.get("weld_m"),
        "scenery": row.get("scenery", 0), "over": bool(row.get("over_budget")),
    }


def fmt_delta(a, b):
    if a is None or b is None:
        return "-"
    d = b - a
    pct = f" ({100.0 * d / a:+.1f}%)" if a else ""
    return f"{d:+,}{pct}"


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    m_before, before = load(sys.argv[1])
    m_after, after = load(sys.argv[2])
    print(f"before: baker {m_before.get('baker_version')}, {len(before)} nodes, regions {m_before.get('regions')}")
    print(f"after:  baker {m_after.get('baker_version')}, {len(after)} nodes, regions {m_after.get('regions')}")
    print()
    head = f"{'node':<10} {'weld b->a':>11} {'opaque before':>14} {'opaque after':>13} {'opaque change':>20} " \
           f"{'glass b':>9} {'glass a':>9} {'road b':>9} {'road a':>9} {'over':>5}"
    print(head)
    print("-" * len(head))
    ids = sorted(set(before) | set(after), key=lambda i: tuple(int(p) for p in i.split("_")))
    totals = {}
    failures = []
    for node in ids:
        b, a = cells(before.get(node)), cells(after.get(node))
        level = int(node.split("_")[0])
        t = totals.setdefault(level, {"before": [0, 0, 0, 0], "after": [0, 0, 0, 0], "n": 0})
        t["n"] += 1
        for side, c in (("before", b), ("after", a)):
            if c:
                for i, k in enumerate(("opaque", "glass", "road", "scenery")):
                    t[side][i] += c[k]
        # Only nodes that changed, or that a gate names, get a row: the 266
        # coarse roots outside the patch are identical and would bury the rest.
        changed = b != a or node in WELD_LIMITS
        if changed:
            weld = f"{b['weld'] if b else '-'}->{a['weld'] if a else '-'}"
            col = lambda c, k: f"{c[k]:,}" if c else "-"
            print(f"{node:<10} {weld:>11} {col(b, 'opaque'):>14} {col(a, 'opaque'):>13} "
                  f"{fmt_delta(b and b['opaque'], a and a['opaque']):>20} "
                  f"{col(b, 'glass'):>9} {col(a, 'glass'):>9} "
                  f"{col(b, 'road'):>9} {col(a, 'road'):>9} {str(a['over']) if a else '-':>5}")
        if a is None and b is not None:
            failures.append(f"{node} is in the before bake but missing after")
        if a and a["over"]:
            failures.append(f"{node} is over budget after")
        if a and b and a["weld"] is not None and b["weld"] is not None and a["weld"] > b["weld"]:
            failures.append(f"{node} weld coarser: {b['weld']} -> {a['weld']}")
        limit = WELD_LIMITS.get(node)
        if limit is not None and a is not None and (a["weld"] is None or a["weld"] > limit):
            failures.append(f"{node} weld {a['weld']} is coarser than the {limit} limit")
    unchanged = len(ids) - sum(1 for n in ids if cells(before.get(n)) != cells(after.get(n)))
    print(f"\n{unchanged} nodes identical in both bakes (not listed).")
    print("\nlevel totals (opaque / glass / road / scenery instances)")
    for level in sorted(totals):
        t = totals[level]
        print(f"  L{level} ({t['n']} nodes): before {t['before'][0]:,} / {t['before'][1]:,} / {t['before'][2]:,} / {t['before'][3]:,}"
              f"   after {t['after'][0]:,} / {t['after'][1]:,} / {t['after'][2]:,} / {t['after'][3]:,}")
    print("\nGATES")
    if failures:
        for f in failures:
            print("  FAIL", f)
        return 1
    print("  PASS: no node over budget, no weld coarser than before, 2_39_43 <= 0.56 and 2_38_43 <= 0.28")
    return 0


if __name__ == "__main__":
    sys.exit(main())
