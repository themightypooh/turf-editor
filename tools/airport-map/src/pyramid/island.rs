//! Island 3D map, manifest format 4: one quadtree, one format.
//!
//! Level 0 roots are 1024 m and cover the whole grid, always, so the
//! runtime can preload every root behind its loading screen and never show
//! a hole. Level 1 (512 m) and level 2 (256 m) nodes exist under the roots
//! being baked in detail (`--region`, or every root). A node is the unit the
//! runtime loads: one ground (texture + height) and one payload (`.t3`,
//! submeshes [opaque, glass, road]).
//!
//! Ground is made once, at level 2, by `preview3d::ground_tile`; parents are
//! exact box downsamples of their children (texture in linear light, heights
//! by decimation), so every level shares one palette and one terrain.
//! Payload colours are the real per-vertex colours (texture averages); the
//! runtime greys them outside a selection, so there is no second palette.

use super::bc7;
use super::grid::{self, TILE_PX, ZMAX};
use super::payload::{self, LodSpec};
use super::placements::{self, Category, Kind, LOD_DETAIL, LOD_PARENT0, LOD_PARENT1, Placement};
use super::preview3d::{GROUND_GUTTER, ISLAND_GROUND_SCALE, cache_path, ground_tile, write_packed};
use super::render::{self, LookStore, MARGIN_M, style};
use super::roads3d::Roads;
use super::prof;
use super::scenery3d;
use super::water::Quads;
use super::world3d::{BOUNDS, fallback, television_set, transport_deck, visible_tiles};
use crate::{Result, invalid};
use rayon::prelude::*;
use std::collections::{BTreeSet, HashMap};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Instant;

pub(super) const FORMAT_VERSION: u32 = 4;
const NODE_M: [f64; 3] = [1024.0, 512.0, 256.0];
/// Parent ground texture (levels 0 and 1): 1024 px inside, 8 px gutter.
const INNER: usize = TILE_PX * ISLAND_GROUND_SCALE;
const GUTTER: usize = GROUND_GUTTER * ISLAND_GROUND_SCALE;
const SIDE: usize = INNER + 2 * GUTTER;
/// Detail ground (level 2) at twice that: 8 px/m over 256 m, 16 px gutter,
/// the same share of the texture as the parents' gutter. BC7 at this size
/// costs the GPU what 4 px/m in RGBA8 did.
const DETAIL_SCALE: usize = ISLAND_GROUND_SCALE * 2;
const DETAIL_SIDE: usize = TILE_PX * DETAIL_SCALE + 2 * GROUND_GUTTER * DETAIL_SCALE;
const HEIGHT_SIDE: usize = 129;
const DETAIL_BUDGET: usize = 1_600_000;
const PARENT1_BUDGET: usize = 600_000;
const ROOT_BUDGET: usize = 120_000;
/// Every root is resident for the life of the view.
const ROOTS_TOTAL_BUDGET: usize = 3_000_000;
const PARENT1_LADDER: [LodSpec; 3] = [
    payload::PARENT1,
    LodSpec { weld: 0.84, min_face_area: 2.0, geometric_error_m: 6.0 },
    LodSpec { weld: 1.12, min_face_area: 4.0, geometric_error_m: 6.0 },
];
const ROOT_LADDER: [LodSpec; 4] = [
    payload::PARENT0,
    LodSpec { weld: 1.68, min_face_area: 9.0, geometric_error_m: 24.0 },
    LodSpec { weld: 2.24, min_face_area: 16.0, geometric_error_m: 24.0 },
    LodSpec { weld: 3.36, min_face_area: 36.0, geometric_error_m: 24.0 },
];

fn root_cols() -> u32 {
    grid::cols(ZMAX).div_ceil(4)
}

fn root_rows() -> u32 {
    grid::rows(ZMAX).div_ceil(4)
}

pub(super) fn node_bounds(level: usize, x: u32, y: u32) -> [f64; 4] {
    let size = NODE_M[level];
    let west = grid::WEST + f64::from(x) * size;
    let north = grid::NORTH - f64::from(y) * size;
    [west, north - size, west + size, north]
}

fn node_id(level: usize, x: u32, y: u32) -> String {
    format!("{level}_{x}_{y}")
}

/// Level-2 cell owning a position (west/north inclusive), inside or past
/// the grid's east/south edge (roots overhang it by up to 768 m).
fn owner(p: &Placement) -> Option<(u32, u32)> {
    let [x, y, _] = p.position;
    if x < grid::WEST || y > grid::NORTH {
        return None;
    }
    let cx = ((x - grid::WEST) / NODE_M[2]).floor() as u32;
    let cy = ((grid::NORTH - y) / NODE_M[2]).floor() as u32;
    (cx < root_cols() * 4 && cy < root_rows() * 4).then_some((cx, cy))
}

/// sRGB ground texture with a gutter, `side` square (SIDE or DETAIL_SIDE).
struct Ground {
    rgb: Vec<u8>,
    side: usize,
    heights: Vec<f32>,
}

fn decimate_heights(children: [&Ground; 4]) -> Vec<f32> {
    let mut out = Vec::with_capacity(HEIGHT_SIDE * HEIGHT_SIDE);
    let half = (HEIGHT_SIDE - 1) / 2;
    let pick = |i: usize| if i == HEIGHT_SIDE - 1 { (1, HEIGHT_SIDE - 1) } else { (i / half, (i % half) * 2) };
    for y in 0..HEIGHT_SIDE {
        let (cy, ly) = pick(y);
        for x in 0..HEIGHT_SIDE {
            let (cx, lx) = pick(x);
            out.push(children[cy * 2 + cx].heights[ly * HEIGHT_SIDE + lx]);
        }
    }
    out
}

/// Parent ground: the children's interiors (NW, NE, SW, SE) as one 2x
/// mosaic, box-filtered in linear light, gutter filled by edge clamp.
/// Detail children (twice the pixels) fold 4x4 into each parent pixel.
fn downsample(children: [&Ground; 4]) -> Ground {
    let lin: Vec<f32> = (0..=255u8).map(render::srgb_lin).collect();
    let mut inner = vec![0u8; INNER * INNER * 3];
    let half = INNER / 2;
    for y in 0..INNER {
        for x in 0..INNER {
            let (cx, cy) = (x / half, y / half);
            let child = children[cy * 2 + cx];
            let child_gutter = child.side * GUTTER / SIDE;
            let k = (child.side - 2 * child_gutter) / half;
            let (lx, ly) = ((x % half) * k, (y % half) * k);
            for c in 0..3 {
                let mut sum = 0.0;
                for dy in 0..k {
                    for dx in 0..k {
                        let at = ((child_gutter + ly + dy) * child.side + child_gutter + lx + dx) * 3 + c;
                        sum += lin[child.rgb[at] as usize];
                    }
                }
                inner[(y * INNER + x) * 3 + c] = render::lin_srgb(sum / (k * k) as f32);
            }
        }
    }
    let mut rgb = Vec::with_capacity(SIDE * SIDE * 3);
    for y in 0..SIDE {
        let iy = y.saturating_sub(GUTTER).min(INNER - 1);
        for x in 0..SIDE {
            let ix = x.saturating_sub(GUTTER).min(INNER - 1);
            rgb.extend_from_slice(&inner[(iy * INNER + ix) * 3..][..3]);
        }
    }
    Ground { rgb, side: SIDE, heights: decimate_heights(children) }
}

struct Inputs<'a> {
    terrain: HashMap<(u32, u32), Vec<&'a Placement>>,
    owned: HashMap<(u32, u32), Vec<&'a Placement>>,
    scenery: &'a scenery3d::Tiles,
    fallback: &'a render::Fallback,
    roads: &'a Roads,
    water: &'a Quads,
    cache_dir: &'a Path,
    out: &'a Path,
    looks: &'a LookStore,
}


/// Level-2 grounds of one 2x2 group (row-major), with their lanes' raster.
/// Groups only folded into a coarse root stay at the parents' resolution.
fn group_grounds(inputs: &Inputs, group: [(u32, u32); 4], detail: bool, read: &Terrain) -> [Ground; 4] {
    let scale = if detail { DETAIL_SCALE } else { ISLAND_GROUND_SCALE };
    let mut terrain: Vec<&Placement> = group.iter()
        .flat_map(|xy| inputs.terrain.get(xy).into_iter().flatten().copied()).collect();
    terrain.sort_unstable_by_key(|p| p.pid);
    terrain.dedup_by_key(|p| p.pid);
    let (bins, materials) = if terrain.is_empty() {
        (vec![Vec::new(); 4], Vec::new())
    } else {
        let (bins, materials, _) = prof::time(0, || render::prepare_block(&group, &terrain, inputs.cache_dir, inputs.looks, &mut read.clone()));
        (bins, materials)
    };
    let mut grounds = bins.into_iter().zip(group).map(|(mut tris, (x, y))| {
        let b = node_bounds(2, x, y);
        let m = MARGIN_M;
        let quads = inputs.water.near([b[0] - m, b[1] - m, b[2] + m, b[3] + m]);
        tris.retain_mut(render::PTri::prepare_preview_ground);
        let raster = prof::time(1, || render::rasterize(&tris, &materials, b[0], b[3]));
        drop(tris);
        let (rgb, heights) = prof::time(2, || ground_tile(&raster, inputs.fallback, &quads, b, Some(inputs.roads), scale));
        let side = TILE_PX * scale + 2 * GROUND_GUTTER * scale;
        debug_assert_eq!(rgb.len(), side * side * 3);
        let heights = heights.chunks_exact(4).map(|c| f32::from_le_bytes(c.try_into().unwrap())).collect();
        Ground { rgb, side, heights }
    });
    std::array::from_fn(|_| grounds.next().unwrap())
}

fn children_of(x: u32, y: u32) -> [(u32, u32); 4] {
    [(2 * x, 2 * y), (2 * x + 1, 2 * y), (2 * x, 2 * y + 1), (2 * x + 1, 2 * y + 1)]
}

/// Placements a node owns at `level`, gated by the level's lod bit.
fn owned_at<'a>(inputs: &Inputs<'a>, level: usize, x: u32, y: u32) -> Vec<&'a Placement> {
    let span = 1u32 << (2 - level);
    let bit = [LOD_PARENT0, LOD_PARENT1, LOD_DETAIL][level];
    let mut owned = Vec::new();
    for cy in y * span..(y + 1) * span {
        for cx in x * span..(x + 1) * span {
            if let Some(list) = inputs.owned.get(&(cx, cy)) {
                owned.extend(list.iter().copied().filter(|p| p.lod_mask & bit != 0));
            }
        }
    }
    owned
}

fn guid_count(inputs: &Inputs, level: usize, x: u32, y: u32) -> usize {
    let span = 1u32 << (2 - level);
    (y * span..(y + 1) * span)
        .flat_map(|cy| (x * span..(x + 1) * span).map(move |cx| (cx, cy)))
        .map(|xy| inputs.owned.get(&xy).map_or(0, Vec::len)).sum()
}

/// Bake one node and write its files; returns its manifest row.
fn write_node(inputs: &Inputs, meshes: &mut payload::Meshes, level: usize, (x, y): (u32, u32), ground: &Ground, children: bool) -> Result<serde_json::Value> {
    let b = node_bounds(level, x, y);
    let id = node_id(level, x, y);
    let reach = scenery3d::CROWN_REACH;
    let lanes = prof::time(11, || inputs.roads.lanes([b[0] - reach, b[1] - reach, b[2] + reach, b[3] + reach]));
    let owned = owned_at(inputs, level, x, y);
    let (ladder, budget): (&[LodSpec], usize) = match level {
        0 => (&ROOT_LADDER, ROOT_BUDGET),
        1 => (&PARENT1_LADDER, PARENT1_BUDGET),
        _ => (&payload::DETAIL_LADDER, DETAIL_BUDGET),
    };
    // Detail rungs keep glass exact, so welding harder never shrinks it:
    // only opaque + road decide the rung there, or glass coarsens the walls.
    let shaped = |b: &payload::Payload| if level == 2 { b.triangles - b.submeshes[1] } else { b.triangles };
    let mut walk = || -> Result<(LodSpec, payload::Payload)> {
        let mut spec = ladder[0];
        let mut baked = prof::time(4, || payload::bake(owned.iter().copied(), inputs.cache_dir, meshes, spec, b, BOUNDS, &lanes, transport_deck))?;
        for &rung in &ladder[1..] {
            if shaped(&baked) <= budget {
                break;
            }
            spec = rung;
            baked = prof::time(5, || payload::bake(owned.iter().copied(), inputs.cache_dir, meshes, spec, b, BOUNDS, &lanes, transport_deck))?;
        }
        Ok((spec, baked))
    };
    let (mut spec, mut baked) = walk()?;
    // Decimation keeps more faces than the weld grid; a node it cannot fit
    // falls back to the grid (this thread only: payload::bake is serial).
    let ratio = payload::decimate_ratio();
    if ratio > 0.0 && shaped(&baked) > budget {
        payload::set_decimate(0.0);
        let grid = walk();
        payload::set_decimate(ratio);
        (spec, baked) = grid?;
        println!("DECIMATE FALLBACK {id}: grid snap, {} tris", baked.triangles);
    }
    let out = inputs.out;
    prof::time(7, || write_packed(&out.join(format!("{id}.t3")), &baked.raw))?;
    prof::time(8, || bc7::write(&out.join(format!("{id}.gbc7")), &ground.rgb, ground.side))?;
    let height_bytes: Vec<u8> = ground.heights.iter().flat_map(|h| h.to_le_bytes()).collect();
    prof::time(9, || write_packed(&out.join(format!("{id}.height")), &height_bytes))?;
    let mut scenery = 0;
    if level == 2 {
        let instances = inputs.scenery.get(&(x, y)).map(Vec::as_slice).unwrap_or_default();
        scenery = prof::time(10, || scenery3d::write(&out.join(format!("{id}.scenery")), instances, b, &height_bytes, &lanes))?.count;
    }
    Ok(serde_json::json!({
        "id": id, "level": level, "xy": [x, y], "bounds": b, "children": children,
        "triangles": baked.triangles, "submeshes": baked.submeshes,
        "error_m": spec.geometric_error_m, "weld_m": spec.weld,
        "guid_count": guid_count(inputs, level, x, y),
        "baked_placements": owned.len(), "scenery": scenery,
        "decal_triangles": baked.decal_triangles, "lane_triangles": baked.lane_triangles,
        "water_triangles": baked.water_triangles, "block_buildings": baked.block_buildings,
        "skipped": baked.skipped_without_surfaces.len(),
        "over_budget": shaped(&baked) > budget,
        "top": baked.top_contributors,
    }))
}

/// Detail-tile decimation sweep (`TURF_SWEEP=2_39_43,2_37_41`, optional
/// `TURF_SWEEP_RATIOS=0,0.25,0.5,1`): bakes each tile's payload once per
/// setting through the same rung ladder as the real bake, writes nothing
/// but `sweep.json`, and prints one line per tile and setting. Ratio 0 is
/// the weld grid; above 0 the error limit is that share of the rung's weld.
/// Times are mesh work on a warm cache (the first read is timed apart).
fn sweep(inputs: &Inputs, tiles: &str, out: &Path) -> Result<()> {
    let ratios: Vec<f64> = std::env::var("TURF_SWEEP_RATIOS").unwrap_or_else(|_| "0,0.25,0.5,1".into())
        .split(',').map(|r| r.trim().parse::<f64>().map_err(|_| invalid(format!("bad ratio {r}"))))
        .collect::<std::result::Result<_, _>>()?;
    // A level-2 id is swept as is. A root id (`0_x_y`) stands for its
    // busiest level-2 tiles by owned placements (`TURF_SWEEP_PER_ROOT`,
    // default 3), so a wide sample can be named one root per kind of area.
    let per_root: usize = std::env::var("TURF_SWEEP_PER_ROOT").ok().and_then(|v| v.parse().ok()).unwrap_or(3);
    let mut ids: Vec<(u32, u32)> = Vec::new();
    let mut from: HashMap<(u32, u32), String> = HashMap::new();
    for t in tiles.split(',').map(str::trim).filter(|t| !t.is_empty()) {
        let parts: Vec<&str> = t.split('_').collect();
        let num = |v: &str| v.parse::<u32>().map_err(|_| invalid(format!("bad tile {t}")));
        let picked: Vec<(u32, u32)> = match parts.as_slice() {
            ["2", x, y] => vec![(num(x)?, num(y)?)],
            ["0", x, y] => {
                let (rx, ry) = (num(x)?, num(y)?);
                let mut kids: Vec<((u32, u32), usize)> = (ry * 4..ry * 4 + 4)
                    .flat_map(|cy| (rx * 4..rx * 4 + 4).map(move |cx| (cx, cy)))
                    .map(|c| (c, guid_count(inputs, 2, c.0, c.1))).filter(|&(_, n)| n > 0).collect();
                kids.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
                kids.truncate(per_root);
                for &((cx, cy), n) in &kids {
                    println!("SWEEP PICK {t} -> {} ({n} placements)", node_id(2, cx, cy));
                }
                if kids.is_empty() {
                    println!("SWEEP PICK {t} -> nothing (no placements)");
                }
                kids.into_iter().map(|(c, _)| c).collect()
            }
            _ => return Err(invalid(format!("sweep tiles are level-2 ids like 2_39_43 or roots like 0_9_10, not {t}")).into()),
        };
        for c in picked {
            if !ids.contains(&c) {
                ids.push(c);
                from.insert(c, t.to_string());
            }
        }
    }
    println!("SWEEP {} tiles, ratios {:?}", ids.len(), ratios);
    let rows: Vec<serde_json::Value> = ids.par_iter().map(|&(x, y)| -> std::result::Result<Vec<serde_json::Value>, String> {
        let b = node_bounds(2, x, y);
        let id = node_id(2, x, y);
        let reach = scenery3d::CROWN_REACH;
        let lanes = inputs.roads.lanes([b[0] - reach, b[1] - reach, b[2] + reach, b[3] + reach]);
        let owned = owned_at(inputs, 2, x, y);
        let picked_from = from.get(&(x, y)).cloned().unwrap_or_default();
        let mut meshes = payload::Meshes::new();
        let bake = |meshes: &mut payload::Meshes, spec| payload::bake(owned.iter().copied(), inputs.cache_dir, meshes, spec, b, BOUNDS, &lanes, transport_deck).map_err(|e| e.to_string());
        let t = Instant::now();
        payload::set_decimate(0.0);
        bake(&mut meshes, payload::DETAIL)?;
        let read_s = t.elapsed().as_secs_f64();
        let mut rows = Vec::new();
        for &ratio in &ratios {
            payload::set_decimate(ratio);
            payload::measure(false);
            let t = Instant::now();
            let mut spec = payload::DETAIL;
            let mut baked = bake(&mut meshes, spec)?;
            for &rung in &payload::DETAIL_LADDER[1..] {
                if baked.triangles - baked.submeshes[1] <= DETAIL_BUDGET {
                    break;
                }
                spec = rung;
                baked = bake(&mut meshes, spec)?;
            }
            let mesh_s = t.elapsed().as_secs_f64();
            let packed = zstd::bulk::compress(&baked.raw, 5).map_err(|e| e.to_string())?.len() + 4;
            payload::measure(true);
            bake(&mut meshes, spec)?;
            let f = payload::measured().unwrap_or_default();
            let mean = f.lost_sum / f.samples.max(1) as f64;
            println!("SWEEP {id} ratio {ratio:.2} limit {:.3} m: weld {:.2} tris {} (opaque {} glass {} road {}) over {} | {:.1} s mesh ({:.1} s first read) | {} bytes | lost max {:.3} mean {:.4} m, >0.1 {} >0.28 {} >0.56 {} gone {} of {} | added max {:.3}",
                ratio * spec.weld, spec.weld, baked.triangles, baked.submeshes[0], baked.submeshes[1], baked.submeshes[2],
                baked.triangles - baked.submeshes[1] > DETAIL_BUDGET, mesh_s, read_s, packed,
                f.lost_max, mean, f.lost_over[0], f.lost_over[1], f.lost_over[2], f.lost_over[3], f.samples, f.added_max);
            for (member, worst) in f.worst.iter().take(5) {
                println!("SWEEP {id} ratio {ratio:.2}   worst {member} {worst:.3} m");
            }
            rows.push(serde_json::json!({
                "id": id, "from": picked_from, "placements": owned.len(), "ratio": ratio, "limit_m": ratio * spec.weld, "weld_m": spec.weld,
                "triangles": baked.triangles, "submeshes": baked.submeshes,
                "over_budget": baked.triangles - baked.submeshes[1] > DETAIL_BUDGET,
                "mesh_s": mesh_s, "first_read_s": read_s, "t3_bytes": packed,
                "lost_max_m": f.lost_max, "lost_mean_m": mean, "lost_over_0_1": f.lost_over[0],
                "lost_over_0_28": f.lost_over[1], "lost_over_0_56": f.lost_over[2], "gone": f.lost_over[3],
                "samples": f.samples, "added_max_m": f.added_max, "worst": f.worst,
            }));
        }
        payload::measure(false);
        payload::set_decimate(0.0);
        Ok(rows)
    }).collect::<std::result::Result<Vec<_>, String>>().map_err(invalid)?.into_iter().flatten().collect();
    fs::write(out.join("sweep.json"), serde_json::to_vec_pretty(&rows)?)?;
    println!("SWEEP DONE: {} rows in {}", rows.len(), out.join("sweep.json").display());
    Ok(())
}

/// One root and, when `detail`, its whole subtree.
/// Terrain models read for one root, shared by its four ground groups
/// (neighbouring groups draw many of the same models across their seams).
type Terrain = HashMap<String, Option<std::sync::Arc<crate::pyramid::cache::Resource>>>;

fn read_terrain(inputs: &Inputs, rx: u32, ry: u32) -> Terrain {
    let mut wanted: Vec<&str> = children_of(rx, ry).iter().flat_map(|&(x1, y1)| children_of(x1, y1))
        .flat_map(|xy| inputs.terrain.get(&xy).into_iter().flatten().map(|p| p.resource.as_str())).collect();
    wanted.sort_unstable();
    wanted.dedup();
    wanted.par_iter().map(|&resource| {
        let offset = resource.rsplit_once('@').map_or(resource, |(_, o)| o);
        let read = prof::time(12, || crate::pyramid::cache::read(&inputs.cache_dir.join(format!("{offset}.tmc"))).ok().map(std::sync::Arc::new));
        (resource.to_string(), read)
    }).collect()
}

fn bake_root(inputs: &Inputs, (rx, ry): (u32, u32), detail: bool) -> Result<Vec<serde_json::Value>> {
    let l1 = children_of(rx, ry);
    let terrain = read_terrain(inputs, rx, ry);
    let parts: Vec<(Ground, Vec<serde_json::Value>)> = l1.as_slice().par_iter().map(|&(x1, y1)| -> std::result::Result<_, String> {
        let l2 = children_of(x1, y1);
        let grounds = group_grounds(inputs, l2, detail, &terrain);
        let mut rows = Vec::new();
        // One thread bakes the group's four tiles and their parent, which
        // mostly own the same props.
        let mut meshes = payload::Meshes::new();
        if detail {
            for (&xy, ground) in l2.iter().zip(&grounds) {
                rows.push(write_node(inputs, &mut meshes, 2, xy, ground, false).map_err(|e| e.to_string())?);
            }
        }
        let ground = prof::time(3, || downsample(std::array::from_fn(|i| &grounds[i])));
        if detail {
            rows.push(write_node(inputs, &mut meshes, 1, (x1, y1), &ground, true).map_err(|e| e.to_string())?);
        }
        Ok((ground, rows))
    }).collect::<std::result::Result<_, String>>().map_err(invalid)?;
    let ground = prof::time(3, || downsample(std::array::from_fn(|i| &parts[i].0)));
    let mut rows = vec![write_node(inputs, &mut payload::Meshes::new(), 0, (rx, ry), &ground, detail)?];
    rows.extend(parts.into_iter().flat_map(|(_, rows)| rows));
    Ok(rows)
}

pub fn bake(regions: &[[f64; 4]]) -> Result<()> {
    let start = Instant::now();
    let table = placements::build_island(Path::new("library/area-cache"))?;
    let recon = table.reconciliation.clone();
    recon.check()?;
    let scenery = scenery3d::load(&table.scenery)?;
    let fallback = fallback()?;
    let roads = Roads::load()?;
    let water = Quads::load(Path::new("source/map-inputs/leonida-map/world-data/water_quads/water_quads.json"))?;
    let out_dir = std::env::var_os("TURF_MAP3D_OUT").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("map3d/island"));
    let out = out_dir.as_path();
    fs::create_dir_all(out)?;
    fs::write(out.join(".gdignore"), [])?;
    let cache_dir = Path::new("build/map/cache");
    println!("island: inputs loaded in {:.1}s", start.elapsed().as_secs_f64());

    let mut present: HashMap<&str, bool> = HashMap::new();
    let mut absent: BTreeSet<&str> = BTreeSet::new();
    fn cached<'a>(p: &'a Placement, cache_dir: &Path, present: &mut HashMap<&'a str, bool>, absent: &mut BTreeSet<&'a str>) -> bool {
        let ok = *present.entry(p.resource.as_str()).or_insert_with(|| cache_path(cache_dir, p).is_file());
        if !ok {
            absent.insert(p.resource.as_str());
        }
        ok
    }
    let mut check = |p| cached(p, cache_dir, &mut present, &mut absent);
    let mut terrain: HashMap<(u32, u32), Vec<&Placement>> = HashMap::new();
    for p in table.placements.iter().filter(|p| p.kind == Kind::Terrain) {
        if television_set(p.position[0], p.position[1]) || !check(p) {
            continue;
        }
        for xy in visible_tiles(p) {
            terrain.entry(xy).or_default().push(p);
        }
    }
    let mut owned: HashMap<(u32, u32), Vec<&Placement>> = HashMap::new();
    let (mut excluded, mut outside) = (0usize, 0usize);
    for p in &table.payload {
        if television_set(p.position[0], p.position[1]) || p.member.starts_with("prefab_am_pylon_") {
            excluded += 1;
            continue;
        }
        match owner(p) {
            Some(xy) => {
                check(p);
                owned.entry(xy).or_default().push(p);
            }
            None => outside += 1,
        }
    }
    let owned_total: usize = owned.values().map(Vec::len).sum();
    if owned_total + excluded + outside != table.payload.len() {
        return Err(invalid("payload ownership does not sum").into());
    }

    let roots: Vec<(u32, u32)> = (0..root_rows()).flat_map(|y| (0..root_cols()).map(move |x| (x, y))).collect();
    let detail: BTreeSet<(u32, u32)> = if regions.is_empty() {
        roots.iter().copied().collect()
    } else {
        roots.iter().copied().filter(|&(x, y)| {
            let b = node_bounds(0, x, y);
            regions.iter().any(|r| r[0] < b[2] && r[2] > b[0] && r[1] < b[3] && r[3] > b[1])
        }).collect()
    };
    let looks = LookStore::default();
    let inputs = Inputs {
        terrain, owned, scenery: &scenery, fallback: &fallback, roads: &roads, water: &water,
        cache_dir, out, looks: &looks,
    };
    println!("island: {} roots ({} with detail), {} owned payload placements, {} absent resources",
        roots.len(), detail.len(), owned_total, absent.len());
    if let Ok(tiles) = std::env::var("TURF_SWEEP") {
        return sweep(&inputs, &tiles, out);
    }

    // Detail roots first, heaviest first: they are the slow ones and the
    // ones a region bake is for, and a heavy root started last would run
    // on alone. Rows are sorted below, so the order changes no output.
    let mut order: Vec<(u32, u32)> = detail.iter().copied().collect();
    order.sort_by_key(|&(x, y)| std::cmp::Reverse(guid_count(&inputs, 0, x, y)));
    prof::note(&format!("detail roots own {} of {} payload placements",
        order.iter().map(|&(x, y)| guid_count(&inputs, 0, x, y)).sum::<usize>(), owned_total));
    order.extend(roots.iter().copied().filter(|r| !detail.contains(r)));
    let done = AtomicUsize::new(0);
    let failures = Mutex::new(Vec::new());
    let rows: Vec<serde_json::Value> = order.par_iter().flat_map_iter(|&root| {
        let t = Instant::now();
        let is_detail = detail.contains(&root);
        let result = bake_root(&inputs, root, is_detail).map_err(|e| e.to_string());
        // One line per root, for extrapolating a region bake to the full
        // island: thread time against the root's owned placements.
        println!("island root {},{} {} guids {} in {:.1}s", root.0, root.1,
            if is_detail { "detail" } else { "coarse" }, guid_count(&inputs, 0, root.0, root.1), t.elapsed().as_secs_f64());
        let n = done.fetch_add(1, Ordering::Relaxed) + 1;
        if n % 8 == 0 || n == order.len() {
            println!("island: {n}/{} roots, {:.0}s", order.len(), start.elapsed().as_secs_f64());
        }
        match result {
            Ok(rows) => rows,
            Err(e) => {
                failures.lock().unwrap().push(format!("{root:?}: {e}"));
                Vec::new()
            }
        }
    }).collect();
    let failures = failures.into_inner().unwrap();
    if !failures.is_empty() {
        return Err(invalid(format!("{} roots failed: {}", failures.len(), failures.join("; "))).into());
    }

    let mut rows = rows;
    rows.sort_by_key(|r| (r["level"].as_u64(), r["xy"][1].as_u64(), r["xy"][0].as_u64()));
    let level = |l: u64| rows.iter().filter(move |r| r["level"].as_u64() == Some(l));
    let sum = |l: u64, key: &str| level(l).filter_map(|r| r[key].as_u64()).sum::<u64>();
    let root_tris = sum(0, "triangles") as usize;
    let root_guids = sum(0, "guid_count") as usize;
    let over: Vec<String> = rows.iter().filter(|r| r["over_budget"] == true)
        .map(|r| format!("{}:{}", r["id"].as_str().unwrap_or(""), r["triangles"])).collect();
    let structures: Vec<&Placement> = inputs.owned.values().flatten().copied()
        .filter(|p| p.category == Category::Structure).collect();
    println!("ISLAND NODES: L0 {} ({} tris, max {}), L1 {} ({} tris), L2 {} ({} tris, {} scenery)",
        level(0).count(), root_tris, level(0).filter_map(|r| r["triangles"].as_u64()).max().unwrap_or(0),
        level(1).count(), sum(1, "triangles"), level(2).count(), sum(2, "triangles"), sum(2, "scenery"));
    println!("ISLAND GATES: recon {}/{} owned {} = roots {} (+{} tv/pylon, {} off-grid), structures {}, absent {}, over_budget {}, roots_tris {}/{}",
        recon.sum(), recon.source, owned_total, root_guids, excluded, outside, structures.len(),
        absent.len(), over.len(), root_tris, ROOTS_TOTAL_BUDGET);
    if root_guids != owned_total {
        return Err(invalid(format!("root coverage {root_guids} != owned {owned_total}")).into());
    }
    if root_tris > ROOTS_TOTAL_BUDGET {
        return Err(invalid(format!("roots carry {root_tris} triangles > {ROOTS_TOTAL_BUDGET}")).into());
    }
    if !over.is_empty() {
        return Err(invalid(format!("over budget: {}", over.join(", "))).into());
    }

    let mut recon_json = serde_json::to_value(&recon)?;
    recon_json["validation"] = serde_json::json!({
        "owned_total": owned_total, "root_guids": root_guids, "tv_or_pylon_excluded": excluded,
        "off_grid": outside, "absent_resources": absent.iter().collect::<Vec<_>>(),
    });
    fs::write(out.join("reconciliation.json"), serde_json::to_vec_pretty(&recon_json)?)?;
    let manifest = serde_json::json!({
        "format_version": FORMAT_VERSION, "baker_version": payload::BAKER_VERSION,
        "grid_bounds": BOUNDS, "node_metres": NODE_M,
        "root_cols": root_cols(), "root_rows": root_rows(),
        "ground_side": SIDE, "ground_gutter": GUTTER, "height_side": HEIGHT_SIDE,
        "ground_format": "bc7", "ground_sides": [SIDE, SIDE, DETAIL_SIDE],
        "sun": render::SUN, "ocean_rgb": style::WATER_DEEP,
        "regions": regions, "nodes": rows,
        "reconciliation": "reconciliation.json",
        "game_build": {"levels_size": table.archive_size, "levels_mtime": table.archive_mtime},
    });
    let temp = out.join("manifest.tmp");
    fs::write(&temp, serde_json::to_vec(&manifest)?)?;
    fs::rename(temp, out.join("manifest.json"))?;
    let bytes = fs::read_dir(out)?.try_fold(0u64, |sum, f| Ok::<_, std::io::Error>(sum + f?.metadata()?.len()))?;
    prof::report(start.elapsed().as_secs_f64());
    println!("ISLAND BAKE: {} nodes, {bytes} bytes in {}, {:.1}s", manifest["nodes"].as_array().map_or(0, Vec::len),
        out.display(), start.elapsed().as_secs_f64());
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roots_cover_grid() {
        let last = node_bounds(0, root_cols() - 1, root_rows() - 1);
        assert!(last[2] >= grid::EAST && last[1] <= grid::SOUTH);
        assert_eq!(node_bounds(2, 3, 5), grid::bounds(ZMAX, 3, 5));
    }

    #[test]
    fn parent_heights_decimate_children() {
        let child = |v: f32| Ground { rgb: vec![0; SIDE * SIDE * 3], side: SIDE, heights: (0..HEIGHT_SIDE * HEIGHT_SIDE).map(|i| v + i as f32).collect() };
        let c = [child(0.0), child(1e5), child(2e5), child(3e5)];
        let h = decimate_heights([&c[0], &c[1], &c[2], &c[3]]);
        assert_eq!(h[0], 0.0);
        assert_eq!(h[63], 126.0); // child 0, column 126
        assert_eq!(h[64], 1e5); // shared edge: east child's column 0
        assert_eq!(h[65], 1e5 + 2.0);
        assert_eq!(h[HEIGHT_SIDE * HEIGHT_SIDE - 1], 3e5 + (HEIGHT_SIDE * HEIGHT_SIDE - 1) as f32);
    }

    #[test]
    fn detail_children_fold_four_by_four_into_parents() {
        // Each detail child is one flat colour inside, another in its gutter.
        let gutter = DETAIL_SIDE * GUTTER / SIDE;
        let child = |v: u8| {
            let mut rgb = vec![0u8; DETAIL_SIDE * DETAIL_SIDE * 3];
            for y in gutter..DETAIL_SIDE - gutter {
                for x in gutter..DETAIL_SIDE - gutter {
                    rgb[(y * DETAIL_SIDE + x) * 3..][..3].copy_from_slice(&[v; 3]);
                }
            }
            Ground { rgb, side: DETAIL_SIDE, heights: vec![0.0; HEIGHT_SIDE * HEIGHT_SIDE] }
        };
        let c = [child(10), child(60), child(120), child(250)];
        let parent = downsample([&c[0], &c[1], &c[2], &c[3]]);
        assert_eq!((parent.side, gutter), (SIDE, 16));
        let at = |x: usize, y: usize| parent.rgb[(y * SIDE + x) * 3];
        assert_eq!(at(GUTTER, GUTTER), 10);
        assert_eq!(at(SIDE - GUTTER - 1, GUTTER), 60);
        assert_eq!(at(GUTTER, SIDE - GUTTER - 1), 120);
        assert_eq!(at(SIDE - GUTTER - 1, SIDE - GUTTER - 1), 250);
        assert_eq!(at(0, 0), 10, "gutter clamps to the edge");
    }
}
