//! Scenery proxies use placement transforms only. SixNG prop batches store
//! 11 little-endian floats: position, quaternion, XYZ scale and one extra slot.

use super::grid;
use super::placements::Placement;
use super::preview3d::write_packed;
use super::world3d::television_set;
use crate::{Result, invalid};
use serde::Deserialize;
use std::collections::{HashMap, HashSet};
use std::fs::{self, File};
use std::io::BufReader;
use std::path::Path;

const BATCHES: &str = "source/map-inputs/leonida-map/world-data/placement-batches";
const STRIDE: usize = 11 * 4;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub(super) enum Kind {
    Palm, Broadleaf, Conifer, Bench, Lamp, Pylon, RoadSign, StopSign,
    Bollard, Parasol, Cabinet, Container, Lifeguard, Planter, Signal,
}

pub(super) fn variant(name: &str) -> Option<Kind> {
    if name.starts_with("veg_tree_") {
        if ["_stump", "_log", "_branch", "_support", "_root", "_dead", "_debris", "_bark"]
            .iter().any(|part| name.contains(part))
        {
            return None;
        }
        return Some(if name.contains("_palm") { Kind::Palm }
            else if ["_pine", "_cypress", "_spruce", "_fir_"].iter().any(|part| name.contains(part)) { Kind::Conifer }
            else { Kind::Broadleaf });
    }
    if name.starts_with("prop_am_bench_") && !name.contains("_int_") && !name.contains("_wait_") {
        return Some(Kind::Bench);
    }
    if name.starts_with("prop_am_streetlight_") {
        return Some(Kind::Lamp);
    }
    if name == "prefab_am_pylon_02a" {
        return Some(Kind::Pylon);
    }
    if name.starts_with("prop_am_sign_") {
        if name.contains("reg_stop") || name.contains("board_stop") {
            return Some(Kind::StopSign);
        }
        return ["_speedlimit", "_speed_", "_reg_yield", "_crossroad", "_parking_payatmeter", "_parking_0",
                "_trafficlight", "_advisory", "_reg_oneway", "_reg_donotenter"].iter()
            .any(|part| name.contains(part)).then_some(Kind::RoadSign);
    }
    if name.contains("lifeguardhut") && !["dtl", "flag", "lifeguardhut_bl_cln"].iter().any(|part| name.contains(part)) {
        return Some(Kind::Lifeguard);
    }
    for (prefix, kind) in [
        ("prop_am_bollard_", Kind::Bollard), ("prop_am_parasol_", Kind::Parasol),
        ("prop_am_electricbox_", Kind::Cabinet), ("prop_am_dock_electricbox_", Kind::Cabinet),
        ("prop_am_container_", Kind::Container), ("prop_am_con_container_", Kind::Container),
        ("prop_am_plantpot_", Kind::Planter), ("prop_am_plant_pot_", Kind::Planter),
        ("prop_am_trafficlight_", Kind::Signal),
    ] {
        if name.starts_with(prefix) {
            return Some(kind);
        }
    }
    None
}

#[derive(Clone, Copy)]
pub(super) struct Instance {
    pub pos: [f64; 3],
    kind: Kind,
    width: f32,
    height: f32,
    yaw: f32,
}

impl Instance {
    fn new(name: &str, kind: Kind, pos: [f64; 3], rotation: [f64; 4], scale: [f64; 2], reach: f64) -> Self {
        let [x, y, z, w] = rotation;
        let yaw = (2.0 * (w * z + x * y)).atan2(1.0 - 2.0 * (y * y + z * z));
        let tree_size = if name.contains("_sap") { 0.51 } else if name.contains("_sml") { 0.76 }
            else if name.contains("_lrg") { 1.25 } else { 1.0 };
        let (width, height) = match kind {
            Kind::Palm => (4.7 * tree_size, 10.8 * tree_size),
            Kind::Broadleaf => (7.9 * tree_size, 11.0 * tree_size),
            Kind::Conifer => (5.8 * tree_size, 16.8 * tree_size),
            Kind::Bench => (1.95, 0.83),
            Kind::Lamp => (2.6, (reach * 1.62).clamp(3.0, 11.5)),
            Kind::Pylon => (13.0, 34.0),
            Kind::RoadSign | Kind::StopSign => (0.77, (reach * 1.54).clamp(1.9, 3.5)),
            Kind::Bollard => (0.26, (reach * 1.38).clamp(0.62, 1.36)),
            Kind::Parasol => ((reach * 1.55).clamp(1.8, 4.6), (reach * 1.4).clamp(1.9, 3.3)),
            Kind::Cabinet => ((reach * 0.92).clamp(0.55, 2.3), (reach * 1.15).clamp(0.7, 2.4)),
            Kind::Container => ((reach * 1.76).clamp(2.6, 12.3), 2.62),
            Kind::Lifeguard => ((reach * 1.26).clamp(5.3, 8.4), 4.5),
            Kind::Planter => ((reach * 1.24).clamp(0.6, 2.0), (reach * 1.65).clamp(0.8, 2.55)),
            Kind::Signal => ((reach * 1.44).clamp(2.3, 10.0), (reach * 1.3).clamp(3.7, 7.5)),
        };
        Self { pos, kind, width: (width * scale[0].abs().clamp(0.35, 2.1)) as f32,
            height: (height * scale[1].abs().clamp(0.35, 2.1)) as f32, yaw: yaw as f32 }
    }
}

#[derive(Deserialize)]
struct Batch {
    kind: String,
    name: Option<String>,
    first: usize,
    count: usize,
    archetype: Option<String>,
}

pub(super) type Tiles = HashMap<(u32, u32), Vec<Instance>>;

pub(super) fn load(ordinary: &[Placement]) -> Result<Tiles> {
    let mut seen = HashSet::new();
    let mut tiles = Tiles::new();
    let mut insert = |instance: Instance| {
        let [x, y, z] = instance.pos;
        if !instance.pos.iter().all(|x| x.is_finite()) || !(grid::WEST..grid::EAST).contains(&x)
            || y > grid::NORTH || y <= grid::SOUTH || television_set(x,y)
        {
            return;
        }
        let spacing = match instance.kind {
            Kind::Palm | Kind::Broadleaf | Kind::Conifer => 1.45,
            Kind::Bench => 2.0,
            Kind::Lamp => 3.0,
            Kind::Pylon | Kind::Lifeguard => 4.0,
            Kind::Bollard => 1.8,
            Kind::Cabinet | Kind::RoadSign | Kind::StopSign | Kind::Parasol | Kind::Container
                | Kind::Signal | Kind::Planter => 2.3,
        };
        if !seen.insert((instance.kind, (x / spacing).round() as i32, (y / spacing).round() as i32, (z / 2.0).round() as i32)) {
            return;
        }
        let tile = grid::tiles_touching([x,y,x,y]).next().expect("position inside map bounds");
        tiles.entry(tile).or_default().push(instance);
    };
    for p in ordinary {
        if let Some(kind) = variant(&p.member) {
            if kind == Kind::Container && p.reach < 2.4 {
                continue;
            }
            insert(Instance::new(&p.member, kind, p.position, p.rotation, [p.scale_xy,p.scale_z], p.reach));
        }
    }
    let input = Path::new(BATCHES);
    if !input.join("batches.jsonl").is_file() {
        eprintln!("map3d: no SixNG placement batches at {BATCHES}; using ordinary scenery placements");
        return Ok(tiles);
    }
    let props = fs::read(input.join("batch_props.bin"))?;
    let reaches: HashMap<String, f64> = serde_json::from_reader(BufReader::new(File::open("library/area-cache/archetypes.json")?))?;
    // The urban batches may carry both an HD entry and its imposter; rural
    // batches can carry only the imposter. Both use the same original transform.
    for row in serde_json::Deserializer::from_reader(BufReader::new(File::open(input.join("batches.jsonl"))?))
        .into_iter::<Batch>()
    {
        let row = row?;
        let Some(name) = row.name else { continue };
        if row.kind != "prop" {
            continue;
        }
        let Some(kind) = variant(&name) else { continue };
        let reach = row.archetype.as_deref().and_then(|hex| u32::from_str_radix(hex, 16).ok())
            .and_then(|hash| reaches.get(&hash.to_string()).copied()).unwrap_or(2.0);
        if kind == Kind::Container && reach < 2.4 {
            continue;
        }
        let end = row.first.checked_add(row.count).and_then(|n| n.checked_mul(STRIDE));
        let data = end.and_then(|end| props.get(row.first * STRIDE..end))
            .ok_or_else(|| invalid(format!("Placement batch outside batch_props.bin: {name}")))?;
        for bytes in data.chunks_exact(STRIDE) {
            let values: [f64; 10] = std::array::from_fn(|i|
                f64::from(f32::from_le_bytes(bytes[i*4..i*4+4].try_into().unwrap())));
            let [x,y,z,qx,qy,qz,qw,sx,sy,sz] = values;
            insert(Instance::new(&name, kind, [x,y,z], [qx,qy,qz,qw], [sx.abs().max(sy.abs()),sz], reach));
        }
    }
    println!("map3d: {} distinct scenery placements in {} tiles", seen.len(), tiles.len());
    Ok(tiles)
}

pub(super) fn write(out: &Path, instances: &[Instance], bounds: [f64; 4], heights: &[u8]) -> Result<usize> {
    let mut bytes = Vec::with_capacity(instances.len() * 28);
    let side = 129;
    let step = 2.0;
    let height_at = |x: usize, y: usize| {
        let i = (y * side + x) * 4;
        f32::from_le_bytes(heights[i..i+4].try_into().unwrap())
    };
    for p in instances {
        let [x,y,z] = p.pos;
        let x = (x - bounds[0]) as f32;
        let y = (bounds[3] - y) as f32;
        let gx = (x / step).clamp(0.0, (side-1) as f32);
        let gy = (y / step).clamp(0.0, (side-1) as f32);
        let (ix, iy) = (gx.floor() as usize, gy.floor() as usize);
        let (jx, jy) = ((ix + 1).min(side-1), (iy + 1).min(side-1));
        let a = height_at(ix, iy) + (height_at(jx, iy) - height_at(ix, iy)) * gx.fract();
        let b = height_at(ix, jy) + (height_at(jx, jy) - height_at(ix, jy)) * gx.fract();
        let ground = a + (b - a) * gy.fract();
        let z = z as f32;
        let tolerance = match p.kind {
            Kind::Pylon => 8.0,
            Kind::Palm | Kind::Broadleaf | Kind::Conifer | Kind::Lamp | Kind::Lifeguard => 3.8,
            _ => 1.35,
        };
        // Indoor/roof placements and distant LOD transforms must not get
        // snapped to streets. Only correct small terrain sampling differences.
        if (z - ground).abs() > tolerance {
            continue;
        }
        for v in [x, ground - 0.08, y, p.width, p.height, p.yaw] {
            bytes.extend_from_slice(&v.to_le_bytes());
        }
        bytes.extend_from_slice(&(p.kind as u32).to_le_bytes());
    }
    if !bytes.is_empty() {
        write_packed(out, &bytes)?;
    }
    Ok(bytes.len() / 28)
}
