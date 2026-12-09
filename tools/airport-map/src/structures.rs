//! Island-wide source structure/surface selection: scan the warm area cache
//! for major-structure candidates, then classify actual exported geometry.
//! Names and bounding reach only generate candidates; classification reads
//! real triangles and bounds, and every kept record preserves its source
//! resource, member, map resource, cache id, and GUID.

use crate::overview::cell_and_detail;
use crate::world_terrain::TerrainPlacement;
use crate::{Result, invalid, read_glb, visit_mesh_faces};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::fs::{self, File};
use std::io::{BufRead, BufReader, BufWriter, Write};
use std::path::{Path, PathBuf};

#[derive(Deserialize)]
struct CacheRecord {
    archetype: u32,
    kind: String,
    scope: String,
    resource: String,
    index: usize,
    guid: String,
    position: [f64; 3],
    rotation: [f64; 4],
    scale: [f64; 2],
    id: String,
}

#[derive(Serialize, Deserialize)]
pub(crate) struct Candidate {
    pub name: String,
    pub resource: String,
    pub member: String,
    pub map_resource: String,
    pub placement_index: usize,
    pub cache_id: String,
    pub guid: String,
    pub position: [f64; 3],
    pub rotation_world: [f64; 4],
    pub scale_xy: f64,
    pub scale_z: f64,
    pub reach: f64,
}

#[derive(Serialize, Deserialize)]
struct CandidateFile {
    archive_size: u64,
    archive_mtime: u64,
    placements: Vec<Candidate>,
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

fn excluded_name(name: &str) -> Option<&'static str> {
    if name.starts_with("prop_") {
        return Some("small prop");
    }
    if name.starts_with("veh_") {
        return Some("vehicle");
    }
    if name.starts_with("veg_") || name.contains("tree") || name.contains("palm")
        || name.contains("bush") || name.contains("grass") || name.contains("shrub")
    {
        return Some("vegetation");
    }
    if cell_and_detail(name).is_some() {
        return Some("terrain member");
    }
    None
}

pub fn scan_candidates(cache: &Path, min_reach: f64, out_json: &Path, out_ids: &Path) -> Result<()> {
    let meta: BlocksMeta = serde_json::from_reader(BufReader::new(File::open(cache.join("blocks.json"))?))?;
    let names: HashMap<String, String> = serde_json::from_reader(BufReader::new(File::open(cache.join("names.json"))?))?;
    let reaches: HashMap<String, f64> = serde_json::from_reader(BufReader::new(File::open(cache.join("archetypes.json"))?))?;
    let model_ids: HashMap<String, String> = serde_json::from_reader(BufReader::new(File::open(cache.join("model_ids.json"))?))?;

    let mut placements: Vec<Candidate> = Vec::new();
    let mut resources = BTreeSet::new();
    let mut stats: BTreeMap<&str, usize> = BTreeMap::new();
    let mut cells: Vec<PathBuf> = fs::read_dir(cache.join("blocks"))?
        .filter_map(|e| e.ok().map(|e| e.path()))
        .filter(|p| p.extension().is_some_and(|x| x == "jsonl"))
        .collect();
    cells.sort();
    for cell in cells {
        for line in BufReader::new(File::open(&cell)?).lines() {
            let line = line?;
            if line.is_empty() {
                continue;
            }
            let record: CacheRecord = serde_json::from_str(&line)?;
            *stats.entry("records").or_default() += 1;
            if record.kind != "entity" {
                *stats.entry("not_entity").or_default() += 1;
                continue;
            }
            if record.scope != "instance" {
                *stats.entry("not_world_scope").or_default() += 1;
                continue;
            }
            let key = record.archetype.to_string();
            let Some(name) = names.get(&key) else {
                *stats.entry("unnamed").or_default() += 1;
                continue;
            };
            if let Some(reason) = excluded_name(name) {
                *stats.entry(reason).or_default() += 1;
                continue;
            }
            let reach = reaches.get(&key).copied().unwrap_or(0.0)
                * record.scale[0].abs().max(record.scale[1].abs());
            if reach < min_reach {
                *stats.entry("below_reach").or_default() += 1;
                continue;
            }
            let Some(resource) = model_ids.get(name) else {
                *stats.entry("no_model_id").or_default() += 1;
                continue;
            };
            resources.insert(resource.clone());
            placements.push(Candidate {
                name: name.clone(),
                resource: resource.clone(),
                member: name.clone(),
                map_resource: record.resource.clone(),
                placement_index: record.index,
                cache_id: record.id.clone(),
                guid: record.guid.trim_start_matches("0x").to_lowercase(),
                position: record.position,
                rotation_world: record.rotation,
                scale_xy: record.scale[0],
                scale_z: record.scale[1],
                reach,
            });
        }
    }
    for (key, count) in &stats {
        println!("scan: {key} = {count}");
    }
    println!("scan: {} candidate placements, {} unique resources", placements.len(), resources.len());
    let file = CandidateFile {
        archive_size: meta.fingerprint.levels_size,
        archive_mtime: meta.fingerprint.levels_mtime,
        placements,
    };
    let mut writer = BufWriter::new(File::create(out_json)?);
    serde_json::to_writer(&mut writer, &file)?;
    writer.flush()?;
    let mut ids = BufWriter::new(File::create(out_ids)?);
    for id in &resources {
        writeln!(ids, "{id}")?;
    }
    ids.flush()?;
    Ok(())
}

#[derive(Deserialize)]
struct Description {
    name: String,
    source: SourceId,
    drawable: Drawable,
    meshes: Vec<ExportedMesh>,
}

#[derive(Deserialize)]
struct SourceId {
    id: String,
}

#[derive(Deserialize)]
struct Drawable {
    members: Vec<String>,
    models: Vec<DrawableModel>,
}

#[derive(Deserialize)]
struct DrawableModel {
    member: Option<usize>,
}

#[derive(Deserialize)]
struct ExportedMesh {
    name: String,
    model: usize,
    lod: Option<u8>,
}

#[derive(Default, Clone, Copy)]
struct MemberStats {
    min: [f64; 3],
    max: [f64; 3],
    up_area: f64,
    top_up_area: f64,
    triangles: usize,
}

impl MemberStats {
    fn add_triangle(&mut self, tri: [[f64; 3]; 3]) {
        // GLB local axes: x east, y up, z south (world -y). Height is local Y.
        let [a, b, c] = tri;
        for p in [a, b, c] {
            for i in 0..3 {
                self.min[i] = self.min[i].min(p[i]);
                self.max[i] = self.max[i].max(p[i]);
            }
        }
        let ab: [f64; 3] = std::array::from_fn(|i| b[i] - a[i]);
        let ac: [f64; 3] = std::array::from_fn(|i| c[i] - a[i]);
        let n = [
            ab[1] * ac[2] - ab[2] * ac[1],
            ab[2] * ac[0] - ab[0] * ac[2],
            ab[0] * ac[1] - ab[1] * ac[0],
        ];
        let len = n.iter().map(|v| v * v).sum::<f64>().sqrt();
        if len <= 0.0 {
            return;
        }
        self.triangles += 1;
        let area = 0.5 * len;
        if n[1] / len > 0.5 {
            self.up_area += area;
            let centroid_y = (a[1] + b[1] + c[1]) / 3.0;
            let dz = self.max[1] - self.min[1];
            if dz > 0.0 && centroid_y >= self.min[1] + 0.7 * dz {
                self.top_up_area += area;
            }
        }
    }
}

#[derive(Serialize)]
struct ManifestEntry {
    resource: String,
    member: String,
    map_resource: String,
    placement_index: usize,
    cache_id: String,
    guid: String,
    name: String,
    classification: String,
    position: [f64; 3],
    rotation_world: [f64; 4],
    scale_xy: f64,
    scale_z: f64,
    local_bounds: [f64; 6],
}

#[derive(Serialize)]
struct Manifest {
    archive: String,
    archive_size: u64,
    archive_mtime: u64,
    placements: Vec<ManifestEntry>,
}

#[derive(Serialize)]
struct Reject {
    resource: String,
    member: String,
    reason: String,
    dx: f64,
    dz: f64,
    dy: f64,
    up_area: f64,
    top_up_area: f64,
    triangles: usize,
}

pub fn classify(
    candidates_path: &Path,
    exports: &Path,
    structures_out: &Path,
    surfaces_out: &Path,
    rejects_out: &Path,
    raster_out: Option<&Path>,
) -> Result<()> {
    let file: CandidateFile = serde_json::from_reader(BufReader::new(File::open(candidates_path)?))?;
    let mut by_resource: BTreeMap<&str, Vec<&Candidate>> = BTreeMap::new();
    for candidate in &file.placements {
        by_resource.entry(candidate.resource.as_str()).or_default().push(candidate);
    }
    let mut folders = BTreeMap::<String, PathBuf>::new();
    for entry in fs::read_dir(exports.join("models/levels"))? {
        let entry = entry?;
        if let Some((_, offset)) = entry.file_name().to_str().and_then(|n| n.rsplit_once('_')) {
            folders.insert(format!("levels.rpf@{offset}"), entry.path());
        }
    }
    const RASTER_WEST: f64 = -10240.0;
    const RASTER_NORTH: f64 = 10240.0;
    const RASTER_SPACING: f64 = 8.0;
    const RASTER_W: usize = 1728;
    const RASTER_H: usize = 2368;
    let mut raster_top = vec![f32::NEG_INFINITY; RASTER_W * RASTER_H];
    let mut raster_col = vec![[0u8; 3]; RASTER_W * RASTER_H];
    let mut structures: Vec<ManifestEntry> = Vec::new();
    let mut surfaces: Vec<ManifestEntry> = Vec::new();
    let mut rejects: Vec<Reject> = Vec::new();
    let mut seen_guids = HashSet::new();
    let mut duplicates = 0usize;
    let mut missing_exports = 0usize;
    for (resource, candidates) in &by_resource {
        let Some(folder) = folders.get(*resource) else {
            missing_exports += candidates.len();
            continue;
        };
        let description: Description = match serde_json::from_reader(BufReader::new(
            File::open(folder.join("model.json"))?,
        )) {
            Ok(d) => d,
            Err(e) => {
                rejects.push(Reject {
                    resource: resource.to_string(), member: String::new(),
                    reason: format!("unreadable model.json: {e}"),
                    dx: 0.0, dz: 0.0, dy: 0.0, up_area: 0.0, top_up_area: 0.0, triangles: 0,
                });
                continue;
            }
        };
        if description.source.id != *resource {
            return Err(invalid(format!("Wrong archive resource for {}", folder.display())).into());
        }
        // Map mesh index -> member name.
        let mut member_of_mesh: HashMap<String, String> = HashMap::new();
        for mesh in &description.meshes {
            if mesh.lod != Some(0) {
                continue;
            }
            let member = if description.drawable.members.is_empty() {
                description.name.clone()
            } else {
                let Some(model) = description.drawable.models.get(mesh.model) else { continue };
                let Some(index) = model.member else { continue };
                let Some(name) = description.drawable.members.get(index) else { continue };
                name.clone()
            };
            member_of_mesh.insert(mesh.name.clone(), member);
        }
        // One unreadable or unusual export is recorded as a reject; it never aborts the run.
        let reject_all = |rejects: &mut Vec<Reject>, reason: String| rejects.push(Reject {
            resource: resource.to_string(), member: String::new(), reason,
            dx: 0.0, dz: 0.0, dy: 0.0, up_area: 0.0, top_up_area: 0.0, triangles: 0,
        });
        let (data, gltf, binary_offset) = match read_glb(&folder.join("model.glb")) {
            Ok(glb) => glb,
            Err(e) => {
                reject_all(&mut rejects, format!("unreadable model.glb: {e}"));
                continue;
            }
        };
        if gltf.nodes.iter().any(|node| {
            node.matrix.is_some() || node.translation.is_some()
                || node.rotation.is_some() || node.scale.is_some()
        }) {
            reject_all(&mut rejects, "local node transform (not supported by the flat GLB reader)".to_string());
            continue;
        }
        let mut stats: BTreeMap<String, MemberStats> = BTreeMap::new();
        let mut geometry_error: Option<String> = None;
        let mut member_meshes: BTreeMap<String, Vec<usize>> = BTreeMap::new();
        // sixng writes one node per mesh with node.name == mesh record name.
        for node in &gltf.nodes {
            let (Some(mesh_index), Some(node_name)) = (node.mesh, node.name.as_deref()) else { continue };
            let Some(member) = member_of_mesh.get(node_name) else { continue };
            member_meshes.entry(member.clone()).or_default().push(mesh_index);
            let entry = stats.entry(member.clone()).or_insert(MemberStats {
                min: [f64::INFINITY; 3],
                max: [f64::NEG_INFINITY; 3],
                ..Default::default()
            });
            if let Err(e) = visit_mesh_faces(&gltf, &data[binary_offset..], mesh_index, |triangle, _| {
                entry.add_triangle(triangle);
            }) {
                geometry_error = Some(format!("unreadable mesh {node_name}: {e}"));
                break;
            }
        }
        if let Some(reason) = geometry_error {
            reject_all(&mut rejects, reason);
            continue;
        }
        for (member, stat) in &stats {
            // Local axes: dx = x extent, dz = z extent (world plane), dy = height.
            let dx = stat.max[0] - stat.min[0];
            let dz = stat.max[2] - stat.min[2];
            let dy = stat.max[1] - stat.min[1];
            let footprint = dx * dz;
            let (class, reason) = if dy >= 3.0 && footprint >= 25.0 && stat.top_up_area >= 4.0 {
                ("building", "")
            } else if dy <= 1.5 && footprint >= 40.0 && stat.up_area >= 20.0 {
                ("ground_surface", "")
            } else if footprint >= 100.0 && dy >= 1.5 {
                ("infrastructure", "")
            } else if dy > 1.5 && dy < 3.0 && footprint >= 60.0 {
                ("infrastructure", "")
            } else {
                ("", "below major-structure thresholds")
            };
            if class.is_empty() {
                rejects.push(Reject {
                    resource: resource.to_string(), member: member.clone(), reason: reason.to_string(),
                    dx, dz, dy, up_area: stat.up_area, top_up_area: stat.top_up_area,
                    triangles: stat.triangles,
                });
                continue;
            }
            if raster_out.is_some() && class != "ground_surface" {
                if let Some(mesh_indices) = member_meshes.get(member) {
                    for candidate in candidates {
                        let placement: TerrainPlacement = serde_json::from_value(serde_json::json!({
                            "resource": resource,
                            "member": member,
                            "map_resource": candidate.map_resource,
                            "placement_index": candidate.placement_index,
                            "guid": candidate.guid,
                            "position": candidate.position,
                            "rotation_world": candidate.rotation_world,
                            "scale_xy": candidate.scale_xy,
                            "scale_z": candidate.scale_z,
                        })).map_err(|e| invalid(format!("placement build: {e}")))?;
                        let shade_variation = (candidate.guid.bytes().map(u64::from).sum::<u64>() % 7) as i16 - 3;
                        let tint = [
                            (199 + shade_variation) as u8,
                            (201 + shade_variation) as u8,
                            (192 + shade_variation) as u8,
                        ];
                        for &mesh_index in mesh_indices {
                            visit_mesh_faces(&gltf, &data[binary_offset..], mesh_index, |triangle, material| {
                                if material.alpha_mode.as_deref().unwrap_or("OPAQUE") != "OPAQUE" {
                                    return;
                                }
                                let world = triangle.map(|p| crate::terrain_tile::placed_vertex_pub(p, &placement));
                                let [a, b, c] = world;
                                let ab: [f64; 3] = std::array::from_fn(|i| b[i] - a[i]);
                                let ac: [f64; 3] = std::array::from_fn(|i| c[i] - a[i]);
                                let n = crate::terrain_tile::cross(ab, ac);
                                let len = n.iter().map(|v| v * v).sum::<f64>().sqrt();
                                if len <= 0.0 || n[2] / len < 0.5 {
                                    return;
                                }
                                let centroid_z = (a[2] + b[2] + c[2]) / 3.0;
                                if centroid_z < candidate.position[2] + 2.0 {
                                    return;
                                }
                                // Rasterize into the world lattice buffer.
                                let px = world.map(|[x, y, z]| [
                                    (x - RASTER_WEST) / RASTER_SPACING,
                                    (RASTER_NORTH - y) / RASTER_SPACING,
                                    z,
                                ]);
                                let [pa, pb, pc] = px;
                                let cross2 = (pb[0] - pa[0]) * (pc[1] - pa[1]) - (pb[1] - pa[1]) * (pc[0] - pa[0]);
                                if cross2.abs() < 1e-12 {
                                    return;
                                }
                                let x0 = ((pa[0].min(pb[0]).min(pc[0]) - 0.5).ceil().max(0.0)) as usize;
                                let x1 = ((pa[0].max(pb[0]).max(pc[0]) - 0.5).ceil() as usize).min(RASTER_W);
                                let y0 = ((pa[1].min(pb[1]).min(pc[1]) - 0.5).ceil().max(0.0)) as usize;
                                let y1 = ((pa[1].max(pb[1]).max(pc[1]) - 0.5).ceil() as usize).min(RASTER_H);
                                for yy in y0..y1 {
                                    for xx in x0..x1 {
                                        let (fx, fy) = (xx as f64 + 0.5, yy as f64 + 0.5);
                                        let u = ((fx - pa[0]) * (pc[1] - pa[1]) - (fy - pa[1]) * (pc[0] - pa[0])) / cross2;
                                        let v = ((pb[0] - pa[0]) * (fy - pa[1]) - (pb[1] - pa[1]) * (fx - pa[0])) / cross2;
                                        if u >= -1e-9 && v >= -1e-9 && u + v <= 1.0 + 1e-9 {
                                            let z = pa[2] + u * (pc[2] - pa[2]) + v * (pb[2] - pa[2]);
                                            let i = yy * RASTER_W + xx;
                                            if z as f32 > raster_top[i] {
                                                raster_top[i] = z as f32;
                                                raster_col[i] = tint;
                                            }
                                        }
                                    }
                                }
                            })?;
                        }
                    }
                }
            }
            for candidate in candidates {
                if !seen_guids.insert(format!("{}#{member}", candidate.guid)) {
                    duplicates += 1;
                    continue;
                }
                let entry = ManifestEntry {
                    resource: resource.to_string(),
                    member: member.clone(),
                    map_resource: candidate.map_resource.clone(),
                    placement_index: candidate.placement_index,
                    cache_id: candidate.cache_id.clone(),
                    guid: candidate.guid.clone(),
                    name: candidate.name.clone(),
                    classification: class.to_string(),
                    position: candidate.position,
                    rotation_world: candidate.rotation_world,
                    scale_xy: candidate.scale_xy,
                    scale_z: candidate.scale_z,
                    local_bounds: [stat.min[0], stat.min[1], stat.min[2], stat.max[0], stat.max[1], stat.max[2]],
                };
                if class == "ground_surface" {
                    surfaces.push(entry);
                } else {
                    structures.push(entry);
                }
            }
        }
        if stats.is_empty() {
            rejects.push(Reject {
                resource: resource.to_string(), member: String::new(),
                reason: "no LOD0 geometry joined to members".to_string(),
                dx: 0.0, dz: 0.0, dy: 0.0, up_area: 0.0, top_up_area: 0.0, triangles: 0,
            });
        }
    }
    if let Some(path) = raster_out {
        let mut bin = BufWriter::new(File::create(path)?);
        for z in &raster_top {
            bin.write_all(&z.to_le_bytes())?;
        }
        for c in &raster_col {
            bin.write_all(c)?;
        }
        bin.flush()?;
        let covered = raster_top.iter().filter(|z| z.is_finite()).count();
        println!("classify: wide raster {covered} pixels covered");
    }
    println!("classify: {} structure placements, {} surface placements, {} rejected members, {} duplicate GUID placements skipped, {} placements without exports",
        structures.len(), surfaces.len(), rejects.len(), duplicates, missing_exports);
    for (path, placements) in [(structures_out, structures), (surfaces_out, surfaces)] {
        let manifest = Manifest {
            archive: "levels.rpf".to_string(),
            archive_size: file.archive_size,
            archive_mtime: file.archive_mtime,
            placements,
        };
        let mut writer = BufWriter::new(File::create(path)?);
        serde_json::to_writer(&mut writer, &manifest)?;
        writer.flush()?;
    }
    let mut writer = BufWriter::new(File::create(rejects_out)?);
    serde_json::to_writer(&mut writer, &rejects)?;
    writer.flush()?;
    Ok(())
}


/// Merge two wide-structure rasters from --classify (same 8 m lattice): the
/// higher roof wins per sample, so split classify runs combine exactly.
pub fn combine_rasters(a: &Path, b: &Path, out: &Path) -> Result<()> {
    let (ra, rb) = (fs::read(a)?, fs::read(b)?);
    if ra.len() != rb.len() || ra.len() % 7 != 0 {
        return Err(invalid("Rasters differ in size or are not wide-structure rasters").into());
    }
    let npix = ra.len() / 7;
    let top = |r: &[u8], i: usize| f32::from_le_bytes(r[i * 4..i * 4 + 4].try_into().unwrap());
    let mut merged = ra.clone();
    let mut from_b = 0usize;
    for i in 0..npix {
        let (za, zb) = (top(&ra, i), top(&rb, i));
        if zb.is_finite() && (!za.is_finite() || zb > za) {
            merged[i * 4..i * 4 + 4].copy_from_slice(&rb[i * 4..i * 4 + 4]);
            let o = npix * 4 + i * 3;
            merged[o..o + 3].copy_from_slice(&rb[o..o + 3]);
            from_b += 1;
        }
    }
    let covered = (0..npix).filter(|&i| top(&merged, i).is_finite()).count();
    fs::write(out, &merged)?;
    println!("combine-rasters: {covered} pixels covered ({from_b} taken from the second raster)");
    Ok(())
}
