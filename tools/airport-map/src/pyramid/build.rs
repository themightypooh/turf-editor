//! One-command, incremental pyramid build.
//!
//!   turf-airport-map --map-build <area-cache> <game-dir> <sixng.exe> <sixng-work> <build-dir>
//!       [--region west,south,east,north] [--min-reach 8] [--batch 120] [--quality 78] [--no-ingest]
//!
//! <build-dir>/cache    compact meshes (kept between builds; incremental input)
//! <build-dir>/sixng    sixng output root: texture stubs only between batches
//! <project>/map        shipped files: manifest.json, places.json, t/<z>/<x>_<y>.tile (WebP), p/<x>_<y>.tpk
//! <build-dir>/state.json  per-tile input hashes (what makes re-runs incremental)

use super::grid::{self, TILE_PX, ZMAX};
use super::placements::{self, Kind, Placement};
use super::render::{self, Fallback};
use super::texavg::TexCache;
use super::water::Quads;
use super::{hash_bytes, reduce_all, stub_textures};
use crate::{Result, invalid};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::fs::{self, File};
use std::io::{BufReader, BufWriter, Write};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::Mutex;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Instant;

/// Bump when the look changes: every tile re-renders.
const RENDER_VERSION: u32 = 2;
pub const OCEAN_RGB: [u8; 3] = [27, 79, 103];

struct Options {
    region: [f64; 4],
    min_reach: f64,
    batch: usize,
    quality: f32,
    ingest: bool,
}

#[derive(Serialize, Deserialize, Default)]
struct State {
    /// "z/x_y" -> (input hash, ocean). Ocean tiles have no file.
    tiles: BTreeMap<String, (u64, bool)>,
}

fn parse_options(rest: &[PathBuf]) -> Result<Options> {
    let mut o = Options {
        region: [grid::WEST, grid::SOUTH, grid::EAST, grid::NORTH],
        min_reach: 8.0,
        batch: 120,
        quality: 78.0,
        ingest: true,
    };
    let mut i = 0;
    let s = |p: &PathBuf| p.to_str().map(str::to_owned).ok_or_else(|| invalid("Invalid argument"));
    while i < rest.len() {
        match rest[i].to_str() {
            Some("--region") => {
                let v: Vec<f64> = s(&rest[i + 1])?.split(',').map(str::parse).collect::<std::result::Result<_, _>>()?;
                o.region = v.try_into().map_err(|_| invalid("--region needs west,south,east,north"))?;
                i += 2;
            }
            Some("--min-reach") => { o.min_reach = s(&rest[i + 1])?.parse()?; i += 2; }
            Some("--batch") => { o.batch = s(&rest[i + 1])?.parse()?; i += 2; }
            Some("--quality") => { o.quality = s(&rest[i + 1])?.parse()?; i += 2; }
            Some("--no-ingest") => { o.ingest = false; i += 1; }
            other => return Err(invalid(format!("Unknown option {other:?}")).into()),
        }
    }
    Ok(o)
}

pub(super) fn load_fallback(height_dir: &Path, relief: &Path) -> Result<Fallback> {
    #[derive(Deserialize)]
    struct Header {
        bounds: [f64; 4],
        size: [usize; 2],
        metres_per_sample: f64,
        height_bias: f64,
        height_codes_per_metre: f64,
    }
    let header: Header = serde_json::from_reader(BufReader::new(File::open(height_dir.join("terrain-height.json"))?))?;
    let heights = image::open(height_dir.join("terrain-height.png"))?.into_luma16();
    let relief = image::open(relief)?.into_rgba8();
    let [w, h] = header.size;
    if heights.dimensions() != (w as u32, h as u32) || relief.dimensions() != (w as u32, h as u32) {
        return Err(invalid("Fallback height and relief images must share the 8 m lattice").into());
    }
    let z = heights.pixels().map(|p| {
        if p[0] == 0 { f32::NAN } else { ((f64::from(p[0]) - header.height_bias) / header.height_codes_per_metre) as f32 }
    }).collect();
    let rgba = relief.pixels().map(|p| p.0).collect();
    Ok(Fallback {
        west: header.bounds[0], north: header.bounds[3], spacing: header.metres_per_sample,
        width: w, height: h, z, rgba,
    })
}

fn overlaps(a: [f64; 4], b: [f64; 4]) -> bool {
    a[0] <= b[2] && a[2] >= b[0] && a[1] <= b[3] && a[3] >= b[1]
}

/// Seed a parallel worker's sixng root with hardlinks to the main root's
/// texture stubs, so sixng skips already-averaged textures there too
/// instead of re-extracting them. Stubs are 0-byte and sixng never writes
/// through an existing output, so sharing inodes is safe.
fn seed_stub_tree(src_root: &Path, dst_root: &Path) -> Result<()> {
    let src = src_root.join("textures");
    let dst = dst_root.join("textures");
    if !src.is_dir() || dst.is_dir() {
        return Ok(());
    }
    let started = Instant::now();
    let mut stack = vec![src.clone()];
    let mut linked = 0usize;
    while let Some(dir) = stack.pop() {
        let rel = dir.strip_prefix(&src).unwrap_or(&dir);
        fs::create_dir_all(dst.join(rel))?;
        for entry in fs::read_dir(&dir)? {
            let entry = entry?;
            let path = entry.path();
            if path.is_dir() {
                stack.push(path);
            } else {
                let target = dst.join(rel).join(entry.file_name());
                if fs::hard_link(&path, &target).is_err() {
                    fs::copy(&path, &target)?;
                }
                linked += 1;
            }
        }
    }
    println!("ingest: seeded {} texture stubs into {} in {:.1}s", linked, dst_root.display(), started.elapsed().as_secs_f64());
    Ok(())
}

/// Run sixng over the missing resources in small batches; reduce each batch
/// into the mesh cache and leave nothing but texture stubs behind.
pub(super) fn ingest(
    needed: &BTreeSet<String>,
    cache_dir: &Path,
    root: &Path,
    textures: &TexCache,
    sixng: &Path,
    game: &Path,
    work: &Path,
    batch: usize,
    refresh: &BTreeSet<String>,
    report: &mut Vec<String>,
) -> Result<(usize, Vec<(String, String)>)> {
    fs::create_dir_all(cache_dir)?;
    fs::create_dir_all(root)?;
    // Only a current (cache::MAGIC) cache file counts as present; older files are
    // re-pulled so glass models reduced without glass get their skin.
    // `refresh` lists current files to re-pull anyway (pool and fountain water).
    // The version check opens every cache file, so run it in parallel.
    let needed_vec: Vec<&String> = needed.iter().collect();
    let mut missing_idx: Vec<usize> = needed_vec.par_iter().enumerate()
        .filter(|(_, id)| {
            let off = id.rsplit_once('@').map_or(id.as_str(), |(_, o)| o);
            refresh.contains(id.as_str()) || super::cache::version(&cache_dir.join(format!("{off}.tmc"))) != Some(*super::cache::MAGIC)
        })
        .map(|(i, _)| i)
        .collect();
    missing_idx.sort_unstable();
    let missing: Vec<&String> = missing_idx.into_iter().map(|i| needed_vec[i]).collect();
    println!("ingest: {} resources needed, {} already cached, {} to extract", needed.len(), needed.len() - missing.len(), missing.len());
    let chunks: Vec<&[&String]> = missing.chunks(batch.max(1)).collect();
    let total = chunks.len();
    // Batches are independent (disjoint cache offsets, per-worker sixng
    // roots, mutex-guarded texture cache), and sixng extraction is the
    // wall-clock bottleneck, so run several batches at once.
    let workers = std::env::var("TURF_INGEST_WORKERS").ok()
        .and_then(|v| v.parse::<usize>().ok())
        // Default: every core but two, so the player's PC stays usable while the map builds.
        .unwrap_or_else(|| std::thread::available_parallelism().map_or(6, |n| n.get().saturating_sub(2)))
        .clamp(1, 16)
        .min(total.max(1));
    println!("ingest: {total} batches, {workers} parallel workers");
    // Once per run, record sixng's own extract options in the log, so the
    // extraction can be tuned from a log alone (read-only, no files touched).
    if total > 0 {
        if let Ok(help) = Command::new(sixng).args(["extract", "--help"]).output() {
            for line in String::from_utf8_lossy(&help.stdout).lines().chain(String::from_utf8_lossy(&help.stderr).lines()) {
                println!("ingest: sixng help: {line}");
            }
        }
    }
    for w in 1..workers {
        seed_stub_tree(root, &root.join(format!("w{w}")))?;
    }
    let failures: Mutex<Vec<(String, String)>> = Mutex::new(Vec::new());
    let notes: Mutex<Vec<String>> = Mutex::new(Vec::new());
    let reduced = AtomicUsize::new(0);
    let glass_triangles = AtomicUsize::new(0);
    let done_batches = AtomicUsize::new(0);
    let next = AtomicUsize::new(0);
    let save_lock = Mutex::new(());
    // Thread time per phase in ms: sixng extraction, reduction into the
    // cache, texture stubbing. Tells which step a first-run ingest waits on.
    let phase_ms = [AtomicUsize::new(0), AtomicUsize::new(0), AtomicUsize::new(0)];
    let started = Instant::now();
    let results: Vec<std::result::Result<(), String>> = std::thread::scope(|scope| {
        let handles: Vec<_> = (0..workers).map(|w| {
            let (chunks, failures, notes, reduced, glass_triangles, done_batches, next, save_lock, phase_ms) =
                (&chunks, &failures, &notes, &reduced, &glass_triangles, &done_batches, &next, &save_lock, &phase_ms);
            // Box<dyn Error> is not Send, so workers report errors as String.
            scope.spawn(move || -> std::result::Result<(), String> {
              let run = || -> Result<()> {
                let wroot = if w == 0 { root.to_path_buf() } else { root.join(format!("w{w}")) };
                fs::create_dir_all(&wroot)?;
                loop {
                    let n = next.fetch_add(1, Ordering::Relaxed);
                    let Some(chunk) = chunks.get(n) else { break };
                    let list = wroot.join("batch-ids.txt");
                    fs::write(&list, chunk.iter().map(|s| s.as_str()).collect::<Vec<_>>().join("\n"))?;
                    let t_sixng = Instant::now();
                    let out = Command::new(sixng)
                        .args(["--game"]).arg(game)
                        .args(["extract", "--work"]).arg(work)
                        .args(["--kind", "rageobj", "--id-file"]).arg(&list)
                        .args(["--lod", "0", "--tex", "dds", "--quiet", "-o"]).arg(&wroot)
                        .arg("levels.rpf")
                        .output()?;
                    let text = String::from_utf8_lossy(&out.stdout);
                    if let Some(last) = text.lines().rev().find(|l| l.starts_with('{')) {
                        if let Ok(v) = serde_json::from_str::<serde_json::Value>(last) {
                            if let Some(errors) = v.pointer("/result/errors").and_then(|e| e.as_array()) {
                                for e in errors {
                                    let id = e.get("id").and_then(|v| v.as_str()).unwrap_or("?").to_owned();
                                    let why = e.get("error").map(|v| v.to_string()).unwrap_or_else(|| e.to_string());
                                    failures.lock().unwrap().push((id, format!("sixng: {why}")));
                                }
                            }
                        }
                    }
                    if !out.status.success() {
                        notes.lock().unwrap().push(format!("sixng batch {n} exited {:?}: {}", out.status.code(), String::from_utf8_lossy(&out.stderr).lines().last().unwrap_or("")));
                    }
                    phase_ms[0].fetch_add(t_sixng.elapsed().as_millis() as usize, Ordering::Relaxed);
                    let t_reduce = Instant::now();
                    let (done, failed, stats) = reduce_all(&wroot, cache_dir, textures, true)?;
                    phase_ms[1].fetch_add(t_reduce.elapsed().as_millis() as usize, Ordering::Relaxed);
                    let t_stub = Instant::now();
                    reduced.fetch_add(done, Ordering::Relaxed);
                    glass_triangles.fetch_add(stats.glass_triangles, Ordering::Relaxed);
                    failures.lock().unwrap().extend(failed);
                    stub_textures(&wroot)?;
                    let _ = fs::remove_file(wroot.join("manifest.jsonl"));
                    phase_ms[2].fetch_add(t_stub.elapsed().as_millis() as usize, Ordering::Relaxed);
                    let done_n = done_batches.fetch_add(1, Ordering::Relaxed) + 1;
                    if done_n % 10 == 0 {
                        let _guard = save_lock.lock().unwrap();
                        textures.save()?;
                    }
                    let el = started.elapsed().as_secs_f64();
                    println!("ingest: batch {}/{} done, {} reduced, {} glass triangles, {:.0}s elapsed, ~{:.0}s left",
                        done_n, total, reduced.load(Ordering::Relaxed), glass_triangles.load(Ordering::Relaxed),
                        el, el / done_n as f64 * (total - done_n) as f64);
                }
                Ok(())
              };
              run().map_err(|e| e.to_string())
            })
        }).collect();
        handles.into_iter().map(|h| h.join().unwrap_or_else(|_| Err("ingest worker panicked".to_owned()))).collect()
    });
    let secs = |i: usize| phase_ms[i].load(Ordering::Relaxed) as f64 / 1000.0;
    println!("ingest: phases (thread s): sixng {:.0}, reduce {:.0}, stubs {:.0}; wall {:.0}s with {workers} workers",
        secs(0), secs(1), secs(2), started.elapsed().as_secs_f64());
    for r in results {
        r.map_err(|e| invalid(e))?;
    }
    textures.save()?;
    report.extend(notes.into_inner().unwrap());
    let _ = fs::remove_dir_all(root.join("models"));
    for w in 1..workers {
        let _ = fs::remove_dir_all(root.join(format!("w{w}")).join("models"));
    }
    Ok((reduced.into_inner(), failures.into_inner().unwrap()))
}

fn tile_name(z: u32, x: u32, y: u32) -> String {
    format!("{z}/{x}_{y}")
}

pub(super) fn write_webp(path: &Path, rgb: &[u8], size: usize, quality: f32) -> Result<u64> {
    let encoder = webp::Encoder::from_rgb(rgb, size as u32, size as u32);
    let mem = encoder.encode(quality);
    fs::create_dir_all(path.parent().unwrap())?;
    fs::write(path, &*mem)?;
    Ok(mem.len() as u64)
}

pub(super) fn read_webp(path: &Path) -> Option<Vec<u8>> {
    let data = fs::read(path).ok()?;
    let img = webp::Decoder::new(&data).decode()?;
    let img = img.to_image().into_rgb8();
    Some(img.into_raw())
}

fn write_pick(path: &Path, h: &[u16], id: &[u32]) -> Result<u64> {
    let mut palette: Vec<u32> = vec![0];
    let mut index: HashMap<u32, u16> = HashMap::from([(0, 0)]);
    let mut idx = Vec::with_capacity(id.len());
    for &v in id {
        let k = *index.entry(v).or_insert_with(|| {
            palette.push(v);
            (palette.len() - 1) as u16
        });
        idx.push(k);
    }
    let mut raw = Vec::with_capacity(8 + palette.len() * 4 + h.len() * 4);
    raw.extend_from_slice(&(TILE_PX as u16).to_le_bytes());
    raw.extend_from_slice(&(TILE_PX as u16).to_le_bytes());
    raw.extend_from_slice(&(palette.len() as u32).to_le_bytes());
    for p in &palette {
        raw.extend_from_slice(&p.to_le_bytes());
    }
    for v in h {
        raw.extend_from_slice(&v.to_le_bytes());
    }
    for v in &idx {
        raw.extend_from_slice(&v.to_le_bytes());
    }
    let packed = zstd::bulk::compress(&raw, 12)?;
    fs::create_dir_all(path.parent().unwrap())?;
    let mut f = BufWriter::new(File::create(path)?);
    f.write_all(b"TPK1")?;
    f.write_all(&(raw.len() as u32).to_le_bytes())?;
    f.write_all(&packed)?;
    f.flush()?;
    Ok(8 + packed.len() as u64)
}

/// `--map-ingest <game-dir> <sixng.exe> <sixng-work> <build-dir> <ids.txt> [--batch n]`:
/// pull an explicit list of resources (one `levels.rpf@offset` per line, e.g.
/// the island bake's absent list) into the mesh cache. Writes
/// `<build-dir>/ingest-failures.json` with every resource that did not land.
pub fn cmd_ingest(args: &[PathBuf]) -> Result<()> {
    if args.len() < 5 {
        return Err(invalid("Usage: --map-ingest <game-dir> <sixng.exe> <sixng-work> <build-dir> <ids.txt> [--batch n]").into());
    }
    let (game, sixng, work, build) = (&args[0], &args[1], &args[2], &args[3]);
    let opt = parse_options(&args[5..])?;
    let needed: BTreeSet<String> = fs::read_to_string(&args[4])?
        .lines().map(str::trim).filter(|l| !l.is_empty()).map(str::to_owned).collect();
    let textures = TexCache::open(&build.join("texavg.json"))?;
    let cache_dir = build.join("cache");
    let mut report = Vec::new();
    let (reduced, mut failures) = ingest(&needed, &cache_dir, &build.join("sixng"), &textures, sixng, game, work, opt.batch, &BTreeSet::new(), &mut report)?;
    // Anything still not a current cache file failed, reported or not.
    let reported: BTreeSet<String> = failures.iter().map(|f| f.0.clone()).collect();
    for id in &needed {
        let off = id.rsplit_once('@').map_or(id.as_str(), |(_, o)| o);
        if super::cache::version(&cache_dir.join(format!("{off}.tmc"))) != Some(*super::cache::MAGIC) && !reported.contains(id) {
            failures.push((id.clone(), "not in cache after ingest".to_owned()));
        }
    }
    fs::write(build.join("ingest-failures.json"), serde_json::to_vec_pretty(&failures)?)?;
    for note in &report {
        println!("note: {note}");
    }
    println!("INGEST: {} listed, {} reduced, {} failed", needed.len(), reduced, failures.len());
    Ok(())
}

pub fn cmd_build(args: &[PathBuf]) -> Result<()> {
    if args.len() < 5 {
        return Err(invalid("Usage: --map-build <area-cache> <game-dir> <sixng.exe> <sixng-work> <build-dir> [--region w,s,e,n] [--min-reach m] [--batch n] [--quality q] [--no-ingest]").into());
    }
    let (area, game, sixng, work, build) = (&args[0], &args[1], &args[2], &args[3], &args[4]);
    let opt = parse_options(&args[5..])?;
    let t_all = Instant::now();
    let project = std::env::current_dir()?;
    let inputs = project.join("source").join("map-inputs").join("leonida-map");
    let cache_dir = build.join("cache");
    let out_dir = project.join("map");
    fs::create_dir_all(&out_dir)?;
    let mut report: Vec<String> = Vec::new();

    // 1. Placements.
    let t = Instant::now();
    let table = placements::build(area, opt.min_reach)?;
    // Everything that can reach a rendered tile: the tiles touching the region, plus the margin.
    let reach = {
        let mut r = [f64::INFINITY, f64::INFINITY, f64::NEG_INFINITY, f64::NEG_INFINITY];
        for (x, y) in grid::tiles_touching(opt.region) {
            let b = grid::bounds(ZMAX, x, y);
            r = [r[0].min(b[0]), r[1].min(b[1]), r[2].max(b[2]), r[3].max(b[3])];
        }
        let m = render::MARGIN_M;
        [r[0] - m, r[1] - m, r[2] + m, r[3] + m]
    };
    let in_region: Vec<&Placement> = table.placements.iter()
        .filter(|p| overlaps(p.footprint(), reach))
        .collect();
    let terrain = in_region.iter().filter(|p| p.kind == Kind::Terrain).count();
    println!("placements: {} in region ({} terrain, {} structures) in {:.1}s",
        in_region.len(), terrain, in_region.len() - terrain, t.elapsed().as_secs_f64());

    // 2. Ingest.
    let textures = TexCache::open(&build.join("texavg.json"))?;
    let needed: BTreeSet<String> = in_region.iter().map(|p| p.resource.clone()).collect();
    let t = Instant::now();
    let mut failures = Vec::new();
    if opt.ingest {
        let (_, f) = ingest(&needed, &cache_dir, &build.join("sixng"), &textures, sixng, game, work, opt.batch, &BTreeSet::new(), &mut report)?;
        failures = f;
    }
    let t_ingest = t.elapsed().as_secs_f64();

    // 3. Render level ZMAX by 512 m blocks.
    let t = Instant::now();
    let fallback = load_fallback(&inputs.join("tiles").join("world-combined"), &project.join("assets").join("map").join("leonida_relief.png"))?;
    let quads = Quads::load(&inputs.join("world-data").join("water_quads").join("water_quads.json"))?;
    let state_path = build.join("state.json");
    let mut state: State = fs::read(&state_path).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default();
    let region_tiles: Vec<(u32, u32)> = grid::tiles_touching(opt.region).collect();
    // Bin placements to tiles by conservative footprint (with render margin).
    let mut by_tile: HashMap<(u32, u32), Vec<&Placement>> = HashMap::new();
    for p in &in_region {
        let f = p.footprint();
        let m = render::MARGIN_M;
        for t in grid::tiles_touching([f[0] - m, f[1] - m, f[2] + m, f[3] + m]) {
            by_tile.entry(t).or_default().push(p);
        }
    }
    let cache_sig = |p: &Placement| -> u64 {
        let off = p.resource.rsplit_once('@').map_or(p.resource.as_str(), |(_, o)| o);
        fs::metadata(cache_dir.join(format!("{off}.tmc")))
            .map(|m| m.len() ^ m.modified().ok().and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok()).map_or(0, |d| d.as_secs()).rotate_left(32))
            .unwrap_or(0)
    };
    let tile_hash = |t: (u32, u32)| -> u64 {
        let mut s = format!("v{RENDER_VERSION};w{};", quads.hash);
        if let Some(list) = by_tile.get(&t) {
            let mut items: Vec<String> = list.iter().map(|p| format!("{}:{}:{:x}|", p.pid, p.member, cache_sig(p))).collect();
            items.sort();
            s.extend(items);
        }
        hash_bytes(s.as_bytes())
    };
    let todo: Vec<(u32, u32)> = region_tiles.iter().copied().filter(|&(x, y)| {
        let key = tile_name(ZMAX, x, y);
        let h = tile_hash((x, y));
        match state.tiles.get(&key) {
            Some(&(old, ocean)) if old == h => !(ocean || out_dir.join("t").join(format!("{key}.tile")).is_file()),
            _ => true,
        }
    }).collect();
    println!("render: {} tiles in region, {} need rendering", region_tiles.len(), todo.len());
    // Group into 512 m blocks (2x2 tiles).
    let mut blocks: BTreeMap<(u32, u32), Vec<(u32, u32)>> = BTreeMap::new();
    for &(x, y) in &todo {
        blocks.entry((x / 2, y / 2)).or_default().push((x, y));
    }
    let blocks: Vec<Vec<(u32, u32)>> = blocks.into_values().collect();
    let done = AtomicUsize::new(0);
    let stats = Mutex::new((0usize, 0usize, 0usize, 0usize, 0usize, 0u64, 0u64, BTreeSet::<String>::new()));
    let new_state = Mutex::new(Vec::<(String, u64, bool)>::new());
    let tri_count = AtomicUsize::new(0);
    let look_store = render::LookStore::default();
    for group in blocks.chunks(8) {
        group.par_iter().for_each(|tiles| {
            let mut placements: Vec<&Placement> = tiles.iter().flat_map(|t| by_tile.get(t).into_iter().flatten().copied()).collect();
            placements.sort_by_key(|p| p.pid);
            placements.dedup_by_key(|p| p.pid);
            let mut resources = HashMap::new();
            let (bins, looks, bstats) = render::prepare_block(tiles, &placements, &cache_dir, &look_store, &mut resources);
            drop(resources);
            tri_count.fetch_add(bstats.triangles, Ordering::Relaxed);
            let outs: Vec<_> = tiles.par_iter().zip(bins.par_iter()).map(|(&t, tris)| {
                render::render_tile(t, tris, &looks, &quads, &fallback)
            }).collect();
            for out in outs {
                let key = tile_name(ZMAX, out.x, out.y);
                let ocean = out.land_px == 0 && out.pick_id.iter().all(|&v| v == 0);
                let (mut tile_bytes, mut pick_bytes) = (0, 0);
                if !ocean {
                    tile_bytes = write_webp(&out_dir.join("t").join(format!("{key}.tile")), &out.rgb, TILE_PX, opt.quality).expect("write tile");
                    pick_bytes = write_pick(&out_dir.join("p").join(format!("{}_{}.tpk", out.x, out.y)), &out.pick_h, &out.pick_id).expect("write pick tile");
                } else {
                    let _ = fs::remove_file(out_dir.join("t").join(format!("{key}.tile")));
                    let _ = fs::remove_file(out_dir.join("p").join(format!("{}_{}.tpk", out.x, out.y)));
                }
                let mut s = stats.lock().unwrap();
                s.0 += out.land_px;
                s.1 += out.hole_px;
                s.2 += out.fallback_px;
                s.3 += out.water_px;
                s.4 += usize::from(ocean);
                s.5 += tile_bytes;
                s.6 += pick_bytes;
                s.7.extend(bstats.missing_members.iter().cloned());
                new_state.lock().unwrap().push((key, tile_hash((out.x, out.y)), ocean));
            }
            let n = done.fetch_add(tiles.len(), Ordering::Relaxed) + tiles.len();
            if n % 64 < tiles.len() {
                println!("render: {n}/{} tiles", todo.len());
            }
        });
        // Persist progress so an interrupted build resumes.
        for (k, h, o) in new_state.lock().unwrap().drain(..) {
            state.tiles.insert(k, (h, o));
        }
        fs::write(&state_path, serde_json::to_vec(&state)?)?;
    }
    let t_render = t.elapsed().as_secs_f64();
    let s = stats.into_inner().unwrap();

    // 4. Mips: each level from the one below (2x2 box in linear light).
    let t = Instant::now();
    let mut mip_tiles = 0usize;
    let mut mip_bytes = 0u64;
    let lin: Vec<f32> = (0..=255u8).map(render::srgb_lin).collect();
    for z in (0..ZMAX).rev() {
        let parents: BTreeSet<(u32, u32)> = grid::tiles_touching(opt.region).map(|(x, y)| (x >> (ZMAX - z), y >> (ZMAX - z))).collect();
        let results: Vec<(String, u64, bool, u64)> = parents.par_iter().map(|&(px, py)| {
            let key = tile_name(z, px, py);
            let children = [(px * 2, py * 2), (px * 2 + 1, py * 2), (px * 2, py * 2 + 1), (px * 2 + 1, py * 2 + 1)];
            let mut sig = format!("v{RENDER_VERSION};");
            let mut all_ocean = true;
            for &(cx, cy) in &children {
                match state.tiles.get(&tile_name(z + 1, cx, cy)) {
                    Some(&(h, o)) => { sig.push_str(&format!("{h:x}{o}|")); all_ocean &= o; }
                    None => { sig.push_str("none|"); }
                }
            }
            let h = hash_bytes(sig.as_bytes());
            let path = out_dir.join("t").join(format!("{key}.tile"));
            if let Some(&(old, o)) = state.tiles.get(&key) {
                if old == h && (o || path.is_file()) {
                    return (key, h, o, 0);
                }
            }
            if all_ocean {
                let _ = fs::remove_file(&path);
                return (key, h, true, 0);
            }
            let mut acc = vec![0.0f32; TILE_PX * TILE_PX * 3];
            for (i, &(cx, cy)) in children.iter().enumerate() {
                let child = read_webp(&out_dir.join("t").join(format!("{}.tile", tile_name(z + 1, cx, cy))));
                let (ox, oy) = ((i % 2) * TILE_PX / 2, (i / 2) * TILE_PX / 2);
                for y in 0..TILE_PX / 2 {
                    for x in 0..TILE_PX / 2 {
                        let o = ((oy + y) * TILE_PX + ox + x) * 3;
                        for c in 0..3 {
                            let v = match &child {
                                Some(px) => {
                                    let at = |dx: usize, dy: usize| lin[px[((2 * y + dy) * TILE_PX + 2 * x + dx) * 3 + c] as usize];
                                    (at(0, 0) + at(1, 0) + at(0, 1) + at(1, 1)) * 0.25
                                }
                                None => lin[OCEAN_RGB[c] as usize],
                            };
                            acc[o + c] = v;
                        }
                    }
                }
            }
            let rgb: Vec<u8> = acc.iter().map(|&c| render::lin_srgb(c)).collect();
            let bytes = write_webp(&path, &rgb, TILE_PX, opt.quality).expect("write mip tile");
            (key, h, false, bytes)
        }).collect();
        for (key, h, o, bytes) in results {
            if bytes > 0 {
                mip_tiles += 1;
                mip_bytes += bytes;
            }
            state.tiles.insert(key, (h, o));
        }
    }
    fs::write(&state_path, serde_json::to_vec(&state)?)?;
    let t_mips = t.elapsed().as_secs_f64();

    // 5. Manifest and the structure table the picker shows.
    let mut levels = Vec::new();
    for z in 0..=ZMAX {
        let mut present: Vec<[u32; 2]> = Vec::new();
        for (key, &(_, ocean)) in state.tiles.range(format!("{z}/")..format!("{z}0")) {
            if ocean {
                continue;
            }
            let Some((x, y)) = key[key.find('/').unwrap() + 1..].split_once('_') else { continue };
            present.push([x.parse()?, y.parse()?]);
        }
        levels.push(serde_json::json!({
            "z": z, "cols": grid::cols(z), "rows": grid::rows(z), "mpp": grid::mpp(z), "tiles": present,
        }));
    }
    let manifest = serde_json::json!({
        "version": RENDER_VERSION,
        "game_build": {
            "levels_size": table.archive_size,
            "levels_mtime": table.archive_mtime,
        },
        "bounds": [grid::WEST, grid::SOUTH, grid::EAST, grid::NORTH],
        "tile_px": TILE_PX,
        "zmax": ZMAX,
        "heading_deg": grid::HEADING_DEG,
        "pitch_scale": grid::PITCH_SCALE,
        "roof_shift": grid::roof_shift(),
        "ocean_rgb": OCEAN_RGB,
        "pick": {"format": "TPK1: u32 raw size, zstd(u16 w, u16 h, u32 n, u32 palette[n], u16 height_cm[w*h], u16 index[w*h])", "level": ZMAX},
        "levels": levels,
    });
    fs::write(out_dir.join("manifest.json"), serde_json::to_vec(&manifest)?)?;
    let places: Vec<serde_json::Value> = table.placements.iter().filter(|p| p.kind == Kind::Structure)
        .map(|p| serde_json::json!([p.pid, p.member, p.cache_id, (p.position[0] * 100.0).round() / 100.0, (p.position[1] * 100.0).round() / 100.0, (p.position[2] * 100.0).round() / 100.0]))
        .collect();
    fs::write(out_dir.join("places.json"), serde_json::to_vec(&places)?)?;
    fs::write(build.join("failures.json"), serde_json::to_vec_pretty(&failures)?)?;

    println!("placements: {} missing members (see failures and log)", s.7.len());
    for m in s.7.iter().take(20) {
        println!("  missing {m}");
    }
    println!(
        "SUMMARY ingest {:.1}s | render {:.1}s ({} tiles, {} triangles binned, {} ocean) | mips {:.1}s ({} tiles) | total {:.1}s",
        t_ingest, t_render, todo.len(), tri_count.into_inner(), s.4, t_mips, mip_tiles, t_all.elapsed().as_secs_f64()
    );
    println!(
        "SUMMARY land px {} | hole px {} | fallback px {} | water px {} | z{ZMAX} tiles {:.1} MB, pick {:.1} MB, mips {:.1} MB | extraction failures {}",
        s.0, s.1, s.2, s.3, s.5 as f64 / 1e6, s.6 as f64 / 1e6, mip_bytes as f64 / 1e6, failures.len()
    );
    for r in &report {
        println!("  {r}");
    }
    Ok(())
}
