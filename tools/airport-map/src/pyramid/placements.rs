//! Placement table for the pyramid, read from T.U.R.F.'s area index
//! (library/area-cache): every HD terrain member plus every structure big
//! enough to read from above. Each placement carries a conservative world
//! footprint (from the archetype reach), enough to plan extraction batches
//! and bin by tile before any geometry is loaded.

use super::grid;
use crate::{Result, invalid};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap};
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
}

#[derive(Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Debug)]
pub enum Kind {
    Terrain,
    Structure,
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
}

impl Placement {
    /// Rotate, scale and place a RAGE-local point (the same transform the
    /// terrain baker validated against the original meshes).
    #[inline]
    pub fn place(&self, [x, y, z]: [f32; 3]) -> [f64; 3] {
        let local = [x as f64 * self.scale_xy, y as f64 * self.scale_xy, z as f64 * self.scale_z];
        let [qx, qy, qz, qw] = self.rotation;
        let q = [qx, qy, qz];
        let t = cross(q, local).map(|v| v * 2.0);
        let u = cross(q, t);
        std::array::from_fn(|i| self.position[i] + local[i] + qw * t[i] + u[i])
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
fn world_rotation([x, y, z, w]: [f64; 4]) -> [f64; 4] {
    [-x, -y, -z, w]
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
    pub placements: Vec<Placement>,
    #[serde(skip)]
    pub scenery: Vec<Placement>,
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
/// of bounding radius to be kept.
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
    let mut seen = std::collections::HashSet::new();
    let mut placements = Vec::new();
    let mut scenery = Vec::new();
    for cell in cells {
        for line in BufReader::new(File::open(&cell)?).lines() {
            let line = line?;
            if line.trim().is_empty() {
                continue;
            }
            let r: CacheRecord = serde_json::from_str(&line)
                .map_err(|e| invalid(format!("{}: {e}", cell.display())))?;
            *stats.entry("records").or_default() += 1;
            if !r.kind.is_empty() && r.kind != "entity" {
                continue;
            }
            let key = r.archetype.to_string();
            let Some(name) = names.get(&key) else {
                *stats.entry("unnamed").or_default() += 1;
                continue;
            };
            let reach = reaches.get(&key).copied().unwrap_or(0.0) * r.scale[0].abs().max(r.scale[1].abs());
            if include_scenery && (r.scope.is_empty() || r.scope == "instance")
                && super::scenery3d::variant(name).is_some()
            {
                scenery.push(Placement {
                    pid: 0, kind: Kind::Structure, resource: String::new(), member: name.clone(),
                    cache_id: r.id, guid: r.guid, map_resource: r.resource, placement_index: r.index,
                    position: r.position, rotation: world_rotation(r.rotation), scale_xy: r.scale[0], scale_z: r.scale[1], reach,
                });
                continue;
            }
            let kind = if is_terrain_hd(name) {
                Kind::Terrain
            } else if structure_excluded(name) {
                *stats.entry("excluded").or_default() += 1;
                continue;
            } else {
                Kind::Structure
            };
            if kind == Kind::Structure && (reach < min_reach || (!r.scope.is_empty() && r.scope != "instance")) {
                *stats.entry("small_or_scoped").or_default() += 1;
                continue;
            }
            let Some(model) = model_ids.get(name) else {
                *stats.entry("no_model_id").or_default() += 1;
                continue;
            };
            let resource = model.split_once('#').map_or(model.as_str(), |(r, _)| r).to_owned();
            let guid = r.guid.trim_start_matches("0x").to_lowercase();
            if !seen.insert((guid.clone(), name.clone(), r.position.map(|v| (v * 100.0) as i64))) {
                *stats.entry("duplicate").or_default() += 1;
                continue;
            }
            *stats.entry(if kind == Kind::Terrain { "terrain" } else { "structure" }).or_default() += 1;
            placements.push(Placement {
                pid: 0,
                kind,
                resource,
                member: name.clone(),
                cache_id: r.id,
                guid,
                map_resource: r.resource,
                placement_index: r.index,
                position: r.position,
                rotation: world_rotation(r.rotation),
                scale_xy: r.scale[0],
                scale_z: r.scale[1],
                reach: reach.max(if kind == Kind::Terrain { 64.0 } else { 0.0 }),
            });
        }
    }
    // Stable ids: sorted by kind, resource, member, guid.
    placements.sort_by(|a, b| {
        (a.kind as u8, &a.resource, &a.member, &a.guid).cmp(&(b.kind as u8, &b.resource, &b.member, &b.guid))
    });
    for (i, p) in placements.iter_mut().enumerate() {
        p.pid = i as u32 + 1;
    }
    for (k, v) in &stats {
        println!("placements: {k} = {v}");
    }
    Ok(Table {
        archive_size: meta.fingerprint.levels_size,
        archive_mtime: meta.fingerprint.levels_mtime,
        placements,
        scenery,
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
        };
        assert_eq!(p.place([1.0, 2.0, 3.0]), [12.0, 24.0, 33.0]);
    }
}
