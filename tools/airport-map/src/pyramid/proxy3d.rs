//! Rebuild roof decks from the contours measured in the terrain/placement
//! cache. Continuous planes preserve diagonal streets and sloped roofs.

use super::preview3d::{Face, Point, append_face};
use super::render::Fallback;
use super::roads3d::{RoadPixel, Roads};
use super::water::WaterQuad;
use std::collections::{BTreeMap, HashMap, HashSet};

/// The far blocks wear the same grey clay as the close-up detail, a touch
/// darker toward the foot, so zooming in swaps detail without a colour flip.
const ROOF: [u8; 3] = super::clay3d::CLAY;
const WALL: [u8; 3] = [178, 181, 181];
const BASE: [u8; 3] = [160, 163, 163];
const ROAD: [u8; 3] = super::clay3d::ROAD;
/// A roof edge this far above the ground under it, with a lane running on
/// the roof, is a bridge or overpass deck: it gets a fascia, not a wall.
const DECK_CLEAR: f64 = 3.0;
const DECK_FASCIA: f64 = 1.5;

type Key = [i64; 3];
type Edge = (Key, Key);
type Edges = BTreeMap<Edge, (i32, Point, Point)>;

fn key(point: Point) -> Key {
    point.map(|v| (v * 64.0).round() as i64)
}

fn insert_edge(edges: &mut Edges, a: Point, b: Point) {
    let (ka, kb) = (key(a), key(b));
    if ka == kb {
        return;
    }
    let (edge, sign, start, end) = if ka < kb { ((ka,kb), 1, a,b) } else { ((kb,ka), -1,b,a) };
    edges.entry(edge).or_insert((0, start, end)).0 += sign;
}

fn contour(edges: Edges) -> impl Iterator<Item = (Point, Point)> {
    edges.into_values().filter_map(|(count, a, b)| match count.cmp(&0) {
        std::cmp::Ordering::Greater => Some((a,b)),
        std::cmp::Ordering::Less => Some((b,a)),
        std::cmp::Ordering::Equal => None,
    })
}

fn edge_at(a: Point, b: Point, y: f64) -> Point {
    let t = ((y - a[1]) / (b[1] - a[1])).clamp(0.0, 1.0);
    [a[0] + t * (b[0] - a[0]), y, a[2] + t * (b[2] - a[2])]
}

/// Slice contours into trapezoids by winding. Internal seams cancel, and
/// holes remain open even when several roof wings share one plane.
fn deck(edges: Edges, out: &mut Vec<u8>, bounds: [f64; 4], clip: [f64; 4], colour: [u8; 3]) -> usize {
    let mut segments: Vec<_> = contour(edges).filter_map(|(a,b)| {
        let (y0, y1) = (key(a)[1], key(b)[1]);
        if y0 == y1 { None }
        else if y0 < y1 { Some((y0, y1, a, b, -1)) }
        else { Some((y1, y0, b, a, 1)) }
    }).collect();
    // Exact source elevation of every slice line: the 1/64 m keys only order
    // and join the slices, so placed corners keep their measured position.
    let mut exact: HashMap<i64, f64> = HashMap::new();
    for &(k0, k1, a, b, _) in &segments {
        exact.entry(k0).or_insert(a[1]);
        exact.entry(k1).or_insert(b[1]);
    }
    let at = |k: i64| exact.get(&k).copied().unwrap_or(k as f64 / 64.0);
    let mut cuts: Vec<_> = segments.iter().flat_map(|(a,b,_,_,_)| [*a,*b]).collect();
    cuts.sort_unstable();
    cuts.dedup();
    segments.sort_by_key(|segment| segment.0);
    let mut active: Vec<usize> = Vec::new();
    let mut next = 0;
    let mut spans: BTreeMap<(usize,usize), (i64,i64)> = BTreeMap::new();
    let mut triangles = 0;
    let mut write_span = |left: usize, right: usize, lo: i64, hi: i64| {
        let (_,_,l0,l1,_) = segments[left];
        let (_,_,r0,r1,_) = segments[right];
        let (y0, y1) = (at(lo), at(hi));
        let a0 = edge_at(l0,l1,y0);
        let a1 = edge_at(l0,l1,y1);
        let b0 = edge_at(r0,r1,y0);
        let b1 = edge_at(r0,r1,y1);
        if b0[0] - a0[0] > 0.002 {
            triangles += append_face(out, [a0,b0,b1], [colour; 3], bounds, clip);
        }
        if b1[0] - a1[0] > 0.002 {
            triangles += append_face(out, [a0,b1,a1], [colour; 3], bounds, clip);
        }
    };
    for band in cuts.windows(2) {
        let (lo, hi) = (band[0], band[1]);
        active.retain(|&i| segments[i].1 > lo);
        while next < segments.len() && segments[next].0 <= lo {
            active.push(next);
            next += 1;
        }
        let mid = (at(lo) + at(hi)) * 0.5;
        active.sort_unstable_by(|&j, &k| {
            let (_,_,a,b,_) = segments[j];
            let (_,_,c,d,_) = segments[k];
            edge_at(a,b,mid)[0].total_cmp(&edge_at(c,d,mid)[0]).then(j.cmp(&k))
        });
        let (mut winding, mut start) = (0_i32, None);
        for &i in &active {
            let (_,_,a,b,dir) = segments[i];
            let prior = winding;
            winding += dir;
            if prior == 0 && winding != 0 {
                start = Some(i);
            } else if winding == 0 && let Some(left) = start.take() {
                let (_,_,l0,l1,_) = segments[left];
                if edge_at(a,b,mid)[0] - edge_at(l0,l1,mid)[0] < 0.007 {
                    continue;
                }
                let span = spans.entry((left,i)).or_insert((lo,lo));
                if span.1 != lo {
                    write_span(left,i,span.0,span.1);
                    span.0 = lo;
                }
                span.1 = hi;
            }
        }
    }
    for ((left,right), (lo,hi)) in spans {
        write_span(left,right,lo,hi);
    }
    triangles
}

/// Facets binned on a 4 m grid for vertical probes at a point.
struct Probe<'a> {
    faces: &'a [Face],
    bins: HashMap<(i64, i64), Vec<u32>>,
}

const PROBE_CELL: f64 = 4.0;

impl<'a> Probe<'a> {
    fn new(faces: &'a [Face]) -> Self {
        let mut bins: HashMap<(i64, i64), Vec<u32>> = HashMap::new();
        for (i, f) in faces.iter().enumerate() {
            let lo = |k: usize| f.iter().map(|p| p[k]).fold(f64::INFINITY, f64::min);
            let hi = |k: usize| f.iter().map(|p| p[k]).fold(f64::NEG_INFINITY, f64::max);
            let (x0, x1) = ((lo(0) / PROBE_CELL).floor() as i64, (hi(0) / PROBE_CELL).floor() as i64);
            let (y0, y1) = ((lo(1) / PROBE_CELL).floor() as i64, (hi(1) / PROBE_CELL).floor() as i64);
            if (x1 - x0 + 1) * (y1 - y0 + 1) > 4096 {
                continue;
            }
            for y in y0..=y1 {
                for x in x0..=x1 {
                    bins.entry((x, y)).or_default().push(i as u32);
                }
            }
        }
        Self { faces, bins }
    }

    /// Elevation of every facet whose projection contains (x, y).
    fn heights(&self, x: f64, y: f64) -> impl Iterator<Item = f64> + '_ {
        let key = ((x / PROBE_CELL).floor() as i64, (y / PROBE_CELL).floor() as i64);
        self.bins.get(&key).into_iter().flatten().filter_map(move |&i| {
            let [a, b, c] = self.faces[i as usize];
            let det = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]);
            if det.abs() < 1e-9 {
                return None;
            }
            let u = ((x - a[0]) * (c[1] - a[1]) - (y - a[1]) * (c[0] - a[0])) / det;
            let v = ((b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0])) / det;
            (u >= -1e-6 && v >= -1e-6 && u + v <= 1.0 + 1e-6).then(|| a[2] + u * (b[2] - a[2]) + v * (c[2] - a[2]))
        })
    }

    fn highest_below(&self, x: f64, y: f64, z: f64) -> Option<f64> {
        self.heights(x, y).filter(|&h| h < z).fold(None, |m: Option<f64>, h| Some(m.map_or(h, |m| m.max(h))))
    }

    fn lowest_above(&self, x: f64, y: f64, z: f64) -> Option<f64> {
        self.heights(x, y).filter(|&h| h > z).fold(None, |m: Option<f64>, h| Some(m.map_or(h, |m| m.min(h))))
    }
}

/// Steep source facets binned on a 4 m grid, to ask whether a real wall
/// stands under a roof edge.
struct Walls<'a> {
    faces: Vec<&'a Face>,
    bins: HashMap<(i64, i64), Vec<u32>>,
}

impl<'a> Walls<'a> {
    fn new(solid: &'a [Face]) -> Self {
        let mut faces = Vec::new();
        let mut bins: HashMap<(i64, i64), Vec<u32>> = HashMap::new();
        for f in solid {
            let ab = [f[1][0]-f[0][0], f[1][1]-f[0][1], f[1][2]-f[0][2]];
            let ac = [f[2][0]-f[0][0], f[2][1]-f[0][1], f[2][2]-f[0][2]];
            let n = [ab[1]*ac[2]-ab[2]*ac[1], ab[2]*ac[0]-ab[0]*ac[2], ab[0]*ac[1]-ab[1]*ac[0]];
            let len = (n[0]*n[0] + n[1]*n[1] + n[2]*n[2]).sqrt();
            if len < 1e-9 || n[2].abs() > 0.5 * len {
                continue;
            }
            let lo = |k: usize| f.iter().map(|p| p[k]).fold(f64::INFINITY, f64::min);
            let hi = |k: usize| f.iter().map(|p| p[k]).fold(f64::NEG_INFINITY, f64::max);
            let (x0, x1) = ((lo(0) / PROBE_CELL).floor() as i64, (hi(0) / PROBE_CELL).floor() as i64);
            let (y0, y1) = ((lo(1) / PROBE_CELL).floor() as i64, (hi(1) / PROBE_CELL).floor() as i64);
            if (x1 - x0 + 1) * (y1 - y0 + 1) > 4096 {
                continue;
            }
            let i = faces.len() as u32;
            faces.push(f);
            for y in y0..=y1 {
                for x in x0..=x1 {
                    bins.entry((x, y)).or_default().push(i);
                }
            }
        }
        Self { faces, bins }
    }

    /// Grid cells sampled for the plan segment p→q: its ends and middle.
    fn cells(p: [f64; 2], q: [f64; 2]) -> [(i64, i64); 3] {
        [0.0, 0.5, 1.0].map(|t| {
            let c = [p[0] + (q[0]-p[0]) * t, p[1] + (q[1]-p[1]) * t];
            ((c[0] / PROBE_CELL).floor() as i64, (c[1] / PROBE_CELL).floor() as i64)
        })
    }

    /// The plan line where facet i cuts the level z, if it spans it.
    fn section(&self, i: u32, z: f64) -> Option<([f64; 2], [f64; 2])> {
        let f = self.faces[i as usize];
        let mut ends = [[0.0; 2]; 2];
        let mut n = 0;
        for j in 0..3 {
            let (a, b) = (f[j], f[(j + 1) % 3]);
            if (a[2] > z) != (b[2] > z) {
                if n == 2 {
                    return None;
                }
                let t = (z - a[2]) / (b[2] - a[2]);
                ends[n] = [a[0] + t * (b[0]-a[0]), a[1] + t * (b[1]-a[1])];
                n += 1;
            }
        }
        (n == 2).then_some((ends[0], ends[1]))
    }

    /// Whether the plan segments p→q and u→v meet.
    fn meets(p: [f64; 2], q: [f64; 2], u: [f64; 2], v: [f64; 2]) -> bool {
        let cross = |a: [f64; 2], b: [f64; 2], c: [f64; 2]| (b[0]-a[0]) * (c[1]-a[1]) - (b[1]-a[1]) * (c[0]-a[0]);
        let (d1, d2) = (cross(p, q, u), cross(p, q, v));
        let (d3, d4) = (cross(u, v, p), cross(u, v, q));
        d1 * d2 <= 0.0 && d3 * d4 <= 0.0 && (d1 != 0.0 || d2 != 0.0)
    }

    /// Whether the plan segment p→q crosses a steep source facet at height z.
    fn crosses(&self, p: [f64; 2], q: [f64; 2], z: f64) -> bool {
        let mut cells = Self::cells(p, q).to_vec();
        cells.sort_unstable();
        cells.dedup();
        cells.into_iter().filter_map(|k| self.bins.get(&k)).flatten()
            .any(|&i| self.section(i, z).is_some_and(|(u, v)| Self::meets(p, q, u, v)))
    }
}

/// How far behind a roof edge a source wall may stand and still count as
/// the façade under it (eaves, mullions, recessed glazing).
const FACADE_SETBACK: f64 = 1.5;

/// Building proxy detail tier (TURF_DETAIL_TIER = 0 legacy, 1 light,
/// 2 medium, 3 crisp). Unset defaults to the approved clean tier 2.
pub(super) fn detail_tier() -> u8 {
    std::env::var("TURF_DETAIL_TIER").ok().and_then(|v| v.trim().parse().ok()).unwrap_or(2)
}

/// Distance along the inward normal from a roof-edge piece to the outermost
/// source wall standing at height z, within `reach`.
fn inset_at(walls: &Walls, m: Point, inward: [f64; 2], z: f64, reach: f64) -> Option<f64> {
    // The same 10 cm steps as asking `walls.crosses` at each one, but every
    // facet near the ray is cut at z once instead of once per step.
    let step = 0.1;
    let mut steps = Vec::new();
    let mut d = -0.3;
    while d <= reach {
        let a = [m[0] + inward[0] * d, m[1] + inward[1] * d];
        let b = [m[0] + inward[0] * (d + step), m[1] + inward[1] * (d + step)];
        steps.push((d, a, b, Walls::cells(a, b)));
        d += step;
    }
    let mut union: Vec<(i64, i64)> = steps.iter().flat_map(|s| s.3).collect();
    union.sort_unstable();
    union.dedup();
    if union.len() > 64 {
        return steps.iter().find(|s| walls.crosses(s.1, s.2, z)).map(|s| s.0.max(0.0));
    }
    let bit = |k: (i64, i64)| 1u64 << union.binary_search(&k).unwrap_or(0);
    let mut masks: HashMap<u32, u64> = HashMap::new();
    for &k in &union {
        for &i in walls.bins.get(&k).into_iter().flatten() {
            *masks.entry(i).or_default() |= bit(k);
        }
    }
    let cut: Vec<(u64, [f64; 2], [f64; 2])> = masks.into_iter()
        .filter_map(|(i, mask)| walls.section(i, z).map(|(u, v)| (mask, u, v))).collect();
    if cut.is_empty() {
        return None;
    }
    steps.iter().find(|(_, a, b, cells)| {
        let here = cells.iter().fold(0, |m, &k| m | bit(k));
        cut.iter().any(|&(mask, u, v)| mask & here != 0 && Walls::meets(*a, *b, u, v))
    }).map(|s| s.0.max(0.0))
}

/// A horizontal band (soffit under an overhang, top of a beam) from edge
/// a→b to the parallel edge shifted by `shift`, at heights za/zb.
fn band(out: &mut Vec<u8>, a: Point, b: Point, shift: [f64; 2], colour: [u8; 3], bounds: [f64; 4], clip: [f64; 4]) -> usize {
    let a2 = [a[0] + shift[0], a[1] + shift[1], a[2]];
    let b2 = [b[0] + shift[0], b[1] + shift[1], b[2]];
    append_face(out, [a, b, b2], [colour; 3], bounds, clip) + append_face(out, [a, b2, a2], [colour; 3], bounds, clip)
}

/// Height of the head of a ground-floor recess: the underside of the slab or
/// canopy above the set-back shopfront (lowest source soffit between street
/// and the upper façade), else the upper sample height.
fn recess_head(walls: &Walls, undersides: &Probe, m: Point, inward: [f64; 2], street: f64, upper: f64) -> f64 {
    let mut best: Option<f64> = None;
    for d in [0.15, 0.45, 0.75] {
        let q = [m[0] + inward[0] * d, m[1] + inward[1] * d];
        if let Some(z) = undersides.lowest_above(q[0], q[1], street + 0.6) {
            if z <= upper + 1.5 {
                best = Some(best.map_or(z, |b: f64| b.min(z)));
            }
        }
    }
    let _ = walls;
    best.unwrap_or(upper)
}

/// Elevation of the main roof deck: the highest level holding at least a
/// fifth of the largest level's roof area (rooftop frames and small plant
/// above it do not count).
fn main_roof_top(decks: &[Face]) -> f64 {
    let mut levels: BTreeMap<i64, f64> = BTreeMap::new();
    for f in decks {
        let ab = [f[1][0]-f[0][0], f[1][1]-f[0][1]];
        let ac = [f[2][0]-f[0][0], f[2][1]-f[0][1]];
        let area = (ab[0]*ac[1] - ab[1]*ac[0]).abs() * 0.5;
        let z = (f[0][2] + f[1][2] + f[2][2]) / 3.0;
        *levels.entry((z * 2.0).round() as i64).or_default() += area;
    }
    let largest = levels.values().copied().fold(0.0, f64::max);
    levels.iter().rev().find(|&(_, &a)| a >= largest * 0.2).map_or(f64::NEG_INFINITY, |(&k, _)| k as f64 / 2.0 + 0.25)
}

/// Open rooftop frames (posts and top beams above the highest roof deck):
/// posts rebuilt as slim prisms from their plan footprint, the top band as
/// a thin ring of beams. Everything stays at its placed source position.
fn rooftop_frames(
    out: &mut Vec<u8>, solid: &[Face], roof_top: f64, bounds: [f64; 4], clip: [f64; 4],
) -> usize {
    let mut tris = 0;
    let frame: Vec<Face> = solid.iter().copied()
        .filter(|f| f.iter().map(|p| p[2]).fold(f64::INFINITY, f64::min) >= roof_top + 0.3).collect();
    if frame.is_empty() {
        return 0;
    }
    let top = frame.iter().flatten().map(|p| p[2]).fold(f64::NEG_INFINITY, f64::max);
    if top < roof_top + 1.5 {
        return 0;
    }
    // Posts: a slim section that persists at three heights with the same
    // centre and size is a post; rails, slats and clutter appear at one.
    // Heights are measured down from the frame top: its lowest faces can be
    // parapets and plant well below the posts themselves.
    let reach = (top - roof_top - 0.3).min(3.2);
    let heights = [0.7, 0.45, 0.25].map(|t| top - reach * t);
    let slim = |ring: &Vec<[f64; 2]>| {
        let area = ring_area(ring).abs();
        let lo = |k: usize| ring.iter().map(|p| p[k]).fold(f64::INFINITY, f64::min);
        let hi = |k: usize| ring.iter().map(|p| p[k]).fold(f64::NEG_INFINITY, f64::max);
        let (w, h) = (hi(0) - lo(0), hi(1) - lo(1));
        ((0.01..=3.0).contains(&area) && w.max(h) <= 2.0 && w.min(h) >= 0.08)
            .then(|| ([(lo(0) + hi(0)) * 0.5, (lo(1) + hi(1)) * 0.5], [w, h]))
    };
    let upper: Vec<Vec<([f64; 2], [f64; 2])>> = heights.iter()
        .map(|&z| section(&frame, z).iter().filter_map(|r| slim(r).map(|(c, size)| (c, size))).collect())
        .collect();
    let mut keep: Vec<[f64; 2]> = Vec::new();
    for ring in section(&frame, heights[1]) {
        let Some((c, size)) = slim(&ring) else { continue };
        let persists = |level: &Vec<([f64; 2], [f64; 2])>| level.iter().any(|(c2, s2)|
            (c2[0] - c[0]).abs() < 0.15 && (c2[1] - c[1]).abs() < 0.15
            && (s2[0] - size[0]).abs() < 0.2 && (s2[1] - size[1]).abs() < 0.2);
        if !persists(&upper[0]) || !persists(&upper[2]) {
            continue;
        }
        let post_top = frame.iter().filter(|f| {
            let fx = f.iter().map(|p| p[0]).sum::<f64>() / 3.0;
            let fy = f.iter().map(|p| p[1]).sum::<f64>() / 3.0;
            (fx - c[0]).abs() < size[0].max(0.3) && (fy - c[1]).abs() < size[1].max(0.3)
        }).flatten().map(|p| p[2]).fold(heights[1], f64::max);
        for i in 0..ring.len() {
            let (a, b) = (ring[i], ring[(i + 1) % ring.len()]);
            tris += wall(out, [a[0], a[1], post_top], [b[0], b[1], post_top], roof_top, roof_top, WALL, bounds, clip);
        }
        keep.push(c);
    }
    if keep.is_empty() {
        return tris;
    }
    // The top band only exists where posts hold it up.
    let near_post = |f: &Face| {
        let fx = f.iter().map(|p| p[0]).sum::<f64>() / 3.0;
        let fy = f.iter().map(|p| p[1]).sum::<f64>() / 3.0;
        keep.iter().any(|c| (fx - c[0]).abs() < 4.0 && (fy - c[1]).abs() < 4.0)
    };
    // Top band: upward faces near the top of the frame, as horizontal decks
    // with a shallow fascia.
    let mut edges = Edges::new();
    for f in &frame {
        let ab = [f[1][0]-f[0][0], f[1][1]-f[0][1], f[1][2]-f[0][2]];
        let ac = [f[2][0]-f[0][0], f[2][1]-f[0][1], f[2][2]-f[0][2]];
        let n = [ab[1]*ac[2]-ab[2]*ac[1], ab[2]*ac[0]-ab[0]*ac[2], ab[0]*ac[1]-ab[1]*ac[0]];
        let len = (n[0]*n[0] + n[1]*n[1] + n[2]*n[2]).sqrt();
        let zc = (f[0][2] + f[1][2] + f[2][2]) / 3.0;
        if len < 1e-9 || n[2] < 0.7 * len || zc < top - 1.2 || !near_post(f) {
            continue;
        }
        for (a, b) in [(f[0], f[1]), (f[1], f[2]), (f[2], f[0])] {
            insert_edge(&mut edges, a, b);
        }
    }
    let contour_edges: Vec<_> = contour(edges.clone()).collect();
    tris += deck(edges, out, bounds, clip, ROOF);
    for (a, b) in contour_edges {
        // Short stubs and slivers of the band outline stay flat decks.
        if (a[0]-b[0]).hypot(a[1]-b[1]) < 0.3 {
            continue;
        }
        tris += wall(out, a, b, a[2] - 0.35, b[2] - 0.35, WALL, bounds, clip);
    }
    tris
}

/// Road lanes around one placement, rasterised from the same strips the
/// ground tiles paint, so a proxy wall never closes a lane the source
/// leaves open.
pub(super) struct Lanes {
    west: f64,
    north: f64,
    side: usize,
    pixels: Vec<RoadPixel>,
}

const LANE_STEP: f64 = 0.5;
/// Vehicle clearance kept open over a lane at its own elevation.
pub(super) const LANE_CLEARANCE: f64 = 2.2;

impl Lanes {
    pub(super) fn new(roads: &Roads, faces: &[Face]) -> Option<Self> {
        let lo = |k: usize| faces.iter().flatten().map(|p| p[k]).fold(f64::INFINITY, f64::min);
        let hi = |k: usize| faces.iter().flatten().map(|p| p[k]).fold(f64::NEG_INFINITY, f64::max);
        if faces.is_empty() {
            return None;
        }
        let west = ((lo(0) - 1.0) / LANE_STEP).floor() * LANE_STEP;
        let north = ((hi(1) + 1.0) / LANE_STEP).ceil() * LANE_STEP;
        let side = (((hi(0) + 1.0 - west).max(north - (lo(1) - 1.0))) / LANE_STEP).ceil() as usize + 1;
        if side > 4096 {
            return None;
        }
        let pixels = roads.tile(west, north, side, LANE_STEP);
        (!pixels.is_empty()).then_some(Self { west, north, side, pixels })
    }

    #[cfg(test)]
    pub(super) fn from_pixels(west: f64, north: f64, side: usize, pixels: Vec<RoadPixel>) -> Self {
        Self { west, north, side, pixels }
    }

    /// Elevation of a driven lane at (x, y).
    pub(super) fn at(&self, x: f64, y: f64) -> Option<f64> {
        let (cx, cy) = (((x - self.west) / LANE_STEP).floor(), ((self.north - y) / LANE_STEP).floor());
        if cx < 0.0 || cy < 0.0 || cx as usize >= self.side || cy as usize >= self.side {
            return None;
        }
        let r = self.pixels[cy as usize * self.side + cx as usize];
        (r.road >= 64).then_some(f64::from(r.elevation))
    }
}

/// Largest plan and height deviation, in metres, that outline smoothing
/// may introduce along a straight façade.
const OUTLINE_TOLERANCE: f64 = 0.2;

/// Chain contour edges into polylines. Chains stop where three or more edges
/// meet in space, so junctions keep their vertices; outlines stacked at
/// other heights stay separate chains.
fn chains(edges: &[(Point, Point)], spatial: bool) -> Vec<Vec<Point>> {
    let k = |p: Point| { let q = key(p); if spatial { q } else { [q[0], q[1], 0] } };
    let mut starts: HashMap<Key, Vec<usize>> = HashMap::new();
    let mut ends: HashMap<Key, usize> = HashMap::new();
    for (i, &(a, b)) in edges.iter().enumerate() {
        starts.entry(k(a)).or_default().push(i);
        *ends.entry(k(b)).or_default() += 1;
    }
    let single = |p: Point| starts.get(&k(p)).is_some_and(|v| v.len() == 1) && ends.get(&k(p)) == Some(&1);
    let mut used = vec![false; edges.len()];
    let mut out = Vec::new();
    let mut order: Vec<usize> = (0..edges.len()).filter(|&i| !single(edges[i].0)).collect();
    order.extend(0..edges.len());
    for first in order {
        if used[first] {
            continue;
        }
        used[first] = true;
        let mut chain = vec![edges[first].0, edges[first].1];
        let mut at = edges[first].1;
        while single(at) {
            let next = starts[&k(at)][0];
            if used[next] {
                break;
            }
            used[next] = true;
            chain.push(edges[next].1);
            at = edges[next].1;
        }
        out.push(chain);
    }
    out
}

/// Douglas-Peucker marks of the vertices a chain keeps, with a plan and a
/// height bound.
fn keep_vertices(chain: &[Point], tol: f64) -> Vec<bool> {
    let mut keep = vec![false; chain.len()];
    keep[0] = true;
    *keep.last_mut().unwrap() = true;
    let mut stack = vec![(0usize, chain.len() - 1)];
    while let Some((i, j)) = stack.pop() {
        let (p, q) = (chain[i], chain[j]);
        let (dx, dy) = (q[0] - p[0], q[1] - p[1]);
        let len = dx.hypot(dy);
        let mut worst = (0.0, i);
        for m in i + 1..j {
            let r = chain[m];
            let t = if len < 1e-9 { 0.0 } else { (((r[0]-p[0])*dx + (r[1]-p[1])*dy) / (len*len)).clamp(0.0, 1.0) };
            let off = (r[0] - p[0] - t*dx).hypot(r[1] - p[1] - t*dy);
            let high = (r[2] - (p[2] + t*(q[2]-p[2]))).abs();
            let miss = (off / tol).max(high / tol);
            if miss > worst.0 {
                worst = (miss, m);
            }
        }
        if worst.0 > 1.0 {
            keep[worst.1] = true;
            stack.push((i, worst.1));
            stack.push((worst.1, j));
        }
    }
    keep
}

/// Outline edges shorter than this collapse to a point.
const STUB: f64 = 0.2;

/// Both ends of every outline edge shorter than `min` in plan move to its
/// middle, so a sliver-wide jog becomes no wall at all instead of a needle.
fn collapse_stubs(faces: &[Face], min: f64) -> HashMap<[i64; 2], [f64; 2]> {
    let mut edges = Edges::new();
    for f in faces {
        for (a, b) in [(f[0], f[1]), (f[1], f[2]), (f[2], f[0])] {
            insert_edge(&mut edges, a, b);
        }
    }
    let mut snaps: HashMap<[i64; 2], [f64; 2]> = HashMap::new();
    let contour: Vec<_> = contour(edges).collect();
    // Only welded outlines: both ends of a stub must join exactly two outline
    // edges. Loose, unwelded facets (every edge "outline") never collapse.
    let mut degree: HashMap<Key, usize> = HashMap::new();
    for (a, b) in &contour {
        *degree.entry(key(*a)).or_default() += 1;
        *degree.entry(key(*b)).or_default() += 1;
    }
    let mut stubs: Vec<_> = contour.into_iter()
        .filter(|(a, b)| (a[0]-b[0]).hypot(a[1]-b[1]) < min && degree[&key(*a)] == 2 && degree[&key(*b)] == 2).collect();
    stubs.sort_by(|x, y| (x.0[0], x.0[1], x.1[0], x.1[1]).partial_cmp(&(y.0[0], y.0[1], y.1[0], y.1[1])).unwrap());
    for (a, b) in stubs {
        let (ka, kb) = (key(a), key(b));
        let (ka, kb) = ([ka[0], ka[1]], [kb[0], kb[1]]);
        if ka == kb || snaps.contains_key(&ka) || snaps.contains_key(&kb) {
            continue;
        }
        let mid = [(a[0] + b[0]) * 0.5, (a[1] + b[1]) * 0.5];
        snaps.insert(ka, mid);
        snaps.insert(kb, mid);
    }
    snaps
}

/// A closed ring without the vertices that stay within `tol` of the chord
/// between their kept neighbours: a round column keeps six or eight facets
/// instead of twenty needles that each catch the light differently.
fn simplify_ring(ring: &[[f64; 2]], tol: f64) -> Vec<[f64; 2]> {
    if ring.len() < 5 {
        return ring.to_vec();
    }
    let pts: Vec<Point> = ring.iter().map(|p| [p[0], p[1], 0.0]).collect();
    let far = (1..pts.len()).max_by(|&i, &j| {
        let d = |k: usize| (pts[k][0] - pts[0][0]).hypot(pts[k][1] - pts[0][1]);
        d(i).total_cmp(&d(j))
    }).unwrap();
    let mut keep = vec![false; pts.len()];
    let first: Vec<Point> = pts[..=far].to_vec();
    let mut second: Vec<Point> = pts[far..].to_vec();
    second.push(pts[0]);
    for (i, k) in keep_vertices(&first, tol).into_iter().enumerate() {
        keep[i] |= k;
    }
    for (i, k) in keep_vertices(&second, tol).into_iter().enumerate().take(second.len() - 1) {
        keep[far + i] |= k;
    }
    let out: Vec<[f64; 2]> = ring.iter().zip(&keep).filter(|(_, k)| **k).map(|(p, _)| *p).collect();
    if out.len() < 3 { ring.to_vec() } else { out }
}

/// Outline smoothing for a set of faces: tiny jogs collapse and near-straight
/// runs snap onto their chord, keeping heights and every corner that matters.
fn smooth_outline(faces: Vec<Face>) -> Vec<Face> {
    let before = faces.clone();
    let smoothed = smooth_outline_unchecked(faces);
    // Thin members, rails and lattice collapse under any straightening: when
    // smoothing would eat more than 4% of the plan area, keep the source.
    let plan = |faces: &[Face]| faces.iter().map(|f| 0.5 * ((f[1][0]-f[0][0])*(f[2][1]-f[0][1]) - (f[2][0]-f[0][0])*(f[1][1]-f[0][1])).abs()).sum::<f64>();
    let (a, b) = (plan(&before), plan(&smoothed));
    if (a - b).abs() > 0.04 * a { before } else { smoothed }
}

fn smooth_outline_unchecked(faces: Vec<Face>) -> Vec<Face> {
    let moved = |faces: Vec<Face>, snaps: HashMap<[i64; 2], [f64; 2]>| -> Vec<Face> {
        faces.into_iter().map(|f| f.map(|p| {
            let k = key(p);
            snaps.get(&[k[0], k[1]]).map_or(p, |s| [s[0], s[1], p[2]])
        })).collect()
    };
    // Straighten first so that only real jogs, not curves, are left as stubs.
    let mut faces = faces;
    for _ in 0..2 {
        let snaps = outline_snaps(&faces, OUTLINE_TOLERANCE);
        faces = moved(faces, snaps);
        let stubs = collapse_stubs(&faces, STUB);
        if stubs.is_empty() {
            break;
        }
        faces = moved(faces, stubs);
    }
    let snaps = outline_snaps(&faces, OUTLINE_TOLERANCE);
    moved(faces, snaps)
}

/// `keep_vertices` that also handles a closed loop (first vertex repeated at
/// the end): the loop is cut at its farthest vertex so a thin loop keeps its
/// shape instead of collapsing onto its start.
fn keep_chain(chain: &[Point], tol: f64) -> Vec<bool> {
    let closed = chain.len() > 3 && key(chain[0]) == key(chain[chain.len() - 1]);
    if !closed {
        return keep_vertices(chain, tol);
    }
    // Rails, ribs and posts are thinner than any jog worth smoothing.
    let area: f64 = chain.windows(2).map(|w| w[0][0]*w[1][1] - w[1][0]*w[0][1]).sum::<f64>().abs() * 0.5;
    let perimeter: f64 = chain.windows(2).map(|w| (w[1][0]-w[0][0]).hypot(w[1][1]-w[0][1])).sum();
    if 2.0 * area / perimeter.max(1e-9) < 0.75 {
        return vec![true; chain.len()];
    }
    let far = (1..chain.len() - 1).max_by(|&i, &j| {
        let d = |k: usize| (chain[k][0] - chain[0][0]).hypot(chain[k][1] - chain[0][1]);
        d(i).total_cmp(&d(j))
    }).unwrap();
    let mut keep = keep_vertices(&chain[..=far], tol);
    let second = keep_vertices(&chain[far..], tol);
    keep.extend(second.into_iter().skip(1));
    keep
}

/// Where each outline vertex that smoothing drops moves: onto the straight
/// chord between the kept vertices around it. Source façades carry
/// centimetre jogs and mullions; as full-height walls each one is a needle
/// facing a different way, which reads as dark streaks, and it leaves slivers
/// of deck and canopy poking out of the wall. Moving the vertices in the
/// roof and canopy faces themselves keeps decks, walls and awnings watertight
/// and on one line. Heights are untouched.
fn outline_snaps(faces: &[Face], tol: f64) -> HashMap<[i64; 2], [f64; 2]> {
    let mut edges = Edges::new();
    for f in faces {
        for (a, b) in [(f[0], f[1]), (f[1], f[2]), (f[2], f[0])] {
            insert_edge(&mut edges, a, b);
        }
    }
    let contour: Vec<_> = contour(edges).collect();
    let mut snaps = HashMap::new();
    for chain in chains(&contour, true) {
        let keep = keep_chain(&chain, tol);
        let mut from = 0;
        for to in 1..chain.len() {
            if !keep[to] {
                continue;
            }
            let (p, q) = (chain[from], chain[to]);
            let (dx, dy) = (q[0] - p[0], q[1] - p[1]);
            let len2 = dx * dx + dy * dy;
            for r in &chain[from + 1..to] {
                let t = if len2 < 1e-12 { 0.0 } else { (((r[0]-p[0])*dx + (r[1]-p[1])*dy) / len2).clamp(0.0, 1.0) };
                let k = key(*r);
                snaps.entry([k[0], k[1]]).or_insert([p[0] + t*dx, p[1] + t*dy]);
            }
            from = to;
        }
    }
    snaps
}

/// Minimum clear height under a soffit before it opens the façade.
const SOFFIT_CLEARANCE: f64 = 1.8;
/// Wall pieces are classified along each edge at this spacing.
const PIECE: f64 = 1.0;
/// Neighbouring fascia or header pieces within this height (1/64 m, 0.15 m)
/// merge into one flat fascia.
const HEADER_TOLERANCE: i64 = 10;

fn lerp(a: Point, b: Point, t: f64) -> Point {
    std::array::from_fn(|i| a[i] + (b[i] - a[i]) * t)
}

/// A vertical wall under the edge a→b (interior on its left, so the face
/// looks to the right) down to za/zb, with the established 2.3 m foot band.
fn wall(out: &mut Vec<u8>, a: Point, b: Point, za: f64, zb: f64, shade: [u8; 3], bounds: [f64; 4], clip: [f64; 4]) -> usize {
    let fa = [a[0],a[1],za.min(a[2])];
    let fb = [b[0],b[1],zb.min(b[2])];
    let am = [a[0],a[1],(fa[2]+2.3).min(a[2])];
    let bm = [b[0],b[1],(fb[2]+2.3).min(b[2])];
    let mut walls = 0;
    if a[2] - am[2] > 0.01 {
        walls += append_face(out, [a,am,b], [WALL; 3], bounds, clip);
    }
    if b[2] - bm[2] > 0.01 {
        walls += append_face(out, [b,am,bm], [WALL; 3], bounds, clip);
    }
    if am[2] - fa[2] > 0.01 {
        walls += append_face(out, [am,fa,bm], [WALL,shade,WALL], bounds, clip);
    }
    if bm[2] - fb[2] > 0.01 {
        walls += append_face(out, [bm,fa,fb], [WALL,shade,shade], bounds, clip);
    }
    walls
}

/// Pieces of an edge classified by `class`; consecutive pieces with equal
/// classes merge back into one wall so plain façades keep four triangles.
fn runs<T: PartialEq + Copy>(a: Point, b: Point, class: impl FnMut(Point, Point) -> T) -> Vec<(Point, Point, T)> {
    runs_by(a, b, class, |x, y| x == y)
}

/// As `runs`, merging neighbouring pieces whenever `same` accepts them, so
/// a fascia or header does not stair-step with every few centimetres of
/// source noise along the edge.
fn runs_by<T: Copy>(
    a: Point, b: Point, mut class: impl FnMut(Point, Point) -> T, same: impl Fn(&T, &T) -> bool,
) -> Vec<(Point, Point, T)> {
    let length = (a[0]-b[0]).hypot(a[1]-b[1]);
    let pieces = ((length / PIECE).ceil() as usize).max(1);
    let mut out: Vec<(Point, Point, T)> = Vec::new();
    for k in 0..pieces {
        let p0 = lerp(a, b, k as f64 / pieces as f64);
        let p1 = lerp(a, b, (k + 1) as f64 / pieces as f64);
        let c = class(p0, p1);
        match out.last_mut() {
            Some(last) if same(&last.2, &c) => last.1 = p1,
            _ => out.push((p0, p1, c)),
        }
    }
    out
}

#[derive(Clone, Copy, PartialEq)]
enum Under {
    /// Wall to the ground (or terrain foot).
    Ground,
    /// Fascia down to a soffit at this elevation (quantised to 0.25 m).
    Soffit(i64),
    /// A lane passes under the edge where the source is open: the wall stops
    /// at this elevation (1/64 m) above the lane clearance.
    Lane(i64),
}

/// Full-height wall pieces in plan, to avoid doubling a façade with the
/// inner edge of a balcony or arcade ceiling that runs along it.
struct Drops {
    bins: HashMap<(i64, i64), Vec<([f64; 2], [f64; 2], f64, f64)>>,
}

impl Drops {
    fn add(&mut self, a: Point, b: Point, bottom: f64) {
        let top = a[2].min(b[2]);
        for x in ((a[0].min(b[0]) - 0.5) / PROBE_CELL).floor() as i64..=((a[0].max(b[0]) + 0.5) / PROBE_CELL).floor() as i64 {
            for y in ((a[1].min(b[1]) - 0.5) / PROBE_CELL).floor() as i64..=((a[1].max(b[1]) + 0.5) / PROBE_CELL).floor() as i64 {
                self.bins.entry((x, y)).or_default().push(([a[0],a[1]], [b[0],b[1]], bottom, top));
            }
        }
    }

    fn covers(&self, a: Point, b: Point, bottom: f64, top: f64) -> bool {
        self.covers_within(a, b, bottom, top, 0.3)
    }

    fn covers_within(&self, a: Point, b: Point, bottom: f64, top: f64, offset: f64) -> bool {
        let m = [(a[0]+b[0])*0.5, (a[1]+b[1])*0.5];
        let d = [b[0]-a[0], b[1]-a[1]];
        let len = d[0].hypot(d[1]).max(1e-9);
        let key = ((m[0] / PROBE_CELL).floor() as i64, (m[1] / PROBE_CELL).floor() as i64);
        self.bins.get(&key).into_iter().flatten().any(|&(p, q, lo, hi)| {
            let e = [q[0]-p[0], q[1]-p[1]];
            let el = e[0].hypot(e[1]).max(1e-9);
            let parallel = ((d[0]*e[0] + d[1]*e[1]) / (len * el)).abs() > 0.95;
            let t = ((m[0]-p[0])*e[0] + (m[1]-p[1])*e[1]) / (el * el);
            let off = ((m[0]-p[0])*e[1] - (m[1]-p[1])*e[0]).abs() / el;
            parallel && (-0.05..=1.05).contains(&t) && off < offset && lo <= bottom + 0.3 && hi >= top - 0.3
        })
    }
}

/// Horizontal section of the source at z: closed loops (counter-clockwise)
/// of the cut through every opaque facet.
fn section(solid: &[Face], z: f64) -> Vec<Vec<[f64; 2]>> {
    let k = |p: [f64; 2]| [(p[0] * 1000.0).round() as i64, (p[1] * 1000.0).round() as i64];
    let mut links: HashMap<[i64; 2], Vec<[i64; 2]>> = HashMap::new();
    let mut at: HashMap<[i64; 2], [f64; 2]> = HashMap::new();
    for f in solid {
        let above = f.map(|p| p[2] > z);
        if above.iter().all(|&a| a) || above.iter().all(|&a| !a) {
            continue;
        }
        let mut ends = Vec::with_capacity(2);
        for i in 0..3 {
            let (mut p, mut q) = (f[i], f[(i + 1) % 3]);
            if (p[2] > z) == (q[2] > z) {
                continue;
            }
            // Same edge, same arithmetic from both neighbouring facets.
            if (p[0], p[1], p[2]) > (q[0], q[1], q[2]) {
                std::mem::swap(&mut p, &mut q);
            }
            let t = (z - p[2]) / (q[2] - p[2]);
            ends.push([p[0] + t * (q[0] - p[0]), p[1] + t * (q[1] - p[1])]);
        }
        if let &[u, v] = ends.as_slice() {
            let (ku, kv) = (k(u), k(v));
            if ku == kv {
                continue;
            }
            at.insert(ku, u);
            at.insert(kv, v);
            links.entry(ku).or_default().push(kv);
            links.entry(kv).or_default().push(ku);
        }
    }
    let mut loops = Vec::new();
    let mut used = HashSet::new();
    let mut starts: Vec<_> = links.keys().copied().collect();
    starts.sort_unstable();
    for start in starts {
        if used.contains(&start) || links[&start].len() != 2 {
            continue;
        }
        let mut ring = vec![start];
        used.insert(start);
        let (mut prev, mut here) = (start, links[&start][0]);
        let closed = loop {
            if here == start {
                break true;
            }
            let next = &links[&here];
            if next.len() != 2 || !used.insert(here) {
                break false;
            }
            ring.push(here);
            let n = if next[0] == prev { next[1] } else { next[0] };
            prev = here;
            here = n;
            if ring.len() > 4096 {
                break false;
            }
        };
        if closed && ring.len() >= 3 {
            let mut pts: Vec<[f64; 2]> = ring.iter().map(|k| at[k]).collect();
            let area: f64 = (0..pts.len()).map(|i| {
                let (a, b) = (pts[i], pts[(i + 1) % pts.len()]);
                a[0] * b[1] - b[0] * a[1]
            }).sum::<f64>() * 0.5;
            if area < 0.0 {
                pts.reverse();
            }
            loops.push(pts);
        }
    }
    loops
}

fn contains(ring: &[[f64; 2]], p: [f64; 2]) -> bool {
    let mut inside = false;
    for i in 0..ring.len() {
        let (a, b) = (ring[i], ring[(i + 1) % ring.len()]);
        if (a[1] > p[1]) != (b[1] > p[1]) && p[0] < a[0] + (p[1] - a[1]) * (b[0] - a[0]) / (b[1] - a[1]) {
            inside = !inside;
        }
    }
    inside
}

fn ring_area(ring: &[[f64; 2]]) -> f64 {
    (0..ring.len()).map(|i| {
        let (a, b) = (ring[i], ring[(i + 1) % ring.len()]);
        a[0] * b[1] - b[0] * a[1]
    }).sum::<f64>() * 0.5
}

/// Columns, piers and kiosks standing under soffits, rebuilt as prisms from
/// the source sections at 3 m spacing. Identical sections on consecutive
/// levels merge into one prism.
#[allow(clippy::too_many_arguments)]
fn supports(
    out: &mut Vec<u8>, solid: &[Face], soffits: &Probe, roofs: &Probe, soffit_top: f64, base: f64,
    foot: &dyn Fn(Point) -> f64, bounds: [f64; 4], clip: [f64; 4],
) -> usize {
    let mut walls = 0;
    let mut active: HashMap<Vec<[i64; 2]>, (Vec<[f64; 2]>, f64, f64, bool)> = HashMap::new();
    let emit = |out: &mut Vec<u8>, ring: &[[f64; 2]], bottom: f64, top: f64, grounded: bool| {
        let shade = if grounded { BASE } else { WALL };
        let mut n = 0;
        let smooth;
        let ring = if detail_tier() >= 2 {
            smooth = simplify_ring(ring, 0.06);
            &smooth[..]
        } else {
            ring
        };
        for i in 0..ring.len() {
            let (a, b) = (ring[i], ring[(i + 1) % ring.len()]);
            n += wall(out, [a[0],a[1],top], [b[0],b[1],top], bottom, bottom, shade, bounds, clip);
        }
        n
    };
    let levels = (((soffit_top - 0.3 - (base + 1.5)) / 3.0).floor().max(-1.0) + 1.0) as usize;
    for level in 0..levels.min(60) {
        let z = base + 1.5 + level as f64 * 3.0;
        let mut seen = HashSet::new();
        let cut = section(solid, z);
        let areas: Vec<f64> = cut.iter().map(|r| ring_area(r)).collect();
        for (index, ring) in cut.iter().enumerate() {
            let area = areas[index];
            let lo = |k: usize| ring.iter().map(|p| p[k]).fold(f64::INFINITY, f64::min);
            let hi = |k: usize| ring.iter().map(|p| p[k]).fold(f64::NEG_INFINITY, f64::max);
            let (w, h) = (hi(0) - lo(0), hi(1) - lo(1));
            if !(0.15..=80.0).contains(&area) || w.max(h) > 16.0 || w.min(h) < if detail_tier() >= 2 { 0.5 } else { 0.25 } {
                continue;
            }
            let c = ring.iter().fold([0.0, 0.0], |s, p| [s[0] + p[0], s[1] + p[1]]).map(|v| v / ring.len() as f64);
            // Columns and partitions inside an enclosed hall stay hidden.
            let enclosing = cut.iter().zip(&areas).enumerate()
                .filter(|&(j, (r, &a))| j != index && a > area && contains(r, c)).count();
            if enclosing % 2 == 1 {
                continue;
            }
            let Some(ceiling) = soffits.lowest_above(c[0], c[1], z + 0.3) else { continue };
            if roofs.lowest_above(c[0], c[1], z).is_some_and(|r| r < ceiling) {
                continue;
            }
            let signature: Vec<[i64; 2]> = ring.iter().map(|p| [(p[0] * 20.0).round() as i64, (p[1] * 20.0).round() as i64]).collect();
            seen.insert(signature.clone());
            let top = (z + 1.5).min(ceiling);
            let extends = active.get(&signature).is_some_and(|run| run.2 >= z - 1.5 - 1e-6);
            match extends {
                true => {
                    let run = active.get_mut(&signature).unwrap();
                    run.2 = run.2.max(top);
                }
                false => {
                    let first = level == 0;
                    let bottom = if first { foot([c[0], c[1], z]).min(z - 1.5) } else { z - 1.5 };
                    if let Some((ring, b, t, g)) = active.insert(signature.clone(), (ring.clone(), bottom, top, first)) {
                        walls += emit(out, &ring, b, t, g);
                    }
                }
            }
        }
        let stale: Vec<_> = active.keys().filter(|k| !seen.contains(*k)).cloned().collect();
        for key in stale {
            let (ring, b, t, g) = active.remove(&key).unwrap();
            walls += emit(out, &ring, b, t, g);
        }
    }
    let mut rest: Vec<_> = active.into_values().collect();
    rest.sort_by(|a, b| a.1.total_cmp(&b.1));
    for (ring, b, t, g) in rest {
        walls += emit(out, &ring, b, t, g);
    }
    walls
}

#[allow(clippy::too_many_arguments)]
pub(super) fn build(
    faces: impl Iterator<Item = Face>, ceilings: &[Face], solid: &[Face], base: f64, origin: Point,
    terrain: &Fallback, water: &[&WaterQuad], out: &mut Vec<u8>, bounds: [f64; 4], clip: [f64; 4],
    freeway: bool, lanes: Option<&Lanes>,
) -> [usize; 2] {
    let roof_colour = if freeway { ROAD } else { ROOF };
    let base_colour = if freeway { WALL } else { BASE };
    // A roof plane that a lane runs on (at its own height) is a road deck.
    let on_lane = |face: &Face| {
        let c: Point = std::array::from_fn(|i| (face[0][i] + face[1][i] + face[2][i]) / 3.0);
        lanes.and_then(|lanes| lanes.at(c[0], c[1])).is_some_and(|e| (e - c[2]).abs() <= 1.0)
    };
    let faces: Vec<Face> = faces.collect();
    let faces = if detail_tier() >= 2 && !freeway { smooth_outline(faces) } else { faces };
    let mut planes: BTreeMap<Key, (Edges, f64, f64)> = BTreeMap::new();
    let mut exterior = Edges::new();
    let mut seen = HashSet::new();
    let mut decks = Vec::new();
    for face @ [[ax,ay,az], [bx,by,bz], [cx,cy,cz]] in faces {
        let mut corners = face.map(key);
        corners.sort_unstable();
        if !seen.insert(corners) {
            continue;
        }
        let ab = [bx-ax,by-ay,bz-az];
        let ac = [cx-ax,cy-ay,cz-az];
        let area = ab[0]*ac[1] - ab[1]*ac[0];
        if area < 0.004 {
            continue;
        }
        decks.push(face);
        let dx = (ab[2]*ac[1] - ab[1]*ac[2]) / area;
        let dy = (ab[0]*ac[2] - ab[2]*ac[0]) / area;
        let z = az + dx * (origin[0] - ax) + dy * (origin[1] - ay);
        let plane = [(dx * 512.0).round() as i64, (dy * 512.0).round() as i64, (z * 16.0).round() as i64];
        let (edges, road, total) = planes.entry(plane).or_default();
        *total += area;
        if on_lane(&face) {
            *road += area;
        }
        for (a,b) in [(face[0],face[1]),(face[1],face[2]),(face[2],face[0])] {
            insert_edge(edges,a,b);
            insert_edge(&mut exterior,a,b);
        }
    }
    let roofs = planes.into_values().map(|(edges, road, total)| {
        let colour = if road >= 0.5 * total { ROAD } else { roof_colour };
        deck(edges, out, bounds, clip, colour)
    }).sum();
    let mut exterior: Vec<_> = contour(exterior).collect();
    if detail_tier() >= 2 && !freeway {
        // After smoothing, runs of collinear edges are one wall.
        exterior = chains(&exterior, false).into_iter().flat_map(|chain| {
            let keep = keep_chain(&chain, 0.003);
            let kept: Vec<Point> = chain.iter().zip(&keep).filter(|(_, k)| **k).map(|(p, _)| *p).collect();
            kept.windows(2).map(|w| (w[0], w[1])).collect::<Vec<_>>()
        }).collect();
    }
    let mut under: BTreeMap<_, Vec<(Point, Point)>> = BTreeMap::new();
    let xy = |p: Point| { let k = key(p); [k[0],k[1]] };
    for &(mut a, mut b) in &exterior {
        if xy(a) > xy(b) {
            std::mem::swap(&mut a,&mut b);
        }
        under.entry((xy(a),xy(b))).or_default().push((a,b));
    }
    let foot = |[x,y,_]: Point| {
        if water.iter().any(|q| q.covers(x,y) && f64::from(q.z) > base - 0.25) {
            return base;
        }
        terrain.sample(x,y).0.map_or(base, |z| base.min(f64::from(z).max(base - 1.8) - 0.12))
    };
    // Undersides high enough to walk or drive under: canopies, arcade and
    // overhang soffits, balcony slabs and deck bottoms.
    let soffits: Vec<Face> = ceilings.iter().copied()
        .filter(|f| f.iter().map(|p| p[2]).fold(f64::INFINITY, f64::min) >= base + 1.0).collect();
    let soffits = if detail_tier() >= 2 && !freeway { smooth_outline(soffits) } else { soffits };
    let soffit_probe = Probe::new(&soffits);
    let roof_probe = Probe::new(&decks);
    let source_walls = Walls::new(solid);
    let detail = detail_tier();
    let undersides = Probe::new(ceilings);
    // The highest same-level lane under the piece p0→p1 that the source keeps
    // open, and where the wall has to stop above it.
    let lane_opening = |p0: Point, p1: Point, inward: [f64; 2]| -> Option<f64> {
        let lanes = lanes?;
        let m = lerp(p0, p1, 0.5);
        let mut lane: Option<f64> = None;
        for k in 0..=4 {
            let q = lerp(p0, p1, k as f64 / 4.0);
            for off in [-0.3, 0.0, 0.3] {
                if let Some(e) = lanes.at(q[0] + inward[0] * off, q[1] + inward[1] * off) {
                    if e >= base - 1.5 && e <= base + 3.0 && e + LANE_CLEARANCE < q[2] - 0.05 {
                        lane = Some(lane.map_or(e, |l: f64| l.max(e)));
                    }
                }
            }
        }
        let e = lane?;
        let across = |d: f64| [m[0] + inward[0] * d, m[1] + inward[1] * d];
        // A source wall standing across the lane is kept as it is.
        if source_walls.crosses(across(-0.6), across(0.6), e + 1.2) {
            return None;
        }
        // The wall stops at the source's own header or soffit over the lane.
        let q = across(0.35);
        let mut under = undersides.lowest_above(q[0], q[1], e + LANE_CLEARANCE - 0.25).unwrap_or(m[2]);
        let mut z = e + LANE_CLEARANCE;
        while z < under {
            if source_walls.crosses(across(-0.6), across(0.6), z) {
                under = z;
                break;
            }
            z += 0.25;
        }
        Some(under.max(e + LANE_CLEARANCE).min(m[2]))
    };
    // An edge piece of a road deck high over the ground: the lane continues
    // just inside the edge at the roof's own height.
    let deck_edge = |p0: Point, p1: Point, inward: [f64; 2]| -> bool {
        let Some(lanes) = lanes else { return false };
        let m = lerp(p0, p1, 0.5);
        if m[2] - foot(m) < DECK_CLEAR {
            return false;
        }
        [0.6, 1.5, 3.0].iter().any(|&d| lanes.at(m[0] + inward[0] * d, m[1] + inward[1] * d)
            .is_some_and(|e| (e - m[2]).abs() <= 1.2))
    };
    let mut drops = Drops { bins: HashMap::new() };
    let mut walls = 0;
    for (a,b) in exterior {
        let length = (a[0]-b[0]).hypot(a[1]-b[1]);
        if length < 0.05 {
            continue;
        }
        let (start,end) = (xy(a),xy(b));
        let neighbors = &under[&(start.min(end),start.max(end))];
        let below = neighbors.iter().copied()
            .map(|(c,d)| if start < end { (c,d) } else { (d,c) })
            .filter(|(c,d)| c[2] < a[2] - 0.025 && d[2] < b[2] - 0.025)
            .max_by(|(c,_),(d,_)| c[2].total_cmp(&d[2]));
        if let Some((c,d)) = below {
            walls += wall(out, a, b, c[2], d[2], WALL, bounds, clip);
            continue;
        }
        let inward = [-(b[1]-a[1]) / length, (b[0]-a[0]) / length];
        let pieces = runs_by(a, b, |p0, p1| {
            let m = lerp(p0, p1, 0.5);
            let probe = |d: f64| soffit_probe.highest_below(m[0] + inward[0] * d, m[1] + inward[1] * d, m[2] - 0.05);
            match (probe(0.35), probe(0.9)) {
                (Some(z1), Some(z2)) if (z1 - z2).abs() < 0.35 && z1.min(z2) >= foot(m) + SOFFIT_CLEARANCE => {
                    // A real overhang has no source wall under its edge; an
                    // enclosed hall or room ceiling does.
                    let ceiling = z1.min(z2);
                    let street = (foot(m) + 2.0).min(ceiling - 0.4);
                    let from = [m[0] - inward[0] * 0.3, m[1] - inward[1] * 0.3];
                    let to = [m[0] + inward[0] * FACADE_SETBACK, m[1] + inward[1] * FACADE_SETBACK];
                    if source_walls.crosses(from, to, street) {
                        Under::Ground
                    } else {
                        Under::Soffit((z1.max(z2) * 64.0).round() as i64)
                    }
                }
                _ if freeway => Under::Ground,
                _ => match lane_opening(p0, p1, inward) {
                    Some(z) => Under::Lane((z * 64.0).round() as i64),
                    None => Under::Ground,
                },
            }
        }, |x, y| match (x, y) {
            (Under::Soffit(p), Under::Soffit(q)) | (Under::Lane(p), Under::Lane(q)) => (p - q).abs() <= HEADER_TOLERANCE,
            _ => x == y,
        });
        for (p0, p1, class) in pieces {
            match class {
                Under::Soffit(z) | Under::Lane(z) => {
                    let z = z as f64 / 64.0;
                    // A fascia that another wall already covers within a few
                    // centimetres would z-fight with it.
                    if !drops.covers_within(p0, p1, z, p0[2].min(p1[2]), 0.04) {
                        walls += wall(out, p0, p1, z, z, WALL, bounds, clip);
                        drops.add(p0, p1, z);
                    }
                }
                Under::Ground if deck_edge(p0, p1, inward) => {
                    walls += wall(out, p0, p1, p0[2] - DECK_FASCIA, p1[2] - DECK_FASCIA, WALL, bounds, clip);
                }
                Under::Ground if freeway => {
                    walls += wall(out, p0, p1, (p0[2] - 1.35).max(base - 0.05), (p1[2] - 1.35).max(base - 0.05), base_colour, bounds, clip);
                }
                Under::Ground if detail >= 1 && !freeway => {
                    let (za, zb) = (foot(p0), foot(p1));
                    let m = lerp(p0, p1, 0.5);
                    let street = za.max(zb) + 2.0;
                    let upper = street + 3.2;
                    let recess = match (inset_at(&source_walls, m, inward, street, 3.0), inset_at(&source_walls, m, inward, upper.min(m[2] - 0.3), 3.0)) {
                        (Some(low), Some(high)) if low - high >= 0.35 && low - high <= 2.5 && upper < m[2] - 0.3 => Some((low, high)),
                        _ => None,
                    };
                    match recess {
                        Some((low, high)) => {
                            // Upper façade on the roof edge down to the head of
                            // the recess; the shopfront set back behind it.
                            let head = recess_head(&source_walls, &undersides, m, inward, street, upper);
                            walls += wall(out, p0, p1, head, head, WALL, bounds, clip);
                            let shift = [inward[0] * low, inward[1] * low];
                            let q0 = [p0[0] + shift[0], p0[1] + shift[1], head];
                            let q1 = [p1[0] + shift[0], p1[1] + shift[1], head];
                            walls += band(out, [p0[0], p0[1], head], [p1[0], p1[1], head], shift, WALL, bounds, clip);
                            walls += wall(out, q0, q1, za, zb, base_colour, bounds, clip);
                            let _ = high;
                        }
                        None => {
                            if !drops.covers_within(p0, p1, za.max(zb), p0[2].min(p1[2]), 0.04) {
                                walls += wall(out, p0, p1, za, zb, base_colour, bounds, clip);
                                drops.add(p0, p1, za.max(zb));
                            }
                        }
                    }
                }
                Under::Ground => {
                    let (za, zb) = (foot(p0), foot(p1));
                    if !drops.covers_within(p0, p1, za.max(zb), p0[2].min(p1[2]), 0.04) {
                        walls += wall(out, p0, p1, za, zb, base_colour, bounds, clip);
                        drops.add(p0, p1, za.max(zb));
                    }
                }
            }
        }
    }
    if soffits.is_empty() {
        if detail >= 2 {
            let roof_top = main_roof_top(&decks);
            walls += rooftop_frames(out, solid, roof_top, bounds, clip);
        }
        return [roofs, walls];
    }
    // The inner edge of a soffit is the set-back façade behind an arcade,
    // canopy or overhang: a wall from the soffit down to the ground.
    let mut edges = Edges::new();
    for f in &soffits {
        for (a,b) in [(f[0],f[1]),(f[1],f[2]),(f[2],f[0])] {
            insert_edge(&mut edges, a, b);
        }
    }
    for (c, d) in contour(edges) {
        let length = (c[0]-d[0]).hypot(c[1]-d[1]);
        if length < 0.05 {
            continue;
        }
        let outward = [-(d[1]-c[1]) / length, (d[0]-c[0]) / length];
        let pieces = runs(c, d, |p0, p1| {
            let m = lerp(p0, p1, 0.5);
            let q = [m[0] + outward[0] * 0.3, m[1] + outward[1] * 0.3];
            let inside = roof_probe.heights(q[0], q[1]).any(|z| z > m[2] + 0.3);
            let street = (foot(m) + 2.0).min(m[2] - 0.4);
            let across = |d: f64| [m[0] + outward[0] * d, m[1] + outward[1] * d];
            inside && m[2] >= foot(m) + SOFFIT_CLEARANCE && !drops.covers(p0, p1, foot(m), m[2])
                && source_walls.crosses(across(-FACADE_SETBACK), across(0.6), street)
                && lane_opening(p0, p1, [-outward[0], -outward[1]]).is_none()
        });
        for (p0, p1, inner) in pieces {
            if inner {
                walls += wall(out, p0, p1, foot(p0), foot(p1), base_colour, bounds, clip);
            }
        }
    }
    let top = soffits.iter().flatten().map(|p| p[2]).fold(f64::NEG_INFINITY, f64::max);
    walls += supports(out, solid, &soffit_probe, &roof_probe, top, base, &foot, bounds, clip);
    if detail >= 2 {
        let roof_top = main_roof_top(&decks);
        walls += rooftop_frames(out, solid, roof_top, bounds, clip);
    }
    [roofs,walls]
}


#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reconstructed_deck_keeps_courtyard_open() {
        let mut edges = Edges::new();
        let border = [[0.0,0.0,9.0], [10.0,0.0,9.0], [10.0,10.0,9.0], [0.0,10.0,9.0]];
        let courtyard = [[3.0,3.0,9.0], [3.0,7.0,9.0], [7.0,7.0,9.0], [7.0,3.0,9.0]];
        for ring in [border, courtyard] {
            for i in 0..ring.len() {
                insert_edge(&mut edges, ring[i], ring[(i+1) % ring.len()]);
            }
        }
        let mut bytes = Vec::new();
        let bounds = [0.0,0.0,10.0,10.0];
        let triangles = deck(edges, &mut bytes, bounds, bounds, ROOF);
        assert_eq!(bytes.len(), triangles * 48);
        let area: f32 = bytes.chunks_exact(48).map(|face| {
            let xy = |i| f32::from_le_bytes(face[i..i+4].try_into().unwrap());
            let a = [xy(0),xy(4)];
            let b = [xy(16),xy(20)];
            let c = [xy(32),xy(36)];
            ((b[0]-a[0])*(c[1]-a[1]) - (b[1]-a[1])*(c[0]-a[0])).abs() * 0.5
        }).sum();
        assert!((area - 84.0).abs() < 0.001);
    }
}
