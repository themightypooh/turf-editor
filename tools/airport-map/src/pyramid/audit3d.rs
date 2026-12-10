//! Building fidelity audit. Every eligible structure placement is compared
//! with the proxy the island build bakes for it, both in world metres: the
//! placed LOD0 source mesh (Placement::place) against the decoded proxy
//! triangles (proxy3d::build through the same tile vertex encoding).
//!
//!   --map-3d --audit <out-dir> [--region w,s,e,n]... [--dump name-or-id,...]

use super::cache::{self, LAYER_DECAL, LAYER_WATER};
use super::placements::{self, Kind, Placement};
use super::preview3d::{self, Point};
use super::render::Fallback;
use super::roads3d::{RoadPixel, Roads};
use super::water::Quads;
use super::world3d::{self, BOUNDS};
use crate::{Result, invalid};
use rayon::prelude::*;
use std::collections::{BTreeMap, HashMap, HashSet};
use std::fmt::Write as _;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

const CELL: f64 = 0.5;
/// Lane clearance used for the same-elevation road check.
const CLEARANCE: f64 = 2.2;

struct Raster {
    west: f64,
    north: f64,
    w: usize,
    h: usize,
}

impl Raster {
    fn new(b: [f64; 4]) -> Self {
        let west = (b[0] / CELL).floor() * CELL - 2.0;
        let north = (b[3] / CELL).ceil() * CELL + 2.0;
        let w = (((b[2] - west) / CELL).ceil() as usize + 4).max(1);
        let h = (((north - b[1]) / CELL).ceil() as usize + 4).max(1);
        Self { west, north, w, h }
    }

    fn len(&self) -> usize {
        self.w * self.h
    }

    fn centre(&self, i: usize) -> [f64; 2] {
        [self.west + ((i % self.w) as f64 + 0.5) * CELL, self.north - ((i / self.w) as f64 + 0.5) * CELL]
    }

    /// Visit the cells whose centres lie inside the projected triangle with
    /// the interpolated elevation there.
    fn fill(&self, f: [Point; 3], mut visit: impl FnMut(usize, f64)) {
        let [a, b, c] = f;
        let det = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]);
        if det.abs() < 1e-9 {
            return;
        }
        let xs = [a[0], b[0], c[0]];
        let ys = [a[1], b[1], c[1]];
        let lo = |v: [f64; 3]| v.into_iter().fold(f64::INFINITY, f64::min);
        let hi = |v: [f64; 3]| v.into_iter().fold(f64::NEG_INFINITY, f64::max);
        let x0 = (((lo(xs) - self.west) / CELL - 0.5).ceil().max(0.0)) as usize;
        let x1 = (((hi(xs) - self.west) / CELL - 0.5).floor()).min(self.w as f64 - 1.0);
        let y0 = (((self.north - hi(ys)) / CELL - 0.5).ceil().max(0.0)) as usize;
        let y1 = (((self.north - lo(ys)) / CELL - 0.5).floor()).min(self.h as f64 - 1.0);
        if x1 < 0.0 || y1 < 0.0 {
            return;
        }
        for y in y0..=y1 as usize {
            let py = self.north - (y as f64 + 0.5) * CELL;
            for x in x0..=x1 as usize {
                let px = self.west + (x as f64 + 0.5) * CELL;
                let u = ((px - a[0]) * (c[1] - a[1]) - (py - a[1]) * (c[0] - a[0])) / det;
                let v = ((b[0] - a[0]) * (py - a[1]) - (b[1] - a[1]) * (px - a[0])) / det;
                if u >= -1e-9 && v >= -1e-9 && u + v <= 1.0 + 1e-9 {
                    visit(y * self.w + x, a[2] + u * (b[2] - a[2]) + v * (c[2] - a[2]));
                }
            }
        }
    }
}

/// Plan cells that are solid at height h: cells the horizontal cut of the
/// mesh passes through, plus cells it encloses (not reachable from the
/// raster border without crossing the cut). A doorway or lane opening wider
/// than a cell lets the outside in, as it would a car.
fn enclosed(raster: &Raster, faces: &[[Point; 3]], h: f64) -> Vec<bool> {
    let (w, hh) = (raster.w, raster.h);
    let mut wall = vec![false; raster.len()];
    for f in faces {
        let above = f.map(|p| p[2] > h);
        if above.iter().all(|&a| a) || above.iter().all(|&a| !a) {
            continue;
        }
        let mut ends = Vec::with_capacity(2);
        for i in 0..3 {
            let (p, q) = (f[i], f[(i + 1) % 3]);
            if (p[2] > h) != (q[2] > h) {
                let t = (h - p[2]) / (q[2] - p[2]);
                ends.push([p[0] + t * (q[0] - p[0]), p[1] + t * (q[1] - p[1])]);
            }
        }
        let &[a, b] = ends.as_slice() else { continue };
        let steps = ((a[0] - b[0]).hypot(a[1] - b[1]) / (CELL * 0.25)).ceil().max(1.0) as usize;
        for k in 0..=steps {
            let t = k as f64 / steps as f64;
            let (x, y) = (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t);
            let (cx, cy) = (((x - raster.west) / CELL).floor(), ((raster.north - y) / CELL).floor());
            if cx >= 0.0 && cy >= 0.0 && (cx as usize) < w && (cy as usize) < hh {
                wall[cy as usize * w + cx as usize] = true;
            }
        }
    }
    let mut outside = vec![false; raster.len()];
    let mut stack: Vec<usize> = Vec::new();
    for x in 0..w {
        stack.push(x);
        stack.push((hh - 1) * w + x);
    }
    for y in 0..hh {
        stack.push(y * w);
        stack.push(y * w + w - 1);
    }
    while let Some(i) = stack.pop() {
        if outside[i] || wall[i] {
            continue;
        }
        outside[i] = true;
        let (x, y) = (i % w, i / w);
        if x > 0 { stack.push(i - 1); }
        if x + 1 < w { stack.push(i + 1); }
        if y > 0 { stack.push(i - w); }
        if y + 1 < hh { stack.push(i + w); }
    }
    outside.iter().map(|o| !o).collect()
}

/// Cells where a steep facet stands across the lane clearance band
/// [e + 0.3, e + CLEARANCE] of the lane in that cell.
fn steep_mask(raster: &Raster, faces: &[[Point; 3]], lane: &dyn Fn(usize) -> Option<f64>) -> Vec<bool> {
    let mut mask = vec![false; raster.len()];
    for f in faces {
        let (nrm, len) = normal(*f);
        if len < 1e-9 || nrm[2].abs() > 0.3 * len {
            continue;
        }
        // The facet projects to a plan segment; walk it at quarter cells.
        let (mut a, mut b, mut far) = (0, 1, -1.0);
        for i in 0..3 {
            for j in i + 1..3 {
                let d = (f[i][0] - f[j][0]).hypot(f[i][1] - f[j][1]);
                if d > far {
                    (a, b, far) = (i, j, d);
                }
            }
        }
        if far < 1e-6 {
            continue;
        }
        let dir = [(f[b][0] - f[a][0]) / far, (f[b][1] - f[a][1]) / far];
        let u: Vec<f64> = f.iter().map(|q| (q[0] - f[a][0]) * dir[0] + (q[1] - f[a][1]) * dir[1]).collect();
        let steps = (far / (CELL * 0.5)).ceil() as usize;
        for k in 0..=steps {
            let s = far * k as f64 / steps as f64;
            let (x, y) = (f[a][0] + dir[0] * s, f[a][1] + dir[1] * s);
            let (cx, cy) = (((x - raster.west) / CELL).floor(), ((raster.north - y) / CELL).floor());
            if cx < 0.0 || cy < 0.0 || cx as usize >= raster.w || cy as usize >= raster.h {
                continue;
            }
            let i = cy as usize * raster.w + cx as usize;
            let Some(e) = lane(i) else { continue };
            let (mut lo, mut hi) = (f64::INFINITY, f64::NEG_INFINITY);
            for (p, q) in [(0, 1), (1, 2), (2, 0)] {
                let (u0, u1) = (u[p], u[q]);
                if (u0 - s) * (u1 - s) > 0.0 || (u0 - u1).abs() < 1e-9 {
                    if (u0 - s).abs() < 1e-9 {
                        lo = lo.min(f[p][2]);
                        hi = hi.max(f[p][2]);
                    }
                    continue;
                }
                let z = f[p][2] + (s - u0) / (u1 - u0) * (f[q][2] - f[p][2]);
                lo = lo.min(z);
                hi = hi.max(z);
            }
            if lo < e + CLEARANCE && hi > e + 0.3 {
                mask[i] = true;
            }
        }
    }
    mask
}

fn normal(f: [Point; 3]) -> (Point, f64) {
    let [a, b, c] = f;
    let ab: Point = std::array::from_fn(|i| b[i] - a[i]);
    let ac: Point = std::array::from_fn(|i| c[i] - a[i]);
    let n = [ab[1] * ac[2] - ab[2] * ac[1], ab[2] * ac[0] - ab[0] * ac[2], ab[0] * ac[1] - ab[1] * ac[0]];
    (n, n[0].hypot(n[1]).hypot(n[2]))
}

fn aabb<'a>(faces: impl Iterator<Item = &'a [Point; 3]>) -> [f64; 6] {
    let mut b = [f64::INFINITY, f64::INFINITY, f64::INFINITY, f64::NEG_INFINITY, f64::NEG_INFINITY, f64::NEG_INFINITY];
    for f in faces {
        for p in f {
            for i in 0..3 {
                b[i] = b[i].min(p[i]);
                b[i + 3] = b[i + 3].max(p[i]);
            }
        }
    }
    b
}

/// Proxy triangles decoded back to world metres from the tile vertex bytes
/// (f32 east-of-west, south-of-north, elevation; Godot clockwise winding).
pub(super) fn decode_proxy(bytes: &[u8], tile: [f64; 4]) -> Vec<[Point; 3]> {
    bytes.chunks_exact(48).map(|face| {
        let v = |k: usize| {
            let f = |o: usize| f64::from(f32::from_le_bytes(face[k * 16 + o..k * 16 + o + 4].try_into().unwrap()));
            [tile[0] + f(0), tile[3] - f(4), f(8)]
        };
        // write_face stores a, c, b.
        [v(0), v(2), v(1)]
    }).collect()
}

fn yaw_pitch_roll([x, y, z, w]: [f64; 4]) -> [f64; 3] {
    let yaw = (2.0 * (w * z + x * y)).atan2(1.0 - 2.0 * (y * y + z * z));
    let pitch = (2.0 * (w * y - z * x)).clamp(-1.0, 1.0).asin();
    let roll = (2.0 * (w * x + y * z)).atan2(1.0 - 2.0 * (x * x + y * y));
    [yaw, pitch, roll].map(f64::to_degrees)
}

/// Mask centroid, principal-axis angle (degrees, -90..90) and the two
/// principal standard deviations.
fn moments(raster: &Raster, mask: &[bool]) -> Option<([f64; 2], f64, [f64; 2])> {
    let (mut n, mut sx, mut sy) = (0.0, 0.0, 0.0);
    for (i, _) in mask.iter().enumerate().filter(|(_, m)| **m) {
        let [x, y] = raster.centre(i);
        n += 1.0;
        sx += x;
        sy += y;
    }
    if n < 4.0 {
        return None;
    }
    let (cx, cy) = (sx / n, sy / n);
    let (mut xx, mut yy, mut xy) = (0.0, 0.0, 0.0);
    for (i, _) in mask.iter().enumerate().filter(|(_, m)| **m) {
        let [x, y] = raster.centre(i);
        xx += (x - cx).powi(2);
        yy += (y - cy).powi(2);
        xy += (x - cx) * (y - cy);
    }
    let (xx, yy, xy) = (xx / n, yy / n, xy / n);
    let angle = 0.5 * (2.0 * xy).atan2(xx - yy);
    let common = ((xx - yy).powi(2) * 0.25 + xy * xy).sqrt();
    let mid = (xx + yy) * 0.5;
    Some(([cx, cy], angle.to_degrees(), [(mid + common).max(0.0).sqrt(), (mid - common).max(0.0).sqrt()]))
}

fn iou(a: &[bool], b: &[bool]) -> (f64, usize, usize) {
    let (mut both, mut any, mut only_b) = (0usize, 0usize, 0usize);
    for (&x, &y) in a.iter().zip(b) {
        both += usize::from(x && y);
        any += usize::from(x || y);
        only_b += usize::from(y && !x);
    }
    (if any == 0 { 1.0 } else { both as f64 / any as f64 }, any, only_b)
}

/// Distinct roof elevation bands: upward area histogram in 0.25 m bins,
/// joined across gaps up to 0.75 m, keeping bands of at least 2 m².
fn bands(samples: &[(f64, f64)]) -> Vec<f64> {
    let mut bins: BTreeMap<i64, f64> = BTreeMap::new();
    for &(z, area) in samples {
        *bins.entry((z * 4.0).round() as i64).or_default() += area;
    }
    let mut out = Vec::new();
    let (mut last, mut total, mut weighted) = (i64::MIN, 0.0, 0.0);
    for (&k, &area) in &bins {
        if last != i64::MIN && k - last > 3 {
            if total >= 2.0 {
                out.push(weighted / total);
            }
            total = 0.0;
            weighted = 0.0;
        }
        total += area;
        weighted += area * k as f64 / 4.0;
        last = k;
    }
    if total >= 2.0 {
        out.push(weighted / total);
    }
    out
}

fn role_flags(p: &Placement) -> Vec<&'static str> {
    let name = p.member.as_str();
    let mut flags = Vec::new();
    if world3d::transport_deck(p) {
        flags.push("deck");
    }
    if name.contains("rail") || name.contains("track") {
        flags.push("rail-name");
    }
    if ["_road_", "_bridge", "_ramp", "_fw_", "overpass", "flyover"].iter().any(|k| name.contains(k)) && !world3d::transport_deck(p) {
        flags.push("road-name");
    }
    if name.contains("_led_") || name.contains("_anim") || name.contains("_sign") || name.contains("billboard") {
        flags.push("overlay-name");
    }
    if name.contains("glass") || name.contains("_win") {
        flags.push("glass-name");
    }
    if name.contains("_lod") || name.contains("lod_") {
        flags.push("lod-name");
    }
    if ["fence", "railing", "barrier", "_wall_", "hedge"].iter().any(|k| name.contains(k)) {
        flags.push("thin-name");
    }
    flags
}

#[derive(Clone)]
struct Row {
    pid: u32,
    member: String,
    cache_id: String,
    source: String,
    position: [f64; 3],
    ypr: [f64; 3],
    scale: [f64; 2],
    owner: (u32, u32),
    src: [f64; 6],
    prx: [f64; 6],
    base: f64,
    terrain: f64,
    proxy_floor: f64,
    centroid_delta: f64,
    yaw_delta: f64,
    scale_ratio: f64,
    footprint_iou: f64,
    footprint_m2: [f64; 2],
    upper_iou: f64,
    height_within: f64,
    height_p95: f64,
    sections: [f64; 3],
    street_overfill_m2: f64,
    street_underfill_m2: f64,
    bands: [usize; 2],
    road_block_m2: [f64; 2],
    lane_wall_m2: f64,
    lane_spill_m2: f64,
    crosses_tiles: bool,
    triangles: [usize; 3],
    flags: Vec<String>,
}

struct Context<'a> {
    fallback: &'a Fallback,
    water: &'a Quads,
    roads: &'a Roads,
}

fn audit_one(ctx: &Context, p: &Placement, member: &cache::Member, dump: Option<&Path>) -> Option<Row> {
    let points: Vec<Point> = member.verts.iter().map(|v| p.place(v.p)).collect();
    let base = points.iter().map(|q| q[2]).fold(f64::INFINITY, f64::min);
    let source: Vec<[Point; 3]> = member.tris.iter()
        .filter(|(_, layer, _)| *layer != LAYER_DECAL && *layer != LAYER_WATER)
        .map(|(t, _, _)| t.map(|i| points[i as usize]))
        .collect();
    if source.is_empty() {
        return None;
    }
    let src = aabb(source.iter());
    // Proxy through the production path, encoded against the owner tile.
    let owner = super::grid::tiles_touching([p.position[0], p.position[1], p.position[0], p.position[1]]).next()?;
    let tile = super::grid::bounds(super::grid::ZMAX, owner.0, owner.1);
    let near = ctx.water.near([src[0] - 32.0, src[1] - 32.0, src[3] + 32.0, src[4] + 32.0]);
    let placed = preview3d::placed_faces(p, member);
    let mut bytes = Vec::new();
    let lanes = super::proxy3d::Lanes::new(ctx.roads, &placed.solid);
    let [roof_tris, wall_tris] = super::proxy3d::build(placed.roofs.into_iter(), &placed.ceilings, &placed.solid, placed.base, p.position, ctx.fallback,
        &near, &mut bytes, tile, BOUNDS, world3d::transport_deck(p), lanes.as_ref());
    let proxy = decode_proxy(&bytes, tile);
    let prx = if proxy.is_empty() { [f64::NAN; 6] } else { aabb(proxy.iter()) };
    let crosses_tiles = proxy.iter().flatten().any(|q| q[0] < tile[0] || q[0] > tile[2] || q[1] < tile[1] || q[1] > tile[3]);

    let raster = Raster::new([src[0], src[1], src[3], src[4]]);
    let n = raster.len();
    let mut src_top = vec![f64::NEG_INFINITY; n];
    let mut src_bot = vec![f64::INFINITY; n];
    let mut src_cover = vec![false; n];
    let mut src_upper = vec![false; n];
    let mut src_samples = Vec::new();
    let upper_z = src[2] + (src[5] - src[2]) * 0.35;
    for f in &source {
        if f.iter().all(|q| q[2] <= base + 0.3) {
            continue;
        }
        let (nrm, len) = normal(*f);
        if len < 1e-7 || nrm[2].abs() < 0.05 * len {
            continue;
        }
        let up = nrm[2] > 0.0;
        let roof = nrm[2] > 0.45 * len;
        let centroid = (f[0][2] + f[1][2] + f[2][2]) / 3.0;
        if roof {
            src_samples.push((centroid, nrm[2] * 0.5));
        }
        raster.fill(*f, |i, z| {
            if z <= base + 0.3 {
                return;
            }
            src_cover[i] = true;
            if up {
                src_top[i] = src_top[i].max(z);
            } else {
                src_bot[i] = src_bot[i].min(z);
            }
            if roof && centroid > upper_z {
                src_upper[i] = true;
            }
        });
    }
    let mut prx_top = vec![f64::NEG_INFINITY; n];
    let mut prx_cover = vec![false; n];
    let mut prx_upper = vec![false; n];
    let mut prx_samples = Vec::new();
    for f in &proxy {
        let (nrm, len) = normal(*f);
        if len < 1e-7 || nrm[2].abs() < 0.05 * len {
            continue;
        }
        let centroid = (f[0][2] + f[1][2] + f[2][2]) / 3.0;
        prx_samples.push((centroid, nrm[2].abs() * 0.5));
        raster.fill(*f, |i, z| {
            prx_cover[i] = true;
            prx_top[i] = prx_top[i].max(z);
            if centroid > upper_z {
                prx_upper[i] = true;
            }
        });
    }
    // Cells covered only by downward faces have no measured top; treat the
    // column top as its underside so sections see the overhang.
    for i in 0..n {
        if src_cover[i] && !src_top[i].is_finite() {
            src_top[i] = src_bot[i];
        }
    }
    let area = |m: &[bool]| m.iter().filter(|v| **v).count() as f64 * CELL * CELL;
    let (footprint_iou, _, _) = iou(&src_cover, &prx_cover);
    let (upper_iou, _, _) = iou(&src_upper, &prx_upper);
    let mut errors: Vec<f64> = (0..n).filter(|&i| src_cover[i] && prx_cover[i] && src_top[i].is_finite())
        .map(|i| (src_top[i] - prx_top[i]).abs()).collect();
    errors.sort_by(f64::total_cmp);
    let height_within = if errors.is_empty() { 0.0 } else { errors.iter().filter(|e| **e <= 0.5).count() as f64 / errors.len() as f64 };
    let height_p95 = errors.get(((errors.len() as f64 * 0.95) as usize).min(errors.len().saturating_sub(1))).copied().unwrap_or(f64::NAN);
    let top = src[5];
    let levels = [base + 2.5, base + ((top - base) * 0.35).clamp(4.0, 30.0), top - 1.0];
    // A column is solid at h when its top is above h and no underside
    // (arcade ceiling, overhang soffit, cantilever) starts above h.
    let src_occ = |i: usize, h: f64| src_cover[i] && src_top[i] >= h && (!src_bot[i].is_finite() || src_bot[i] <= h);
    let mut sections = [0.0; 3];
    let mut street = (0.0, 0.0);
    // Proxy occupancy: inside or on the horizontal cut (the proxy has no
    // interior floors, so a column test would see every hall as open).
    let street_mask = enclosed(&raster, &proxy, levels[0]);
    for (k, &h) in levels.iter().enumerate() {
        let a: Vec<bool> = (0..n).map(|i| src_occ(i, h)).collect();
        let b: Vec<bool> = if k == 0 { street_mask.clone() } else { enclosed(&raster, &proxy, h) };
        sections[k] = iou(&a, &b).0;
        if k == 0 {
            let over = a.iter().zip(&b).filter(|(x, y)| **y && !**x).count() as f64 * CELL * CELL;
            let under = a.iter().zip(&b).filter(|(x, y)| **x && !**y).count() as f64 * CELL * CELL;
            street = (over, under);
        }
    }
    let side = raster.w.max(raster.h);
    let pixels: Vec<RoadPixel> = ctx.roads.tile(raster.west, raster.north, side, CELL);
    let mut road_block = [0.0, 0.0];
    let mut road_cells = Vec::new();
    if !pixels.is_empty() {
        for i in 0..n {
            let (x, y) = (i % raster.w, i / raster.w);
            let r = pixels[y * side + x];
            if r.road < 64 {
                continue;
            }
            let e = f64::from(r.elevation);
            if e < base - 1.5 || e > base + 3.0 {
                continue;
            }
            let h = e + CLEARANCE;
            let blocked_proxy = street_mask[i] && prx_top[i] >= h;
            let blocked_source = src_occ(i, h);
            road_block[0] += f64::from(u8::from(blocked_proxy)) * CELL * CELL;
            road_block[1] += f64::from(u8::from(blocked_source)) * CELL * CELL;
            if dump.is_some() {
                road_cells.push((i, e, blocked_proxy, blocked_source));
            }
        }
    }
    // Walls standing on a lane at its own level where the source has none,
    // and proxy cover over a lane the source leaves uncovered.
    let (mut lane_wall, mut lane_spill) = (0.0, 0.0);
    if !pixels.is_empty() {
        let lane_e = |i: usize| -> Option<f64> {
            let r = pixels[(i / raster.w) * side + i % raster.w];
            (r.road >= 64).then(|| f64::from(r.elevation)).filter(|&e| e >= base - 1.5 && e <= base + 3.0)
        };
        let src_wall = steep_mask(&raster, &source, &lane_e);
        let prx_wall = steep_mask(&raster, &proxy, &lane_e);
        let near = |m: &[bool], i: usize| {
            let (x, y) = ((i % raster.w) as i64, (i / raster.w) as i64);
            (-1..=1).any(|dy| (-1..=1).any(|dx| {
                let (u, v) = (x + dx, y + dy);
                u >= 0 && v >= 0 && (u as usize) < raster.w && (v as usize) < raster.h && m[v as usize * raster.w + u as usize]
            }))
        };
        for i in 0..n {
            if lane_e(i).is_none() {
                continue;
            }
            if prx_wall[i] && !near(&src_wall, i) {
                lane_wall += CELL * CELL;
            }
            if prx_cover[i] && !near(&src_cover, i) {
                lane_spill += CELL * CELL;
            }
        }
    }
    let ms = moments(&raster, &src_cover);
    let mp = moments(&raster, &prx_cover);
    let (centroid_delta, yaw_delta, scale_ratio) = match (ms, mp) {
        (Some((cs, as_, ss)), Some((cp, ap, sp))) => {
            let mut d = ap - as_;
            while d > 90.0 { d -= 180.0; }
            while d < -90.0 { d += 180.0; }
            // Near-isotropic footprints have no stable principal axis.
            if ss[0] < ss[1] * 1.08 { d = 0.0; }
            ((cp[0] - cs[0]).hypot(cp[1] - cs[1]), d, (sp[0] * sp[1]).sqrt() / (ss[0] * ss[1]).sqrt().max(1e-6))
        }
        _ => (f64::NAN, f64::NAN, f64::NAN),
    };
    let terrain = ctx.fallback.sample(p.position[0], p.position[1]).0.map_or(f64::NAN, f64::from);
    let proxy_floor = prx[2];
    let mut flags: Vec<String> = role_flags(p).into_iter().map(str::to_owned).collect();
    let sb = bands(&src_samples);
    let pb = bands(&prx_samples);
    if footprint_iou < 0.8 { flags.push("footprint<0.80".into()); }
    if street.0 > 25.0 && sections[0] < 0.8 { flags.push("street-overfill".into()); }
    if road_block[0] - road_block[1] > 10.0 { flags.push("proxy-blocks-lane".into()); }
    if road_block[1] > 10.0 { flags.push("source-over-lane".into()); }
    if lane_wall >= 1.0 { flags.push("proxy-wall-on-lane".into()); }
    if lane_spill >= 5.0 { flags.push("proxy-spills-lane".into()); }
    if base - terrain > 3.0 { flags.push("elevated".into()); }
    if crosses_tiles { flags.push("crosses-tiles".into()); }
    if sb.len() != pb.len() { flags.push("band-mismatch".into()); }
    if !proxy.is_empty() && (proxy_floor - base).abs() > 2.0 { flags.push("floor-shift".into()); }
    if proxy.is_empty() { flags.push("no-proxy".into()); }
    if let Some(dir) = dump {
        let tri = |f: &[Point; 3]| f.iter().flat_map(|q| q.iter().map(|v| (v * 1000.0).round() / 1000.0)).collect::<Vec<_>>();
        let doc = serde_json::json!({
            "pid": p.pid, "member": p.member, "cache_id": p.cache_id, "map_resource": p.map_resource,
            "placement_index": p.placement_index, "resource": p.resource,
            "position": p.position, "rotation": p.rotation, "scale": [p.scale_xy, p.scale_z], "ypr": yaw_pitch_roll(p.rotation),
            "local_min": member.min, "local_max": member.max,
            "owner": [owner.0, owner.1], "tile": tile, "base": base, "terrain": terrain,
            "source": source.iter().map(tri).collect::<Vec<_>>(),
            "proxy": proxy.iter().map(tri).collect::<Vec<_>>(),
            "raster": {"west": raster.west, "north": raster.north, "w": raster.w, "h": raster.h, "cell": CELL},
            "roads": road_cells.iter().map(|&(i, e, a, b)| serde_json::json!([i, e, a, b])).collect::<Vec<_>>(),
            "levels": levels, "bands_source": sb, "bands_proxy": pb,
        });
        let name = format!("{}_{}.json", p.member, p.pid);
        let _ = fs::write(dir.join(name), serde_json::to_vec(&doc).unwrap_or_default());
    }
    Some(Row {
        pid: p.pid, member: p.member.clone(), cache_id: p.cache_id.clone(),
        source: format!("{}#{}", p.map_resource, p.placement_index),
        position: p.position, ypr: yaw_pitch_roll(p.rotation), scale: [p.scale_xy, p.scale_z], owner,
        src, prx, base, terrain, proxy_floor, centroid_delta, yaw_delta, scale_ratio,
        footprint_iou, footprint_m2: [area(&src_cover), area(&prx_cover)], upper_iou, height_within, height_p95,
        sections, street_overfill_m2: street.0, street_underfill_m2: street.1, bands: [sb.len(), pb.len()],
        road_block_m2: road_block, lane_wall_m2: lane_wall, lane_spill_m2: lane_spill, crosses_tiles, triangles: [source.len(), roof_tris, wall_tris], flags,
    })
}

fn quantiles(mut v: Vec<f64>) -> serde_json::Value {
    v.retain(|x| x.is_finite());
    v.sort_by(f64::total_cmp);
    if v.is_empty() {
        return serde_json::Value::Null;
    }
    let q = |f: f64| v[((v.len() - 1) as f64 * f).round() as usize];
    serde_json::json!({"n": v.len(), "min": q(0.0), "p01": q(0.01), "p05": q(0.05), "p10": q(0.10), "p25": q(0.25),
        "median": q(0.5), "p75": q(0.75), "p95": q(0.95), "max": q(1.0),
        "mean": v.iter().sum::<f64>() / v.len() as f64})
}

pub fn audit(args: &[PathBuf]) -> Result<()> {
    let start = Instant::now();
    let Some((out, rest)) = args.split_first() else {
        return Err(invalid("Usage: --map-3d --audit <out-dir> [--region w,s,e,n]... [--dump a,b]").into());
    };
    let mut regions = Vec::new();
    let mut dumps: HashSet<String> = HashSet::new();
    let mut i = 0;
    while i < rest.len() {
        let flag = rest[i].to_string_lossy().into_owned();
        let value = rest.get(i + 1).ok_or_else(|| invalid(format!("{flag} needs a value")))?.to_string_lossy().into_owned();
        match flag.as_str() {
            "--region" => {
                let v: Vec<f64> = value.split(',').map(str::parse).collect::<std::result::Result<_, _>>()?;
                let [w, s, e, n]: [f64; 4] = v.try_into().map_err(|_| invalid("region needs 4 numbers"))?;
                regions.push([w, s, e, n]);
            }
            "--dump" => dumps.extend(value.split(',').map(str::to_owned)),
            _ => return Err(invalid(format!("Unknown audit flag {flag}")).into()),
        }
        i += 2;
    }
    fs::create_dir_all(out.join("dump"))?;
    let table = placements::build_island(Path::new("library/area-cache"))?;
    let fallback = world3d::fallback()?;
    let roads = Roads::load()?;
    let water = Quads::load(Path::new("source/map-inputs/leonida-map/world-data/water_quads/water_quads.json"))?;
    let cache_dir = Path::new("build/map/cache");
    let tiles: HashSet<_> = world3d::detailed_tiles(&fallback, &table).into_iter().filter(|&(x, y)| {
        let [w, s, e, n] = super::grid::bounds(super::grid::ZMAX, x, y);
        !world3d::television_set((w + e) * 0.5, (s + n) * 0.5)
    }).collect();
    let inside = |p: &Placement| regions.is_empty() || regions.iter().any(|r| {
        p.position[0] >= r[0] && p.position[0] <= r[2] && p.position[1] >= r[1] && p.position[1] <= r[3]
    });
    // Same eligibility as world3d::render_island for building blocks.
    let mut by_resource: BTreeMap<&str, Vec<&Placement>> = BTreeMap::new();
    let mut skipped = BTreeMap::<&str, usize>::new();
    for p in &table.placements {
        if p.kind != Kind::Structure || !inside(p) {
            continue;
        }
        let reason = if world3d::roof_detail(p) { Some("roof-detail") }
            else if world3d::surface_clutter(p) { Some("surface-clutter") }
            else if world3d::television_set(p.position[0], p.position[1]) || p.member.starts_with("prefab_am_pylon_") { Some("set-or-pylon") }
            else if !world3d::visible_tiles(p).any(|xy| tiles.contains(&xy)) { Some("outside-detail") }
            else { None };
        if let Some(r) = reason {
            *skipped.entry(r).or_default() += 1;
            continue;
        }
        by_resource.entry(p.resource.as_str()).or_default().push(p);
    }
    let ctx = Context { fallback: &fallback, water: &water, roads: &roads };
    let dump_dir = out.join("dump");
    let groups: Vec<_> = by_resource.into_iter().collect();
    let results: Vec<(Vec<Row>, Vec<(String, &'static str)>)> = groups.par_iter().map(|(_, list)| {
        let mut rows = Vec::new();
        let mut missing = Vec::new();
        let Ok(mesh) = cache::read(&preview3d::cache_path(cache_dir, list[0])) else {
            missing.extend(list.iter().map(|p| (p.member.clone(), "absent-cache")));
            return (rows, missing);
        };
        for p in list {
            if p.member.split('_').any(|part| matches!(part, "dtl" | "dtls" | "detail" | "details")) {
                continue;
            }
            let Some(member) = preview3d::placed_member(&mesh, p) else {
                missing.push((p.member.clone(), "member-missing"));
                continue;
            };
            let wanted = dumps.contains(&p.member) || dumps.contains(&p.cache_id)
                || dumps.contains(&format!("{}#{}", p.map_resource, p.placement_index)) || dumps.contains(&p.pid.to_string());
            if let Some(row) = audit_one(&ctx, p, member, wanted.then_some(dump_dir.as_path())) {
                rows.push(row);
            } else {
                missing.push((p.member.clone(), "empty-member"));
            }
        }
        (rows, missing)
    }).collect();
    let mut rows: Vec<Row> = Vec::new();
    let mut missing = Vec::new();
    for (r, m) in results {
        rows.extend(r);
        missing.extend(m);
    }
    rows.sort_by_key(|r| r.pid);
    // Duplicates: different placements whose proxies occupy the same box.
    let mut by_tile: HashMap<(u32, u32), Vec<usize>> = HashMap::new();
    for (i, r) in rows.iter().enumerate() {
        by_tile.entry(r.owner).or_default().push(i);
    }
    let mut duplicates = Vec::new();
    for list in by_tile.values() {
        for (a, &i) in list.iter().enumerate() {
            for &j in &list[a + 1..] {
                let (p, q) = (&rows[i].prx, &rows[j].prx);
                if !p[0].is_finite() || !q[0].is_finite() {
                    continue;
                }
                let inter: f64 = (0..3).map(|k| (p[k + 3].min(q[k + 3]) - p[k].max(q[k])).max(0.0)).product();
                let vol = |b: &[f64; 6]| (0..3).map(|k| (b[k + 3] - b[k]).max(0.01)).product::<f64>();
                let union = vol(p) + vol(q) - inter;
                if union > 0.0 && inter / union > 0.85 {
                    duplicates.push((i, j, inter / union));
                }
            }
        }
    }
    for &(i, j, _) in &duplicates {
        let (a, b) = (rows[i].member.clone(), rows[j].member.clone());
        rows[i].flags.push(format!("duplicate-of:{b}"));
        rows[j].flags.push(format!("duplicate-of:{a}"));
    }
    let mut csv = String::from("pid,member,cache_id,source,x,y,z,yaw,pitch,roll,scale_xy,scale_z,owner,lod,\
src_w,src_s,src_lo,src_e,src_n,src_hi,prx_w,prx_s,prx_lo,prx_e,prx_n,prx_hi,base,terrain,proxy_floor,\
centroid_delta_m,yaw_delta_deg,scale_ratio,footprint_iou,src_m2,prx_m2,upper_roof_iou,height_within_0.5m,height_p95_m,\
street_iou,podium_iou,roof_iou,street_overfill_m2,street_underfill_m2,src_bands,prx_bands,proxy_lane_block_m2,source_lane_block_m2,\
crosses_tiles,src_tris,roof_tris,wall_tris,flags,lane_wall_m2,lane_spill_m2\n");
    for r in &rows {
        let f = |v: f64| if v.is_finite() { format!("{v:.3}") } else { String::new() };
        let _ = writeln!(csv, "{},{},{},{},{},{},{},{},{},{},{},{},{}_{},0,{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{}",
            r.pid, r.member, r.cache_id, r.source, f(r.position[0]), f(r.position[1]), f(r.position[2]),
            f(r.ypr[0]), f(r.ypr[1]), f(r.ypr[2]), f(r.scale[0]), f(r.scale[1]), r.owner.0, r.owner.1,
            r.src.map(f).join(","), r.prx.map(f).join(","), f(r.base), f(r.terrain), f(r.proxy_floor),
            f(r.centroid_delta), f(r.yaw_delta), f(r.scale_ratio), f(r.footprint_iou), f(r.footprint_m2[0]), f(r.footprint_m2[1]),
            f(r.upper_iou), f(r.height_within), f(r.height_p95), f(r.sections[0]), f(r.sections[1]), f(r.sections[2]),
            f(r.street_overfill_m2), f(r.street_underfill_m2), r.bands[0], r.bands[1], f(r.road_block_m2[0]), f(r.road_block_m2[1]),
            r.crosses_tiles, r.triangles[0], r.triangles[1], r.triangles[2], r.flags.join("|"), f(r.lane_wall_m2), f(r.lane_spill_m2));
    }
    fs::write(out.join("audit.csv"), csv)?;
    let mut flag_counts: BTreeMap<String, usize> = BTreeMap::new();
    for r in &rows {
        for f in &r.flags {
            let key = f.split(':').next().unwrap_or(f).to_owned();
            *flag_counts.entry(key).or_default() += 1;
        }
    }
    let weighted = |get: &dyn Fn(&Row) -> f64| {
        let (mut s, mut w) = (0.0, 0.0);
        for r in rows.iter().filter(|r| get(r).is_finite()) {
            s += get(r) * r.footprint_m2[0];
            w += r.footprint_m2[0];
        }
        if w > 0.0 { s / w } else { f64::NAN }
    };
    let worst = |key: &dyn Fn(&Row) -> f64, count: usize| {
        let mut v: Vec<&Row> = rows.iter().filter(|r| key(r).is_finite() && r.footprint_m2[0] >= 40.0).collect();
        v.sort_by(|a, b| key(a).total_cmp(&key(b)));
        v.into_iter().take(count).map(|r| serde_json::json!({
            "pid": r.pid, "member": r.member, "source": r.source, "position": r.position,
            "footprint_iou": r.footprint_iou, "upper_roof_iou": r.upper_iou, "street_iou": r.sections[0],
            "height_within": r.height_within, "street_overfill_m2": r.street_overfill_m2,
            "proxy_lane_block_m2": r.road_block_m2[0], "source_lane_block_m2": r.road_block_m2[1],
            "lane_wall_m2": r.lane_wall_m2, "lane_spill_m2": r.lane_spill_m2, "flags": r.flags,
        })).collect::<Vec<_>>()
    };
    let summary = serde_json::json!({
        "placements_audited": rows.len(), "skipped": skipped, "unreadable": missing.len(),
        "unreadable_sample": missing.iter().take(40).map(|(m, r)| format!("{m}: {r}")).collect::<Vec<_>>(),
        "duplicates": duplicates.len(),
        "footprint_iou": quantiles(rows.iter().map(|r| r.footprint_iou).collect()),
        "upper_roof_iou": quantiles(rows.iter().map(|r| r.upper_iou).collect()),
        "height_within_0.5m": quantiles(rows.iter().map(|r| r.height_within).collect()),
        "height_p95_m": quantiles(rows.iter().map(|r| r.height_p95).collect()),
        "street_iou": quantiles(rows.iter().map(|r| r.sections[0]).collect()),
        "podium_iou": quantiles(rows.iter().map(|r| r.sections[1]).collect()),
        "roof_iou": quantiles(rows.iter().map(|r| r.sections[2]).collect()),
        "centroid_delta_m": quantiles(rows.iter().map(|r| r.centroid_delta).collect()),
        "yaw_delta_deg": quantiles(rows.iter().map(|r| r.yaw_delta.abs()).collect()),
        "scale_ratio": quantiles(rows.iter().map(|r| r.scale_ratio).collect()),
        "floor_minus_base_m": quantiles(rows.iter().map(|r| r.proxy_floor - r.base).collect()),
        "area_weighted": {"footprint_iou": weighted(&|r| r.footprint_iou), "upper_roof_iou": weighted(&|r| r.upper_iou),
            "street_iou": weighted(&|r| r.sections[0])},
        "flag_counts": flag_counts,
        "worst_footprint": worst(&|r| r.footprint_iou, 25),
        "worst_upper_roof": worst(&|r| r.upper_iou, 25),
        "worst_street": worst(&|r| r.sections[0], 25),
        "worst_lane_block": worst(&|r| -(r.road_block_m2[0] - r.road_block_m2[1]), 25),
        "worst_lane_wall": worst(&|r| -r.lane_wall_m2, 25),
        "worst_lane_spill": worst(&|r| -r.lane_spill_m2, 25),
        "lane_totals_m2": {"proxy_blocks": rows.iter().map(|r| (r.road_block_m2[0] - r.road_block_m2[1]).max(0.0)).sum::<f64>(),
            "wall_on_lane": rows.iter().map(|r| r.lane_wall_m2).sum::<f64>(),
            "spill": rows.iter().map(|r| r.lane_spill_m2).sum::<f64>()},
        "triangles": {"source": rows.iter().map(|r| r.triangles[0]).sum::<usize>(),
            "proxy_roof": rows.iter().map(|r| r.triangles[1]).sum::<usize>(),
            "proxy_wall": rows.iter().map(|r| r.triangles[2]).sum::<usize>()},
        "seconds": start.elapsed().as_secs_f64(),
    });
    fs::write(out.join("summary.json"), serde_json::to_vec_pretty(&summary)?)?;
    println!("MAP-3D AUDIT: {} placements, {} duplicates, {} unreadable, {:.1}s", rows.len(), duplicates.len(), missing.len(), start.elapsed().as_secs_f64());
    Ok(())
}

#[cfg(test)]
mod tests {
    //! Transform regressions: source placement -> proxy -> tile bytes -> the
    //! Godot node transform must agree to float precision for position,
    //! yaw/pitch/roll and per-axis scale.
    use super::*;
    use super::super::cache::{Member, Vert};
    use super::super::grid;

    fn placement(position: [f64; 3], rotation: [f64; 4], scale_xy: f64, scale_z: f64) -> Placement {
        Placement {
            pid: 1, kind: Kind::Structure, resource: String::new(), member: "test_block".into(),
            cache_id: String::new(), guid: String::new(), map_resource: String::new(), placement_index: 0,
            position, rotation, scale_xy, scale_z, reach: 20.0, category: super::super::placements::Category::Structure, lod_mask: 0b111, flags: 0,
        }
    }

    fn quat(yaw: f64, pitch: f64, roll: f64) -> [f64; 4] {
        // Z (yaw) * Y (pitch) * X (roll), quaternion stored x, y, z, w.
        let (cy, sy) = ((yaw.to_radians() * 0.5).cos(), (yaw.to_radians() * 0.5).sin());
        let (cp, sp) = ((pitch.to_radians() * 0.5).cos(), (pitch.to_radians() * 0.5).sin());
        let (cr, sr) = ((roll.to_radians() * 0.5).cos(), (roll.to_radians() * 0.5).sin());
        [sr * cp * cy - cr * sp * sy, cr * sp * cy + sr * cp * sy, cr * cp * sy - sr * sp * cy, cr * cp * cy + sr * sp * sy]
    }

    /// Reference: explicit rotation matrix of the same quaternion.
    fn matrix_place(p: &Placement, v: [f64; 3]) -> [f64; 3] {
        let [x, y, z, w] = p.rotation;
        let m = [
            [1.0 - 2.0 * (y * y + z * z), 2.0 * (x * y - z * w), 2.0 * (x * z + y * w)],
            [2.0 * (x * y + z * w), 1.0 - 2.0 * (x * x + z * z), 2.0 * (y * z - x * w)],
            [2.0 * (x * z - y * w), 2.0 * (y * z + x * w), 1.0 - 2.0 * (x * x + y * y)],
        ];
        let s = [v[0] * p.scale_xy, v[1] * p.scale_xy, v[2] * p.scale_z];
        std::array::from_fn(|i| p.position[i] + m[i][0] * s[0] + m[i][1] * s[1] + m[i][2] * s[2])
    }

    fn close(a: [f64; 3], b: [f64; 3], tol: f64) -> bool {
        (0..3).all(|i| (a[i] - b[i]).abs() <= tol)
    }

    #[test]
    fn place_matches_rotation_matrix_for_yaw_pitch_roll_and_axis_scale() {
        for &(yaw, pitch, roll, sxy, sz) in &[
            (0.0, 0.0, 0.0, 1.0, 1.0), (23.134, 0.0, 0.0, 1.0, 1.0), (90.0, 0.0, 0.0, 1.0, 1.0),
            (-119.923, 0.0, 0.0, 1.3, 0.8), (47.5, 4.0, -2.5, 2.0, 3.0), (180.0, 0.0, 0.0, 0.5, 1.7),
        ] {
            let p = placement([-2140.049, -5507.249, 7.871], quat(yaw, pitch, roll), sxy, sz);
            for v in [[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0], [12.5, -7.25, 3.5]] {
                let got = p.place([v[0] as f32, v[1] as f32, v[2] as f32]);
                assert!(close(got, matrix_place(&p, v), 1e-9), "{yaw} {pitch} {roll}: {got:?}");
            }
            let back = yaw_pitch_roll(p.rotation);
            let wrap = |d: f64| (d + 540.0) % 360.0 - 180.0;
            assert!(wrap(back[0] - yaw).abs() < 1e-6 && (back[1] - pitch).abs() < 1e-6 && (back[2] - roll).abs() < 1e-6, "{back:?}");
        }
        // +90° yaw turns local +X to world +Y (counter-clockwise seen from above).
        let p = placement([10.0, 20.0, 30.0], quat(90.0, 0.0, 0.0), 1.0, 1.0);
        assert!(close(p.place([1.0, 0.0, 0.0]), [10.0, 21.0, 30.0], 1e-12));
    }

    fn block(w: f32, d: f32, h: f32, ox: f32, oy: f32) -> Member {
        // Closed box with an off-centre pivot: roof up, floor down, four walls.
        let c = [[ox, oy], [ox + w, oy], [ox + w, oy + d], [ox, oy + d]];
        let mut verts = Vec::new();
        for z in [0.0, h] {
            for [x, y] in c {
                verts.push(Vert { p: [x, y, z], rgba: [255; 4], uv: [0.0; 2] });
            }
        }
        let mut tris = vec![([4, 5, 6], 0, u16::MAX), ([4, 6, 7], 0, u16::MAX), ([0, 2, 1], 0, u16::MAX), ([0, 3, 2], 0, u16::MAX)];
        for i in 0..4u32 {
            let j = (i + 1) % 4;
            tris.push(([i, j, j + 4], 0, u16::MAX));
            tris.push(([i, j + 4, i + 4], 0, u16::MAX));
        }
        Member { name: "test_block".into(), verts, tris, min: [ox, oy, 0.0], max: [ox + w, oy + d, h] }
    }

    fn fallback() -> Fallback {
        Fallback { west: -10240.0, north: 10240.0, spacing: 8.0, width: 2, height: 2, z: vec![f32::NAN; 4], rgba: vec![[0; 4]; 4] }
    }

    fn proxy(p: &Placement, m: &Member, tile: [f64; 4]) -> Vec<[Point; 3]> {
        proxy_with_lanes(p, m, tile, None)
    }

    fn proxy_with_lanes(p: &Placement, m: &Member, tile: [f64; 4], lanes: Option<&super::super::proxy3d::Lanes>) -> Vec<[Point; 3]> {
        let placed = preview3d::placed_faces(p, m);
        let mut bytes = Vec::new();
        super::super::proxy3d::build(placed.roofs.into_iter(), &placed.ceilings, &placed.solid, placed.base, p.position,
            &fallback(), &[], &mut bytes, tile, BOUNDS, false, lanes);
        decode_proxy(&bytes, tile)
    }

    #[test]
    fn proxy_keeps_position_rotation_scale_and_base_through_tile_bytes() {
        for &(yaw, sxy, sz, ox, oy) in &[(0.0, 1.0, 1.0, 0.0, 0.0), (23.134, 1.0, 1.0, -6.0, -15.0),
            (-119.923, 1.5, 2.0, 3.0, -4.0), (47.5, 0.75, 1.25, -20.0, 8.0)] {
            // Placed on a tile corner so the building crosses four tiles.
            let p = placement([-10240.0 + 256.0 * 31.0, 10240.0 - 256.0 * 62.0, 7.871], quat(yaw, 0.0, 0.0), sxy, sz);
            let m = block(18.0, 30.0, 8.0, ox, oy);
            let owner = grid::tiles_touching([p.position[0], p.position[1], p.position[0], p.position[1]]).next().unwrap();
            let tile = grid::bounds(grid::ZMAX, owner.0, owner.1);
            let tris = proxy(&p, &m, tile);
            let corners: Vec<[f64; 3]> = [[ox, oy], [ox + 18.0, oy], [ox + 18.0, oy + 30.0], [ox, oy + 30.0]].iter()
                .map(|&[x, y]| p.place([x, y, 8.0])).collect();
            let roof: Vec<_> = tris.iter().filter(|f| f.iter().all(|v| (v[2] - corners[0][2]).abs() < 1e-3)).collect();
            assert!(!roof.is_empty());
            // Every roof vertex is one of the placed source corners or on its outline.
            for v in roof.iter().flat_map(|f| f.iter()) {
                let on_edge = (0..4).any(|i| {
                    let (a, b) = (corners[i], corners[(i + 1) % 4]);
                    let (dx, dy) = (b[0] - a[0], b[1] - a[1]);
                    let t = ((v[0] - a[0]) * dx + (v[1] - a[1]) * dy) / (dx * dx + dy * dy);
                    let off = ((v[0] - a[0]) * dy - (v[1] - a[1]) * dx).abs() / dx.hypot(dy);
                    (-1e-4..=1.0001).contains(&t) && off < 2e-3
                });
                assert!(on_edge, "yaw {yaw}: proxy vertex {v:?} off the placed outline");
            }
            let area: f64 = roof.iter().map(|f| {
                let (a, b, c) = (f[0], f[1], f[2]);
                ((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])).abs() * 0.5
            }).sum();
            let expected = 18.0 * 30.0 * sxy * sxy;
            assert!((area - expected).abs() < expected * 1e-4, "yaw {yaw}: roof {area} vs {expected}");
            let bounds = aabb(tris.iter());
            let src = aabb(m.tris.iter().map(|(t, _, _)| t.map(|i| p.place(m.verts[i as usize].p))).collect::<Vec<_>>().iter());
            for k in 0..6 {
                assert!((bounds[k] - src[k]).abs() < 2e-3, "yaw {yaw}: axis {k} {} vs {}", bounds[k], src[k]);
            }
            // The Godot node transform: corner + xy * tile_size, vertex (east, up, south).
            let corner = [-10240.0, 10240.0];
            let node = [corner[0] + owner.0 as f64 * 256.0, corner[1] - owner.1 as f64 * 256.0];
            assert_eq!(node, [tile[0], tile[3]]);
        }
    }

    #[test]
    fn proxy_keeps_pitch_roll_and_per_axis_scale() {
        // Sloped placements (ramps, tilted kiosks, hillside slabs) keep the
        // placed roof plane, outline and extents exactly.
        for &(yaw, pitch, roll, sxy, sz) in &[(31.0, 4.0, -2.5, 1.2, 0.9), (-77.25, -6.5, 3.75, 0.8, 1.6), (165.0, 0.0, 8.0, 1.0, 1.0)] {
            let p = placement([-10240.0 + 256.0 * 31.0 + 3.3, 10240.0 - 256.0 * 62.0 - 2.1, 12.5], quat(yaw, pitch, roll), sxy, sz);
            let m = block(16.0, 24.0, 7.0, -5.0, -9.0);
            let owner = grid::tiles_touching([p.position[0], p.position[1], p.position[0], p.position[1]]).next().unwrap();
            let tile = grid::bounds(grid::ZMAX, owner.0, owner.1);
            let tris = proxy(&p, &m, tile);
            let corners: Vec<[f64; 3]> = [[-5.0, -9.0], [11.0, -9.0], [11.0, 15.0], [-5.0, 15.0]].iter()
                .map(|&[x, y]| p.place([x, y, 7.0])).collect();
            let (a, b, d) = (corners[0], corners[1], corners[3]);
            let u = [b[0] - a[0], b[1] - a[1], b[2] - a[2]];
            let v = [d[0] - a[0], d[1] - a[1], d[2] - a[2]];
            let n = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]];
            let nl = (n[0] * n[0] + n[1] * n[1] + n[2] * n[2]).sqrt();
            let plane = |q: Point| ((q[0] - a[0]) * n[0] + (q[1] - a[1]) * n[1] + (q[2] - a[2]) * n[2]) / nl;
            let roof: Vec<_> = tris.iter().filter(|f| f.iter().all(|&q| plane(q).abs() < 0.05)).collect();
            assert!(!roof.is_empty(), "yaw {yaw} pitch {pitch} roll {roll}: no roof");
            for q in roof.iter().flat_map(|f| f.iter()) {
                assert!(plane(*q).abs() < 2e-3, "yaw {yaw} pitch {pitch} roll {roll}: roof vertex {q:?} off the placed plane by {}", plane(*q));
            }
            let area: f64 = roof.iter().map(|f| {
                let (a, b, c) = (f[0], f[1], f[2]);
                ((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])).abs() * 0.5
            }).sum();
            let expected = (n[2]).abs();
            assert!((area - expected).abs() < expected * 1e-4, "yaw {yaw} pitch {pitch} roll {roll}: plan roof {area} vs {expected}");
            let bounds = aabb(tris.iter());
            let src = aabb(m.tris.iter().map(|(t, _, _)| t.map(|i| p.place(m.verts[i as usize].p))).collect::<Vec<_>>().iter());
            // The roof outline and the top are exact. Walls drop vertically
            // from the roof edge, so a tilted block's lower corners (which
            // lean out by height * tan(tilt)) are the one known residual.
            let outline = aabb(std::iter::once(&[corners[0], corners[1], corners[2]]).chain(std::iter::once(&[corners[0], corners[2], corners[3]])));
            for k in [0, 1, 3, 4] {
                assert!((bounds[k] - outline[k]).abs() < 2e-3, "yaw {yaw} pitch {pitch} roll {roll}: axis {k} {} vs {}", bounds[k], outline[k]);
            }
            assert!((bounds[5] - src[5]).abs() < 2e-3, "yaw {yaw} pitch {pitch} roll {roll}: top {} vs {}", bounds[5], src[5]);
            let lean = 7.0 * sz * (pitch.abs().max(roll.abs()) as f64).to_radians().tan() * 1.5;
            for k in [0, 1] {
                assert!(bounds[k] - src[k] <= lean + 2e-3 && src[k + 3] - bounds[k + 3] <= lean + 2e-3);
            }
        }
    }

    #[test]
    fn proxy_walls_leave_same_level_lanes_open() {
        // A 20 x 20 m car park hall (roof at 6 m) with a driveway lane at its
        // own level through the west and east faces under a 3 m header. The source has no wall across the driveway, so neither has the
        // proxy: nothing stands in the lane's 2.2 m clearance.
        let mut m = Member { name: "test_block".into(), min: [0.0; 3], max: [20.0, 20.0, 6.0], verts: Vec::new(), tris: Vec::new() };
        let quad = |m: &mut Member, q: [[f32; 3]; 4]| {
            let b = m.verts.len() as u32;
            for p in q {
                m.verts.push(Vert { p, rgba: [255; 4], uv: [0.0; 2] });
            }
            m.tris.extend([([b, b + 1, b + 2], 0, u16::MAX), ([b, b + 2, b + 3], 0, u16::MAX)]);
        };
        quad(&mut m, [[0.0, 0.0, 6.0], [20.0, 0.0, 6.0], [20.0, 20.0, 6.0], [0.0, 20.0, 6.0]]);
        quad(&mut m, [[0.0, 0.0, 0.0], [0.0, 20.0, 0.0], [20.0, 20.0, 0.0], [20.0, 0.0, 0.0]]);
        // Perimeter walls, open between y = 8 and y = 12 on the west and east.
        for (a, b) in [([0.0, 0.0], [20.0, 0.0]), ([20.0, 20.0], [0.0, 20.0]), ([20.0, 0.0], [20.0, 8.0]), ([20.0, 12.0], [20.0, 20.0]),
                       ([0.0, 20.0], [0.0, 12.0]), ([0.0, 8.0], [0.0, 0.0])] {
            quad(&mut m, [[a[0], a[1], 0.0], [b[0], b[1], 0.0], [b[0], b[1], 6.0], [a[0], a[1], 6.0]]);
        }
        for x in [0.0, 20.0] {
            quad(&mut m, [[x, 8.0, 3.0], [x, 12.0, 3.0], [x, 12.0, 6.0], [x, 8.0, 6.0]]);
        }
        let p = placement([100.0, 100.0, 0.0], quat(0.0, 0.0, 0.0), 1.0, 1.0);
        let tile = grid::bounds(grid::ZMAX, 40, 39);
        let (west, north, side) = (90.0, 130.0, 80);
        let mut pixels = vec![crate::pyramid::roads3d::RoadPixel::default(); side * side];
        for (i, px) in pixels.iter_mut().enumerate() {
            let y = north - ((i / side) as f64 + 0.5) * 0.5;
            if (108.0..112.0).contains(&y) {
                px.road = 255;
                px.elevation = 0.0;
            }
        }
        let lanes = super::super::proxy3d::Lanes::from_pixels(west, north, side, pixels);
        let blocked = |tris: &[[Point; 3]]| tris.iter().any(|f| {
            let plan_y = f.iter().map(|v| v[1]).fold(f64::INFINITY, f64::min)..=f.iter().map(|v| v[1]).fold(f64::NEG_INFINITY, f64::max);
            let low = f.iter().map(|v| v[2]).fold(f64::INFINITY, f64::min);
            let on_face = f.iter().all(|v| (v[0] - 100.0).abs() < 1e-3) || f.iter().all(|v| (v[0] - 120.0).abs() < 1e-3);
            on_face && low < 2.2 && *plan_y.end() > 108.3 && *plan_y.start() < 111.7
        });
        assert!(blocked(&proxy(&p, &m, tile)), "without lane data the old proxy walls the driveway");
        let tris = proxy_with_lanes(&p, &m, tile, Some(&lanes));
        assert!(!blocked(&tris), "a wall stands in the driveway clearance");
        // The opening keeps the source header: the wall stops at 3 m (within the 0.25 m search step).
        let header = tris.iter().filter(|f| f.iter().all(|v| (v[0] - 100.0).abs() < 1e-3 && (108.0..=112.0).contains(&v[1])))
            .flat_map(|f| f.iter().map(|v| v[2])).fold(f64::INFINITY, f64::min);
        assert!((header - 3.0).abs() <= 0.26, "header bottom {header}");
        // Elsewhere the façades still reach the ground.
        assert!(tris.iter().any(|f| f.iter().all(|v| (v[0] - 100.0).abs() < 1e-3 && v[1] <= 108.001) && f.iter().any(|v| v[2] < 0.5)));
        // And the roof outline is untouched.
        let roof: f64 = tris.iter().filter(|f| f.iter().all(|v| (v[2] - 6.0).abs() < 1e-3)).map(|f| {
            let (a, b, c) = (f[0], f[1], f[2]);
            ((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])).abs() * 0.5
        }).sum();
        assert!((roof - 400.0).abs() < 1e-3, "roof {roof}");
    }

    #[test]
    fn enclosed_hall_keeps_its_walls_to_the_ground() {
        // A 30 x 30 m hall 10 m tall with an interior ceiling at 9.6 m: the
        // ceiling is not an overhang, so the façade still reaches the ground.
        let mut m = block(30.0, 30.0, 10.0, 0.0, 0.0);
        let base = m.verts.len() as u32;
        for (x, y) in [(0.2, 0.2), (29.8, 0.2), (29.8, 29.8), (0.2, 29.8)] {
            m.verts.push(Vert { p: [x, y, 9.6], rgba: [255; 4], uv: [0.0; 2] });
        }
        m.tris.extend([([base, base + 2, base + 1], 0, u16::MAX), ([base, base + 3, base + 2], 0, u16::MAX)]);
        let p = placement([100.0, 100.0, 0.0], quat(12.0, 0.0, 0.0), 1.0, 1.0);
        let tile = grid::bounds(grid::ZMAX, 40, 39);
        let tris = proxy(&p, &m, tile);
        let raster = Raster::new([90.0, 90.0, 140.0, 140.0]);
        let street = enclosed(&raster, &tris, 2.0);
        let centre = p.place([15.0, 15.0, 0.0]);
        let i = ((raster.north - centre[1]) / CELL) as usize * raster.w + ((centre[0] - raster.west) / CELL) as usize;
        assert!(street[i], "the hall is solid at street level");
        let low = tris.iter().filter(|f| f.iter().any(|v| v[2] < 1.0)).count();
        assert!(low >= 8, "four façades reach the ground ({low} low triangles)");
    }

    #[test]
    fn overhang_stops_at_its_soffit_and_keeps_the_street_open() {
        // A 20 x 20 m block 9 m tall with a 4 m deep canopy on its east side
        // (soffit at 4 m, top 4.4 m): the canopy edge gets a fascia, not a wall
        // to the ground, and a wall stands at the set-back façade.
        let mut m = block(20.0, 20.0, 9.0, 0.0, 0.0);
        let base = m.verts.len() as u32;
        for (x, y, z) in [(20.0, 0.0, 4.0), (24.0, 0.0, 4.0), (24.0, 20.0, 4.0), (20.0, 20.0, 4.0),
                          (20.0, 0.0, 4.4), (24.0, 0.0, 4.4), (24.0, 20.0, 4.4), (20.0, 20.0, 4.4)] {
            m.verts.push(Vert { p: [x, y, z], rgba: [255; 4], uv: [0.0; 2] });
        }
        m.tris.extend([([base + 4, base + 5, base + 6], 0, u16::MAX), ([base + 4, base + 6, base + 7], 0, u16::MAX),
                       ([base, base + 2, base + 1], 0, u16::MAX), ([base, base + 3, base + 2], 0, u16::MAX)]);
        let p = placement([100.0, 100.0, 0.0], quat(0.0, 0.0, 0.0), 1.0, 1.0);
        let tile = grid::bounds(grid::ZMAX, 40, 39);
        let tris = proxy(&p, &m, tile);
        let raster = Raster::new([95.0, 95.0, 130.0, 125.0]);
        let street = enclosed(&raster, &tris, 2.0);
        let cell = |x: f64, y: f64| {
            let i = ((raster.north - y) / CELL) as usize * raster.w + ((x - raster.west) / CELL) as usize;
            street[i]
        };
        assert!(cell(110.0, 110.0), "the block interior is solid at street level");
        assert!(!cell(122.0, 110.0), "the canopy keeps the street open below its soffit");
        let fascia = tris.iter().any(|f| f.iter().all(|v| (v[0] - 124.0).abs() < 1e-3) && f.iter().any(|v| (v[2] - 4.0).abs() < 1e-3));
        assert!(fascia, "the canopy edge ends at the soffit");
        assert!(!tris.iter().any(|f| f.iter().all(|v| (v[0] - 124.0).abs() < 1e-3) && f.iter().any(|v| v[2] < 3.9)),
            "no wall drops from the canopy edge to the ground");
    }
}
