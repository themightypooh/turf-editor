//! Join overview terrain members to sixng's original world placements.

use crate::overview::{ArchiveIndex, cell_and_detail, select_sources};
use crate::{Result, invalid};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::fs::{self, File};
use std::io::{BufRead, BufReader, Write};
use std::path::Path;

#[derive(Deserialize)]
struct Cache {
    fingerprint: CacheFingerprint,
}

#[derive(Deserialize)]
struct CacheFingerprint {
    levels: String,
    levels_size: u64,
    levels_mtime: u64,
}

#[derive(Deserialize)]
struct CachedPlacement {
    archetype: u32,
    resource: String,
}

/// Return a short list of metadata resources likely to contain the overview
/// placements. Final resolution always checks the members against actual records.
pub fn write_metadata_candidates(
    index: &ArchiveIndex, cache: &Path, mut out: impl Write,
) -> Result<()> {
    let cache_state: Cache =
        serde_json::from_reader(BufReader::new(File::open(cache.join("blocks.json"))?))?;
    let fp = cache_state.fingerprint;
    if fp.levels != index.archive || fp.levels_size != index.size || fp.levels_mtime != index.mtime {
        return Err(invalid("The terrain placement cache belongs to a different game archive").into());
    }
    let names: HashMap<u32, String> =
        serde_json::from_reader(BufReader::new(File::open(cache.join("names.json"))?))?;
    let terrain: HashSet<u32> = names.iter()
        .filter(|(_, name)| cell_and_detail(name).is_some_and(|(_, detail)| detail == "hd"))
        .map(|(hash, _)| *hash)
        .collect();

    let mut detailed_maps = BTreeSet::new();
    for entry in fs::read_dir(cache.join("blocks"))? {
        let path = entry?.path();
        if path.extension().and_then(|v| v.to_str()) != Some("jsonl") {
            continue;
        }
        for line in BufReader::new(File::open(&path)?).lines() {
            let record: CachedPlacement = serde_json::from_str(&line?)?;
            if terrain.contains(&record.archetype) {
                detailed_maps.insert(record.resource);
            }
        }
    }
    if detailed_maps.is_empty() {
        return Err(invalid("No detailed terrain placement resources found in the cache").into());
    }

    let mut metadata: Vec<_> = index.entries.iter().filter(|entry| {
        entry.kind.as_deref() == Some("resource") && entry.sub.as_deref() == Some("7a")
    }).collect();
    metadata.sort_unstable_by_key(|entry| entry.off);
    let metadata_rows: HashMap<_, _> = metadata.iter().enumerate()
        .map(|(i, entry)| (entry.id.as_str(), i))
        .collect();
    let mut candidates = BTreeSet::new();
    // Related terrain maps are packed near each other. Search a small window
    // around the known detailed maps for the smaller low-detail placement lists.
    const NEIGHBOURS: usize = 12;
    const MAX_PLACEMENT_BYTES: u64 = 32 * 1024;
    for map in detailed_maps {
        let &i = metadata_rows.get(map.as_str())
            .ok_or_else(|| invalid(format!("Terrain map {map} is missing in the archive index")))?;
        let end = (i + NEIGHBOURS + 1).min(metadata.len());
        for entry in &metadata[i.saturating_sub(NEIGHBOURS)..end] {
            if entry.unpacked_bytes <= MAX_PLACEMENT_BYTES {
                candidates.insert(entry.id.as_str());
            }
        }
    }
    for id in candidates {
        writeln!(out, "{id}")?;
    }
    Ok(())
}

#[derive(Deserialize)]
struct DecodedMap {
    id: String,
    space: String,
    entities: Vec<DecodedEntity>,
}

#[derive(Deserialize)]
struct DecodedEntity {
    name: Option<String>,
    model_id: Option<String>,
    guid: String,
    position: [f64; 3],
    rotation_world: [f64; 4],
    scale_xy: f64,
    scale_z: f64,
}

#[derive(Serialize, Deserialize)]
pub(crate) struct TerrainPlacement {
    pub resource: String,
    pub member: String,
    map_resource: String,
    placement_index: usize,
    guid: String,
    pub position: [f64; 3],
    pub rotation_world: [f64; 4],
    pub scale_xy: f64,
    pub scale_z: f64,
}

#[derive(Serialize)]
struct TerrainWorld<'a> {
    archive: &'a str,
    archive_size: u64,
    archive_mtime: u64,
    cells: usize,
    placements: Vec<TerrainPlacement>,
}

pub fn write_world_placements(index: &ArchiveIndex, decoded: &Path, out: impl Write) -> Result<()> {
    let plan = select_sources(index)?;
    let wanted: BTreeMap<_, _> = plan.sources.iter().flat_map(|source| {
        source.members.iter().map(move |&name| (name, source.id))
    }).collect();
    let mut resolved = BTreeMap::new();
    for entry in fs::read_dir(decoded)? {
        let path = entry?.path();
        if path.extension().and_then(|v| v.to_str()) != Some("json") {
            continue;
        }
        let map: DecodedMap = serde_json::from_reader(BufReader::new(File::open(&path)?))
            .map_err(|error| invalid(format!("{}: {error}", path.display())))?;
        if map.space != "world" {
            continue;
        }
        for (i, entity) in map.entities.into_iter().enumerate() {
            let Some(name) = entity.name.as_deref() else { continue };
            let Some(&resource) = wanted.get(name) else { continue };
            let model_id = entity.model_id.as_deref().unwrap_or("");
            if model_id != resource && model_id.split_once('#') != Some((resource, name)) {
                return Err(invalid(format!(
                    "Terrain member {name} resolves to {model_id} in {}, expected {resource}", map.id,
                )).into());
            }
            let row = TerrainPlacement {
                resource: resource.to_owned(),
                member: name.to_owned(),
                map_resource: map.id.clone(),
                placement_index: i,
                guid: entity.guid,
                position: entity.position,
                rotation_world: entity.rotation_world,
                scale_xy: entity.scale_xy,
                scale_z: entity.scale_z,
            };
            if resolved.insert(row.member.clone(), row).is_some() {
                return Err(invalid(format!("Multiple world placements for {name}")).into());
            }
        }
    }

    let missing: Vec<_> = wanted.keys().filter(|name| !resolved.contains_key(**name)).copied().collect();
    if !missing.is_empty() {
        return Err(invalid(format!(
            "{} terrain members lack a world placement: {}", missing.len(), missing.join(", "),
        )).into());
    }
    let world = TerrainWorld {
        archive: &index.archive,
        archive_size: index.size,
        archive_mtime: index.mtime,
        cells: plan.cells,
        placements: resolved.into_values().collect(),
    };
    serde_json::to_writer_pretty(out, &world)?;
    Ok(())
}

