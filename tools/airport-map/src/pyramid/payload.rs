//! Manifest v3 tile payload (`.t3`): one representation per tile per LOD.
//! Real geometry (the clay place logic generalised with a weld grid and a
//! minimum face area per LOD), one palette at every LOD, three submeshes:
//! [0] opaque, [1] glass, [2] road/deck. Decal triangles are excluded and
//! counted. Packed with `preview3d::write_packed` (u32 raw length + zstd).
//!
//! Raw layout: 64-byte header ("TMP1", u32 version=1, u32 submesh_count=3,
//! then 3 x (u32 first_triangle, u32 triangle_count), zero padding), then
//! `godot_layout` runs for all triangles concatenated in submesh order:
//! positions f32 x3/vertex (east, elevation, south; tile-local east/south,
//! absolute elevation), normals RGBA8 snorm, colours RGBA8. 60 B/triangle.

use super::cache::{self, LAYER_DECAL, LAYER_GLASS, LAYER_WATER};
use super::clay3d::{LaneGrid, LaneUse, ROAD, UNDER};
use super::placements::{Category, Placement};
use super::preview3d::{append_face, cache_path, godot_layout, placed_member};
use super::roads3d::Lane;
use crate::Result;
use std::collections::{HashMap, HashSet};
use std::path::Path;

pub(super) const BAKER_VERSION: &str = "payload-4";
pub(super) const HEADER_BYTES: usize = 64;


#[derive(Clone, Copy)]
pub(super) struct LodSpec {
    pub weld: f64,
    pub min_face_area: f64,
    pub geometric_error_m: f64,
}

/// Adaptive detail weld ladder (lead decision 2026-12-10): a detail tile
/// bakes at 0.28 m and rebakes at the next rung while it exceeds the
/// per-tile triangle budget. `geometric_error_m` is the weld actually
/// used, so an adapted tile reports its real error in the manifest and
/// the content hash (which covers weld/min-area/error) names the rung.
pub(super) const DETAIL_LADDER: [LodSpec; 4] = [
    LodSpec { weld: 0.28, min_face_area: 0.02, geometric_error_m: 0.28 },
    LodSpec { weld: 0.42, min_face_area: 0.045, geometric_error_m: 0.42 },
    LodSpec { weld: 0.56, min_face_area: 0.08, geometric_error_m: 0.56 },
    LodSpec { weld: 0.84, min_face_area: 0.18, geometric_error_m: 0.84 },
];
pub(super) const DETAIL: LodSpec = DETAIL_LADDER[0];
pub(super) const PARENT1: LodSpec = LodSpec { weld: 0.56, min_face_area: 1.0, geometric_error_m: 6.0 };
/// Dedupe grid for glass kept exact on detail rungs (only true duplicates merge).
const GLASS_WELD: f64 = 0.01;
pub(super) const PARENT0: LodSpec = LodSpec { weld: 1.12, min_face_area: 4.0, geometric_error_m: 24.0 };

#[derive(Default)]
pub(super) struct Payload {
    /// Raw `.t3` bytes (header + godot_layout runs), before write_packed.
    pub raw: Vec<u8>,
    /// Triangle counts [opaque, glass, road].
    pub submeshes: [usize; 3],
    pub triangles: usize,
    pub decal_triangles: usize,
    pub lane_triangles: usize,
    /// Pool, fountain and pond surfaces drawn as water.
    pub water_triangles: usize,
    pub skipped_without_surfaces: Vec<String>,
    /// Largest per-placement triangle contributors (member, triangles).
    pub top_contributors: Vec<(String, usize)>,
}

type Point = [f64; 3];

fn normal(face: &[Point; 3]) -> Point {
    let [a, b, c] = face;
    let ab: Point = std::array::from_fn(|i| b[i] - a[i]);
    let ac: Point = std::array::from_fn(|i| c[i] - a[i]);
    [ab[1] * ac[2] - ab[2] * ac[1], ab[2] * ac[0] - ab[0] * ac[2], ab[0] * ac[1] - ab[1] * ac[0]]
}

fn mix(a: [u8; 3], b: [u8; 3], t: f64) -> [u8; 3] {
    std::array::from_fn(|i| (f64::from(a[i]) * (1.0 - t) + f64::from(b[i]) * t).round() as u8)
}

/// Real vertex colour (texture average) with a form cue: height shade
/// 0.86..1.0 foot->top, undersides mixed halfway to the UNDER tone. No
/// palette: the runtime derives its clay grey from this colour's luma.
fn opaque_colour(vertex: [u8; 4], up: f64, z: f64, base: f64, top: f64) -> [u8; 3] {
    let mut c = [vertex[0], vertex[1], vertex[2]];
    if up < -0.5 {
        c = mix(c, UNDER, 0.5);
    }
    let rise = ((z - base) / (top - base).max(3.0)).clamp(0.0, 1.0);
    let shade = 0.86 + 0.14 * rise;
    c.map(|v| (f64::from(v) * shade).round() as u8)
}

fn glass_colour(vertex: [u8; 4]) -> [u8; 3] {
    [vertex[0], vertex[1], vertex[2]]
}

/// Cell keys of a face in a canonical rotation that keeps their cyclic
/// order: a face and its reversed twin (the back of a thin panel) differ,
/// while the same face listed from another corner does not.
fn oriented_key(keys: [[i64; 3]; 3]) -> [[i64; 3]; 3] {
    let first = (0..3).min_by_key(|&i| keys[i]).unwrap_or(0);
    [keys[first], keys[(first + 1) % 3], keys[(first + 2) % 3]]
}

struct Kept {
    face: [Point; 3],
    keys: [[i64; 3]; 3],
    n: Point,
    length: f64,
    upward: bool,
    road: bool,
    glass: bool,
    water: bool,
    colours: [[u8; 4]; 3],
}

fn root(parents: &mut [usize], mut i: usize) -> usize {
    while parents[i] != i {
        parents[i] = parents[parents[i]];
        i = parents[i];
    }
    i
}

/// A long thin face: longest edge at least four weld cells, narrower than one.
fn slender(face: [Point; 3], weld: f64) -> bool {
    let edge = |a: Point, b: Point| ((a[0] - b[0]).powi(2) + (a[1] - b[1]).powi(2) + (a[2] - b[2]).powi(2)).sqrt();
    let longest = edge(face[0], face[1]).max(edge(face[1], face[2])).max(edge(face[2], face[0]));
    let n = normal(&face);
    let width = n[0].hypot(n[1]).hypot(n[2]) / longest.max(1e-9);
    longest >= 4.0 * weld && width < weld
}

/// Welds one placed member to the LOD grid and appends its faces to the
/// submesh byte runs (block format, converted by `godot_layout` later).
#[allow(clippy::too_many_arguments)]
fn place(
    p: &Placement, member: &cache::Member, spec: LodSpec, bounds: [f64; 4], clip: [f64; 4],
    lanes: &LaneGrid, deck: bool, runs: &mut [Vec<u8>; 3], out: &mut Payload,
) {
    let points: Vec<Point> = member.verts.iter().map(|v| p.place(v.p)).collect();
    let base = points.iter().map(|q| q[2]).fold(f64::INFINITY, f64::min);
    let top = points.iter().map(|q| q[2]).fold(f64::NEG_INFINITY, f64::max);
    // Weld: every vertex moves to the mean of the vertices in its cell.
    let mut cells: HashMap<[i64; 3], (Point, f64)> = HashMap::new();
    let key = |q: Point| q.map(|v| (v / spec.weld).floor() as i64);
    for &q in &points {
        let cell = cells.entry(key(q)).or_insert(([0.0; 3], 0.0));
        for i in 0..3 {
            cell.0[i] += q[i];
        }
        cell.1 += 1.0;
    }
    let welded = |q: Point| {
        let (sum, n) = cells[&key(q)];
        sum.map(|v| v / n)
    };
    let glass_key = |q: Point| q.map(|v| (v / GLASS_WELD).floor() as i64);
    let mut seen = HashSet::new();
    let mut kept: Vec<Kept> = Vec::new();
    for &(t, layer, _) in &member.tris {
        if layer == LAYER_DECAL {
            out.decal_triangles += 1;
            continue;
        }
        // Glass keeps its exact shape on detail rungs: welding thin window
        // strips on curved facades deleted most of them (jagged, dotted glass).
        // Slender members (poles, crane and scaffold tubes, cables) fit inside
        // one weld cell across, so the weld collapses them: keep them exact too.
        // Only the faces the weld would delete are rescued; the rest weld as before.
        let fine = spec.min_face_area < PARENT1.min_face_area;
        let welded_keys = t.map(|i| key(points[i as usize]));
        let collapsed = welded_keys[0] == welded_keys[1] || welded_keys[1] == welded_keys[2] || welded_keys[0] == welded_keys[2];
        let exact = fine && (layer == LAYER_GLASS || (collapsed && slender(t.map(|i| points[i as usize]), spec.weld)));
        let keys = if exact { t.map(|i| glass_key(points[i as usize])) } else { welded_keys };
        if keys[0] == keys[1] || keys[1] == keys[2] || keys[0] == keys[2] {
            continue;
        }
        // Orientation-aware: the two sides of a thin double-sided panel are
        // different faces; keeping only one let back-face culling punch a
        // checkerboard of holes through lattices and façades.
        if !seen.insert(oriented_key(keys)) {
            continue;
        }
        let face = t.map(|i| if exact { points[i as usize] } else { welded(points[i as usize]) });
        let n = normal(&face);
        let length = n[0].hypot(n[1]).hypot(n[2]);
        if length < 1e-6 || (!exact && length * 0.5 < spec.min_face_area) {
            continue;
        }
        let centre: Point = std::array::from_fn(|i| (face[0][i] + face[1][i] + face[2][i]) / 3.0);
        let upward = n[2] / length > 0.7;
        let water = layer == LAYER_WATER;
        if water && !upward {
            continue; // the top of a pool or fountain, not its underside
        }
        let class = if water { LaneUse::Clear } else { lanes.classify(centre, upward) };
        if !deck && class == LaneUse::Cut {
            out.lane_triangles += 1;
            continue;
        }
        kept.push(Kept {
            face, keys, n, length, upward,
            road: class == LaneUse::Road,
            glass: layer == LAYER_GLASS,
            water,
            colours: t.map(|i| member.verts[i as usize].rgba),
        });
    }
    // Road grey goes on whole deck surfaces, not face by face (same rule as
    // clay): upward faces joined by shared edges with matching normals form
    // one surface, and a surface mostly on lanes is road up to its edges.
    let mut parents: Vec<usize> = (0..kept.len()).collect();
    let mut owners: HashMap<([i64; 3], [i64; 3]), Vec<usize>> = HashMap::new();
    for (i, k) in kept.iter().enumerate().filter(|(_, k)| k.upward && !k.glass && !k.water) {
        for (a, b) in [(k.keys[0], k.keys[1]), (k.keys[1], k.keys[2]), (k.keys[2], k.keys[0])] {
            let adjoining = owners.entry((a.min(b), a.max(b))).or_default();
            for &j in adjoining.iter() {
                let agree: f64 = (0..3).map(|c| k.n[c] * kept[j].n[c]).sum::<f64>() / (k.length * kept[j].length);
                if agree >= 0.96 {
                    let (ra, rb) = (root(&mut parents, i), root(&mut parents, j));
                    parents[ra] = rb;
                }
            }
            adjoining.push(i);
        }
    }
    let mut road_area: HashMap<usize, (f64, f64)> = HashMap::new();
    for i in 0..kept.len() {
        if kept[i].upward && !kept[i].glass && !kept[i].water {
            let r = root(&mut parents, i);
            let area = kept[i].length * 0.5;
            let entry = road_area.entry(r).or_default();
            entry.1 += area;
            if kept[i].road {
                entry.0 += area;
            }
        }
    }
    for i in 0..kept.len() {
        let k = &kept[i];
        let surface = if k.upward && !k.glass && !k.water {
            road_area.get(&root(&mut parents, i)).copied()
        } else {
            None
        };
        let road = surface.is_some_and(|(road, total)| road >= 0.4 * total);
        let (submesh, colours) = if k.water {
            out.water_triangles += 1;
            (0, [super::render::style::WATER_SHALLOW; 3])
        } else if k.glass {
            (1, k.colours.map(glass_colour))
        } else if road {
            (2, [ROAD; 3])
        } else {
            let up = k.n[2] / k.length;
            (0, std::array::from_fn(|v| opaque_colour(k.colours[v], up, k.face[v][2], base, top)))
        };
        let added = append_face(&mut runs[submesh], k.face, colours, bounds, clip);
        out.submeshes[submesh] += added;
        out.triangles += added;
    }
}

/// Header + godot_layout runs for the three submesh block-format runs.
fn assemble(runs: [Vec<u8>; 3], submeshes: [usize; 3]) -> Vec<u8> {
    let mut raw = Vec::with_capacity(HEADER_BYTES + runs.iter().map(Vec::len).sum::<usize>() * 60 / 48);
    raw.extend_from_slice(b"TMP1");
    raw.extend_from_slice(&1u32.to_le_bytes());
    raw.extend_from_slice(&3u32.to_le_bytes());
    let mut first = 0u32;
    for count in submeshes {
        raw.extend_from_slice(&first.to_le_bytes());
        raw.extend_from_slice(&(count as u32).to_le_bytes());
        first += count as u32;
    }
    raw.resize(HEADER_BYTES, 0);
    let mut block = Vec::new();
    for run in runs {
        block.extend_from_slice(&run);
    }
    raw.extend_from_slice(&godot_layout(&block));
    raw
}

/// Mesh caches read so far, by path. Repeated props (the same house, kiosk
/// or lamp) are read once per map; callers share one across a node's ladder
/// rungs and across nodes that own the same placements.
pub(super) type Meshes = HashMap<std::path::PathBuf, Option<cache::Resource>>;

/// Bake one tile/parent payload from its owned placements (already gated by
/// `lod_mask`). `deck` marks transport-deck placements lane clearance must
/// not cut. Missing cache files/members land in `skipped_without_surfaces`.
pub(super) fn bake<'a>(
    placements: impl Iterator<Item = &'a Placement>, cache_dir: &Path, meshes: &mut Meshes, spec: LodSpec,
    bounds: [f64; 4], clip: [f64; 4], lanes: &[Lane], deck: impl Fn(&Placement) -> bool,
) -> Result<Payload> {
    let mut out = Payload::default();
    let mut runs: [Vec<u8>; 3] = Default::default();
    let grid = LaneGrid::new(lanes);
    for p in placements {
        debug_assert!(p.category != Category::Terrain);
        let path = cache_path(cache_dir, p);
        let mesh = meshes.entry(path).or_insert_with_key(|path| super::prof::time(6, || cache::read(path).ok()));
        let Some(mesh) = mesh.as_ref() else {
            out.skipped_without_surfaces.push(p.member.clone());
            continue;
        };
        let Some(member) = placed_member(mesh, p) else {
            out.skipped_without_surfaces.push(p.member.clone());
            continue;
        };
        if member.tris.is_empty() {
            out.skipped_without_surfaces.push(p.member.clone());
            continue;
        }
        let before = out.triangles;
        place(p, member, spec, bounds, clip, &grid, deck(p), &mut runs, &mut out);
        out.top_contributors.push((p.member.clone(), out.triangles - before));
    }
    out.top_contributors.sort_by(|a, b| b.1.cmp(&a.1));
    out.top_contributors.truncate(5);
    out.raw = assemble(runs, out.submeshes);
    Ok(out)
}

/// Content hash for incremental rebake: baker version + LOD options + each
/// owned placement's guid, position, rotation and category, in a stable
/// order. Hex FNV-1a (see `super::hash_bytes`).
pub(super) fn content_hash(spec: LodSpec, placements: &[&Placement]) -> String {
    let mut owned: Vec<&Placement> = placements.to_vec();
    owned.sort_by(|a, b| (&a.guid, &a.member, a.position.map(f64::to_bits))
        .cmp(&(&b.guid, &b.member, b.position.map(f64::to_bits))));
    let mut bytes = Vec::new();
    bytes.extend_from_slice(BAKER_VERSION.as_bytes());
    for v in [spec.weld, spec.min_face_area, spec.geometric_error_m] {
        bytes.extend_from_slice(&v.to_bits().to_le_bytes());
    }
    for p in owned {
        bytes.extend_from_slice(p.guid.as_bytes());
        bytes.push(p.category as u8);
        bytes.push(p.lod_mask);
        for v in p.position.iter().chain(&p.rotation) {
            bytes.extend_from_slice(&v.to_bits().to_le_bytes());
        }
    }
    format!("{:016x}", super::hash_bytes(&bytes))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::pyramid::placements::{Category, Kind};

    fn placement(guid: &str, x: f64) -> Placement {
        Placement {
            pid: 1, kind: Kind::Structure, resource: String::new(), member: "dn_tower".into(),
            cache_id: String::new(), guid: guid.into(), map_resource: String::new(),
            placement_index: 0, position: [x, 0.0, 0.0], rotation: [0.0, 0.0, 0.0, 1.0],
            scale_xy: 1.0, scale_z: 1.0, reach: 20.0,
            category: Category::Structure, lod_mask: 0b111, flags: 0,
        }
    }

    #[test]
    fn header_and_submesh_counts() {
        // One block-format triangle per submesh run (16 B/vertex).
        let tri = |r: u8| -> Vec<u8> {
            let mut v = Vec::new();
            for (x, y, z) in [(0.0f32, 0.0f32, 0.0f32), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0)] {
                for c in [x, y, z] {
                    v.extend_from_slice(&c.to_le_bytes());
                }
                v.extend_from_slice(&[r, 0, 0, 255]);
            }
            v
        };
        let raw = assemble([tri(10), tri(20), tri(30)], [1, 1, 1]);
        assert_eq!(&raw[0..4], b"TMP1");
        let u32at = |at: usize| u32::from_le_bytes(raw[at..at + 4].try_into().unwrap());
        assert_eq!(u32at(4), 1);
        assert_eq!(u32at(8), 3);
        assert_eq!((u32at(12), u32at(16)), (0, 1));
        assert_eq!((u32at(20), u32at(24)), (1, 1));
        assert_eq!((u32at(28), u32at(32)), (2, 1));
        assert!(raw[36..HEADER_BYTES].iter().all(|&b| b == 0));
        // 3 triangles x 60 B/vertex-run layout after the header.
        assert_eq!(raw.len(), HEADER_BYTES + 3 * 60);
    }

    #[test]
    fn pool_water_is_drawn_as_water_from_above_only() {
        let vert = |x: f32, y: f32| cache::Vert { p: [x, y, 1.0], rgba: [0, 0, 0, 255], uv: [0.0; 2] };
        let member = cache::Member {
            name: "dn_pool_water".into(),
            verts: vec![vert(0.0, 0.0), vert(6.0, 0.0), vert(6.0, 4.0), vert(0.0, 4.0)],
            // Top (counter-clockwise from above) and the underside twin.
            tris: vec![([0, 1, 2], LAYER_WATER, cache::NO_LOOK), ([0, 2, 3], LAYER_WATER, cache::NO_LOOK),
                ([0, 2, 1], LAYER_WATER, cache::NO_LOOK), ([0, 3, 2], LAYER_WATER, cache::NO_LOOK)],
            min: [0.0, 0.0, 1.0],
            max: [6.0, 4.0, 1.0],
        };
        let mut runs: [Vec<u8>; 3] = Default::default();
        let mut out = Payload::default();
        let area = [-50.0, -50.0, 50.0, 50.0];
        place(&placement("g", 0.0), &member, DETAIL, area, area, &LaneGrid::new(&[]), false, &mut runs, &mut out);
        assert_eq!(out.water_triangles, 2);
        assert_eq!(out.submeshes, [2, 0, 0]);
        let [r, g, b] = super::super::render::style::WATER_SHALLOW;
        assert!(runs[0].windows(4).any(|w| w == [r, g, b, 255]));
    }

    #[test]
    fn real_colours() {
        // Vertex at top of its member: no height shade, colour unchanged.
        assert_eq!(opaque_colour([40, 90, 140, 255], 1.0, 10.0, 0.0, 10.0), [40, 90, 140]);
        // Underside is darker than the same face facing up.
        let up = opaque_colour([200, 200, 200, 255], 1.0, 10.0, 0.0, 10.0);
        let under = opaque_colour([200, 200, 200, 255], -1.0, 10.0, 0.0, 10.0);
        assert!(under[0] < up[0]);
        assert_eq!(glass_colour([118, 138, 150, 255]), [118, 138, 150]);
    }

    #[test]
    fn content_hash_stable_and_sensitive() {
        let a = placement("aa", 1.0);
        let b = placement("bb", 2.0);
        let h1 = content_hash(DETAIL, &[&a, &b]);
        // Order-independent, run-independent.
        assert_eq!(h1, content_hash(DETAIL, &[&b, &a]));
        // Position, category and LOD options all move the hash.
        let moved = placement("aa", 1.5);
        assert_ne!(h1, content_hash(DETAIL, &[&moved, &b]));
        assert_ne!(h1, content_hash(PARENT1, &[&a, &b]));
    }

    #[test]
    fn detail_ladder_rungs() {
        // Weld and min-area strictly increase; error is the weld used, and
        // every rung hashes differently so incremental reuse can tell an
        // adapted tile from a base-weld one.
        let a = placement("aa", 1.0);
        let hashes: Vec<String> = DETAIL_LADDER.iter()
            .map(|&spec| content_hash(spec, &[&a])).collect();
        for (i, spec) in DETAIL_LADDER.iter().enumerate() {
            assert_eq!(spec.geometric_error_m, spec.weld);
            if i > 0 {
                assert!(spec.weld > DETAIL_LADDER[i - 1].weld);
                assert!(spec.min_face_area > DETAIL_LADDER[i - 1].min_face_area);
            }
        }
        let mut unique = hashes.clone();
        unique.sort();
        unique.dedup();
        assert_eq!(unique.len(), DETAIL_LADDER.len());
        assert_eq!(DETAIL.weld, 0.28);
    }
}
