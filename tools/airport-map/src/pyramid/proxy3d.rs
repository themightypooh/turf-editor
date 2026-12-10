//! Rebuild roof decks from the contours measured in the terrain/placement
//! cache. Continuous planes preserve diagonal streets and sloped roofs.

use super::preview3d::{Face, Point, append_face};
use super::render::Fallback;
use super::water::WaterQuad;
use std::collections::{BTreeMap, HashSet};

const ROOF: [u8; 3] = [218, 218, 211];
const WALL: [u8; 3] = [143, 153, 157];
const BASE: [u8; 3] = [99, 111, 115];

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
        let (y0, y1) = (lo as f64 / 64.0, hi as f64 / 64.0);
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
        let (y0, y1) = (lo as f64 / 64.0, hi as f64 / 64.0);
        let mid = (y0 + y1) * 0.5;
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

pub(super) fn build(
    faces: impl Iterator<Item = Face>, base: f64, origin: Point,
    terrain: &Fallback, water: &[&WaterQuad], out: &mut Vec<u8>, bounds: [f64; 4], clip: [f64; 4],
    freeway: bool,
) -> [usize; 2] {
    let roof_colour = if freeway { [105, 116, 121] } else { ROOF };
    let base_colour = if freeway { [116, 126, 128] } else { BASE };
    let mut planes: BTreeMap<Key, Edges> = BTreeMap::new();
    let mut exterior = Edges::new();
    let mut seen = HashSet::new();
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
        let dx = (ab[2]*ac[1] - ab[1]*ac[2]) / area;
        let dy = (ab[0]*ac[2] - ab[2]*ac[0]) / area;
        let z = az + dx * (origin[0] - ax) + dy * (origin[1] - ay);
        let plane = [(dx * 512.0).round() as i64, (dy * 512.0).round() as i64, (z * 16.0).round() as i64];
        let edges = planes.entry(plane).or_default();
        for (a,b) in [(face[0],face[1]),(face[1],face[2]),(face[2],face[0])] {
            insert_edge(edges,a,b);
            insert_edge(&mut exterior,a,b);
        }
    }
    let roofs = planes.into_values().map(|edges| deck(edges, out, bounds, clip, roof_colour)).sum();
    let exterior: Vec<_> = contour(exterior).collect();
    let mut under: BTreeMap<_, Vec<(Point, Point)>> = BTreeMap::new();
    let xy = |p: Point| { let k = key(p); [k[0],k[1]] };
    for &(mut a, mut b) in &exterior {
        if xy(a) > xy(b) {
            std::mem::swap(&mut a,&mut b);
        }
        under.entry((xy(a),xy(b))).or_default().push((a,b));
    }
    let foot = |[x,y,z]: Point| {
        if freeway {
            return (z - 1.35).max(base - 0.05);
        }
        if water.iter().any(|q| q.covers(x,y) && f64::from(q.z) > base - 0.25) {
            return base;
        }
        terrain.sample(x,y).0.map_or(base, |z| base.min(f64::from(z).max(base - 1.8) - 0.12))
    };
    let mut walls = 0;
    for (a,b) in exterior {
        if (a[0]-b[0]).hypot(a[1]-b[1]) < 0.05 {
            continue;
        }
        let (start,end) = (xy(a),xy(b));
        let neighbors = &under[&(start.min(end),start.max(end))];
        let below = neighbors.iter().copied()
            .map(|(c,d)| if start < end { (c,d) } else { (d,c) })
            .filter(|(c,d)| c[2] < a[2] - 0.025 && d[2] < b[2] - 0.025)
            .max_by(|(c,_),(d,_)| c[2].total_cmp(&d[2]));
        let (za,zb,shade) = below.map_or_else(|| (foot(a),foot(b),base_colour), |(c,d)| (c[2],d[2],WALL));
        let fa = [a[0],a[1],za.min(a[2])];
        let fb = [b[0],b[1],zb.min(b[2])];
        let am = [a[0],a[1],(fa[2]+2.3).min(a[2])];
        let bm = [b[0],b[1],(fb[2]+2.3).min(b[2])];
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
