//! Island-wide tiled map pyramid: ingest (sixng batches -> compact mesh
//! cache), placement binning, per-tile rendering and mip building.

mod bc7;
mod audit3d;
pub mod build;
pub mod cache;
mod clay3d;
mod decimate;
pub mod glbx;
pub mod grid;
mod island;
pub mod placements;
pub mod preview3d;
pub mod render;
mod payload;
mod placecheck;
mod prof;
mod scenery3d;
mod proxy3d;
mod roads3d;
pub mod texavg;
pub mod water;
pub mod world3d;

/// FNV-1a 64: deterministic across runs and machines (state hashes).
pub fn hash_bytes(bytes: &[u8]) -> u64 {
    let mut h: u64 = 0xcbf29ce484222325;
    for &b in bytes {
        h ^= u64::from(b);
        h = h.wrapping_mul(0x100000001b3);
    }
    h
}

use crate::Result;
use rayon::prelude::*;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::Instant;

/// Offset part of "levels.rpf@<offset>" from a sixng model folder name
/// ("<name>_<offset>").
pub fn folder_offset(folder: &Path) -> Option<String> {
    folder.file_name()?.to_str()?.rsplit_once('_').map(|(_, o)| o.to_owned())
}

/// Reduce every model folder under `<root>/models/levels` into `<cache>`,
/// deleting each raw folder once its cache file is written. Returns the
/// resource ids that failed with their reasons.
pub fn reduce_all(root: &Path, cache_dir: &Path, textures: &texavg::TexCache, delete_raw: bool) -> Result<(usize, Vec<(String, String)>, cache::ReduceStats)> {
    fs::create_dir_all(cache_dir)?;
    let models = root.join("models").join("levels");
    let folders: Vec<PathBuf> = match fs::read_dir(&models) {
        Ok(rd) => rd.filter_map(|e| e.ok().map(|e| e.path())).filter(|p| p.is_dir()).collect(),
        Err(_) => Vec::new(),
    };
    let failures = Mutex::new(Vec::new());
    let totals = Mutex::new(cache::ReduceStats::default());
    let done = std::sync::atomic::AtomicUsize::new(0);
    folders.par_iter().for_each(|folder| {
        let Some(offset) = folder_offset(folder) else { return };
        let mut stats = cache::ReduceStats::default();
        let result = cache::reduce(folder, root, cache_dir, textures, &mut stats)
            .and_then(|(_, res)| cache::write(&cache_dir.join(format!("{offset}.tmc")), &res));
        match result {
            Ok(()) => {
                done.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                let mut t = totals.lock().unwrap();
                t.triangles += stats.triangles;
                t.skipped_prims += stats.skipped_prims;
                t.missing_textures += stats.missing_textures;
                t.node_transforms += stats.node_transforms;
                t.missing_looks += stats.missing_looks;
                t.glass_triangles += stats.glass_triangles;
            }
            Err(e) => failures.lock().unwrap().push((format!("levels.rpf@{offset}"), e.to_string())),
        }
        if delete_raw {
            let _ = fs::remove_dir_all(folder);
        }
    });
    Ok((done.into_inner(), failures.into_inner().unwrap(), totals.into_inner().unwrap()))
}

/// Truncate every non-empty extracted texture to a 0-byte stub. sixng skips
/// outputs that exist, so later batches neither rewrite nor re-store them.
pub fn stub_textures(root: &Path) -> Result<u64> {
    let mut freed = 0u64;
    let dir = root.join("textures");
    if !dir.is_dir() {
        return Ok(0);
    }
    let mut stack = vec![dir];
    while let Some(d) = stack.pop() {
        for e in fs::read_dir(&d)? {
            let e = e?;
            let p = e.path();
            if p.is_dir() {
                stack.push(p);
            } else {
                let len = e.metadata()?.len();
                if len > 0 {
                    fs::File::create(&p)?; // truncates
                    freed += len;
                }
            }
        }
    }
    Ok(freed)
}

pub fn cmd_reduce(args: &[PathBuf]) -> Result<()> {
    let [root, cache_dir, tex_json] = args else {
        return Err(crate::invalid("Usage: --map-reduce <sixng-root> <cache-dir> <texavg.json>").into());
    };
    let started = Instant::now();
    let textures = texavg::TexCache::open(tex_json)?;
    let (done, failures, stats) = reduce_all(root, cache_dir, &textures, false)?;
    textures.save()?;
    let bytes: u64 = fs::read_dir(cache_dir)?.filter_map(|e| e.ok()?.metadata().ok()).map(|m| m.len()).sum();
    println!(
        "reduce: {done} resources, {} triangles ({} glass), {} node transforms applied, {} prims skipped, {} missing textures, {} texture averages, cache {:.1} MB, {:.1}s",
        stats.triangles, stats.glass_triangles, stats.node_transforms, stats.skipped_prims, stats.missing_textures,
        textures.len(), bytes as f64 / 1e6, started.elapsed().as_secs_f64()
    );
    for (id, reason) in &failures {
        println!("  failed {id}: {reason}");
    }
    Ok(())
}
