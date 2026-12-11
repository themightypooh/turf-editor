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
    /// Small buildings drawn as one block on a coarse level.
    pub block_buildings: usize,
    pub skipped_without_surfaces: Vec<String>,
    /// Largest per-placement triangle contributors (member, triangles).
    pub top_contributors: Vec<(String, usize)>,
}

type Point = [f64; 3];

/// Simplified faces of one model, by (cache file, member, placed scale):
/// (original face index, corners as distinct-position ids).
type Simplified = std::rc::Rc<Vec<(u32, [u32; 3])>>;
type Decimated = HashMap<(std::path::PathBuf, String, u64, u64), Simplified>;

thread_local! {
    /// Detail rungs decimate in place of the weld grid when this is above
    /// zero: the error limit as a share of the rung's weld cell. Set by
    /// `TURF_DECIMATE` (default 0, the weld grid, unchanged output) or by
    /// the sweep for one bake at a time.
    static DECIMATE: std::cell::Cell<f64> = std::cell::Cell::new(
        std::env::var("TURF_DECIMATE").ok().and_then(|v| v.parse().ok()).filter(|v: &f64| v.is_finite() && *v > 0.0).unwrap_or(0.0));
    /// Fidelity tally for the sweep (None: not measured).
    static FIDELITY: std::cell::RefCell<Option<Fidelity>> = const { std::cell::RefCell::new(None) };
    /// Decimation time in this bake: (seconds, models, slowest seconds, slowest name).
    static DECIMATE_TIME: std::cell::RefCell<(f64, usize, f64, String)> = std::cell::RefCell::new((0.0, 0, 0.0, String::new()));
    /// Fidelity measuring time in this bake.
    static MEASURE_TIME: std::cell::Cell<f64> = const { std::cell::Cell::new(0.0) };
}

pub(super) fn set_decimate(ratio: f64) {
    DECIMATE.with(|d| d.set(ratio));
}

pub(super) fn decimate_ratio() -> f64 {
    DECIMATE.with(std::cell::Cell::get)
}

/// How far baked detail strays from the source models, per placement:
/// every corner and centre of each source face against the baked faces of
/// the same placement (`lost`), and the other way (`added`). Lane cuts and
/// decals are not counted; a stray of `CAP` means nothing was near.
#[derive(Default, Clone)]
pub(super) struct Fidelity {
    pub samples: usize,
    pub lost_max: f64,
    pub lost_sum: f64,
    /// Source samples further than 0.1, 0.28, 0.56 m and CAP from the bake.
    pub lost_over: [usize; 4],
    pub added_max: f64,
    pub worst: Vec<(String, f64)>,
}

pub(super) const CAP: f64 = 2.0;

pub(super) fn measure(on: bool) {
    FIDELITY.with(|f| *f.borrow_mut() = on.then(Fidelity::default));
}

pub(super) fn measured() -> Option<Fidelity> {
    FIDELITY.with(|f| f.borrow_mut().take())
}

fn tally(member: &str, source: &[[Point; 3]], baked: &[[Point; 3]]) {
    FIDELITY.with(|f| {
        let mut f = f.borrow_mut();
        let Some(f) = f.as_mut() else { return };
        let started = std::time::Instant::now();
        let lost = super::decimate::strays(source, baked, CAP);
        let added = super::decimate::strays(baked, source, CAP);
        let mut worst = 0.0f64;
        for &d in &lost {
            f.samples += 1;
            f.lost_sum += d;
            worst = worst.max(d);
            for (i, t) in [0.1, 0.28, 0.56, CAP - 1e-9].into_iter().enumerate() {
                if d > t {
                    f.lost_over[i] += 1;
                }
            }
        }
        f.lost_max = f.lost_max.max(worst);
        f.added_max = added.into_iter().fold(f.added_max, f64::max);
        f.worst.push((member.to_string(), worst));
        f.worst.sort_by(|a, b| b.1.total_cmp(&a.1));
        f.worst.truncate(8);
        MEASURE_TIME.with(|m| m.set(m.get() + started.elapsed().as_secs_f64()));
    });
}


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

/// A small building on a coarse level: its bounding box as one block (a
/// roof and four walls, ten triangles) in its own roof and wall colours.
/// Coarse welds would tear a small model apart, and leaving it out made it
/// pop in on zoom. Only members shaped like a building qualify: at least
/// 2 m tall, 6 m2 of footprint, and a roof covering half of it. Walls,
/// fences and rails are skipped at these levels.
fn place_block(p: &Placement, member: &cache::Member, bounds: [f64; 4], clip: [f64; 4],
    runs: &mut [Vec<u8>; 3], out: &mut Payload)
{
    let [lx0, ly0, lz0] = member.min.map(f64::from);
    let [lx1, ly1, lz1] = member.max.map(f64::from);
    let (sx, sy) = ((lx1 - lx0) * p.scale_xy, (ly1 - ly0) * p.scale_xy);
    let height = (lz1 - lz0) * p.scale_z;
    if height < 2.0 || sx * sy < 6.0 {
        return;
    }
    let local: Vec<Point> = member.verts.iter().map(|v| v.p.map(f64::from)).collect();
    // Roof cover (projected), and area-weighted roof and wall colours.
    let mut cover = 0.0;
    let mut sums = [([0.0; 3], 0.0); 2];
    for &(t, layer, _) in &member.tris {
        if layer == LAYER_DECAL || layer == LAYER_WATER {
            continue;
        }
        let n = normal(&t.map(|i| local[i as usize]));
        let length = n[0].hypot(n[1]).hypot(n[2]);
        if length < 1e-9 {
            continue;
        }
        let roof = n[2] / length > 0.7;
        if roof {
            cover += 0.5 * n[2];
        }
        let (sum, weight) = &mut sums[usize::from(!roof)];
        let rgba = member.verts[t[0] as usize].rgba;
        for c in 0..3 {
            sum[c] += f64::from(rgba[c]) * length * 0.5;
        }
        *weight += length * 0.5;
    }
    if cover < 0.5 * (lx1 - lx0) * (ly1 - ly0) {
        return;
    }
    let mean = |(sum, weight): ([f64; 3], f64)| -> Option<[u8; 3]> {
        (weight > 0.0).then(|| sum.map(|v| (v / weight).round().clamp(0.0, 255.0) as u8))
    };
    let roof = mean(sums[0]).unwrap_or(super::clay3d::CLAY);
    let wall = mean(sums[1]).unwrap_or(roof);
    let corner = |x: f64, y: f64, z: f64| p.place_f64([x, y, z]);
    let [a0, b0, c0, d0] = [corner(lx0, ly0, lz0), corner(lx1, ly0, lz0), corner(lx1, ly1, lz0), corner(lx0, ly1, lz0)];
    let [a1, b1, c1, d1] = [corner(lx0, ly0, lz1), corner(lx1, ly0, lz1), corner(lx1, ly1, lz1), corner(lx0, ly1, lz1)];
    let centre: Point = std::array::from_fn(|i| (a0[i] + c1[i]) * 0.5);
    let (base, top) = (a0[2].min(c0[2]), a1[2].max(c1[2]));
    let quads = [
        ([a1, b1, c1, d1], roof, 1.0),
        ([a0, b0, b1, a1], wall, 0.0),
        ([b0, c0, c1, b1], wall, 0.0),
        ([c0, d0, d1, c1], wall, 0.0),
        ([d0, a0, a1, d1], wall, 0.0),
    ];
    for (q, colour, up) in quads {
        for tri in [[q[0], q[1], q[2]], [q[0], q[2], q[3]]] {
            let n = normal(&tri);
            let mid: Point = std::array::from_fn(|i| (tri[0][i] + tri[1][i] + tri[2][i]) / 3.0 - centre[i]);
            // Outward faces only: back-face culling hides an inward one.
            let face = if n[0] * mid[0] + n[1] * mid[1] + n[2] * mid[2] < 0.0 { [tri[0], tri[2], tri[1]] } else { tri };
            let colours = face.map(|v| opaque_colour([colour[0], colour[1], colour[2], 255], up, v[2], base, top));
            let added = append_face(&mut runs[0], face, colours, bounds, clip);
            out.submeshes[0] += added;
            out.triangles += added;
        }
    }
    out.block_buildings += 1;
}

/// Welds one placed member to the LOD grid and appends its faces to the
/// submesh byte runs (block format, converted by `godot_layout` later).
#[allow(clippy::too_many_arguments)]
fn place(
    p: &Placement, member: &cache::Member, spec: LodSpec, bounds: [f64; 4], clip: [f64; 4],
    lanes: &LaneGrid, deck: bool, runs: &mut [Vec<u8>; 3], out: &mut Payload,
    decimated: &mut Decimated, path: &Path,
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
    let fine = spec.min_face_area < PARENT1.min_face_area;
    let ratio = if fine { decimate_ratio() } else { 0.0 };
    // Faces to place: (source face, corner positions, exact). On a detail
    // rung with decimation on, the error-bounded collapse of the source
    // model replaces the weld grid; every corner is then a source corner.
    let mut todo: Vec<(usize, [usize; 3], bool)> = Vec::with_capacity(member.tris.len());
    let mut moved: Vec<usize> = Vec::new();
    if ratio > 0.0 {
        let mut ids: super::decimate::FxMap<[u32; 3], u32> = Default::default();
        let mut first: Vec<usize> = Vec::new();
        let unique: Vec<u32> = member.verts.iter().enumerate().map(|(i, v)| {
            *ids.entry(v.p.map(f32::to_bits)).or_insert_with(|| {
                first.push(i);
                (first.len() - 1) as u32
            })
        }).collect();
        let faces: Vec<usize> = (0..member.tris.len()).filter(|&f| member.tris[f].1 != LAYER_DECAL).collect();
        out.decal_triangles += member.tris.len() - faces.len();
        let cache_key = (path.to_path_buf(), member.name.clone(), p.scale_xy.to_bits(), p.scale_z.to_bits());
        let simplified = decimated.entry(cache_key).or_insert_with(|| {
            let pos: Vec<Point> = first.iter().map(|&i| points[i]).collect();
            let tris: Vec<[u32; 3]> = faces.iter().map(|&f| member.tris[f].0.map(|i| unique[i as usize])).collect();
            let fixed: Vec<bool> = faces.iter().map(|&f| member.tris[f].1 == LAYER_GLASS).collect();
            let thin: Vec<bool> = faces.iter().map(|&f| slender(member.tris[f].0.map(|i| points[i as usize]), spec.weld)).collect();
            if tris.len() >= 20_000 {
            }
            let started = std::time::Instant::now();
            let kept = super::decimate::simplify(&pos, &tris, &fixed, &thin, ratio * spec.weld);
            let took = started.elapsed().as_secs_f64();
            DECIMATE_TIME.with(|d| {
                let mut d = d.borrow_mut();
                d.0 += took;
                d.1 += 1;
                if took > d.2 {
                    d.2 = took;
                    d.3 = format!("{} ({} faces)", member.name, tris.len());
                }
            });
            if took > 2.0 {
                println!("DECIMATE SLOW {} faces {} -> {} in {took:.1} s", member.name, tris.len(), kept.len());
            }
            std::rc::Rc::new(kept.into_iter().map(|(k, t)| (faces[k as usize] as u32, t)).collect())
        }).clone();
        moved = first;
        for &(f, t) in simplified.iter() {
            todo.push((f as usize, t.map(|u| u as usize), true));
        }
    } else {
        for f in 0..member.tris.len() {
            todo.push((f, member.tris[f].0.map(|i| i as usize), false));
        }
    }
    let at = |i: usize| if ratio > 0.0 { points[moved[i]] } else { points[i] };
    let measuring = FIDELITY.with(|f| f.borrow().is_some());
    let mut made: Vec<[Point; 3]> = Vec::new();
    let mut seen = HashSet::new();
    let mut kept: Vec<Kept> = Vec::new();
    for &(f, corners, decimated_face) in &todo {
        let (t, layer, _) = member.tris[f];
        if layer == LAYER_DECAL {
            out.decal_triangles += 1;
            continue;
        }
        // Glass keeps its exact shape on detail rungs: welding thin window
        // strips on curved facades deleted most of them (jagged, dotted glass).
        // Slender members (poles, crane and scaffold tubes, cables) fit inside
        // one weld cell across, so the weld collapses them: keep them exact too.
        // Only the faces the weld would delete are rescued; the rest weld as before.
        let welded_keys = corners.map(|i| key(at(i)));
        let collapsed = welded_keys[0] == welded_keys[1] || welded_keys[1] == welded_keys[2] || welded_keys[0] == welded_keys[2];
        let exact = decimated_face || (fine && (layer == LAYER_GLASS || (collapsed && slender(t.map(|i| points[i as usize]), spec.weld))));
        let keys = if exact { corners.map(|i| glass_key(at(i))) } else { welded_keys };
        if keys[0] == keys[1] || keys[1] == keys[2] || keys[0] == keys[2] {
            continue;
        }
        // Orientation-aware: the two sides of a thin double-sided panel are
        // different faces; keeping only one let back-face culling punch a
        // checkerboard of holes through lattices and façades.
        if !seen.insert(oriented_key(keys)) {
            continue;
        }
        let face = corners.map(|i| if exact { at(i) } else { welded(at(i)) });
        let n = normal(&face);
        let length = n[0].hypot(n[1]).hypot(n[2]);
        if length < 1e-6 || (!exact && length * 0.5 < spec.min_face_area) {
            continue;
        }
        if measuring {
            made.push(face);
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
    if measuring {
        let source: Vec<[Point; 3]> = member.tris.iter().filter(|(_, layer, _)| *layer != LAYER_DECAL)
            .map(|(t, _, _)| t.map(|i| points[i as usize])).collect();
        tally(&member.name, &source, &made);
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
    let mut decimated = Decimated::new();
    let bake_started = std::time::Instant::now();
    let mut placed = 0usize;
    DECIMATE_TIME.with(|d| *d.borrow_mut() = (0.0, 0, 0.0, String::new()));
    MEASURE_TIME.with(|m| m.set(0.0));
    for p in placements {
        placed += 1;
        debug_assert!(p.category != Category::Terrain);
        let path = cache_path(cache_dir, p);
        let mesh = meshes.entry(path.clone()).or_insert_with_key(|path| super::prof::time(6, || cache::read(path).ok()));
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
        if p.category == Category::Small && spec.min_face_area >= PARENT1.min_face_area {
            place_block(p, member, bounds, clip, &mut runs, &mut out);
        } else {
            place(p, member, spec, bounds, clip, &grid, deck(p), &mut runs, &mut out, &mut decimated, &path);
        }
        out.top_contributors.push((p.member.clone(), out.triangles - before));
    }
    let total = bake_started.elapsed().as_secs_f64();
    if total > 1.0 {
        DECIMATE_TIME.with(|d| {
            let d = d.borrow();
            println!("BAKE TIME weld {:.2} ratio {:.2}: {placed} placements in {total:.1} s, measure {:.1} s, decimate {:.1} s over {} models, slowest {:.2} s {}",
                spec.weld, decimate_ratio(), MEASURE_TIME.with(std::cell::Cell::get), d.0, d.1, d.2, d.3);
        });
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
    // Decimation changes detail output; the weld grid (0) keeps old hashes.
    if decimate_ratio() > 0.0 {
        bytes.extend_from_slice(b"decimate");
        bytes.extend_from_slice(&decimate_ratio().to_bits().to_le_bytes());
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
    fn small_buildings_are_one_outward_block_on_coarse_levels() {
        let v = |x: f32, y: f32, z: f32| cache::Vert { p: [x, y, z], rgba: [150, 120, 100, 255], uv: [0.0; 2] };
        // A 4 x 3 m shed, 3 m tall: roof (up) and one wall.
        let shed = cache::Member {
            name: "sb_shed".into(),
            verts: vec![v(0.0, 0.0, 3.0), v(4.0, 0.0, 3.0), v(4.0, 3.0, 3.0), v(0.0, 3.0, 3.0), v(0.0, 0.0, 0.0), v(4.0, 0.0, 0.0)],
            tris: vec![([0, 1, 2], 0, cache::NO_LOOK), ([0, 2, 3], 0, cache::NO_LOOK), ([4, 5, 1], 0, cache::NO_LOOK)],
            min: [0.0, 0.0, 0.0],
            max: [4.0, 3.0, 3.0],
        };
        // A 6 m long garden wall: no roof to speak of.
        let wall = cache::Member {
            name: "sb_wall".into(),
            verts: vec![v(0.0, 0.0, 0.0), v(6.0, 0.0, 0.0), v(6.0, 0.0, 2.2), v(0.0, 2.0, 2.2)],
            tris: vec![([0, 1, 2], 0, cache::NO_LOOK)],
            min: [0.0, 0.0, 0.0],
            max: [6.0, 2.0, 2.2],
        };
        let area = [-50.0, -50.0, 50.0, 50.0];
        let mut p = placement("g", 10.0);
        p.category = Category::Small;
        let mut runs: [Vec<u8>; 3] = Default::default();
        let mut out = Payload::default();
        place_block(&p, &shed, area, area, &mut runs, &mut out);
        assert_eq!((out.block_buildings, out.triangles, out.submeshes), (1, 10, [10, 0, 0]));
        place_block(&p, &wall, area, area, &mut runs, &mut out);
        assert_eq!(out.block_buildings, 1);
        // Back to world space (write_face stores x - west, north - y, z and
        // swaps two corners for Godot's clockwise front faces): every face
        // must then face away from the block's centre.
        let tris: Vec<[Point; 3]> = runs[0].chunks_exact(48).map(|t| {
            let corner = |k: usize| {
                let f = |i: usize| f64::from(f32::from_le_bytes(t[k * 16 + i * 4..k * 16 + i * 4 + 4].try_into().unwrap()));
                [f(0) + area[0], area[3] - f(1), f(2)]
            };
            [corner(0), corner(2), corner(1)]
        }).collect();
        assert_eq!(tris.len(), 10);
        let centre = [12.0, 1.5, 1.5];
        for t in &tris {
            let n = normal(t);
            let mid: Point = std::array::from_fn(|i| (t[0][i] + t[1][i] + t[2][i]) / 3.0 - centre[i]);
            assert!(n[0] * mid[0] + n[1] * mid[1] + n[2] * mid[2] > 0.0, "{t:?}");
        }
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
        place(&placement("g", 0.0), &member, DETAIL, area, area, &LaneGrid::new(&[]), false, &mut runs, &mut out, &mut Decimated::new(), Path::new("g"));
        assert_eq!(out.water_triangles, 2);
        assert_eq!(out.submeshes, [2, 0, 0]);
        let [r, g, b] = super::super::render::style::WATER_SHALLOW;
        assert!(runs[0].windows(4).any(|w| w == [r, g, b, 255]));
    }

    /// A 10 m dense facade (40 x 40 squares, standing at y = 0) and a 15 cm
    /// pole beside it: the weld grid's bad case and the reason for the sweep.
    fn wall_and_pole() -> cache::Member {
        let mut verts = Vec::new();
        let mut tris = Vec::new();
        let vert = |x: f64, y: f64, z: f64| cache::Vert { p: [x as f32, y as f32, z as f32], rgba: [150, 140, 130, 255], uv: [0.0; 2] };
        let cells = 40u32;
        for k in 0..=cells {
            for i in 0..=cells {
                verts.push(vert(10.0 * f64::from(i) / f64::from(cells), 0.0, 10.0 * f64::from(k) / f64::from(cells)));
            }
        }
        let at = |i: u32, k: u32| k * (cells + 1) + i;
        for k in 0..cells {
            for i in 0..cells {
                tris.push(([at(i, k), at(i + 1, k + 1), at(i + 1, k)], cache::LAYER_OPAQUE, cache::NO_LOOK));
                tris.push(([at(i, k), at(i, k + 1), at(i + 1, k + 1)], cache::LAYER_OPAQUE, cache::NO_LOOK));
            }
        }
        let base = verts.len() as u32;
        for z in [0.0, 6.0] {
            for s in 0..8 {
                let a = std::f64::consts::TAU * f64::from(s) / 8.0;
                verts.push(vert(15.0 + 0.075 * a.cos(), 3.0 + 0.075 * a.sin(), z));
            }
        }
        for s in 0..8 {
            let (a, b) = (base + s, base + (s + 1) % 8);
            tris.push(([a, b, b + 8], cache::LAYER_OPAQUE, cache::NO_LOOK));
            tris.push(([a, b + 8, a + 8], cache::LAYER_OPAQUE, cache::NO_LOOK));
        }
        cache::Member { name: "test_wall_pole".into(), verts, tris, min: [0.0, 0.0, 0.0], max: [15.1, 3.1, 10.0] }
    }

    #[test]
    fn decimation_shrinks_the_facade_keeps_the_pole_and_stays_within_its_limit() {
        let member = wall_and_pole();
        let area = [-50.0, -50.0, 50.0, 50.0];
        let run = |ratio: f64| {
            set_decimate(ratio);
            measure(true);
            let mut runs: [Vec<u8>; 3] = Default::default();
            let mut out = Payload::default();
            place(&placement("g", 0.0), &member, DETAIL, area, area, &LaneGrid::new(&[]), false, &mut runs, &mut out, &mut Decimated::new(), Path::new("g"));
            set_decimate(0.0);
            (out.triangles, measured().unwrap())
        };
        let (grid, grid_fid) = run(0.0);
        let (dec, dec_fid) = run(1.0);
        println!("facade+pole: grid {grid} tris lost max {:.3} gone {}, decimated {dec} tris lost max {:.3} added {:.3}", grid_fid.lost_max, grid_fid.lost_over[3], dec_fid.lost_max, dec_fid.added_max);
        assert!(dec * 4 < grid, "decimated {dec} vs grid {grid}");
        // Every source point is within the 0.28 m limit of the decimated
        // bake, and nothing it draws strays further either.
        assert!(dec_fid.lost_max <= DETAIL.weld + 1e-6, "lost {}", dec_fid.lost_max);
        assert!(dec_fid.added_max <= DETAIL.weld + 1e-6, "added {}", dec_fid.added_max);
        assert_eq!(dec_fid.lost_over[3], 0);
        // The pole is drawn whole: its 16 faces survive.
        assert!(dec >= 16 + 2);
        assert!(grid_fid.samples == dec_fid.samples);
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
