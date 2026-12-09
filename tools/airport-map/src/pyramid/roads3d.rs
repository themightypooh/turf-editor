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
const SHOULDER: f32 = 0.55;
/// Half width of a painted line; real US lane lines are 0.10-0.15 m wide.
const LINE_HALF: f32 = 0.12;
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
    flag_names: Vec<String>,
}

impl Node {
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
    radius: f32,
    marks: Vec<Mark>,
    /// Unpainted length at each end where the link meets a junction or ends.
    trim: [f32; 2],
}

pub struct Roads {
    strips: Vec<Strip>,
    by_tile: HashMap<(u32, u32), Vec<usize>>,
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

impl Roads {
    pub fn load() -> Result<Self> {
        let file: PathFile = serde_json::from_reader(BufReader::new(File::open(PATHS)?))?;
        let nodes: HashMap<_, _> = file.regions.iter().flat_map(|region| &region.nodes)
            .filter_map(|node| node.vehicle_position().map(|p| (node.address, p))).collect();
        let mut seen = HashSet::new();
        let mut links = Vec::new();
        let mut degree: HashMap<[u32; 2], u32> = HashMap::new();
        for link in file.regions.iter().flat_map(|region| &region.links) {
            let Some(&a) = nodes.get(&link.from) else { continue };
            let Some(&b) = nodes.get(&link.to) else { continue };
            let key = (link.from.min(link.to), link.from.max(link.to));
            let lanes = u16::from(link.lanes_from) + u16::from(link.lanes_to);
            if lanes == 0 || !seen.insert(key) {
                continue;
            }
            if (b[0] - a[0]).hypot(b[1] - a[1]) < 0.1 {
                continue;
            }
            *degree.entry(link.from).or_default() += 1;
            *degree.entry(link.to).or_default() += 1;
            links.push((link, a, b));
        }
        let mut strips = Vec::new();
        let mut marked = 0usize;
        for (link, a, b) in links {
            let (dx, dy) = (b[0] - a[0], b[1] - a[1]);
            let length = dx.hypot(dy);
            let lane = link.lane_width.clamp(2.2, 6.0);
            let normal = [-dy / length, dx / length];
            let lanes = u16::from(link.lanes_from) + u16::from(link.lanes_to);
            let half_road = f32::from(lanes) * lane * 0.5;
            // Lines stop short of junctions and dead ends, as painted ones do.
            let trim_for = |node: [u32; 2]| if degree.get(&node) == Some(&2) { 0.0 } else { half_road + 1.5 };
            let trim = [trim_for(link.from), trim_for(link.to)];
            let mut add = |width: f32, offset: f32, marks: Vec<Mark>| {
                let shifted = |p: [f32; 3]| [p[0] + normal[0] * offset, p[1] + normal[1] * offset, p[2]];
                marked += usize::from(!marks.is_empty());
                strips.push(Strip { a: shifted(a), b: shifted(b), radius: width * 0.5, marks, trim });
            };
            let median = link.central_reservation_width.clamp(0.0, 12.0);
            let offset = link.offset_m.clamp(-8.0, 8.0);
            if median >= 1.2 && link.lanes_from > 0 && link.lanes_to > 0 {
                let left = f32::from(link.lanes_from) * lane;
                let right = f32::from(link.lanes_to) * lane;
                add(left, offset + (median + left) * 0.5, lane_marks(link.lanes_from, 0, lane, false));
                add(right, offset - (median + right) * 0.5, lane_marks(0, link.lanes_to, lane, false));
            } else {
                let two_way = link.lanes_from > 0 && link.lanes_to > 0;
                add(f32::from(lanes) * lane, offset, lane_marks(link.lanes_from, link.lanes_to, lane, two_way));
            }
        }
        let mut by_tile: HashMap<_, Vec<_>> = HashMap::new();
        for (i, strip) in strips.iter().enumerate() {
            let bounds = strip.bounds(1.0);
            for xy in grid::tiles_touching(bounds.map(f64::from)) {
                by_tile.entry(xy).or_default().push(i);
            }
        }
        println!("map3d roads: {} paved strips from source links, {marked} with lane lines", strips.len());
        Ok(Self { strips, by_tile })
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
        self.raster(west, north, side, side, step, ids.into_iter().map(|i| &self.strips[i]))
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
            let outer = strip.radius + SHOULDER + filter;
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
                    let road = coverage(strip.radius, distance);
                    let shoulder = coverage(strip.radius + SHOULDER, distance);
                    let h = az + (bz - az) * t;
                    let p = &mut pixels[y as usize * width + x as usize];
                    if (road, shoulder) > (p.road, p.shoulder)
                        || (road, shoulder) == (p.road, p.shoulder) && h > p.elevation
                    {
                        p.road = road;
                        p.shoulder = shoulder;
                        p.elevation = h;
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
                        if mark.dashed && s.rem_euclid(DASH_CYCLE) >= DASH {
                            continue;
                        }
                        let paint = coverage(LINE_HALF, (lateral - mark.offset).abs());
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

impl Strip {
    fn bounds(&self, border: f32) -> [f32; 4] {
        let r = self.radius + SHOULDER + border;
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
    use super::lane_marks;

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
