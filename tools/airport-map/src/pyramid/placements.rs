//! Placement table for the pyramid, read from T.U.R.F.'s area index
//! (library/area-cache): every HD terrain member plus every structure big
//! enough to read from above. Each placement carries a conservative world
//! footprint (from the archetype reach), enough to plan extraction batches
//! and bin by tile before any geometry is loaded.
//!
//! Payload redo (manifest v3): every source record is also classified into
//! exactly one `Category` with a LOD eligibility mask, and the counts are
//! reconciled against the source total (`Reconciliation`). The legacy
//! `Table::placements` set (terrain + structures at/above `min_reach`) is
//! unchanged for the old bake/2D callers; `Table::payload` carries every
//! placement eligible for at least one payload LOD.

use super::grid;
use crate::{Result, invalid};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::Path;

#[derive(Deserialize)]
struct CacheRecord {
    archetype: u32,
    #[serde(default)]
    kind: String,
    #[serde(default)]
    scope: String,
    #[serde(default)]
    resource: String,
    #[serde(default)]
    index: usize,
    #[serde(default)]
    guid: String,
    position: [f64; 3],
    rotation: [f64; 4],
    scale: [f64; 2],
    #[serde(default)]
    id: String,
    /// Entity flags, carried through undecoded: the bit meanings for this
    /// build are unverified (132 distinct values), so nothing gates on them.
    #[serde(default)]
    flags: u64,
}

#[derive(Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Debug)]
pub enum Kind {
    Terrain,
    Structure,
}

/// Payload category of a source record. Every record lands in exactly one
/// category; `Reconciliation` counts them and the bake fails if the sum
/// differs from the source record total. Classification order is the order
/// of checks in `classify` (terrain, roof-detail, interior and the other
/// explicit exclusions before the reach-based structure/prefab/small/prop
/// split).
#[derive(Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Debug, Default)]
pub enum Category {
    Terrain,
    /// Reach >= 8 m, non-excluded: payload at every LOD.
    Structure,
    /// `prefab_*` any reach: detail + LOD1 (LOD0 too when reach >= 8 m).
    Prefab,
    /// Small structure, reach < 8 m, non-prefab: detail only.
    Small,
    /// `prop_*` kept when readable at street zoom: footprint >= 1.5 m on
    /// any side or >= 2.5 m tall. Reach is the bounding radius, so a
    /// 1.5 m footprint is reach >= 0.75 m; anything 2.5 m tall has a
    /// bounding radius of at least 1.25 m and is kept by the same test.
    /// Detail only.
    Prop,
    /// `prop_*` below the readable threshold: counted, excluded.
    PropSmallExcluded,
    /// Vegetation: scenery proxy path, never payload geometry.
    VegScenery,
    /// Landmark / interior-instance (`kind != entity` or interior scope):
    /// detail payload when a model exists.
    InteriorLandmark,
    Light,
    Vfx,
    Fakeint,
    Proxy,
    Lod,
    Veh,
    /// Surface clutter (cable/decal/cloth/...): counted, excluded.
    Clutter,
    Unnamed,
    Duplicate,
    NoModel,
    #[default]
    Other,
    /// Roof-detail pieces (`dtl`/`dtls`/`detail`/`details`/`roofdtl`/
    /// `roofdetail` part, or `_led_anim_`): counted, excluded at all LODs.
    RoofDetail,
}


/// LOD eligibility bits on `Placement::lod_mask`.
pub const LOD_DETAIL: u8 = 0b001;
pub const LOD_PARENT1: u8 = 0b010;
pub const LOD_PARENT0: u8 = 0b100;

/// Interior shells the game parks high in the sky (an interior's outside
/// box, a cave's lightbox): baked, they float as windowless boxes over the
/// city. The same names at ground level (bunkers) are real exteriors.
pub fn is_sky_shell(name: &str, z: f64) -> bool {
    z > 40.0 && (name.contains("_exterior") || name.contains("_lightbox"))
}

/// Category + LOD mask for one named record. Pure: scenery diversion and
/// model/duplicate checks adjust the result in `build_table`.
pub fn classify(name: &str, kind: &str, scope: &str, reach: f64) -> (Category, u8) {
    if is_terrain_hd(name) {
        return (Category::Terrain, 0);
    }
    if is_roof_detail(name) {
        return (Category::RoofDetail, 0);
    }
    if (!kind.is_empty() && kind != "entity") || scope == "interior-instance" {
        return (Category::InteriorLandmark, LOD_DETAIL);
    }
    if name.contains("fakeint") {
        return (Category::Fakeint, 0);
    }
    if name.contains("_proxy") {
        return (Category::Proxy, 0);
    }
    if name.contains("_slod") || name.ends_with("_lod") || name.contains("_lod") {
        return (Category::Lod, 0);
    }
    if name.starts_with("veh_") {
        return (Category::Veh, 0);
    }
    if name.starts_with("light_") {
        return (Category::Light, 0);
    }
    if name.starts_with("vfx_") {
        return (Category::Vfx, 0);
    }
    if name.starts_with("veg_")
        || ["tree", "palm", "bush", "grass", "shrub"].iter().any(|k| name.contains(k))
    {
        return (Category::VegScenery, 0);
    }
    if is_clutter(name) {
        return (Category::Clutter, 0);
    }
    if name.starts_with("prop_") {
        // Readable-prop threshold (Po, 2026-12-10): footprint >= 1.5 m
        // on any side OR >= 2.5 m tall. Reach = bounding radius, so
        // footprint >= 1.5 m is reach >= 0.75 m, which also covers
        // every prop 2.5 m tall (radius >= 1.25 m). The old reach >=
        // 1.5 m test demanded a 3 m footprint and dropped benches,
        // pumps and canopy columns.
        return if reach >= 0.75 {
            (Category::Prop, LOD_DETAIL)
        } else {
            (Category::PropSmallExcluded, 0)
        };
    }
    if name.starts_with("prefab_") {
        let mask = if reach >= 8.0 {
            LOD_DETAIL | LOD_PARENT1 | LOD_PARENT0
        } else {
            LOD_DETAIL | LOD_PARENT1
        };
        return (Category::Prefab, mask);
    }
    if reach >= 8.0 {
        (Category::Structure, LOD_DETAIL | LOD_PARENT1 | LOD_PARENT0)
    } else {
        // Coarse levels draw small buildings as simple blocks (payload
        // `place_block`) so they do not pop in on zoom; other small
        // structures (walls, fences, rails) are left out there.
        (Category::Small, LOD_DETAIL | LOD_PARENT1 | LOD_PARENT0)
    }
}

/// The roof-detail name rule shared with `world3d::roof_detail` (which
/// additionally requires `Kind::Structure` on a kept placement).
pub fn is_roof_detail(name: &str) -> bool {
    name.contains("_led_anim_")
        || name.split('_').any(|part| matches!(part,
            "dtl" | "dtls" | "detail" | "details" | "roofdtl" | "roofdetail"))
}

/// The surface-clutter name rule shared with `world3d::surface_clutter`
/// (which additionally requires `Kind::Structure` on a kept placement).
pub fn is_clutter(name: &str) -> bool {
    ["cable", "wiring", "wires", "scum", "algae", "decal", "sprinkler", "puddle", "netting"]
        .iter()
        .any(|k| name.contains(k))
        || name.split('_').any(|part| matches!(part, "cloth" | "rope" | "ropes") || part.ends_with("ropes"))
}

/// Per-category record counts. `source` is every record read; the category
/// fields must sum to it. Sub-counts (`scenery_diverted`,
/// `interior_no_model`, `decal_triangles`) are annotations inside a
/// category, not part of the sum.
#[derive(Clone, Default, Serialize, Deserialize, Debug)]
pub struct Reconciliation {
    pub source: usize,
    pub terrain: usize,
    pub structure: usize,
    pub prefab: usize,
    pub small: usize,
    pub prop: usize,
    pub prop_small_excluded: usize,
    pub veg_scenery: usize,
    pub interior_landmark: usize,
    pub light: usize,
    pub vfx: usize,
    pub fakeint: usize,
    pub proxy: usize,
    pub lod: usize,
    pub veh: usize,
    pub clutter: usize,
    pub unnamed: usize,
    pub duplicate: usize,
    pub no_model: usize,
    pub other: usize,
    pub roof_detail: usize,
    /// Records diverted to the scenery proxy path (subset of veg/prop/light).
    pub scenery_diverted: usize,
    /// Interior/landmark records with no model id (subset of interior).
    pub interior_no_model: usize,
    /// Decal triangles excluded from payload geometry (filled by the bake).
    pub decal_triangles: usize,
}

impl Reconciliation {
    pub fn add(&mut self, category: Category) {
        match category {
            Category::Terrain => self.terrain += 1,
            Category::Structure => self.structure += 1,
            Category::Prefab => self.prefab += 1,
            Category::Small => self.small += 1,
            Category::Prop => self.prop += 1,
            Category::PropSmallExcluded => self.prop_small_excluded += 1,
            Category::VegScenery => self.veg_scenery += 1,
            Category::InteriorLandmark => self.interior_landmark += 1,
            Category::Light => self.light += 1,
            Category::Vfx => self.vfx += 1,
            Category::Fakeint => self.fakeint += 1,
            Category::Proxy => self.proxy += 1,
            Category::Lod => self.lod += 1,
            Category::Veh => self.veh += 1,
            Category::Clutter => self.clutter += 1,
            Category::Unnamed => self.unnamed += 1,
            Category::Duplicate => self.duplicate += 1,
            Category::NoModel => self.no_model += 1,
            Category::Other => self.other += 1,
            Category::RoofDetail => self.roof_detail += 1,
        }
    }

    pub fn sum(&self) -> usize {
        self.terrain + self.structure + self.prefab + self.small + self.prop
            + self.prop_small_excluded + self.veg_scenery + self.interior_landmark
            + self.light + self.vfx + self.fakeint + self.proxy + self.lod + self.veh
            + self.clutter + self.unnamed + self.duplicate + self.no_model + self.other
            + self.roof_detail
    }

    pub fn check(&self) -> Result<()> {
        if self.sum() != self.source {
            return Err(invalid(format!(
                "reconciliation: categories sum {} != source records {}",
                self.sum(),
                self.source
            ))
            .into());
        }
        Ok(())
    }
}

#[derive(Clone, Serialize, Deserialize)]
pub struct Placement {
    pub pid: u32,
    pub kind: Kind,
    /// sixng resource id, "levels.rpf@<offset>".
    pub resource: String,
    pub member: String,
    pub cache_id: String,
    pub guid: String,
    pub map_resource: String,
    pub placement_index: usize,
    pub position: [f64; 3],
    pub rotation: [f64; 4],
    pub scale_xy: f64,
    pub scale_z: f64,
    /// Bounding radius in metres (archetype reach x scale).
    pub reach: f64,
    #[serde(default)]
    pub category: Category,
    /// LOD eligibility bits (LOD_DETAIL / LOD_PARENT1 / LOD_PARENT0).
    #[serde(default)]
    pub lod_mask: u8,
    /// Source entity flags, carried undecoded (bit meanings unverified).
    #[serde(default)]
    pub flags: u64,
}

impl Placement {
    /// Rotate, scale and place a RAGE-local point (the same transform the
    /// terrain baker validated against the original meshes).
    #[inline]
    pub fn place(&self, [x, y, z]: [f32; 3]) -> [f64; 3] {
        self.place_f64([f64::from(x), f64::from(y), f64::from(z)])
    }

    #[inline]
    pub fn place_f64(&self, [x, y, z]: [f64; 3]) -> [f64; 3] {
        let local = [x * self.scale_xy, y * self.scale_xy, z * self.scale_z];
        let [qx, qy, qz, qw] = self.rotation;
        let q = [qx, qy, qz];
        let t = cross(q, local).map(|v| v * 2.0);
        let u = cross(q, t);
        std::array::from_fn(|i| self.position[i] + local[i] + qw * t[i] + u[i])
    }

    /// Inverse of `place_f64`: world point back to RAGE-local metres.
    /// Solves the 3x3 system from the placed basis vectors, so it is the
    /// exact inverse even though stored quaternions are not exactly unit
    /// (place() applies them as-is, which is not a pure rotation then).
    pub fn unplace(&self, world: [f64; 3]) -> [f64; 3] {
        let basis: [[f64; 3]; 3] = [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]]
            .map(|e| self.place_f64(e));
        // Columns of A are the placed basis minus the pivot.
        let a = |row: usize, col: usize| basis[col][row] - self.position[row];
        let d: [f64; 3] = std::array::from_fn(|i| world[i] - self.position[i]);
        let det = a(0, 0) * (a(1, 1) * a(2, 2) - a(1, 2) * a(2, 1))
            - a(0, 1) * (a(1, 0) * a(2, 2) - a(1, 2) * a(2, 0))
            + a(0, 2) * (a(1, 0) * a(2, 1) - a(1, 1) * a(2, 0));
        std::array::from_fn(|col| {
            // Cramer's rule: replace column `col` with d.
            let m = |row: usize, c: usize| if c == col { d[row] } else { a(row, c) };
            (m(0, 0) * (m(1, 1) * m(2, 2) - m(1, 2) * m(2, 1))
                - m(0, 1) * (m(1, 0) * m(2, 2) - m(1, 2) * m(2, 0))
                + m(0, 2) * (m(1, 0) * m(2, 1) - m(1, 1) * m(2, 0))) / det
        })
    }

    /// Conservative projected footprint [west, south, east, north] in game
    /// metres: the reach disc, extended along the roof shift for structures.
    pub fn footprint(&self) -> [f64; 4] {
        let r = self.reach.max(1.0);
        let [x, y, _] = self.position;
        let mut b = [x - r, y - r, x + r, y + r];
        if self.kind == Kind::Structure {
            let rise = 2.0 * r;
            let [rx, ry] = grid::roof_shift();
            let (sx, sy) = (x + rx * rise, y + ry * rise);
            b = [b[0].min(sx - r), b[1].min(sy - r), b[2].max(sx + r), b[3].max(sy + r)];
        }
        b
    }
}

/// The area cache stores each entity's rotation the way the game's map files
/// do: inverted. Placing with the stored value turned every rotated object
/// the wrong way about its pivot (the downtown Metromover stood in the park
/// as slabs, freeway pieces and buildings off their lots). Terrain tiles all
/// have the identity rotation, which is why the terrain check never saw it.
/// Exception: landmark/interior (MLO) placements store rotation as-is, so
/// those are NOT conjugated.
fn world_rotation([x, y, z, w]: [f64; 4], conjugate: bool) -> [f64; 4] {
    if conjugate { [-x, -y, -z, w] } else { [x, y, z, w] }
}

fn cross([a, b, c]: [f64; 3], [x, y, z]: [f64; 3]) -> [f64; 3] {
    [b * z - c * y, c * x - a * z, a * y - b * x]
}

fn is_terrain_hd(name: &str) -> bool {
    // n01_e04_001_hd, n01_e04_002_a_hd: cell prefix and an _hd tail.
    if !name.ends_with("_hd") {
        return false;
    }
    let mut parts = name.split('_');
    let (Some(lat), Some(lon)) = (parts.next(), parts.next()) else { return false };
    let axis = |v: &str, initials: &[u8]| {
        v.len() > 1 && initials.contains(&v.as_bytes()[0]) && v[1..].bytes().all(|b| b.is_ascii_digit())
    };
    axis(lat, b"ns") && axis(lon, b"ew")
}

fn structure_excluded(name: &str) -> bool {
    name.starts_with("prop_") || name.starts_with("veh_") || name.starts_with("veg_")
        || ["tree", "palm", "bush", "grass", "shrub", "fakeint", "_proxy"].iter().any(|k| name.contains(k))
        || name.ends_with("_slod") || name.ends_with("_lod") || name.contains("_slod")
}

#[derive(Serialize, Deserialize)]
pub struct Table {
    pub archive_size: u64,
    pub archive_mtime: u64,
    /// Legacy kept set: terrain + structures at/above the reach threshold.
    pub placements: Vec<Placement>,
    #[serde(skip)]
    pub scenery: Vec<Placement>,
    /// Every placement eligible for at least one payload LOD (manifest v3).
    #[serde(skip)]
    pub payload: Vec<Placement>,
    #[serde(skip)]
    pub reconciliation: Reconciliation,
}

#[derive(Deserialize)]
struct BlocksMeta {
    fingerprint: Fingerprint,
}

#[derive(Deserialize)]
struct Fingerprint {
    levels_size: u64,
    levels_mtime: u64,
}

/// Build the table from the area index. Structures need `min_reach` metres
/// of bounding radius to be kept in the legacy set.
pub fn build(cache: &Path, min_reach: f64) -> Result<Table> {
    build_table(cache, min_reach, false)
}

pub(super) fn build_island(cache: &Path) -> Result<Table> {
    build_table(cache, 8.0, true)
}

fn build_table(cache: &Path, min_reach: f64, include_scenery: bool) -> Result<Table> {
    let meta: BlocksMeta = serde_json::from_reader(BufReader::new(File::open(cache.join("blocks.json"))?))?;
    let names: HashMap<String, String> = serde_json::from_reader(BufReader::new(File::open(cache.join("names.json"))?))?;
    let reaches: HashMap<String, f64> = serde_json::from_reader(BufReader::new(File::open(cache.join("archetypes.json"))?))?;
    let model_ids: HashMap<String, String> = serde_json::from_reader(BufReader::new(File::open(cache.join("model_ids.json"))?))?;
    let mut cells: Vec<_> = fs::read_dir(cache.join("blocks"))?
        .filter_map(|e| e.ok().map(|e| e.path()))
        .filter(|p| p.extension().is_some_and(|x| x == "jsonl"))
        .collect();
    cells.sort();
    let mut stats: BTreeMap<&str, usize> = BTreeMap::new();
    // Sky shells dropped, by name: (records, lowest elevation). Logged so a
    // bake shows exactly what the rule removed, and a real building above
    // 40 m with an `_exterior` name would stand out.
    let mut sky_shells: BTreeMap<String, (usize, f64)> = BTreeMap::new();
    let mut recon = Reconciliation::default();
    let mut seen = HashSet::new();
    let mut seen_payload = HashSet::new();
    let mut placements = Vec::new();
    let mut payload = Vec::new();
    let mut scenery = Vec::new();
    let mut census = super::scenery3d::Census::default();
    for cell in cells {
        for line in BufReader::new(File::open(&cell)?).lines() {
            let line = line?;
            if line.trim().is_empty() {
                continue;
            }
            let r: CacheRecord = serde_json::from_str(&line)
                .map_err(|e| invalid(format!("{}: {e}", cell.display())))?;
            *stats.entry("records").or_default() += 1;
            recon.source += 1;
            let key = r.archetype.to_string();
            let Some(name) = names.get(&key) else {
                // Interior/landmark records are counted as interior even
                // when unnamed: kind/scope, not the name, defines them.
                if (!r.kind.is_empty() && r.kind != "entity") || r.scope == "interior-instance" {
                    recon.add(Category::InteriorLandmark);
                    recon.interior_no_model += 1;
                } else {
                    recon.add(Category::Unnamed);
                    *stats.entry("unnamed").or_default() += 1;
                }
                continue;
            };
            let reach = reaches.get(&key).copied().unwrap_or(0.0) * r.scale[0].abs().max(r.scale[1].abs());
            if include_scenery {
                census.note(name, reach, Some(r.position));
            }
            let (mut category, mut lod_mask) = classify(name, &r.kind, &r.scope, reach);
            if is_sky_shell(name, r.position[2]) {
                (category, lod_mask) = (Category::Fakeint, 0);
                let entry = sky_shells.entry(name.clone()).or_insert((0, f64::INFINITY));
                entry.0 += 1;
                entry.1 = entry.1.min(r.position[2]);
            }
            let interior = category == Category::InteriorLandmark;
            let rotation = world_rotation(r.rotation, !interior);
            let guid = r.guid.trim_start_matches("0x").to_lowercase();
            let dup_key = (guid.clone(), name.clone(), r.position.map(|v| (v * 100.0) as i64));

            // Scenery diversion (island only, as before): variant matches
            // become proxies and leave payload geometry, whatever category
            // they counted under.
            let diverted = category != Category::RoofDetail
                && include_scenery
                && (r.scope.is_empty() || r.scope == "instance")
                && super::scenery3d::variant(name).is_some();
            if diverted {
                lod_mask = 0;
                recon.scenery_diverted += 1;
            }

            // Legacy kept-set eligibility, exactly the pre-redo rules.
            let legacy_kind = if is_terrain_hd(name) {
                Some(Kind::Terrain)
            } else if structure_excluded(name) {
                None
            } else {
                Some(Kind::Structure)
            };
            let legacy = !diverted
                && (r.kind.is_empty() || r.kind == "entity")
                && legacy_kind.is_some_and(|k| {
                    k == Kind::Terrain
                        || (reach >= min_reach && (r.scope.is_empty() || r.scope == "instance"))
                });

            let model = model_ids.get(name);
            // A record counts as duplicate only when an identical kept
            // (legacy or payload) record already claimed the slot; excluded
            // categories keep their own count either way.
            let kept = (legacy || lod_mask != 0) && category != Category::RoofDetail;
            if kept && model.is_some() && !seen_payload.insert(dup_key.clone()) {
                recon.add(Category::Duplicate);
                *stats.entry("duplicate").or_default() += 1;
                continue;
            }
            if kept && model.is_none() && !interior {
                recon.add(Category::NoModel);
                *stats.entry("no_model_id").or_default() += 1;
                continue;
            }
            if interior && model.is_none() {
                lod_mask = 0;
                recon.interior_no_model += 1;
            }
            recon.add(category);
            if diverted {
                scenery.push(Placement {
                    pid: 0, kind: Kind::Structure, resource: String::new(), member: name.clone(),
                    cache_id: r.id.clone(), guid: guid.clone(), map_resource: r.resource.clone(),
                    placement_index: r.index, position: r.position, rotation,
                    scale_xy: r.scale[0], scale_z: r.scale[1], reach,
                    category, lod_mask: 0, flags: r.flags,
                });
                continue;
            }
            let resource = model
                .map(|m| m.split_once('#').map_or(m.as_str(), |(res, _)| res).to_owned())
                .unwrap_or_default();
            let placement = Placement {
                pid: 0,
                kind: if category == Category::Terrain { Kind::Terrain } else { Kind::Structure },
                resource,
                member: name.clone(),
                cache_id: r.id.clone(),
                guid,
                map_resource: r.resource.clone(),
                placement_index: r.index,
                position: r.position,
                rotation,
                scale_xy: r.scale[0],
                scale_z: r.scale[1],
                reach: reach.max(if category == Category::Terrain { 64.0 } else { 0.0 }),
                category,
                lod_mask,
                flags: r.flags,
            };
            if include_scenery && lod_mask != 0 {
                payload.push(placement.clone());
            }
            if legacy {
                // The legacy set deduped on the same key; the payload
                // dedupe above already removed repeats, so this only
                // mirrors the old stats.
                if seen.insert(dup_key) {
                    *stats.entry(if legacy_kind == Some(Kind::Terrain) { "terrain" } else { "structure" }).or_default() += 1;
                    placements.push(placement);
                }
            } else if legacy_kind.is_none() {
                *stats.entry("excluded").or_default() += 1;
            } else if !interior {
                *stats.entry("small_or_scoped").or_default() += 1;
            }
        }
    }
    // Stable ids: sorted by kind, resource, member, guid.
    placements.sort_by(|a, b| {
        (a.kind as u8, &a.resource, &a.member, &a.guid).cmp(&(b.kind as u8, &b.resource, &b.member, &b.guid))
    });
    for (i, p) in placements.iter_mut().enumerate() {
        p.pid = i as u32 + 1;
    }
    payload.sort_by(|a, b| {
        (a.category as u8, &a.resource, &a.member, &a.guid).cmp(&(b.category as u8, &b.resource, &b.member, &b.guid))
    });
    for (i, p) in payload.iter_mut().enumerate() {
        p.pid = i as u32 + 1;
    }
    for (k, v) in &stats {
        println!("placements: {k} = {v}");
    }
    println!(
        "placements: sky shells excluded = {} records, {} names: {}",
        sky_shells.values().map(|v| v.0).sum::<usize>(),
        sky_shells.len(),
        sky_shells.iter().map(|(n, (c, z))| format!("{n} x{c} (lowest z {z:.0})")).collect::<Vec<_>>().join(", ")
    );
    if include_scenery {
        census.print("placements");
    }
    println!(
        "placements: reconciliation source={} sum={} payload={} scenery_diverted={}",
        recon.source, recon.sum(), payload.len(), recon.scenery_diverted
    );
    Ok(Table {
        archive_size: meta.fingerprint.levels_size,
        archive_mtime: meta.fingerprint.levels_mtime,
        placements,
        scenery,
        payload,
        reconciliation: recon,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn terrain_names() {
        assert!(is_terrain_hd("n01_e04_001_hd"));
        assert!(is_terrain_hd("n01_e04_002_a_hd"));
        assert!(!is_terrain_hd("ap_07_nterminalc01"));
        assert!(!is_terrain_hd("n01_e04_slod2"));
    }

    #[test]
    fn identity_place_keeps_local_offsets() {
        let p = Placement {
            pid: 1, kind: Kind::Structure, resource: String::new(), member: String::new(),
            cache_id: String::new(), guid: String::new(), map_resource: String::new(), placement_index: 0,
            position: [10.0, 20.0, 30.0], rotation: [0.0, 0.0, 0.0, 1.0], scale_xy: 2.0, scale_z: 1.0, reach: 5.0,
            category: Category::Small, lod_mask: LOD_DETAIL, flags: 0,
        };
        assert_eq!(p.place([1.0, 2.0, 3.0]), [12.0, 24.0, 33.0]);
        assert_eq!(p.unplace([12.0, 24.0, 33.0]), [1.0, 2.0, 3.0]);
    }

    #[test]
    fn classification_and_lod_masks() {
        let e = ("entity", "instance");
        assert_eq!(classify("n01_e04_001_hd", e.0, e.1, 64.0), (Category::Terrain, 0));
        assert_eq!(classify("dn_tower", e.0, e.1, 20.0), (Category::Structure, 0b111));
        assert_eq!(classify("dn_shed", e.0, e.1, 3.0), (Category::Small, LOD_DETAIL | LOD_PARENT1 | LOD_PARENT0));
        assert_eq!(classify("prefab_wall", e.0, e.1, 3.0), (Category::Prefab, LOD_DETAIL | LOD_PARENT1));
        assert_eq!(classify("prefab_wall", e.0, e.1, 9.0), (Category::Prefab, 0b111));
        assert_eq!(classify("prop_bench", e.0, e.1, 2.0), (Category::Prop, LOD_DETAIL));
        // Footprint >= 1.5 m is reach >= 0.75 m: a real bench (reach
        // 1.33) and a 2.5 m tall column (reach >= 1.25) are kept, a
        // bollard (reach 0.64, 1.28 m across) is not.
        assert_eq!(classify("prop_am_bench_01b", e.0, e.1, 1.33), (Category::Prop, LOD_DETAIL));
        assert_eq!(classify("prop_column", e.0, e.1, 1.25), (Category::Prop, LOD_DETAIL));
        assert_eq!(classify("prop_am_bollard_01a", e.0, e.1, 0.64), (Category::PropSmallExcluded, 0));
        assert_eq!(classify("prop_cup", e.0, e.1, 0.2), (Category::PropSmallExcluded, 0));
        assert_eq!(classify("veg_palm", e.0, e.1, 5.0), (Category::VegScenery, 0));
        assert_eq!(classify("dn_treehouse", e.0, e.1, 20.0), (Category::VegScenery, 0));
        assert_eq!(classify("mint_room", "landmark", "interior-instance", 20.0),
            (Category::InteriorLandmark, LOD_DETAIL));
        assert_eq!(classify("light_street", e.0, e.1, 5.0), (Category::Light, 0));
        assert_eq!(classify("vfx_smoke", e.0, e.1, 5.0), (Category::Vfx, 0));
        assert_eq!(classify("dn_fakeint_a", e.0, e.1, 20.0), (Category::Fakeint, 0));
        assert!(is_sky_shell("dn_31_jason_exterior", 250.0));
        assert!(is_sky_shell("fh_shl_07_cave_lightbox", 89.0));
        assert!(!is_sky_shell("fh_sdf_02_bunker_exterior", 7.0));
        assert_eq!(classify("dn_tower_proxy", e.0, e.1, 20.0), (Category::Proxy, 0));
        assert_eq!(classify("dn_tower_lod", e.0, e.1, 20.0), (Category::Lod, 0));
        assert_eq!(classify("veh_car", e.0, e.1, 3.0), (Category::Veh, 0));
        assert_eq!(classify("dn_cable_span", e.0, e.1, 20.0), (Category::Clutter, 0));
        for name in ["dn_tower_dtl", "dn_tower_dtls", "dn_tower_detail", "dn_tower_details",
                     "dn_tower_roofdtl", "dn_tower_roofdetail", "dn_sign_led_anim_01",
                     "prefab_wall_dtl", "prop_ac_dtl"] {
            assert_eq!(classify(name, e.0, e.1, 20.0), (Category::RoofDetail, 0), "{name}");
        }
        assert_eq!(classify("mint_dtl", "landmark", "interior-instance", 20.0),
            (Category::RoofDetail, 0));
    }

    #[test]
    fn reconciliation_sum_synthetic() {
        let mut r = Reconciliation::default();
        for c in [Category::Terrain, Category::Structure, Category::Prefab, Category::Prop,
                  Category::PropSmallExcluded, Category::Duplicate, Category::NoModel,
                  Category::RoofDetail] {
            r.source += 1;
            r.add(c);
        }
        r.scenery_diverted = 1;
        assert_eq!(r.sum(), r.source);
        assert!(r.check().is_ok());
        r.source += 1;
        assert!(r.check().is_err());
    }

    #[test]
    fn interior_rotation_not_conjugated_entity_is() {
        let q = [0.1, 0.2, 0.3, 0.9];
        assert_eq!(world_rotation(q, true), [-0.1, -0.2, -0.3, 0.9]);
        assert_eq!(world_rotation(q, false), q);
    }
}
