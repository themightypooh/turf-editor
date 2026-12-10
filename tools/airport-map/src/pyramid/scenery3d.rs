//! Scenery proxies use placement transforms only. SixNG prop batches store
//! 11 little-endian floats: position, quaternion, XYZ scale and one extra slot.
//!
//! Vegetation keeps its real category (palm, coastal thicket, broadleaf,
//! conifer, scrub) plus a species byte in bits 8..16 of the kind word, so
//! older readers that only know the low byte stay compatible. Every plant is
//! fitted beside the carriageways: trunks never stand in a lane, crowns are
//! trimmed back to the shoulder and plants under an elevated deck are capped
//! below it.

use super::grid;
use super::placements::Placement;
use super::preview3d::write_packed;
use super::roads3d::Lane;
use super::world3d::television_set;
use crate::{Result, invalid};
use serde::Deserialize;
use std::collections::{HashMap, HashSet};
use std::fs::{self, File};
use std::io::BufReader;
use std::path::Path;

const BATCHES: &str = "source/map-inputs/leonida-map/world-data/placement-batches";
const STRIDE: usize = 11 * 4;
/// Gap kept between any foliage and the paved shoulder.
pub(super) const LANE_MARGIN: f32 = 0.6;
/// Height of the vehicle envelope above a road surface.
const VEHICLE_CLEARANCE: f32 = 5.0;
/// Deck slab plus breathing room under an elevated road surface.
const DECK_CLEARANCE: f32 = 2.2;
/// A road this far above a plant's ground is a deck passing over it.
const DECK_RISE: f32 = 3.0;
/// Widest crown half-width after scaling, plus margin: how far around a
/// tile to look for carriageways.
pub(super) const CROWN_REACH: f64 = 16.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub(super) enum Kind {
    Palm, Broadleaf, Conifer, Bench, Lamp, Pylon, RoadSign, StopSign,
    Bollard, Parasol, Cabinet, Container, Lifeguard, Planter, Signal,
    /// Mangroves, buttonwood and sea grape: the coastal thicket.
    Mangrove,
    /// Bushes, bamboo, dracaena, yucca and other low growth.
    Scrub,
    /// Fire hydrants.
    Hydrant,
    /// Beach debris lying on the sand: driftwood and fallen dead royal palms.
    Debris,
}

impl Kind {
    pub(super) fn vegetation(self) -> bool {
        matches!(self, Kind::Palm | Kind::Broadleaf | Kind::Conifer | Kind::Mangrove | Kind::Scrub)
    }
}

/// Species bytes, read by the Godot client for form and colour.
pub(super) mod species {
    pub const PALM_COCONUT: u8 = 0;
    pub const PALM_ROYAL: u8 = 1;
    pub const PALM_FAN: u8 = 2;
    pub const PALM_CLUMP: u8 = 3;
    pub const PALM_DATE: u8 = 4;
    pub const PALM_TRAVELLER: u8 = 5;
    pub const MANGROVE_RED: u8 = 0;
    pub const MANGROVE_BLACK: u8 = 1;
    pub const MANGROVE_BUTTON: u8 = 2;
    pub const SEA_GRAPE: u8 = 3;
    pub const BROADLEAF_GENERIC: u8 = 0;
    pub const BROADLEAF_OAK: u8 = 1;
    pub const BROADLEAF_TROPICAL: u8 = 2;
    pub const BROADLEAF_FRUIT: u8 = 3;
    pub const CONIFER_PINE: u8 = 0;
    pub const CONIFER_CYPRESS: u8 = 1;
    pub const CONIFER_CASUARINA: u8 = 2;
    pub const SCRUB_BUSH: u8 = 0;
    pub const SCRUB_BAMBOO: u8 = 1;
    pub const SCRUB_SPIKY: u8 = 2;
    pub const SCRUB_BANANA: u8 = 3;
}

const NOT_A_PLANT: [&str; 11] = ["_stump", "_log", "_branch", "_support", "_root", "_dead", "_debris",
    "_bark", "_knees", "_fallen", "_post"];
/// Climbers hang on walls and fences; they are not free-standing growth.
const CLIMBERS: [&str; 8] = ["ivy", "kudzu", "vine", "topedge", "_top_", "_att_", "_wall", "_hang"];

/// Tall grasses and reeds: drawn as low scrub once they stand this tall
/// (archetype reach, metres); shorter grass reads as ground.
pub(super) const GRASS_MIN_REACH: f64 = 0.75;
const TALL_GRASS: [&str; 7] = ["veg_grass_tall", "veg_tallgrass", "veg_grass_pampas", "veg_pampas", "veg_reed",
    "veg_sawgrass", "veg_grass_saw"];

fn tall_grass(name: &str) -> bool {
    TALL_GRASS.iter().any(|prefix| name.starts_with(prefix))
}

fn has(name: &str, parts: &[&str]) -> bool {
    parts.iter().any(|part| name.contains(part))
}

pub(super) fn variant(name: &str) -> Option<Kind> {
    plant(name).map(|(kind, _)| kind).or_else(|| prop(name))
}

/// Vegetation category and species byte from an archetype name.
pub(super) fn plant(name: &str) -> Option<(Kind, u8)> {
    use species::*;
    if tall_grass(name) {
        return (!has(name, &NOT_A_PLANT)).then_some((Kind::Scrub, SCRUB_BUSH));
    }
    if let Some(rest) = name.strip_prefix("veg_bush_").or_else(|| name.strip_prefix("veg_shrub_"))
        .or_else(|| name.strip_prefix("veg_hedge_"))
    {
        return (!has(rest, &CLIMBERS) && !has(name, &NOT_A_PLANT)).then_some((Kind::Scrub, SCRUB_BUSH));
    }
    let rest = name.strip_prefix("veg_tree_")?;
    if has(name, &NOT_A_PLANT) {
        return None;
    }
    Some(if rest.starts_with("palm_") {
        (Kind::Palm, if rest.contains("royal") || rest.contains("bottle") { PALM_ROYAL }
            else if has(rest, &["sabal", "thatch", "windmill", "bismarck", "fan"]) { PALM_FAN }
            else if rest.contains("areca") { PALM_CLUMP }
            else if rest.contains("date") { PALM_DATE }
            else if rest.contains("travellers") { PALM_TRAVELLER }
            else { PALM_COCONUT })
    } else if rest.contains("mangrove") || rest.contains("buttonwood") {
        (Kind::Mangrove, if rest.contains("black") { MANGROVE_BLACK }
            else if rest.contains("button") { MANGROVE_BUTTON } else { MANGROVE_RED })
    } else if rest.starts_with("seagrape") {
        (Kind::Mangrove, SEA_GRAPE)
    } else if rest.starts_with("bamboo") {
        (Kind::Scrub, SCRUB_BAMBOO)
    } else if has(rest, &["dracaena", "yucca", "cornplant", "dragon_fruit"]) {
        (Kind::Scrub, SCRUB_SPIKY)
    } else if rest.starts_with("banana") {
        (Kind::Scrub, SCRUB_BANANA)
    } else if rest.starts_with("muscadine") {
        (Kind::Scrub, SCRUB_BUSH)
    } else if has(rest, &["cypress"]) {
        (Kind::Conifer, CONIFER_CYPRESS)
    } else if has(rest, &["norfolk", "australian", "casuarina"]) {
        (Kind::Conifer, CONIFER_CASUARINA)
    } else if has(rest, &["pine", "slash_", "spruce", "fir_"]) {
        (Kind::Conifer, CONIFER_PINE)
    } else if rest.contains("oak") {
        (Kind::Broadleaf, BROADLEAF_OAK)
    } else if has(rest, &["gumbolimbo", "mahogany", "poinciana", "brazilbeauty", "umbrella", "fiddlewood",
        "pigeonplum", "banyan", "laurel", "eucalyptus", "crepemyrtle"])
    {
        (Kind::Broadleaf, BROADLEAF_TROPICAL)
    } else if has(rest, &["orange", "lime", "lemon", "apple"]) {
        (Kind::Broadleaf, BROADLEAF_FRUIT)
    } else {
        (Kind::Broadleaf, BROADLEAF_GENERIC)
    })
}

fn prop(name: &str) -> Option<Kind> {
    if name.contains("driftwood")
        || (name.contains("palm_royal") || name.contains("royal_palm")) && has(name, &["_dead", "_fallen"])
    {
        return (!has(name, &["_dtl", "_decal", "_int_"])).then_some(Kind::Debris);
    }
    if name.contains("hydrant") && !has(name, &["_int_", "_dtl", "_decal", "_cap_", "_water"]) {
        return Some(Kind::Hydrant);
    }
    // Potted plants: the planter stand-in (pot and a leafy crown).
    if name.starts_with("veg_pot_") && !has(name, &NOT_A_PLANT) {
        return Some(Kind::Planter);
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

#[derive(Clone, Copy, Debug)]
pub(super) struct Instance {
    pub pos: [f64; 3],
    kind: Kind,
    species: u8,
    width: f32,
    height: f32,
    yaw: f32,
}

/// Crown width and height in metres for a full-grown plant of each species.
fn plant_size(kind: Kind, species: u8, reach: f64) -> (f64, f64) {
    use species::*;
    match (kind, species) {
        (Kind::Palm, PALM_ROYAL) => (5.6, 14.0),
        (Kind::Palm, PALM_FAN) => (4.6, 9.4),
        (Kind::Palm, PALM_CLUMP) => (4.4, 5.6),
        (Kind::Palm, PALM_DATE) => (5.6, 8.2),
        (Kind::Palm, PALM_TRAVELLER) => (5.0, 7.6),
        (Kind::Palm, _) => (5.4, 10.8),
        (Kind::Mangrove, MANGROVE_BLACK) => (6.8, 7.4),
        (Kind::Mangrove, MANGROVE_BUTTON) => (5.8, 6.2),
        (Kind::Mangrove, SEA_GRAPE) => (6.4, 4.6),
        (Kind::Mangrove, _) => (7.4, 6.0),
        (Kind::Broadleaf, BROADLEAF_OAK) => (9.6, 10.6),
        (Kind::Broadleaf, BROADLEAF_TROPICAL) => (8.6, 10.2),
        (Kind::Broadleaf, BROADLEAF_FRUIT) => (4.6, 4.8),
        (Kind::Broadleaf, _) => (7.9, 11.0),
        (Kind::Conifer, CONIFER_CYPRESS) => (5.0, 15.0),
        (Kind::Conifer, CONIFER_CASUARINA) => (6.4, 15.5),
        (Kind::Conifer, _) => (5.8, 16.8),
        (Kind::Scrub, SCRUB_BAMBOO) => (4.2, 8.4),
        (Kind::Scrub, SCRUB_SPIKY) => (2.8, 4.2),
        (Kind::Scrub, SCRUB_BANANA) => (3.8, 4.6),
        (Kind::Scrub, _) => ((reach * 1.5).clamp(1.2, 5.0), (reach * 1.1).clamp(0.8, 3.2)),
        _ => (1.0, 1.0),
    }
}

impl Instance {
    fn new(name: &str, kind: Kind, pos: [f64; 3], rotation: [f64; 4], scale: [f64; 2], reach: f64) -> Self {
        let [x, y, z, w] = rotation;
        let yaw = (2.0 * (w * z + x * y)).atan2(1.0 - 2.0 * (y * y + z * z));
        let tree_size = if name.contains("_sap") { 0.51 } else if name.contains("_sml") { 0.76 }
            else if name.contains("_lrg") { 1.25 } else { 1.0 };
        let species = plant(name).map_or(0, |(_, species)| species);
        let (width, height) = match kind {
            Kind::Scrub if species == species::SCRUB_BUSH => plant_size(kind, species, reach),
            _ if kind.vegetation() => {
                let (w, h) = plant_size(kind, species, reach);
                (w * tree_size, h * tree_size)
            }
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
            Kind::Hydrant => (0.42, (reach * 1.4).clamp(0.6, 1.0)),
            // Length along the yaw from the bounding radius, a trunk's girth high.
            Kind::Debris => ((reach * 1.9).clamp(1.0, 14.0), (reach * 0.06).clamp(0.2, 0.55)),
            _ => (1.0, 1.0),
        };
        Self { pos, kind, species, width: (width * scale[0].abs().clamp(0.35, 2.1)) as f32,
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
            Kind::Palm | Kind::Broadleaf | Kind::Conifer | Kind::Mangrove => 1.45,
            Kind::Scrub => 1.2,
            Kind::Bench => 2.0,
            Kind::Lamp => 3.0,
            Kind::Pylon | Kind::Lifeguard => 4.0,
            Kind::Bollard => 1.8,
            Kind::Cabinet | Kind::RoadSign | Kind::StopSign | Kind::Parasol | Kind::Container
                | Kind::Signal | Kind::Planter | Kind::Hydrant => 2.3,
            Kind::Debris => 2.0,
        };
        if !seen.insert((instance.kind, (x / spacing).round() as i32, (y / spacing).round() as i32, (z / 2.0).round() as i32)) {
            return;
        }
        let tile = grid::tiles_touching([x,y,x,y]).next().expect("position inside map bounds");
        tiles.entry(tile).or_default().push(instance);
    };
    let mut census = Census::default();
    for p in ordinary {
        if let Some(kind) = variant(&p.member) {
            if kind == Kind::Container && p.reach < 2.4 || tall_grass(&p.member) && p.reach < GRASS_MIN_REACH {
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
        let reach = row.archetype.as_deref().and_then(|hex| u32::from_str_radix(hex, 16).ok())
            .and_then(|hash| reaches.get(&hash.to_string()).copied()).unwrap_or(2.0);
        census.note(&name, reach, None);
        let Some(kind) = variant(&name) else { continue };
        if kind == Kind::Container && reach < 2.4 || tall_grass(&name) && reach < GRASS_MIN_REACH {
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
    census.print("batched props");
    Ok(tiles)
}

/// Vegetation and street-furniture names the scenery does not draw, counted
/// by family, so the next stand-ins can be chosen from real numbers.
#[derive(Default)]
pub(super) struct Census {
    families: HashMap<String, (usize, f64)>,
    /// Vehicle, aircraft and gate families: count, reach and one position,
    /// to find what parked cars and planes can stand on.
    vehicles: HashMap<String, (usize, f64, Option<[f64; 2]>)>,
}

/// Name tokens that mark a vehicle, an aircraft, a jet bridge or a parking spot.
const VEHICLE_TOKENS: &[&str] = &[
    "car", "cars", "veh", "vehicle", "vehicles", "parked", "parking", "carpark", "truck", "van", "suv",
    "plane", "airplane", "aircraft", "airliner", "jet", "jetway", "jetbridge", "airbridge", "boeing",
    "cessna", "airbus", "gate", "apron", "hangar",
];

fn family_of(name: &str) -> String {
    name.trim_end_matches(|c: char| c.is_ascii_digit() || c == '_').to_owned()
}

impl Census {
    pub(super) fn note(&mut self, name: &str, reach: f64, position: Option<[f64; 3]>) {
        if name.split(['_', '-', '.']).any(|t| VEHICLE_TOKENS.contains(&t)) {
            let entry = self.vehicles.entry(family_of(name)).or_insert((0, 0.0, None));
            entry.0 += 1;
            entry.1 = entry.1.max(reach);
            entry.2 = entry.2.or(position.map(|p| [p[0], p[1]]));
        }
        let watched = name.starts_with("veg_") || has(name, &["hydrant", "driftwood"]);
        if !watched || variant(name).is_some() {
            return;
        }
        let entry = self.families.entry(family_of(name)).or_insert((0, 0.0));
        entry.0 += 1;
        entry.1 = entry.1.max(reach);
    }

    pub(super) fn print(&self, source: &str) {
        let mut rows: Vec<_> = self.families.iter().collect();
        rows.sort_by(|a, b| b.1.0.cmp(&a.1.0).then(a.0.cmp(b.0)));
        let total: usize = rows.iter().map(|r| r.1.0).sum();
        println!("map3d scenery census ({source}): {total} vegetation/hydrant/driftwood placements not in the scenery (some may be drawn as buildings), {} families", rows.len());
        for (family, (count, reach)) in rows.into_iter().take(60) {
            println!("  not in scenery {count:>7} {family} (reach up to {reach:.2} m)");
        }
        let mut rows: Vec<_> = self.vehicles.iter().collect();
        rows.sort_by(|a, b| b.1.0.cmp(&a.1.0).then(a.0.cmp(b.0)));
        let total: usize = rows.iter().map(|r| r.1.0).sum();
        println!("map3d vehicle census ({source}): {total} vehicle/aircraft/gate/parking placements, {} families", rows.len());
        for (family, (count, reach, at)) in rows.into_iter().take(80) {
            let at = at.map(|p| format!(", one at {:.0},{:.0}", p[0], p[1])).unwrap_or_default();
            println!("  vehicle family {count:>7} {family} (reach up to {reach:.2} m{at})");
        }
    }
}

/// True when a plant's crown disc (plus margin) reaches a lane's shoulder
/// while its height span meets the vehicle envelope above that road.
pub(super) fn encroaches(x: f32, y: f32, ground: f32, width: f32, height: f32, lane: &Lane) -> bool {
    let (edge, surface) = lane.edge(x, y);
    edge < width * 0.5 + LANE_MARGIN && surface < ground + height && surface + VEHICLE_CLEARANCE > ground
}

/// Fits a plant beside and below the roads. `None` when it cannot stay
/// without touching a lane; otherwise its trimmed width and height.
pub(super) fn fit_beside_roads(x: f32, y: f32, ground: f32, width: f32, height: f32, lanes: &[Lane])
    -> Option<(f32, f32)>
{
    let (mut w, mut h) = (width, height);
    for _ in 0..4 {
        let mut changed = false;
        for lane in lanes {
            if !encroaches(x, y, ground, w, h, lane) {
                continue;
            }
            let (edge, surface) = lane.edge(x, y);
            if surface - ground > DECK_RISE {
                // An elevated deck passes over: keep the whole plant under it.
                let cap = surface - ground - DECK_CLEARANCE;
                if cap < 1.0 {
                    return None;
                }
                h = h.min(cap);
            } else {
                // At grade: the trunk must stand off the shoulder and the
                // crown is trimmed back to the margin.
                let room = 2.0 * (edge - LANE_MARGIN);
                if room < (0.35 * width).max(1.0) {
                    return None;
                }
                w = w.min(room * 0.999);
            }
            changed = true;
        }
        if !changed {
            return Some((w, h));
        }
    }
    (!lanes.iter().any(|lane| encroaches(x, y, ground, w, h, lane))).then_some((w, h))
}

#[derive(Default, Clone, Copy, Debug)]
pub(super) struct Written {
    pub count: usize,
    /// Plants removed because their trunk would stand in a lane.
    pub removed: usize,
    /// Plants trimmed narrower or lower to stay clear of a road.
    pub trimmed: usize,
}

pub(super) fn write(out: &Path, instances: &[Instance], bounds: [f64; 4], heights: &[u8], lanes: &[Lane]) -> Result<Written> {
    let mut bytes = Vec::with_capacity(instances.len() * 28);
    let mut stats = Written::default();
    let side = 129;
    let step = 2.0;
    let height_at = |x: usize, y: usize| {
        let i = (y * side + x) * 4;
        f32::from_le_bytes(heights[i..i+4].try_into().unwrap())
    };
    for p in instances {
        let [wx, wy, z] = p.pos;
        let x = (wx - bounds[0]) as f32;
        let y = (bounds[3] - wy) as f32;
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
            Kind::Palm | Kind::Broadleaf | Kind::Conifer | Kind::Mangrove | Kind::Lamp | Kind::Lifeguard => 3.8,
            Kind::Scrub => 1.8,
            _ => 1.35,
        };
        // Indoor/roof placements and distant LOD transforms must not get
        // snapped to streets. Only correct small terrain sampling differences.
        if (z - ground).abs() > tolerance {
            continue;
        }
        let (mut width, mut height) = (p.width, p.height);
        if p.kind.vegetation() {
            match fit_beside_roads(wx as f32, wy as f32, ground, width, height, lanes) {
                None => {
                    stats.removed += 1;
                    continue;
                }
                Some((w, h)) => {
                    stats.trimmed += usize::from(w < width || h < height);
                    (width, height) = (w, h);
                }
            }
        }
        for v in [x, ground - 0.08, y, width, height, p.yaw] {
            bytes.extend_from_slice(&v.to_le_bytes());
        }
        bytes.extend_from_slice(&(p.kind as u32 | u32::from(p.species) << 8).to_le_bytes());
    }
    if !bytes.is_empty() {
        write_packed(out, &bytes)?;
    }
    stats.count = bytes.len() / 28;
    Ok(stats)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn lane(a: [f32; 3], b: [f32; 3], half: f32) -> Lane {
        Lane { a, b, radius: [half; 3] }
    }

    #[test]
    fn vegetation_keeps_real_categories() {
        use species::*;
        for (name, expect) in [
            ("veg_tree_palm_coconut_sml_01", Some((Kind::Palm, PALM_COCONUT))),
            ("veg_tree_palm_sabal_med_bend_01", Some((Kind::Palm, PALM_FAN))),
            ("veg_tree_palm_royal_lrg_02", Some((Kind::Palm, PALM_ROYAL))),
            ("veg_tree_red_mangrove_sml_01_imposter", Some((Kind::Mangrove, MANGROVE_RED))),
            ("veg_tree_black_mangrove_med_if_01", Some((Kind::Mangrove, MANGROVE_BLACK))),
            ("veg_tree_button_mangrove_lrg_01", Some((Kind::Mangrove, MANGROVE_BUTTON))),
            ("veg_tree_slv_buttonwood_sml_01", Some((Kind::Mangrove, MANGROVE_BUTTON))),
            ("veg_tree_seagrape_med_02", Some((Kind::Mangrove, SEA_GRAPE))),
            ("veg_tree_eng_oak_if_01_thin", Some((Kind::Broadleaf, BROADLEAF_OAK))),
            ("veg_tree_poplar_sap_01", Some((Kind::Broadleaf, BROADLEAF_GENERIC))),
            ("veg_tree_gumbolimbo_lrg_if_01", Some((Kind::Broadleaf, BROADLEAF_TROPICAL))),
            ("veg_tree_pine_slash_lrg_if_01", Some((Kind::Conifer, CONIFER_PINE))),
            ("veg_tree_slash_sap_02", Some((Kind::Conifer, CONIFER_PINE))),
            ("veg_tree_baldcypress_med_01", Some((Kind::Conifer, CONIFER_CYPRESS))),
            ("veg_tree_pine_australian_lrg_01", Some((Kind::Conifer, CONIFER_CASUARINA))),
            ("veg_tree_bamboo_med_01", Some((Kind::Scrub, SCRUB_BAMBOO))),
            ("veg_tree_dracaena_lrg_01", Some((Kind::Scrub, SCRUB_SPIKY))),
            ("veg_bush_hibiscus_01", Some((Kind::Scrub, SCRUB_BUSH))),
            ("veg_bush_ivy_04", None),
            ("veg_bush_kudzu_top_04", None),
            ("veg_tree_baldcypress_knees_01", None),
            ("veg_tree_stump_med_03", None),
            ("veg_tree_fallen_pine_01", None),
            ("veg_tree_palm_support_med_01", None),
        ] {
            assert_eq!(plant(name), expect, "{name}");
        }
        assert_eq!(variant("veg_tree_seagrape_med_02"), Some(Kind::Mangrove));
        assert_eq!(variant("prop_am_streetlight_04a"), Some(Kind::Lamp));
        // Appended kinds keep the existing on-disk numbering.
        assert_eq!(Kind::Signal as u32, 14);
        assert_eq!(Kind::Mangrove as u32, 15);
        assert_eq!(Kind::Scrub as u32, 16);
        assert_eq!(Kind::Hydrant as u32, 17);
        assert_eq!(Kind::Debris as u32, 18);
    }

    #[test]
    fn vehicle_census_counts_whole_name_tokens_only() {
        let mut census = Census::default();
        census.note("prop_parked_car_01a", 2.4, Some([10.0, 20.0, 0.0]));
        census.note("prop_parked_car_02", 2.4, None);
        census.note("ap_jetway_01", 20.0, None);
        census.note("prop_card_table", 1.0, Some([0.0, 0.0, 0.0]));
        census.note("scarlet_bld_01", 30.0, None);
        assert_eq!(census.vehicles.len(), 3);
        assert_eq!(census.vehicles["prop_parked_car_01a"].2, Some([10.0, 20.0]));
        assert_eq!(census.vehicles["ap_jetway"].0, 1);
    }

    #[test]
    fn pots_debris_grass_and_hydrants_get_stand_ins() {
        assert_eq!(variant("veg_pot_palm_02"), Some(Kind::Planter));
        assert_eq!(variant("prop_beach_driftwood_03"), Some(Kind::Debris));
        assert_eq!(variant("veg_tree_palm_royal_dead_01"), Some(Kind::Debris));
        assert_eq!(variant("prop_am_fire_hydrant_01"), Some(Kind::Hydrant));
        assert_eq!(plant("veg_grass_tall_01"), Some((Kind::Scrub, species::SCRUB_BUSH)));
        // A dead pine or a stump is still not drawn.
        assert_eq!(variant("veg_tree_pine_dead_01"), None);
        assert_eq!(variant("veg_tree_stump_med_03"), None);
    }

    #[test]
    fn trunks_never_stand_in_lanes() {
        // A 7 m wide two-lane road along y = 0 at ground level.
        let lanes = [lane([-50.0, 0.0, 10.0], [50.0, 0.0, 10.0], 3.5)];
        assert_eq!(fit_beside_roads(0.0, 1.0, 10.0, 8.0, 11.0, &lanes), None);
        assert_eq!(fit_beside_roads(0.0, 4.0, 10.0, 8.0, 11.0, &lanes), None);
    }

    #[test]
    fn crowns_are_trimmed_to_the_shoulder() {
        let lanes = [lane([-50.0, 0.0, 10.0], [50.0, 0.0, 10.0], 3.5)];
        let (w, h) = fit_beside_roads(0.0, 7.5, 10.0, 8.0, 11.0, &lanes).expect("tree beside road stays");
        assert!(w < 8.0 && h == 11.0);
        assert!(!encroaches(0.0, 7.5, 10.0, w, h, &lanes[0]));
        // Far from the road nothing changes.
        assert_eq!(fit_beside_roads(0.0, 30.0, 10.0, 8.0, 11.0, &lanes), Some((8.0, 11.0)));
        // A road deep in a cutting below the plant does not touch it.
        assert_eq!(fit_beside_roads(0.0, 6.0, 20.0, 8.0, 11.0, &lanes), Some((8.0, 11.0)));
    }

    #[test]
    fn plants_under_decks_are_capped() {
        // Freeway deck 12 m above the ground passing straight over a tree.
        let lanes = [lane([-50.0, 0.0, 12.0], [50.0, 0.0, 12.0], 7.0)];
        let (w, h) = fit_beside_roads(0.0, 2.0, 0.0, 8.0, 16.0, &lanes).expect("tree under deck stays");
        assert_eq!(w, 8.0);
        assert!(h <= 12.0 - DECK_CLEARANCE);
        assert!(!encroaches(0.0, 2.0, 0.0, w, h, &lanes[0]));
        // A low deck leaves no room at all.
        let low = [lane([-50.0, 0.0, 3.1], [50.0, 0.0, 3.1], 7.0)];
        assert_eq!(fit_beside_roads(0.0, 2.0, 0.0, 8.0, 6.0, &low), None);
    }

    #[test]
    fn no_plant_in_a_dense_grid_touches_a_lane() {
        let lanes = [
            lane([-80.0, -3.0, 0.0], [80.0, 5.0, 0.0], 5.5),
            lane([0.0, -80.0, 0.5], [6.0, 80.0, 1.5], 3.2),
            lane([-80.0, 40.0, 9.0], [80.0, 40.0, 9.0], 6.0),
        ];
        let mut kept = 0;
        for i in 0..80 {
            for j in 0..80 {
                let (x, y) = (-79.0 + i as f32 * 2.0, -79.0 + j as f32 * 2.0);
                if let Some((w, h)) = fit_beside_roads(x, y, 0.0, 7.9, 11.0, &lanes) {
                    kept += 1;
                    assert!(lanes.iter().all(|l| !encroaches(x, y, 0.0, w, h, l)), "{x},{y}");
                }
            }
        }
        assert!(kept > 3000, "{kept}");
    }
}
