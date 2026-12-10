//! Source traffic lanes keep streets continuous through missing or
//! misclassified terrain. The ground renderer still owns colour and shadows.
//! Street detail (curb edge, centre line, lane dividers) is procedural and
//! comes only from the source lane graph: link lane counts, recorded lane
//! widths, offsets and medians. No game textures are sampled.

use super::grid;
use crate::Result;
use serde::Deserialize;
use std::collections::{HashMap, HashSet};
use std::fs::File;
use std::io::BufReader;

const PATHS: &str = "source/map-inputs/leonida-map/world-data/paths/levels/regions.json";
const SHOULDER: f32 = 0.38;
/// Half width of a painted line; real US lane lines are 0.10-0.15 m wide.
const LINE_HALF: f32 = 0.14;
/// Broken lane lines: 3 m painted, 6 m gap (the US 10/30 ft pattern, rounded).
const DASH: f32 = 3.0;
const DASH_CYCLE: f32 = 9.0;
/// Markings only render at street-level resolution.
const MARK_MAX_STEP: f32 = 1.0;

#[derive(Deserialize)]
struct PathFile {
    regions: Vec<Region>,
}

#[derive(Deserialize)]
struct Region {
    nodes: Vec<Node>,
    links: Vec<Link>,
}

#[derive(Deserialize)]
struct Node {
    address: [u32; 2],
    p: [Option<f32>; 3],
    kind_name: String,
    #[serde(default)]
    road_class_name: String,
    flag_names: Vec<String>,
}

impl Node {
    fn parking_access(&self) -> bool {
        self.road_class_name == "CarPark" || self.flag_names.iter().any(|flag| flag == "NoThroughGps")
    }

    fn vehicle_position(&self) -> Option<[f32; 3]> {
        let excluded = ["WaterNode", "AirportTaxi", "AirportRunway", "InTunnel"];
        if !self.kind_name.starts_with("OnRoad")
            || self.flag_names.iter().any(|name| excluded.contains(&name.as_str()))
        {
            return None;
        }
        let position = [self.p[0]?, self.p[1]?, self.p[2]?];
        position.into_iter().all(f32::is_finite).then_some(position)
    }
}

#[derive(Deserialize)]
struct Link {
    from: [u32; 2],
    to: [u32; 2],
    // Per-lane width and, where present, the width of the traffic island.
    lane_width: f32,
    central_reservation_width: f32,
    offset_m: f32,
    lanes_from: u8,
    lanes_to: u8,
}

#[derive(Clone, Copy, Default)]
pub struct RoadPixel {
    pub road: u8,
    pub shoulder: u8,
    pub elevation: f32,
    pub parking_access: bool,
    /// Coverage of white lane-divider paint.
    pub white: u8,
    /// Coverage of yellow centre-line paint.
    pub yellow: u8,
}

impl RoadPixel {
    pub fn at_ground(self, height: f32) -> bool {
        self.shoulder > 0 && (!height.is_finite() || (self.elevation - height).abs() < 1.85)
    }
}

#[derive(Clone, Copy)]
struct Mark {
    /// Signed distance from the strip centre along the link's left normal.
    offset: f32,
    yellow: bool,
    dashed: bool,
}

struct Strip {
    a: [f32; 3],
    b: [f32; 3],
    radius: [f32; 3],
    parking_access: bool,
    marks: Vec<Mark>,
    /// Unpainted length at each end where the link meets a junction or ends.
    trim: [f32; 2],
    dash_origin: f32,
    dash_direction: f32,
}

#[derive(Clone, Copy)]
struct Junction {
    position: [f32; 3],
    radius: f32,
}

pub struct Roads {
    strips: Vec<Strip>,
    by_tile: HashMap<(u32, u32), Vec<usize>>,
    junctions: HashMap<(u32, u32), Vec<Junction>>,
}

/// Measure each uninterrupted chain once. Links may face either direction
/// in the archive, but a dashed line keeps the same phase across their joins.
fn dash_stations(links: &[(&Link, [f32; 3], [f32; 3])], adjacency: &HashMap<[u32; 2], Vec<usize>>) -> Vec<[f32; 2]> {
    let mut stations = vec![[0.0, 0.0]; links.len()];
    let mut walk = |mut i: usize, mut node: [u32; 2]| {
        let mut distance = 0.0;
        while stations[i][1] == 0.0 {
            let (link,a,b) = links[i];
            let length = (b[0]-a[0]).hypot(b[1]-a[1]);
            let forward = node == link.from;
            stations[i] = if forward { [distance, 1.0] } else { [distance + length, -1.0] };
            distance += length;
            node = if forward { link.to } else { link.from };
            let arms = &adjacency[&node];
            if arms.len() != 2 {
                break;
            }
            i = if arms[0] == i { arms[1] } else { arms[0] };
        }
    };
    // Start at access points, intersections and endpoints. A second pass
    // supplies a deterministic start for closed loops.
    for (i, &(link,_,_)) in links.iter().enumerate() {
        if adjacency[&link.from].len() != 2 {
            walk(i, link.from);
        }
        if adjacency[&link.to].len() != 2 {
            walk(i, link.to);
        }
    }
    for (i, &(link,_,_)) in links.iter().enumerate() {
        walk(i, link.from);
    }
    stations
}

/// Lane lines across one carriageway of `lanes` lanes centred on zero.
/// `from` lanes sit on the positive (left-normal) side of a two-way link.
fn lane_marks(lanes_from: u8, lanes_to: u8, lane: f32, two_way: bool) -> Vec<Mark> {
    let total = u16::from(lanes_from) + u16::from(lanes_to);
    let half = f32::from(total) * lane * 0.5;
    (1..total).map(|k| {
        let centre = two_way && k == u16::from(lanes_to);
        Mark { offset: -half + f32::from(k) * lane, yellow: centre, dashed: !centre }
    }).collect()
}

fn carriageways(link: &Link) -> [(f32, f32); 2] {
    let lane = link.lane_width.clamp(2.2, 6.0);
    let (left, right) = (f32::from(link.lanes_from) * lane, f32::from(link.lanes_to) * lane);
    let median = link.central_reservation_width.clamp(0.0, 12.0);
    let offset = link.offset_m.clamp(-8.0, 8.0);
    if median >= 1.2 && left > 0.0 && right > 0.0 {
        [(left, offset + (median + left) * 0.5), (right, offset - (median + right) * 0.5)]
    } else {
        [(left + right, offset), (0.0, 0.0)]
    }
}

fn offset_xy(a: [f32; 3], b: [f32; 3], node: [f32; 3], offset: f32) -> [f32; 3] {
    let (dx, dy) = (b[0] - a[0], b[1] - a[1]);
    let inv = dx.hypot(dy).recip();
    [node[0] - dy * inv * offset, node[1] + dx * inv * offset, node[2]]
}

impl Roads {
    pub fn load() -> Result<Self> {
        let file: PathFile = serde_json::from_reader(BufReader::new(File::open(PATHS)?))?;
        let nodes: HashMap<_, _> = file.regions.iter().flat_map(|region| &region.nodes)
            .filter_map(|node| node.vehicle_position().map(|p| (node.address, (p, node.parking_access())))).collect();
        let mut seen = HashSet::new();
        let mut links = Vec::new();
        let mut adjacency: HashMap<[u32; 2], Vec<usize>> = HashMap::new();
        for link in file.regions.iter().flat_map(|region| &region.links) {
            let Some(&(a, _)) = nodes.get(&link.from) else { continue };
            let Some(&(b, _)) = nodes.get(&link.to) else { continue };
            let key = (link.from.min(link.to), link.from.max(link.to));
            let lanes = u16::from(link.lanes_from) + u16::from(link.lanes_to);
            if lanes == 0 || !seen.insert(key) {
                continue;
            }
            if (b[0] - a[0]).hypot(b[1] - a[1]) < 0.1 {
                continue;
            }
            adjacency.entry(link.from).or_default().push(links.len());
            adjacency.entry(link.to).or_default().push(links.len());
            links.push((link, a, b));
        }
        let stations = dash_stations(&links, &adjacency);
        let mut junctions: HashMap<_, Vec<_>> = HashMap::new();
        for (&node, arms) in &adjacency {
            if arms.len() < 3 || nodes[&node].1 {
                continue;
            }
            let radius = arms.iter().map(|&i| {
                let link = links[i].0;
                (f32::from(link.lanes_from) + f32::from(link.lanes_to)) * link.lane_width * 0.5
            }).fold(0.0_f32, f32::max).clamp(3.0, 12.0) + 1.2;
            let p = nodes[&node].0;
            let m = radius + 2.0;
            for xy in grid::tiles_touching([p[0]-m,p[1]-m,p[0]+m,p[1]+m].map(f64::from)) {
                junctions.entry(xy).or_default().push(Junction { position: p, radius });
            }
        }
        let mut strips = Vec::new();
        let mut marked = 0usize;
        let mut lot_strips = 0;
        for (i, (&(link, a, b), [dash_origin, dash_direction])) in links.iter().zip(stations).enumerate() {
            let lane = link.lane_width.clamp(2.2, 6.0);
            let lanes = u16::from(link.lanes_from) + u16::from(link.lanes_to);
            let half_road = f32::from(lanes) * lane * 0.5;
            let parking_access = nodes[&link.from].1 && nodes[&link.to].1;
            // Lines stop short of junctions and dead ends, as painted ones do.
            let trim_for = |node: [u32; 2]| if adjacency[&node].len() == 2 { 0.0 } else { half_road + 1.5 };
            let trim = [trim_for(link.from), trim_for(link.to)];
            let lanes = carriageways(link);
            let divided = lanes[1].0 > 0.0;
            for (side, (width, offset)) in lanes.into_iter().enumerate().filter(|(_, (w,_))| *w > 0.0) {
                let join = |pos, node| -> ([f32; 3], f32) {
                    let center = offset_xy(a, b, pos, offset);
                    let arms = &adjacency[&node];
                    if arms.len() != 2 {
                        return (center, width);
                    }
                    let other = if arms[0] == i { arms[1] } else { arms[0] };
                    let (adjacent, c, d) = links[other];
                    let sides = carriageways(adjacent);
                    let lot = nodes[&adjacent.from].1 && nodes[&adjacent.to].1;
                    if (sides[1].0 > 0.0) != divided || lot != parking_access {
                        return (center, width);
                    }
                    // The source can store successive links in opposite
                    // directions. Match the physical side of the median.
                    let reverses = (link.from == node) == (adjacent.from == node);
                    let other_side = if divided && reverses { 1 - side } else { side };
                    let (other_width, adjust) = sides[other_side];
                    let point = offset_xy(c, d, pos, adjust);
                    if (point[0]-center[0]).hypot(point[1]-center[1]) > 4.0 {
                        return (center, width);
                    }
                    ([(point[0]+center[0])*0.5, (point[1]+center[1])*0.5, pos[2]], (width+other_width)*0.5)
                };
                let (from, start_width) = join(a, link.from);
                let (to, end_width) = join(b, link.to);
                if (to[0]-from[0]).hypot(to[1]-from[1]) < 0.1 {
                    continue;
                }
                let marks = if parking_access { Vec::new() }
                    else if !divided { lane_marks(link.lanes_from, link.lanes_to, lane, link.lanes_from > 0 && link.lanes_to > 0) }
                    else if side == 0 { lane_marks(link.lanes_from, 0, lane, false) }
                    else { lane_marks(0, link.lanes_to, lane, false) };
                marked += usize::from(!marks.is_empty());
                lot_strips += usize::from(parking_access);
                strips.push(Strip { a: from, b: to, radius: [start_width*0.5, width*0.5, end_width*0.5],
                    parking_access, marks, trim, dash_origin, dash_direction });
            }
        }
        let mut by_tile: HashMap<_, Vec<_>> = HashMap::new();
        for (i, strip) in strips.iter().enumerate() {
            let bounds = strip.bounds(1.0);
            for xy in grid::tiles_touching(bounds.map(f64::from)) {
                by_tile.entry(xy).or_default().push(i);
            }
        }
        println!("map3d roads: {} strips from source links, {marked} marked and {lot_strips} parking/access", strips.len());
        Ok(Self { strips, by_tile, junctions })
    }

    pub fn tile(&self, west: f64, north: f64, side: usize, step: f64) -> Vec<RoadPixel> {
        let bounds = [west, north - side as f64 * step, west + side as f64 * step, north];
        let mut ids: Vec<usize> = grid::tiles_touching(bounds).flat_map(|xy| {
            self.by_tile.get(&xy).into_iter().flatten().copied()
        }).collect();
        if ids.is_empty() {
            return Vec::new();
        }
        ids.sort_unstable();
        ids.dedup();
        let mut pixels = self.raster(west, north, side, side, step, ids.into_iter().map(|i| &self.strips[i]));
        for junction in grid::tiles_touching(bounds).flat_map(|xy| self.junctions.get(&xy).into_iter().flatten()) {
            junction.clear_markings(west as f32, north as f32, step as f32, side, &mut pixels);
        }
        pixels
    }

    pub fn overview(&self, west: f64, north: f64, width: usize, height: usize, step: f64) -> Vec<RoadPixel> {
        self.raster(west, north, width, height, step, self.strips.iter())
    }

    fn raster<'a>(
        &self, west: f64, north: f64, width: usize, height: usize, step: f64,
        strips: impl Iterator<Item = &'a Strip>,
    ) -> Vec<RoadPixel> {
        let mut pixels = vec![RoadPixel::default(); width * height];
        let (west, north, step) = (west as f32, north as f32, step as f32);
        let filter = step * 0.5;
        let paint_lines = step <= MARK_MAX_STEP;
        for strip in strips {
            let [w, s, e, n] = strip.bounds(filter);
            let x0 = (((w - west) / step - 0.5).floor() as i32).clamp(0, width as i32);
            let x1 = (((e - west) / step + 0.5).ceil() as i32).clamp(0, width as i32);
            let y0 = (((north - n) / step - 0.5).floor() as i32).clamp(0, height as i32);
            let y1 = (((north - s) / step + 0.5).ceil() as i32).clamp(0, height as i32);
            let [ax, ay, az] = strip.a;
            let [bx, by, bz] = strip.b;
            let (dx, dy) = (bx - ax, by - ay);
            let inv_len = (dx * dx + dy * dy).recip();
            let length = (dx * dx + dy * dy).sqrt();
            let outer = strip.radius.into_iter().fold(0.0_f32, f32::max) + SHOULDER + filter;
            let outer_squared = outer * outer;
            for y in y0..y1 {
                let py = north - (y as f32 + 0.5) * step - ay;
                for x in x0..x1 {
                    let px = west + (x as f32 + 0.5) * step - ax;
                    let along = (px * dx + py * dy) * inv_len;
                    let t = along.clamp(0.0, 1.0);
                    let (qx, qy) = (px - dx * t, py - dy * t);
                    let distance_squared = qx * qx + qy * qy;
                    if distance_squared > outer_squared {
                        continue;
                    }
                    let distance = distance_squared.sqrt();
                    let coverage = |r: f32, d: f32| (((r + filter - d) / step).clamp(0.0, 1.0) * 255.0).round() as u8;
                    let taper = (length * 0.5).min(6.0);
                    let start = (1.0 - t * length / taper).max(0.0);
                    let end = (1.0 - (1.0 - t) * length / taper).max(0.0);
                    let [a, center, b] = strip.radius;
                    let radius = center + (a-center) * start + (b-center) * end;
                    let road = coverage(radius, distance);
                    let shoulder = coverage(radius + SHOULDER, distance);
                    let h = az + (bz - az) * t;
                    let p = &mut pixels[y as usize * width + x as usize];
                    let grade = (h - p.elevation).abs() <= 1.6;
                    let prefer_public = grade && p.parking_access && !strip.parking_access && road > 128;
                    let prefer_coverage = (road, shoulder) > (p.road, p.shoulder)
                        || (road, shoulder) == (p.road, p.shoulder) && h > p.elevation;
                    let keep_public = grade && !p.parking_access && strip.parking_access && p.road > 128;
                    if prefer_public || (prefer_coverage && !keep_public) {
                        if (h - p.elevation).abs() > 1.0 {
                            p.white = 0;
                            p.yellow = 0;
                        }
                        p.road = road;
                        p.shoulder = shoulder;
                        p.elevation = h;
                        p.parking_access = strip.parking_access;
                    }
                    // Lane paint, only on this strip's straight body and only
                    // where it shares the surface that owns the pixel.
                    if !paint_lines || strip.marks.is_empty() || road < 255 || (h - p.elevation).abs() > 1.0 {
                        continue;
                    }
                    let s = along * length;
                    if s < strip.trim[0] || s > length - strip.trim[1] {
                        continue;
                    }
                    let lateral = (dx * py - dy * px) / length;
                    for mark in &strip.marks {
                        let cross = coverage(LINE_HALF, (lateral - mark.offset).abs());
                        let paint = if mark.dashed {
                            let phase = (strip.dash_origin + strip.dash_direction * s - DASH * 0.5 + DASH_CYCLE * 0.5)
                                .rem_euclid(DASH_CYCLE) - DASH_CYCLE * 0.5;
                            cross.min(coverage(DASH * 0.5, phase.abs()))
                        } else {
                            cross
                        };
                        if mark.yellow {
                            p.yellow = p.yellow.max(paint);
                        } else {
                            p.white = p.white.max(paint);
                        }
                    }
                }
            }
        }
        pixels
    }
}

/// A paved carriageway as scenery clearance sees it: centreline ends with
/// their surface heights, and half widths at the start, middle and end.
#[derive(Clone, Copy, Debug)]
pub struct Lane {
    pub a: [f32; 3],
    pub b: [f32; 3],
    pub radius: [f32; 3],
}

impl Lane {
    /// Horizontal distance from a point to the outside of the shoulder
    /// (negative on the road) and the road surface height beside it. The
    /// width tapers exactly as the ground raster paints it.
    pub fn edge(&self, x: f32, y: f32) -> (f32, f32) {
        let [ax, ay, az] = self.a;
        let [bx, by, bz] = self.b;
        let (dx, dy) = (bx - ax, by - ay);
        let length = dx.hypot(dy).max(1e-3);
        let (px, py) = (x - ax, y - ay);
        let t = ((px * dx + py * dy) / (length * length)).clamp(0.0, 1.0);
        let distance = (px - dx * t).hypot(py - dy * t);
        let taper = (length * 0.5).min(6.0);
        let start = (1.0 - t * length / taper).max(0.0);
        let end = (1.0 - (1.0 - t) * length / taper).max(0.0);
        let [r0, rc, r1] = self.radius;
        let radius = rc + (r0 - rc) * start + (r1 - rc) * end;
        (distance - radius - SHOULDER, az + (bz - az) * t)
    }
}

impl Roads {
    /// Every carriageway whose shoulder comes within `bounds` (W, S, E, N).
    pub fn lanes(&self, bounds: [f64; 4]) -> Vec<Lane> {
        let mut ids: Vec<usize> = grid::tiles_touching(bounds)
            .flat_map(|xy| self.by_tile.get(&xy).into_iter().flatten().copied()).collect();
        ids.sort_unstable();
        ids.dedup();
        ids.into_iter().map(|i| &self.strips[i]).filter(|strip| {
            let [w, s, e, n] = strip.bounds(0.0).map(f64::from);
            e >= bounds[0] && w <= bounds[2] && n >= bounds[1] && s <= bounds[3]
        }).map(|strip| Lane { a: strip.a, b: strip.b, radius: strip.radius }).collect()
    }
}

impl Junction {
    fn clear_markings(self, west: f32, north: f32, step: f32, side: usize, pixels: &mut [RoadPixel]) {
        let [x, y, z] = self.position;
        let cx = (x - west) / step - 0.5;
        let cy = (north - y) / step - 0.5;
        let r = self.radius / step;
        let span = |c: f32| (c - r).floor().max(0.0) as usize..((c + r).ceil() as usize).min(side);
        for py in span(cy) {
            for px in span(cx) {
                let p = &mut pixels[py * side + px];
                if p.white == 0 && p.yellow == 0 || (p.elevation - z).abs() > 1.6 {
                    continue;
                }
                if (px as f32 - cx).hypot(py as f32 - cy) < r {
                    p.white = 0;
                    p.yellow = 0;
                }
            }
        }
    }
}

impl Strip {
    fn bounds(&self, border: f32) -> [f32; 4] {
        let r = self.radius.into_iter().fold(0.0_f32, f32::max) + SHOULDER + border;
        [
            self.a[0].min(self.b[0]) - r,
            self.a[1].min(self.b[1]) - r,
            self.a[0].max(self.b[0]) + r,
            self.a[1].max(self.b[1]) + r,
        ]
    }
}

#[cfg(test)]
mod tests {
    use super::{dash_stations, lane_marks, Link};
    use std::collections::HashMap;

    #[test]
    fn paint_stations_continue_over_reversed_links() {
        let link = |from, to| Link {
            from, to, lane_width: 3.5, central_reservation_width: 0.0,
            offset_m: 0.0, lanes_from: 2, lanes_to: 1,
        };
        let a = [0,0];
        let b = [0,1];
        let c = [0,2];
        let ab = link(a,b);
        let cb = link(c,b);
        let links = [(&ab,[0.0,0.0,0.0],[11.0,0.0,0.0]), (&cb,[18.0,0.0,0.0],[11.0,0.0,0.0])];
        let adjacency = HashMap::from([(a,vec![0]),(b,vec![0,1]),(c,vec![1])]);
        assert_eq!(dash_stations(&links, &adjacency), [[0.0,1.0],[18.0,-1.0]]);
    }

    #[test]
    fn two_way_centre_line_sits_between_directions() {
        // 2 lanes "from" on the left, 1 lane "to" on the right, 3.5 m lanes.
        let marks = lane_marks(2, 1, 3.5, true);
        assert_eq!(marks.len(), 2);
        let centre: Vec<_> = marks.iter().filter(|m| m.yellow).collect();
        assert_eq!(centre.len(), 1);
        assert!((centre[0].offset - (-5.25 + 3.5)).abs() < 1e-5);
        assert!(!centre[0].dashed);
        assert!(marks.iter().filter(|m| !m.yellow).all(|m| m.dashed));
        assert!(lane_marks(1, 0, 3.5, false).is_empty());
    }
}
