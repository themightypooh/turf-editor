//! Select original terrain resources for the overview. Keep each member name
//! because placements address individual members of a grouped drawable.

use crate::{Result, invalid};
use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;
use std::fs::File;
use std::io::{BufReader, Write};
use std::path::Path;

#[derive(Deserialize)]
pub(crate) struct ArchiveIndex {
    pub archive: String,
    pub size: u64,
    pub mtime: u64,
    pub entries: Vec<Entry>,
}

impl ArchiveIndex {
    pub fn read(path: &Path) -> Result<Self> {
        Ok(serde_json::from_reader(BufReader::new(File::open(path)?))?)
    }
}

#[derive(Deserialize)]
pub(crate) struct Entry {
    pub id: String,
    pub off: u64,
    pub kind: Option<String>,
    pub sub: Option<String>,
    name: Option<String>,
    rtype: Option<String>,
    #[serde(default)]
    members: Vec<String>,
    #[serde(rename = "usize")]
    pub unpacked_bytes: u64,
}

#[derive(Serialize)]
pub(crate) struct Source<'a> {
    pub id: &'a str,
    detail: &'a str,
    pub members: Vec<&'a str>,
    unpacked_bytes: u64,
}

#[derive(Serialize)]
pub(crate) struct Overview<'a> {
    pub cells: usize,
    fallback_cells: BTreeSet<&'a str>,
    unpacked_bytes: u64,
    pub sources: Vec<Source<'a>>,
}

pub(crate) fn cell_and_detail(name: &str) -> Option<(&str, &str)> {
    let (latitude, rest) = name.split_once('_')?;
    let (longitude, tail) = rest.split_once('_')?;
    if !axis(latitude, b"ns") || !axis(longitude, b"ew") {
        return None;
    }
    let detail = match tail.split_once('_') {
        Some((piece, detail)) if digits(piece) && matches!(detail, "hd" | "slod") => detail,
        None if tail == "slod2" => tail,
        _ => return None,
    };
    Some((&name[..latitude.len() + 1 + longitude.len()], detail))
}

fn digits(value: &str) -> bool {
    !value.is_empty() && value.bytes().all(|byte| byte.is_ascii_digit())
}

fn axis(value: &str, initials: &[u8]) -> bool {
    value.as_bytes().first().is_some_and(|byte| initials.contains(byte))
        && digits(&value[1..])
}

pub fn write_sources(index_path: &Path, out: impl Write) -> Result<()> {
    let index = ArchiveIndex::read(index_path)?;
    serde_json::to_writer_pretty(out, &select_sources(&index)?)?;
    Ok(())
}

pub(crate) fn select_sources(index: &ArchiveIndex) -> Result<Overview<'_>> {
    let terrain: Vec<_> = index.entries.iter().filter_map(|entry| {
        if entry.rtype.as_deref() != Some("dr") {
            return None;
        }
        let name = entry.name.as_deref()?;
        let (cell, detail) = cell_and_detail(name)?;
        Some((entry, name, cell, detail))
    }).collect();
    let required: BTreeSet<_> = terrain.iter()
        .filter(|(_, _, _, detail)| *detail == "hd")
        .map(|(_, _, cell, _)| *cell)
        .collect();
    if required.is_empty() {
        return Err(invalid("The archive index has no named terrain cells").into());
    }

    let mut sources = Vec::new();
    let mut covered = BTreeSet::new();
    let mut fallback_cells = BTreeSet::new();
    for detail in ["slod2", "slod"] {
        let missing: BTreeSet<_> = required.difference(&covered).copied().collect();
        if detail == "slod" {
            fallback_cells.clone_from(&missing);
        }
        for &(entry, name, _, entry_detail) in &terrain {
            if entry_detail != detail {
                continue;
            }
            let mut members = BTreeSet::new();
            for member in std::iter::once(name).chain(entry.members.iter().map(String::as_str)) {
                if let Some((cell, member_detail)) = cell_and_detail(member) {
                    if member_detail == detail && missing.contains(cell) {
                        members.insert(member);
                        covered.insert(cell);
                    }
                }
            }
            if !members.is_empty() {
                sources.push(Source {
                    id: &entry.id,
                    detail,
                    members: members.into_iter().collect(),
                    unpacked_bytes: entry.unpacked_bytes,
                });
            }
        }
    }

    let absent: Vec<_> = required.difference(&covered).copied().collect();
    if !absent.is_empty() {
        return Err(invalid(format!("No overview geometry for {}", absent.join(", "))).into());
    }
    sources.sort_unstable_by_key(|source| (source.detail, source.id));
    Ok(Overview {
        cells: required.len(),
        fallback_cells,
        unpacked_bytes: sources.iter().map(|source| source.unpacked_bytes).sum(),
        sources,
    })
}


#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cell_names_parse() {
        assert_eq!(cell_and_detail("s01_w06_004_slod"), Some(("s01_w06", "slod")));
        assert_eq!(cell_and_detail("s14_e03_slod2"), Some(("s14_e03", "slod2")));
        assert_eq!(cell_and_detail("n20_e07_999_hd"), Some(("n20_e07", "hd")));
        assert_eq!(cell_and_detail("ap_07_nterminalc01"), None);
        assert_eq!(cell_and_detail("s01_w06_004_lod"), None);
    }
}
