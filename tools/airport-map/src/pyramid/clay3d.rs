//! Close-range building detail: the real meshes from the local mesh cache
//! (build/map/cache, read from the player's own game; nothing from it is
//! committed or delivered), lightly decimated and coloured as an untextured
//! architectural clay model: one neutral grey for roofs and walls, road grey
//! on lane decks, darker undersides. The tile files land in map3d/island, which is a local
//! build output like the cache itself.
//!
//! Output uses the block mesh format (three f32 tile-local coordinates and
//! RGBA8 per vertex, unindexed), so the client decodes it like the proxies.

use super::cache::{self, LAYER_DECAL, LAYER_WATER};
use super::placements::Placement;
use super::preview3d::{append_face, cache_path, placed_member};
use super::roads3d::Lane;
use crate::Result;
use std::collections::{HashMap, HashSet};
use std::path::Path;

/// The clay grey: roofs, ledges and walls alike (the far Tier 2 blocks use
/// the same grey, so zooming in changes detail, not colour).
pub(super) const CLAY: [u8; 3] = [186, 189, 189];
/// Upward faces: roofs, ledges, balconies, awning tops.
const ROOF: [u8; 3] = CLAY;
/// Walls and anything steep.
const WALL: [u8; 3] = CLAY;
/// Soffits, canopy and balcony undersides.
pub(super) const UNDER: [u8; 3] = [148, 153, 156];
/// Driving surface of a bridge, ramp or deck: the ground's street grey.
pub(super) const ROAD: [u8; 3] = [107, 115, 120];
/// How far an upward face may sit from a lane's surface and still be that
/// lane's road deck.
const DECK_TOLERANCE: f32 = 0.5;
/// Grid the vertices are welded to: window openings and railings survive,
/// sub-decimetre bevels and trim collapse.
pub(super) const WELD: f64 = 0.14;
/// Height above a carriageway that must stay clear of building parts.
const VEHICLE_CLEARANCE: f32 = 4.8;

pub(super) struct Clay {
    pub bytes: Vec<u8>,
    pub triangles: usize,
    /// Triangles dropped because they stood in a lane.
    pub lane_triangles: usize,
}

type Point = [f64; 3];

fn normal(face: &[Point; 3]) -> Point {
    let [a, b, c] = face;
    let ab: Point = std::array::from_fn(|i| b[i] - a[i]);
    let ac: Point = std::array::from_fn(|i| c[i] - a[i]);
    [ab[1] * ac[2] - ab[2] * ac[1], ab[2] * ac[0] - ab[0] * ac[2], ab[0] * ac[1] - ab[1] * ac[0]]
}

/// Clay colour of a face, slightly darker toward the foot of the building.
fn colour(n: Point, z: f64, base: f64, top: f64) -> [u8; 3] {
    let length = n[0].hypot(n[1]).hypot(n[2]);
    let up = if length > 0.0 { n[2] / length } else { 0.0 };
    let tone = if up > 0.5 { ROOF } else if up < -0.5 { UNDER } else { WALL };
    let rise = ((z - base) / (top - base).max(3.0)).clamp(0.0, 1.0);
    let shade = 0.86 + 0.14 * rise;
    tone.map(|c| (f64::from(c) * shade).round() as u8)
}

/// Lanes bucketed on a coarse grid, so a face is tested only against the
/// lanes near it.
pub(super) struct LaneGrid<'a> {
    lanes: &'a [Lane],
    cells: HashMap<(i32, i32), Vec<u32>>,
}

const LANE_CELL: f32 = 16.0;

impl<'a> LaneGrid<'a> {
    pub(super) fn new(lanes: &'a [Lane]) -> Self {
        let mut cells: HashMap<(i32, i32), Vec<u32>> = HashMap::new();
        for (i, lane) in lanes.iter().enumerate() {
            let r = lane.radius.iter().copied().fold(0.0f32, f32::max);
            let cell = |v: f32| (v / LANE_CELL).floor() as i32;
            for cx in cell(lane.a[0].min(lane.b[0]) - r)..=cell(lane.a[0].max(lane.b[0]) + r) {
                for cy in cell(lane.a[1].min(lane.b[1]) - r)..=cell(lane.a[1].max(lane.b[1]) + r) {
                    cells.entry((cx, cy)).or_default().push(i as u32);
                }
            }
        }
        Self { lanes, cells }
    }

    /// What a face centred at `p` is to the lanes around it. An upward face
    /// on a lane's own surface is its road deck (bridges, ramps, overpasses)
    /// and stays; anything else inside the vehicle envelope is cut.
    pub(super) fn classify(&self, p: Point, upward: bool) -> LaneUse {
        let (x, y, z) = (p[0] as f32, p[1] as f32, p[2] as f32);
        let key = ((x / LANE_CELL).floor() as i32, (y / LANE_CELL).floor() as i32);
        let Some(near) = self.cells.get(&key) else { return LaneUse::Clear };
        let mut class = LaneUse::Clear;
        for &i in near {
            let (edge, surface) = self.lanes[i as usize].edge(x, y);
            if edge >= 0.0 || z <= surface - 0.3 || z >= surface + VEHICLE_CLEARANCE {
                continue;
            }
            if upward && (z - surface).abs() <= DECK_TOLERANCE {
                class = LaneUse::Road;
            } else if class == LaneUse::Clear {
                class = LaneUse::Cut;
            }
        }
        class
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub(super) enum LaneUse {
    Clear,
    Road,
    Cut,
}

/// Cell keys of a face in a canonical rotation that keeps their cyclic
/// order: a face and its reversed twin (the back of a thin panel) differ,
/// while the same face listed from another corner does not.
fn oriented_key(keys: [[i64; 3]; 3]) -> [[i64; 3]; 3] {
    let first = (0..3).min_by_key(|&i| keys[i]).unwrap_or(0);
    [keys[first], keys[(first + 1) % 3], keys[(first + 2) % 3]]
}

/// Welds one placed member to the grid and appends its clay faces.
fn place(p: &Placement, member: &cache::Member, out: &mut Clay, bounds: [f64; 4], clip: [f64; 4], lanes: &LaneGrid,
    deck: bool)
{
    let points: Vec<Point> = member.verts.iter().map(|v| p.place(v.p)).collect();
    let base = points.iter().map(|q| q[2]).fold(f64::INFINITY, f64::min);
    let top = points.iter().map(|q| q[2]).fold(f64::NEG_INFINITY, f64::max);
    // Weld: every vertex moves to the mean of the vertices in its cell.
    let mut cells: HashMap<[i64; 3], (Point, f64)> = HashMap::new();
    let key = |q: Point| q.map(|v| (v / WELD).floor() as i64);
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
    let mut seen = HashSet::new();
    let mut kept: Vec<Kept> = Vec::new();
    for &(t, layer, _) in &member.tris {
        if layer == LAYER_DECAL || layer == LAYER_WATER {
            continue;
        }
        let keys = t.map(|i| key(points[i as usize]));
        if keys[0] == keys[1] || keys[1] == keys[2] || keys[0] == keys[2] {
            continue;
        }
        // Orientation-aware: the two sides of a thin double-sided panel are
        // different faces; keeping only one let back-face culling punch a
        // checkerboard of holes through lattices and façades.
        if !seen.insert(oriented_key(keys)) {
            continue;
        }
        let face = t.map(|i| welded(points[i as usize]));
        let n = normal(&face);
        let length = n[0].hypot(n[1]).hypot(n[2]);
        if length < 1e-6 {
            continue;
        }
        let centre: Point = std::array::from_fn(|i| (face[0][i] + face[1][i] + face[2][i]) / 3.0);
        let upward = n[2] / length > 0.7;
        let class = lanes.classify(centre, upward);
        if !deck && class == LaneUse::Cut {
            out.lane_triangles += 1;
            continue;
        }
        kept.push(Kept { face, keys, n, length, upward, road: class == LaneUse::Road });
    }
    // Road grey goes on whole deck surfaces, not face by face: upward faces
    // joined by shared edges with matching normals form one surface, and a
    // surface mostly on lanes is road grey up to its own edges (kerbs,
    // barriers), so the colour never zig-zags across the deck triangles.
    let mut parents: Vec<usize> = (0..kept.len()).collect();
    let mut owners: HashMap<([i64; 3], [i64; 3]), Vec<usize>> = HashMap::new();
    for (i, k) in kept.iter().enumerate().filter(|(_, k)| k.upward) {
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
        if kept[i].upward {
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
        let surface = if k.upward { road_area.get(&root(&mut parents, i)).copied() } else { None };
        let road = surface.is_some_and(|(road, total)| road >= 0.4 * total);
        let c = if road { [ROAD; 3] } else { k.face.map(|q| colour(k.n, q[2], base, top)) };
        out.triangles += append_face(&mut out.bytes, k.face, c, bounds, clip);
    }
}

struct Kept {
    face: [Point; 3],
    keys: [[i64; 3]; 3],
    n: Point,
    length: f64,
    upward: bool,
    road: bool,
}

fn root(parents: &mut [usize], mut i: usize) -> usize {
    while parents[i] != i {
        parents[i] = parents[parents[i]];
        i = parents[i];
    }
    i
}

/// Clay detail for the structures a tile owns. `deck` marks placements that
/// are road decks themselves, which lane clearance must not cut.
pub(super) fn tile<'a>(
    placements: impl Iterator<Item = &'a Placement>, cache_dir: &Path, bounds: [f64; 4], clip: [f64; 4],
    lanes: &[Lane], deck: impl Fn(&Placement) -> bool,
) -> Result<Clay> {
    let mut out = Clay { bytes: Vec::new(), triangles: 0, lane_triangles: 0 };
    let grid = LaneGrid::new(lanes);
    // Repeated props (the same house, kiosk or lamp) are read once per tile.
    let mut meshes = HashMap::new();
    for p in placements {
        let path = cache_path(cache_dir, p);
        let mesh = meshes.entry(path).or_insert_with_key(|path| cache::read(path).ok());
        let Some(mesh) = mesh.as_ref() else { continue };
        let Some(member) = placed_member(mesh, p) else { continue };
        place(p, member, &mut out, bounds, clip, &grid, deck(p));
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roofs_and_walls_share_the_clay_grey_undersides_dark() {
        assert_eq!(colour([0.0, 0.0, 1.0], 10.0, 0.0, 10.0), ROOF);
        assert_eq!(colour([1.0, 0.0, 0.0], 10.0, 0.0, 10.0), WALL);
        assert_eq!(colour([0.0, 0.0, -1.0], 10.0, 0.0, 10.0), UNDER);
        // The foot of a wall is a touch darker than its top.
        assert!(colour([1.0, 0.0, 0.0], 0.0, 0.0, 10.0)[0] < WALL[0]);
    }

    #[test]
    fn lane_envelope_clears_traffic_but_keeps_the_road_deck() {
        let lanes = [Lane { a: [-50.0, 0.0, 2.0], b: [50.0, 0.0, 2.0], radius: [3.5; 3] }];
        let grid = LaneGrid::new(&lanes);
        assert_eq!(grid.classify([0.0, 1.0, 3.0], false), LaneUse::Cut);
        assert_eq!(grid.classify([0.0, 1.0, 4.0], true), LaneUse::Cut);
        // The deck the lane runs on is the road itself.
        assert_eq!(grid.classify([0.0, 1.0, 2.2], true), LaneUse::Road);
        // Beside the road, or a bridge deck far above it, stays.
        assert_eq!(grid.classify([0.0, 9.0, 3.0], false), LaneUse::Clear);
        assert_eq!(grid.classify([0.0, 1.0, 12.0], true), LaneUse::Clear);
    }

    #[test]
    fn reversed_twin_faces_are_distinct() {
        let (a, b, c) = ([0, 0, 0], [1, 0, 0], [0, 1, 0]);
        assert_eq!(oriented_key([a, b, c]), oriented_key([b, c, a]));
        assert_ne!(oriented_key([a, b, c]), oriented_key([a, c, b]));
    }
}
