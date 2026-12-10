"""Copy the placement records needed by the island bake out of a SixNG batch export."""
import argparse
import json
from pathlib import Path


PROP_STRIDE = 44
PREFIXES = (
    "veg_tree_", "prop_am_bench_", "prop_am_streetlight_", "prefab_am_pylon_",
    "prop_am_bollard_", "prop_am_sign_", "prop_am_parasol_", "prop_am_electricbox_",
    "prop_am_dock_electricbox_", "prop_am_container_", "prop_am_con_container_",
    "prop_am_trafficlight_", "lifeguardhut", "prop_am_plantpot_", "prop_am_plant_pot_",
)
SKIP_TREE = ("_stump", "_log", "_branch", "_support", "_root", "_dead", "_debris", "_bark")


def keep(name):
    if name.startswith("veg_tree_"):
        return not any(part in name for part in SKIP_TREE)
    return "lifeguardhut" in name or name.startswith(PREFIXES[1:])


def compact(source, target):
    target.mkdir(parents=True, exist_ok=True)
    first = 0
    prefixes = tuple(prefix.encode() for prefix in PREFIXES)
    with (
        (source / "batches.jsonl").open("rb") as rows,
        (source / "batch_props.bin").open("rb") as props,
        (target / "batches.jsonl").open("w", encoding="utf-8", newline="\n") as index,
        (target / "batch_props.bin").open("wb") as output,
    ):
        for line in rows:
            if not any(term in line for term in prefixes):
                continue
            row = json.loads(line)
            name = row.get("name") or ""
            if row["kind"] != "prop" or not keep(name):
                continue
            count = row["count"]
            props.seek(row["first"] * PROP_STRIDE)
            data = props.read(count * PROP_STRIDE)
            if len(data) != count * PROP_STRIDE:
                raise ValueError(f"Truncated SixNG batch for {name}")
            output.write(data)
            index.write(json.dumps({"kind": "prop", "name": name, "first": first, "count": count,
                                    "archetype": row.get("archetype")}) + "\n")
            first += count
    print(f"{first:,} source placement transforms, {first * PROP_STRIDE:,} bytes")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="SixNG output under placements/levels")
    parser.add_argument("target", type=Path, help="Island world-data/placement-batches directory")
    args = parser.parse_args()
    compact(args.source, args.target)
