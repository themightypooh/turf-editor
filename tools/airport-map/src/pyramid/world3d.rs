//! Island build planning. Open ocean uses the background, so only coastal
//! and inland geometry needs a detailed tile or extraction.

use super::build::{ingest, load_fallback};
use super::grid::{self, ZMAX};
use super::placements::{self, Kind, Placement};
use super::render::{Fallback, MARGIN_M};
use super::texavg::TexCache;
use crate::{Result, invalid};
use std::collections::{BTreeSet, HashSet};
use std::fs;
use std::path::{Path, PathBuf};

pub const BOUNDS: [f64; 4] = [grid::WEST, grid::SOUTH, grid::EAST, grid::NORTH];

pub fn fallback() -> Result<Fallback> {
    load_fallback(
        Path::new("source/map-inputs/leonida-map/tiles/world-combined"),
        Path::new("assets/map/leonida_relief.png"),
    )
}

pub fn roof_detail(p: &Placement) -> bool {
    p.kind == Kind::Structure && (p.member.split('_')
        .any(|part| matches!(part, "dtl" | "dtls" | "detail" | "details")) || animated_detail(p))
}

fn animated_detail(p: &Placement) -> bool {
    p.member.contains("_led_anim_") || p.member.split('_').any(|part| matches!(part, "roofdtl" | "roofdetail"))
}

pub(super) fn transport_deck(p: &Placement) -> bool {
    let name = p.member.as_str();
    p.kind == Kind::Structure
        && (name.contains("_road_") && name.contains("_fw_2layer_") || name.starts_with("dn_fw_") && name.contains("_block_"))
        && !["railing", "decals", "_mb", "_support", "_collision"].iter().any(|x| name.contains(x))
        && !roof_detail(p)
}

/// Thin overhead and surface clutter (power cables, wiring, ropes, cloth,
/// netting, water scum, decals, sprinklers). From above it reads as white
/// scribbles over streets and water rather than as a structure, so the 3D
/// map leaves it out; the 2D renderer keeps its own rules.
pub fn surface_clutter(p: &Placement) -> bool {
    let name = p.member.as_str();
    p.kind == Kind::Structure
        && (["cable", "wiring", "wires", "scum", "algae", "decal", "sprinkler", "puddle", "netting"]
            .iter().any(|k| name.contains(k))
            || name.split('_').any(|part| matches!(part, "cloth" | "rope" | "ropes") || part.ends_with("ropes")))
}

pub fn detailed_tiles(fallback: &Fallback, table: &placements::Table) -> HashSet<(u32, u32)> {
    let mut tiles = HashSet::new();
    for y in 0..fallback.height {
        for x in 0..fallback.width {
            let h = fallback.z[y * fallback.width + x];
            let [r, g, b, a] = fallback.rgba[y * fallback.width + x];
            let water = i32::from(g) - i32::from(r) > 30 && i32::from(b) + 8 >= i32::from(g);
            if !(h.is_finite() && h >= -16.0 || !h.is_finite() && a > 0 && !water) {
                continue;
            }
            let wx = fallback.west + (x as f64 + 0.5) * fallback.spacing;
            let wy = fallback.north - (y as f64 + 0.5) * fallback.spacing;
            let margin = fallback.spacing;
            tiles.extend(grid::tiles_touching([wx - margin, wy - margin, wx + margin, wy + margin]));
        }
    }
    for p in table.placements.iter().filter(|p| p.kind == Kind::Structure && !roof_detail(p)) {
        tiles.extend(grid::tiles_touching(p.footprint()));
    }
    tiles
}

pub fn visible_tiles(p: &Placement) -> impl Iterator<Item = (u32, u32)> {
    let [w, s, e, n] = p.footprint();
    grid::tiles_touching([w - MARGIN_M, s - MARGIN_M, e + MARGIN_M, n + MARGIN_M])
}

pub fn ingest_island(args: &[PathBuf]) -> Result<()> {
    let [game, sixng, batch] = args else {
        return Err(invalid("Usage: --map-3d --island --ingest-only <game-dir> <sixng.exe> <batch>").into());
    };
    let batch: usize = batch.to_str().ok_or_else(|| invalid("Invalid batch size"))?.parse()?;
    if batch == 0 {
        return Err(invalid("Batch size must be positive").into());
    }
    let area = Path::new("library/area-cache");
    let table = placements::build(area, 8.0)?;
    let tiles = detailed_tiles(&fallback()?, &table);
    let needed: BTreeSet<String> = table.placements.iter()
        .filter(|p| !roof_detail(p) && visible_tiles(p).any(|tile| tiles.contains(&tile)))
        .map(|p| p.resource.clone()).collect();
    let build = Path::new("build/map");
    let work = PathBuf::from(format!("library/work/coverage/{}-{}", table.archive_size, table.archive_mtime));
    if !work.join("ready").is_file() {
        return Err(invalid(format!("The full game index is missing at {}", work.display())).into());
    }
    let textures = TexCache::open(&build.join("texavg.json"))?;
    let mut report = Vec::new();
    println!("island 3D: {} detailed tiles, {} resources before cache reuse", tiles.len(), needed.len());
    let (_, failures) = ingest(
        &needed, &build.join("cache"), &build.join("sixng"), &textures,
        sixng, game, &work, batch, &mut report,
    )?;
    fs::write(build.join("map3d-ingest.json"), serde_json::to_vec_pretty(&failures)?)?;
    println!("MAP-3D INGEST: {} extraction failures", failures.len());
    for entry in report {
        println!("{entry}");
    }
    Ok(())
}


use super::build::write_webp;
use super::grid::TILE_PX;
use super::preview3d::{GROUND_GUTTER, ISLAND_GROUND_SCALE, building_tile, godot_layout, ground_tile, write_packed};
use super::scenery3d;
use super::render::{self, LookStore, style};
use super::water::Quads;
use super::roads3d::Roads;
use rayon::prelude::*;
use std::collections::{BTreeMap, HashMap};
use std::io::{BufRead, BufReader, Write};
use std::time::Instant;

const WORLD_VERSION: u32 = 21;
/// Blocks, clay and decks are written Godot-ready (see preview3d::godot_layout).
const MESH_LAYOUT: &str = "godot-pn8c";

/// Thread time spent in each bake stage, printed at the end of a run.
static STAGE_NANOS: [std::sync::atomic::AtomicU64; 6] = [const { std::sync::atomic::AtomicU64::new(0) }; 6];
const STAGES: [&str; 6] = ["ground meshes", "ground raster", "webp", "buildings", "clay", "scenery+write"];

fn timed<T>(stage: usize, work: impl FnOnce() -> T) -> T {
    let start = Instant::now();
    let value = work();
    STAGE_NANOS[stage].fetch_add(start.elapsed().as_nanos() as u64, std::sync::atomic::Ordering::Relaxed);
    value
}
const OVERVIEW_STEP: usize = 64;

#[derive(Default)]
struct Tile<'a> {
    ground: Vec<&'a Placement>,
    blocks: Vec<&'a Placement>,
}

fn owner(p: &Placement) -> Option<(u32, u32)> {
    let [x, y, _] = p.position;
    if x < BOUNDS[0] || x >= BOUNDS[2] || y <= BOUNDS[1] || y > BOUNDS[3] {
        return None;
    }
    grid::tiles_touching([x, y, x, y]).next()
}

// The telenovela's duplicate terrain occupies four source 512 m cells
// south-east of Leonida. Archive placements in those cells are set dressing.
pub(super) fn television_set(x: f64, y: f64) -> bool {
    (1024.0..2048.0).contains(&x) && (-7680.0..-6656.0).contains(&y)
}

/// Rewrites an older bake's blocks, clay and decks in the Godot-ready layout
/// without rebaking anything: new files (.gmesh, .gclay, .gdecks) beside the
/// old ones, then the manifest points at them. Geometry, colours and
/// world_version stay exactly as baked; only the byte layout changes.
pub fn repack_island() -> Result<()> {
    let start = Instant::now();
    let out = std::env::var_os("TURF_MAP3D_OUT").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("map3d/island"));
    let path = out.join("manifest.json");
    let mut manifest: serde_json::Value = serde_json::from_slice(&fs::read(&path)?)?;
    if manifest["mesh_layout"] == MESH_LAYOUT {
        println!("map3d repack: {} is already {MESH_LAYOUT}", path.display());
        return Ok(());
    }
    let parts: [(&str, &[&str], &str); 3] = [
        ("blocks", &["roof_triangles", "wall_triangles"], "gmesh"),
        ("clay", &["clay_triangles"], "gclay"),
        ("decks", &["deck_triangles"], "gdecks"),
    ];
    let tiles = manifest["tiles"].as_array().ok_or_else(|| invalid("manifest has no tiles"))?;
    let changes = tiles.par_iter().map(|row| {
        let mut renamed = Vec::new();
        for (key, counts, extension) in parts {
            let name = row[key].as_str().unwrap_or("");
            if name.is_empty() {
                continue;
            }
            let triangles: u64 = counts.iter().filter_map(|c| row[*c].as_u64()).sum();
            let packed = fs::read(out.join(name)).map_err(|e| format!("{name}: {e}"))?;
            let raw = zstd::stream::decode_all(packed.get(4..).unwrap_or_default()).map_err(|e| format!("{name}: {e}"))?;
            if raw.len() as u64 != triangles * 48 {
                return Err(format!("{name}: {} bytes, expected {} triangles", raw.len(), triangles));
            }
            let new_name = Path::new(name).with_extension(extension).to_string_lossy().into_owned();
            write_packed(&out.join(&new_name), &godot_layout(&raw)).map_err(|e| format!("{new_name}: {e}"))?;
            renamed.push((key, new_name));
        }
        Ok(renamed)
    }).collect::<std::result::Result<Vec<_>, String>>().map_err(invalid)?;
    let written: usize = changes.iter().map(Vec::len).sum();
    for (row, renamed) in manifest["tiles"].as_array_mut().unwrap().iter_mut().zip(changes) {
        for (key, name) in renamed {
            row[key] = serde_json::Value::from(name);
        }
    }
    manifest["mesh_layout"] = serde_json::Value::from(MESH_LAYOUT);
    let temp = out.join("manifest.tmp");
    fs::write(&temp, serde_json::to_vec(&manifest)?)?;
    fs::rename(temp, path)?;
    println!("map3d repack: {written} files rewritten as {MESH_LAYOUT} in {:.1}s", start.elapsed().as_secs_f64());
    Ok(())
}

pub fn render_island(regions: &[[f64; 4]]) -> Result<()> {
    let start = Instant::now();
    let table = placements::build_island(Path::new("library/area-cache"))?;
    let scenery = scenery3d::load(&table.scenery)?;
    let fallback = fallback()?;
    let roads = Roads::load()?;
    let water = Quads::load(Path::new("source/map-inputs/leonida-map/world-data/water_quads/water_quads.json"))?;
    // TURF_MAP3D_OUT sends a (scoped) test render somewhere else, with its
    // own journal, so the live island in map3d/island is never touched.
    let custom = std::env::var_os("TURF_MAP3D_OUT").map(PathBuf::from);
    let out_dir = custom.clone().unwrap_or_else(|| PathBuf::from("map3d/island"));
    let out = out_dir.as_path();
    let records = custom.clone().unwrap_or_else(|| PathBuf::from("build/map"));
    fs::create_dir_all(out)?;
    fs::write(out.join(".gdignore"), [])?;
    let cache_dir = Path::new("build/map/cache");
    let mut tiles: BTreeMap<_, Tile<'_>> =
        detailed_tiles(&fallback, &table).into_iter().map(|xy| (xy, Tile::default())).collect();
    tiles.retain(|&(x, y), _| {
        let [w,s,e,n] = grid::bounds(ZMAX, x, y);
        !television_set((w + e) * 0.5, (s + n) * 0.5)
    });
    if !regions.is_empty() {
        let selected: HashSet<_> = regions.iter().flat_map(|&bounds| grid::tiles_touching(bounds)).collect();
        tiles.retain(|xy, _| selected.contains(xy));
    }
    if tiles.is_empty() {
        return Err(invalid("No detailed island tiles intersect the region").into());
    }
    let mut available = HashMap::new();
    let mut absent = BTreeSet::new();
    for p in table.placements.iter().filter(|p| !roof_detail(p) && !surface_clutter(p)) {
        if television_set(p.position[0], p.position[1]) || p.member.starts_with("prefab_am_pylon_") {
            continue;
        }
        let reaches = visible_tiles(p).any(|xy| tiles.contains_key(&xy));
        if !reaches {
            continue;
        }
        if !*available.entry(p.resource.as_str()).or_insert_with(|| super::preview3d::cache_path(cache_dir, p).is_file()) {
            absent.insert(p.resource.as_str());
            continue;
        }
        if p.kind == Kind::Terrain {
            for xy in visible_tiles(p) {
                if let Some(job) = tiles.get_mut(&xy) {
                    job.ground.push(p);
                }
            }
        } else if let Some(job) = owner(p).and_then(|xy| tiles.get_mut(&xy)) {
            job.blocks.push(p);
        }
    }

    let (overview, overview_rgb) = write_overview(out, &fallback, &roads, &water)?;
    let checkpoint_path = records.join("map3d-published.jsonl");
    let checkpoint = checkpoint_path.as_path();
    // Cache availability belongs in the resume key so a later extraction
    // naturally replaces previews generated with coarse ground.
    let signature = format!("{WORLD_VERSION}/{}-{}-{}",
        table.archive_size, table.archive_mtime,
        super::hash_bytes(absent.iter().copied().collect::<Vec<_>>().join("\n").as_bytes()));
    let mut done = read_checkpoint(checkpoint, out, &signature)?;
    // v15 changes road and parking paint only. A matching v14 row supplies
    // the exact same building, height and scenery files after the repaint.
    let reusable_geometry = if WORLD_VERSION == 15 {
        read_checkpoint(checkpoint, out, &signature.replacen("15/", "14/", 1))?
    } else {
        BTreeMap::new()
    };
    done.retain(|xy, _| tiles.contains_key(xy));
    if std::env::var_os("TURF_MAP3D_REBUILD").is_some() {
        done.clear();
    }
    let mut journal = fs::OpenOptions::new().append(true).create(true).open(checkpoint)?;
    if WORLD_VERSION == 16 {
        // Only ownership tiles for the freeway decks and discarded façade
        // layers changed. Geometry and paint elsewhere match v15 exactly.
        let changed: HashSet<_> = table.placements.iter()
            .filter(|p| transport_deck(p) || animated_detail(p)).filter_map(owner).collect();
        let previous = read_checkpoint(checkpoint, out, &signature.replacen("16/", "15/", 1))?;
        for (xy,row) in previous {
            if tiles.contains_key(&xy) && !changed.contains(&xy) && !done.contains_key(&xy) {
                serde_json::to_writer(&mut journal, &(&signature, &row))?;
                journal.write_all(b"
")?;
                done.insert(xy,row);
            }
        }
        journal.flush()?;
    }
    let mut groups = BTreeMap::new();
    for (&xy, job) in &tiles {
        if !done.contains_key(&xy) {
            groups.entry((xy.0 / 2, xy.1 / 2)).or_insert_with(Vec::new).push((xy, job));
        }
    }
    let groups: Vec<_> = groups.into_values().collect();
    let reuse_count = tiles.keys().filter(|xy| !done.contains_key(xy) && reusable_geometry.contains_key(xy)).count();
    println!("map3d: {} tiles ({} already built, {reuse_count} reusing geometry), {} absent resources",
        tiles.len(), done.len(), absent.len());
    for batch in groups.chunks(8) {
        let looks = LookStore::default();
        let results: Vec<_> = batch.par_iter().map(|tasks| {
            let coordinates: Vec<_> = tasks.iter().map(|(xy, _)| *xy).collect();
            let mut placements: Vec<_> = tasks.iter().flat_map(|(_, job)| job.ground.iter().copied()).collect();
            placements.sort_unstable_by_key(|p| p.pid);
            placements.dedup_by_key(|p| p.pid);
            let (bins, materials, stats) = timed(0, ||
                render::prepare_block(&coordinates, &placements, cache_dir, &looks, &mut HashMap::new()));
            tasks.iter().zip(bins).map(|(&(xy, job), mut tris)| -> Result<_> {
                let (x, y) = xy;
                let b = grid::bounds(ZMAX, x, y);
                let margin = MARGIN_M;
                let quads = water.near([b[0] - margin, b[1] - margin, b[2] + margin, b[3] + margin]);
                let (rgb, heights) = timed(1, || {
                    tris.retain_mut(render::PTri::prepare_preview_ground);
                    if let Some(dump) = std::env::var_os("TURF_DECAL_DUMP") {
                        let rows: Vec<String> = tris.iter().filter_map(render::PTri::decal_row).collect();
                        let _ = fs::write(PathBuf::from(dump).join(format!("{x}_{y}.txt")), rows.join("\n"));
                    }
                    let raster = render::rasterize(&tris, &materials, b[0], b[3]);
                    drop(tris);
                    ground_tile(&raster, &fallback, &quads, b, Some(&roads), ISLAND_GROUND_SCALE)
                });
                let name = format!("{x}_{y}");
                let texture = format!("{name}.webp");
                timed(2, || write_webp(&out.join(&texture), &rgb, TILE_PX * ISLAND_GROUND_SCALE + 2 * GROUND_GUTTER * ISLAND_GROUND_SCALE, 90.0))?;
                if let Some(row) = reusable_geometry.get(&xy) {
                    return Ok((xy, row.clone()));
                }
                let (decks, structures): (Vec<_>, Vec<_>) =
                    job.blocks.iter().copied().partition(|p| transport_deck(p));
                let terrain = Some((&fallback, quads.as_slice()));
                let (mesh, roofs, walls, mut skipped) = timed(3, ||
                    building_tile(structures.into_iter(), cache_dir, b, BOUNDS, false, terrain, Some(&roads)))?;
                let (deck_mesh, deck_roofs, deck_walls, deck_skipped) = timed(3, ||
                    building_tile(decks.into_iter(), cache_dir, b, BOUNDS, false, terrain, Some(&roads)))?;
                skipped.extend(deck_skipped);
                let deck_file = format!("{name}.decks");
                if !deck_mesh.is_empty() {
                    write_packed(&out.join(&deck_file), &godot_layout(&deck_mesh))?;
                }
                let reach = scenery3d::CROWN_REACH;
                let lanes = roads.lanes([b[0] - reach, b[1] - reach, b[2] + reach, b[3] + reach]);
                let clay = timed(4, || super::clay3d::tile(job.blocks.iter().copied(), cache_dir, b, BOUNDS, &lanes, transport_deck))?;
                let clay_file = format!("{name}.clay");
                if !clay.bytes.is_empty() {
                    timed(4, || write_packed(&out.join(&clay_file), &godot_layout(&clay.bytes)))?;
                }
                let scenery_start = Instant::now();
                let height_file = format!("{name}.height");
                let mesh_file = format!("{name}.mesh");
                let scenery_file = format!("{name}.scenery");
                let instances = scenery.get(&xy).map(Vec::as_slice).unwrap_or_default();
                let written = scenery3d::write(&out.join(&scenery_file), instances, b, &heights, &lanes)?;
                let scenery_count = written.count;
                write_packed(&out.join(&height_file), &heights)?;
                if !mesh.is_empty() {
                    write_packed(&out.join(&mesh_file), &godot_layout(&mesh))?;
                }
                STAGE_NANOS[5].fetch_add(scenery_start.elapsed().as_nanos() as u64, std::sync::atomic::Ordering::Relaxed);
                let row = serde_json::json!({
                    "xy": [x, y], "bounds": b, "ground": texture, "height": height_file,
                    "blocks": if mesh.is_empty() { "" } else { &mesh_file },
                    "roof_triangles": roofs, "wall_triangles": walls,
                    "decks": if deck_mesh.is_empty() { "" } else { &deck_file },
                    "deck_triangles": deck_roofs + deck_walls,
                    "clay": if clay.bytes.is_empty() { "" } else { &clay_file },
                    "clay_triangles": clay.triangles,
                    "clay_lane_triangles": clay.lane_triangles,
                    "scenery": if scenery_count == 0 { "" } else { &scenery_file },
                    "scenery_count": scenery_count,
                    "scenery_road_removed": written.removed,
                    "scenery_road_trimmed": written.trimmed,
                    "skipped_without_surfaces": skipped,
                    "missing_ground_members": &stats.missing_members,
                });
                Ok((xy, row))
            }).collect::<Result<Vec<_>>>().map_err(|err| err.to_string())
        }).collect();
        for result in results {
            for (xy, row) in result.map_err(invalid)? {
                serde_json::to_writer(&mut journal, &(&signature, &row))?;
                journal.write_all(b"\n")?;
                done.insert(xy, row);
            }
        }
        journal.flush()?;
        if done.len() % 128 < batch.len() * 4 || done.len() == tiles.len() {
            println!("map3d: {}/{} tiles, {:.1}s elapsed", done.len(), tiles.len(), start.elapsed().as_secs_f64());
        }
    }
    let rows: Vec<_> = tiles.keys().map(|xy| &done[xy]).collect();
    refine_overview(out, &fallback, overview_rgb, &rows)?;
    let count = |key: &str| rows.iter().filter_map(|row| row[key].as_u64()).sum::<u64>();
    let missing_ground: BTreeSet<_> = rows.iter()
        .flat_map(|row| row["missing_ground_members"].as_array().into_iter().flatten())
        .filter_map(serde_json::Value::as_str).collect();
    let manifest = serde_json::json!({
        "version": 2, "bounds": BOUNDS, "tiles": rows, "overview": overview,
        "height_side": 129, "height_step": 2, "ground_gutter": GROUND_GUTTER * ISLAND_GROUND_SCALE,
        "world_version": WORLD_VERSION, "mesh_layout": MESH_LAYOUT, "tile_metres": grid::tile_metres(ZMAX),
        "cols": grid::cols(ZMAX), "rows": grid::rows(ZMAX),
        "heading_deg": grid::HEADING_DEG, "pitch_scale": grid::PITCH_SCALE,
        "sun": render::SUN, "ocean_rgb": style::WATER_DEEP,
        "game_build": {"levels_size": table.archive_size, "levels_mtime": table.archive_mtime},
    });
    let temp = out.join("manifest.tmp");
    fs::write(&temp, serde_json::to_vec(&manifest)?)?;
    fs::rename(temp, out.join("manifest.json"))?;
    fs::write(records.join("map3d-render-missing.json"), serde_json::to_vec_pretty(&serde_json::json!({
        "absent_resources": absent, "missing_ground_members": missing_ground,
    }))?)?;
    let bytes = fs::read_dir(out)?.try_fold(0, |sum, file| Ok::<_, std::io::Error>(sum + file?.metadata()?.len()))?;
    println!("MAP-3D ISLAND: {} tiles, {} roof and {} wall triangles on disk, {bytes} bytes, {:.2}s",
        tiles.len(), count("roof_triangles"), count("wall_triangles"), start.elapsed().as_secs_f64());
    println!("MAP-3D CLAY: {} detail triangles, {} dropped from lanes", count("clay_triangles"), count("clay_lane_triangles"));
    let stages: Vec<_> = STAGES.iter().zip(&STAGE_NANOS)
        .map(|(name, nanos)| format!("{name} {:.1}s", nanos.load(std::sync::atomic::Ordering::Relaxed) as f64 * 1e-9)).collect();
    println!("MAP-3D STAGES (thread time): {}", stages.join(", "));
    println!("MAP-3D COVERAGE: {} absent resources, {} unresolved ground members, {} scenery instances, {} freeway deck triangles",
        absent.len(), missing_ground.len(), count("scenery_count"), count("deck_triangles"));
    Ok(())
}

fn read_checkpoint(path: &Path, out: &Path, key: &str)
    -> Result<BTreeMap<(u32, u32), serde_json::Value>>
{
    let file = match fs::File::open(path) {
        Ok(file) => file,
        Err(err) if err.kind() == std::io::ErrorKind::NotFound => return Ok(BTreeMap::new()),
        Err(err) => return Err(err.into()),
    };
    let mut done = BTreeMap::new();
    for line in BufReader::new(file).lines() {
        let line = line?;
        let Ok((signature, row)) = serde_json::from_str::<(String, serde_json::Value)>(&line) else { continue };
        if signature != key {
            continue;
        }
        let has_file = |field| row[field].as_str().is_some_and(|file| file.is_empty() || out.join(file).is_file());
        if has_file("ground") && has_file("height") && has_file("blocks") && has_file("scenery")
            && (row.get("decks").is_none() || has_file("decks")) {
            let xy = (row["xy"][0].as_u64().unwrap_or(0) as u32, row["xy"][1].as_u64().unwrap_or(0) as u32);
            done.insert(xy, row);
        }
    }
    Ok(done)
}

fn write_overview(out: &Path, fallback: &Fallback, roads: &Roads, water: &Quads) -> Result<(serde_json::Value, Vec<u8>)> {
    let mut rgb = Vec::with_capacity(3 * fallback.width * fallback.height);
    let roads = roads.overview(fallback.west, fallback.north, fallback.width, fallback.height, fallback.spacing);
    for (i, (&z, &rgba)) in fallback.z.iter().zip(&fallback.rgba).enumerate() {
        let [r, g, b, a] = rgba;
        // Same rule as the detailed tiles: water quads give the real surface,
        // so inland lakes and wetlands above sea level get their true depth.
        let wx = fallback.west + ((i % fallback.width) as f64 + 0.5) * fallback.spacing;
        let wy = fallback.north - ((i / fallback.width) as f64 + 0.5) * fallback.spacing;
        let surface = water.near([wx, wy, wx, wy]).iter().filter(|q| q.covers(wx, wy))
            .map(|q| q.z).fold(f32::NEG_INFINITY, f32::max);
        let water = i32::from(g) - i32::from(r) > 30 && i32::from(b) + 8 >= i32::from(g);
        let colour = if television_set(wx,wy) || (a == 0 && (!z.is_finite() || z <= 0.0)) {
            style::WATER_DEEP
        } else if z.is_finite() && surface.is_finite() && surface > z + 0.02 {
            let depth = (surface - z).min(60.0);
            render::water_colour(depth, 1.0 - (-depth / 6.0).exp()).map(render::lin_srgb)
        } else if water {
            let depth = if z.is_finite() { (-z).max(0.15) } else { 60.0 };
            render::water_colour(depth, 1.0 - (-depth / 6.0).exp()).map(render::lin_srgb)
        } else if a == 0 {
            style::UNKNOWN
        } else if roads[i].at_ground(z) && roads[i].road > 48 && !roads[i].parking_access {
            style::ASPHALT
        } else {
            render::style_ground([r, g, b])
        };
        rgb.extend_from_slice(&colour);
    }
    let art = webp::Encoder::from_rgb(&rgb, fallback.width as u32, fallback.height as u32).encode(78.0);
    fs::write(out.join("overview.webp"), &*art)?;
    let coarse = rgb;
    let cols = ((BOUNDS[2] - BOUNDS[0]) as usize).div_ceil(OVERVIEW_STEP) + 1;
    let rows = ((BOUNDS[3] - BOUNDS[1]) as usize).div_ceil(OVERVIEW_STEP) + 1;
    let mut heights = Vec::with_capacity(cols * rows * 4);
    for y in 0..rows {
        for x in 0..cols {
            let wx = BOUNDS[0] + (x * OVERVIEW_STEP) as f64;
            let wy = BOUNDS[3] - (y * OVERVIEW_STEP) as f64;
            // The 8 m lattice interpolates across the set's boundary.
            let offstage = (1016.0..=2056.0).contains(&wx) && (-7688.0..=-6648.0).contains(&wy);
            let z = if offstage { 0.0 } else { fallback.sample(wx, wy).0.unwrap_or(0.0).max(0.0) };
            heights.extend_from_slice(&z.to_le_bytes());
        }
    }
    write_packed(&out.join("overview.height"), &heights)?;
    Ok((serde_json::json!({
        "ground": "overview.webp", "height": "overview.height", "cols": cols, "rows": rows,
        "step": OVERVIEW_STEP,
    }), coarse))
}

/// Repaints the overview atlas from the finished ground tiles, one 8 m cell
/// at a time, so the far view has the same palette and roads as the detail
/// it gives way to (the 8 m source art alone is greener, with other roads).
fn refine_overview(out: &Path, fallback: &Fallback, mut rgb: Vec<u8>, rows: &[&serde_json::Value]) -> Result<()> {
    let painted: Vec<(Vec<(usize, [u8; 3])>, usize)> = rows.par_iter().filter_map(|row| {
        let b: Vec<f64> = row["bounds"].as_array()?.iter().filter_map(serde_json::Value::as_f64).collect();
        let image = super::build::read_webp(&out.join(row["ground"].as_str()?))?;
        let gutter = GROUND_GUTTER * ISLAND_GROUND_SCALE;
        let side = TILE_PX * ISLAND_GROUND_SCALE + 2 * gutter;
        let mpp = grid::MAX_MPP / ISLAND_GROUND_SCALE as f64;
        if b.len() != 4 || image.len() != side * side * 3 {
            return None;
        }
        let per = (fallback.spacing / mpp).round() as usize;
        let mut cells = Vec::new();
        let x0 = ((b[0] - fallback.west) / fallback.spacing).ceil().max(0.0) as usize;
        let y0 = ((fallback.north - b[3]) / fallback.spacing).ceil().max(0.0) as usize;
        for cy in y0..fallback.height {
            let wy = fallback.north - (cy as f64 + 0.5) * fallback.spacing;
            if wy < b[1] {
                break;
            }
            for cx in x0..fallback.width {
                let wx = fallback.west + (cx as f64 + 0.5) * fallback.spacing;
                if wx > b[2] {
                    break;
                }
                // Tile pixels of this cell, around its centre.
                let px = ((wx - b[0]) / mpp) as isize + gutter as isize - per as isize / 2;
                let py = ((b[3] - wy) / mpp) as isize + gutter as isize - per as isize / 2;
                let mut sum = [0u32; 3];
                let mut n = 0;
                for y in py.max(0)..(py + per as isize).min(side as isize) {
                    for x in px.max(0)..(px + per as isize).min(side as isize) {
                        let i = (y as usize * side + x as usize) * 3;
                        for c in 0..3 {
                            sum[c] += u32::from(image[i + c]);
                        }
                        n += 1;
                    }
                }
                if n > 0 {
                    cells.push((cy * fallback.width + cx, sum.map(|v| (v / n) as u8)));
                }
            }
        }
        let count = cells.len();
        Some((cells, count))
    }).collect();
    for (cells, _) in &painted {
        for &(i, colour) in cells {
            rgb[i * 3..i * 3 + 3].copy_from_slice(&colour);
        }
    }
    let art = webp::Encoder::from_rgb(&rgb, fallback.width as u32, fallback.height as u32).encode(78.0);
    fs::write(out.join("overview.webp"), &*art)?;
    println!("map3d overview: {} cells repainted from {} ground tiles",
        painted.iter().map(|p| p.1).sum::<usize>(), painted.len());
    Ok(())
}
