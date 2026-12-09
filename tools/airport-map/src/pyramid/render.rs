//! Render one 512 m block (2x2 level-ZMAX tiles) of the oblique map.
//!
//! Projection: terrain is drawn top-down; a structure point h metres above
//! the structure's base is drawn at xy + roof_shift() * h, exactly the shift
//! the picker inverts. Along one projection ray the camera sees the highest
//! h first, so the depth rule is "structures over terrain, then larger h";
//! between terrain pieces the higher surface wins (skirts overlap).
//!
//! Each tile is rasterized at 2x supersampling over its area plus a margin,
//! downsampled, then shaded at output resolution: triangle-normal light,
//! ambient occlusion and contact shadows from the visible-surface height
//! field, water with depth tint and a shoreline, and holes filled from the
//! coarse 8 m layer so no pixel is ever transparent.

use super::cache::{self, LAYER_DECAL};
use super::grid::{self, TILE_PX};
use super::placements::{Kind, Placement};
use super::water::{Quads, WaterQuad};
use std::collections::HashMap;
use std::path::Path;
use std::sync::Arc;

pub const SS: usize = 2;
pub const MARGIN_M: f64 = 24.0;
const OUT_MPP: f64 = grid::MAX_MPP;
const RASTER_MPP: f64 = OUT_MPP / SS as f64;
pub const OUT_W: usize = TILE_PX + 2 * (MARGIN_M / OUT_MPP) as usize; // 608
const RAS_W: usize = OUT_W * SS;
const MARGIN_PX: usize = (MARGIN_M / OUT_MPP) as usize; // 48
/// Direction toward the sun, world (east, north, up): from the north-west.
const SUN: [f64; 3] = [-0.42, 0.52, 0.744];
const STRUCTURE_KEY: f32 = 1.0e6;

#[derive(Clone, Copy)]
pub struct PTri {
    /// Projected game-metre coordinates.
    x: [f32; 3],
    y: [f32; 3],
    /// Depth key: terrain world z, or STRUCTURE_KEY + height above base.
    key: [f32; 3],
    /// World z (water depth, decal matching, AO).
    z: [f32; 3],
    /// Height above the structure base (0 for terrain): the pick shift.
    h: [f32; 3],
    rgb: [[u8; 3]; 3],
    alpha: [u8; 3],
    light: f32,
    layer: u8,
    pid: u32,
    min: [f32; 2],
    max: [f32; 2],
}

/// Coarse fallback layers on the old 8 m lattice.
pub struct Fallback {
    pub west: f64,
    pub north: f64,
    pub spacing: f64,
    pub width: usize,
    pub height: usize,
    /// Terrain height in metres; NaN where unknown.
    pub z: Vec<f32>,
    /// Old relief colour (sRGB); alpha 0 where unknown.
    pub rgba: Vec<[u8; 4]>,
}

impl Fallback {
    fn sample(&self, x: f64, y: f64) -> (Option<f32>, Option<[u8; 3]>) {
        let fx = ((x - self.west) / self.spacing - 0.5).clamp(0.0, (self.width - 1) as f64);
        let fy = ((self.north - y) / self.spacing - 0.5).clamp(0.0, (self.height - 1) as f64);
        let (x0, y0) = (fx.floor() as usize, fy.floor() as usize);
        let (x1, y1) = ((x0 + 1).min(self.width - 1), (y0 + 1).min(self.height - 1));
        let (tx, ty) = ((fx - x0 as f64) as f32, (fy - y0 as f64) as f32);
        let idx = [(x0, y0, (1.0 - tx) * (1.0 - ty)), (x1, y0, tx * (1.0 - ty)), (x0, y1, (1.0 - tx) * ty), (x1, y1, tx * ty)];
        let (mut zs, mut zw, mut cs, mut cw) = (0.0f32, 0.0f32, [0.0f32; 3], 0.0f32);
        for (x, y, w) in idx {
            let i = y * self.width + x;
            if self.z[i].is_finite() {
                zs += self.z[i] * w;
                zw += w;
            }
            let c = self.rgba[i];
            if c[3] > 0 {
                for k in 0..3 {
                    cs[k] += c[k] as f32 * w;
                }
                cw += w;
            }
        }
        (
            (zw > 0.01).then(|| zs / zw),
            (cw > 0.01).then(|| cs.map(|v| (v / cw).round() as u8)),
        )
    }
}

pub struct TileOut {
    pub x: u32,
    pub y: u32,
    /// TILE_PX^2 sRGB pixels.
    pub rgb: Vec<u8>,
    /// Pick: height above base in centimetres, and placement id (0 = ground/water).
    pub pick_h: Vec<u16>,
    pub pick_id: Vec<u32>,
    pub land_px: usize,
    pub hole_px: usize,
    pub fallback_px: usize,
    pub water_px: usize,
}

pub struct BlockStats {
    pub placements: usize,
    pub triangles: usize,
    pub missing_members: Vec<String>,
}

fn sun_light(n: [f64; 3], structure: bool) -> f32 {
    let len = (n[0] * n[0] + n[1] * n[1] + n[2] * n[2]).sqrt();
    if len <= 0.0 {
        return 1.0;
    }
    let n = n.map(|v| v / len);
    let ndl = (n[0] * SUN[0] + n[1] * SUN[1] + n[2] * SUN[2]).max(0.0);
    // Normalized so flat ground facing up sits at 1.0.
    let flat = SUN[2];
    let lit = if structure {
        // Walls keep more ambient so facades read, roofs stay bright.
        0.58 + 0.42 * ndl / flat
    } else {
        0.50 + 0.50 * ndl / flat
    };
    lit.clamp(0.35, 1.25) as f32
}

/// Transform every placement's member triangles into projected game space
/// and bin them to the block's tiles (with margin).
pub fn prepare_block(
    tiles: &[(u32, u32)],
    placements: &[&Placement],
    cache_dir: &Path,
    resources: &mut HashMap<String, Option<Arc<cache::Resource>>>,
) -> (Vec<Vec<PTri>>, BlockStats) {
    let mut bins: Vec<Vec<PTri>> = vec![Vec::new(); tiles.len()];
    let tile_boxes: Vec<[f64; 4]> = tiles.iter().map(|&(x, y)| {
        let b = grid::bounds(grid::ZMAX, x, y);
        [b[0] - MARGIN_M, b[1] - MARGIN_M, b[2] + MARGIN_M, b[3] + MARGIN_M]
    }).collect();
    let mut stats = BlockStats { placements: 0, triangles: 0, missing_members: Vec::new() };
    for p in placements {
        let offset = p.resource.rsplit_once('@').map_or(p.resource.as_str(), |(_, o)| o);
        let res = resources.entry(p.resource.clone()).or_insert_with(|| {
            cache::read(&cache_dir.join(format!("{offset}.tmc"))).ok().map(Arc::new)
        });
        let Some(res) = res.clone() else {
            stats.missing_members.push(format!("{} ({})", p.member, p.resource));
            continue;
        };
        // Grouped drawables address one member; single drawables have one.
        let member = res.members.iter().find(|m| m.name == p.member)
            .or_else(|| (res.members.len() == 1).then(|| &res.members[0]));
        let Some(member) = member else {
            stats.missing_members.push(format!("{} ({})", p.member, p.resource));
            continue;
        };
        stats.placements += 1;
        let structure = p.kind == Kind::Structure;
        let world: Vec<[f64; 3]> = member.verts.iter().map(|v| p.place(v.p)).collect();
        let base = if structure {
            world.iter().map(|w| w[2]).fold(f64::INFINITY, f64::min)
        } else {
            0.0
        };
        let roof = grid::roof_shift();
        for &(t, layer) in &member.tris {
            let w = t.map(|i| world[i as usize]);
            let ab = [w[1][0] - w[0][0], w[1][1] - w[0][1], w[1][2] - w[0][2]];
            let ac = [w[2][0] - w[0][0], w[2][1] - w[0][1], w[2][2] - w[0][2]];
            let mut n = [ab[1] * ac[2] - ab[2] * ac[1], ab[2] * ac[0] - ab[0] * ac[2], ab[0] * ac[1] - ab[1] * ac[0]];
            if n[2] < 0.0 && !structure {
                n = n.map(|v| -v);
            }
            let h = w.map(|v| if structure { (v[2] - base).max(0.0) } else { 0.0 });
            let x: [f64; 3] = std::array::from_fn(|i| w[i][0] + roof[0] * h[i]);
            let y: [f64; 3] = std::array::from_fn(|i| w[i][1] + roof[1] * h[i]);
            let (minx, maxx) = (x[0].min(x[1]).min(x[2]), x[0].max(x[1]).max(x[2]));
            let (miny, maxy) = (y[0].min(y[1]).min(y[2]), y[0].max(y[1]).max(y[2]));
            // Degenerate in projection: nothing to draw.
            let area2 = (x[1] - x[0]) * (y[2] - y[0]) - (x[2] - x[0]) * (y[1] - y[0]);
            if area2.abs() < 1e-8 {
                continue;
            }
            let v = t.map(|i| member.verts[i as usize]);
            let tri = PTri {
                x: x.map(|v| v as f32),
                y: y.map(|v| v as f32),
                key: std::array::from_fn(|i| if structure { STRUCTURE_KEY + h[i] as f32 } else { w[i][2] as f32 }),
                z: w.map(|v| v[2] as f32),
                h: h.map(|v| v as f32),
                rgb: v.map(|v| [v.rgba[0], v.rgba[1], v.rgba[2]]),
                alpha: v.map(|v| v.rgba[3]),
                light: if layer == LAYER_DECAL { 1.0 } else { sun_light(n, structure) },
                layer,
                pid: if structure { p.pid } else { 0 },
                min: [minx as f32, miny as f32],
                max: [maxx as f32, maxy as f32],
            };
            for (bin, b) in bins.iter_mut().zip(&tile_boxes) {
                if maxx >= b[0] && minx <= b[2] && maxy >= b[1] && miny <= b[3] {
                    bin.push(tri);
                }
            }
            stats.triangles += 1;
        }
    }
    (bins, stats)
}

struct Raster {
    key: Vec<f32>,
    z: Vec<f32>,
    h: Vec<f32>,
    rgb: Vec<[u8; 3]>,
    pid: Vec<u32>,
}

#[inline]
fn edge(ax: f32, ay: f32, bx: f32, by: f32, px: f32, py: f32) -> f32 {
    (bx - ax) * (py - ay) - (by - ay) * (px - ax)
}

fn rasterize(tris: &[PTri], west: f64, north: f64) -> Raster {
    let n = RAS_W * RAS_W;
    let mut r = Raster {
        key: vec![f32::NEG_INFINITY; n],
        z: vec![f32::NAN; n],
        h: vec![0.0; n],
        rgb: vec![[0; 3]; n],
        pid: vec![0; n],
    };
    let ox = (west - MARGIN_M) as f32;
    let oy = (north + MARGIN_M) as f32;
    let inv = (1.0 / RASTER_MPP) as f32;
    let mut order: Vec<&PTri> = tris.iter().collect();
    // Opaque first, decals after (they blend onto what is visible).
    order.sort_by_key(|t| t.layer);
    for t in order {
        let px = t.x.map(|v| (v - ox) * inv);
        let py = t.y.map(|v| (oy - v) * inv);
        let area = edge(px[0], py[0], px[1], py[1], px[2], py[2]);
        if area.abs() < 1e-6 {
            continue;
        }
        let x0 = (px[0].min(px[1]).min(px[2]) - 0.5).ceil().max(0.0) as usize;
        let x1 = ((px[0].max(px[1]).max(px[2]) - 0.5).floor() + 1.0).clamp(0.0, RAS_W as f32) as usize;
        let y0 = (py[0].min(py[1]).min(py[2]) - 0.5).ceil().max(0.0) as usize;
        let y1 = ((py[0].max(py[1]).max(py[2]) - 0.5).floor() + 1.0).clamp(0.0, RAS_W as f32) as usize;
        if x0 >= x1 || y0 >= y1 {
            continue;
        }
        let inv_area = 1.0 / area;
        let decal = t.layer == LAYER_DECAL;
        for yy in y0..y1 {
            let cy = yy as f32 + 0.5;
            let row = yy * RAS_W;
            for xx in x0..x1 {
                let cx = xx as f32 + 0.5;
                let w0 = edge(px[1], py[1], px[2], py[2], cx, cy) * inv_area;
                let w1 = edge(px[2], py[2], px[0], py[0], cx, cy) * inv_area;
                let w2 = 1.0 - w0 - w1;
                if w0 < -1e-5 || w1 < -1e-5 || w2 < -1e-5 {
                    continue;
                }
                let i = row + xx;
                let z = w0 * t.z[0] + w1 * t.z[1] + w2 * t.z[2];
                if decal {
                    if !r.z[i].is_finite() || (z - r.z[i]).abs() > 0.35 {
                        continue;
                    }
                    let a = (w0 * t.alpha[0] as f32 + w1 * t.alpha[1] as f32 + w2 * t.alpha[2] as f32) / 255.0;
                    let a = a.clamp(0.0, 1.0) * 0.85;
                    for c in 0..3 {
                        let src = w0 * t.rgb[0][c] as f32 + w1 * t.rgb[1][c] as f32 + w2 * t.rgb[2][c] as f32;
                        r.rgb[i][c] = (r.rgb[i][c] as f32 * (1.0 - a) + src * a).round().clamp(0.0, 255.0) as u8;
                    }
                    continue;
                }
                let key = w0 * t.key[0] + w1 * t.key[1] + w2 * t.key[2];
                if key <= r.key[i] {
                    continue;
                }
                r.key[i] = key;
                r.z[i] = z;
                r.h[i] = w0 * t.h[0] + w1 * t.h[1] + w2 * t.h[2];
                r.pid[i] = t.pid;
                for c in 0..3 {
                    let v = (w0 * t.rgb[0][c] as f32 + w1 * t.rgb[1][c] as f32 + w2 * t.rgb[2][c] as f32) * t.light;
                    r.rgb[i][c] = v.round().clamp(0.0, 255.0) as u8;
                }
            }
        }
    }
    r
}

pub fn srgb_lin(v: u8) -> f32 {
    let c = v as f32 / 255.0;
    if c <= 0.04045 { c / 12.92 } else { ((c + 0.055) / 1.055).powf(2.4) }
}

pub fn lin_srgb(c: f32) -> u8 {
    let c = c.clamp(0.0, 1.0);
    let v = if c <= 0.0031308 { c * 12.92 } else { 1.055 * c.powf(1.0 / 2.4) - 0.055 };
    (v * 255.0).round() as u8
}

/// Shade one tile from its binned triangles.
pub fn render_tile(
    (tx, ty): (u32, u32),
    tris: &[PTri],
    quads: &Quads,
    fallback: &Fallback,
) -> TileOut {
    let b = grid::bounds(grid::ZMAX, tx, ty);
    let (west, north) = (b[0], b[3]);
    let ras = rasterize(tris, west, north);
    // Downsample to output resolution. The top-keyed sample owns z, h, pid.
    let n = OUT_W * OUT_W;
    let mut col = vec![[0.0f32; 3]; n];
    let mut z = vec![f32::NAN; n];
    let mut h = vec![0.0f32; n];
    let mut pid = vec![0u32; n];
    let mut covered = vec![false; n];
    for oy in 0..OUT_W {
        for ox in 0..OUT_W {
            let o = oy * OUT_W + ox;
            let (mut sum, mut cnt, mut best) = ([0.0f32; 3], 0, f32::NEG_INFINITY);
            for sy in 0..SS {
                for sx in 0..SS {
                    let i = (oy * SS + sy) * RAS_W + ox * SS + sx;
                    if ras.key[i] == f32::NEG_INFINITY {
                        continue;
                    }
                    for c in 0..3 {
                        sum[c] += srgb_lin(ras.rgb[i][c]);
                    }
                    cnt += 1;
                    if ras.key[i] > best {
                        best = ras.key[i];
                        z[o] = ras.z[i];
                        h[o] = ras.h[i];
                        pid[o] = ras.pid[i];
                    }
                }
            }
            if cnt > 0 {
                col[o] = sum.map(|v| v / cnt as f32);
                covered[o] = true;
            }
        }
    }
    // Fill holes from the coarse layer: never transparent.
    let px_x = |ox: usize| west - MARGIN_M + (ox as f64 + 0.5) * OUT_MPP;
    let px_y = |oy: usize| north + MARGIN_M - (oy as f64 + 0.5) * OUT_MPP;
    let mut fallback_px = 0;
    let mut hole_px = 0;
    let mut from_fallback = vec![false; n];
    for oy in 0..OUT_W {
        for ox in 0..OUT_W {
            let o = oy * OUT_W + ox;
            if covered[o] {
                continue;
            }
            let (fz, fc) = fallback.sample(px_x(ox), px_y(oy));
            if let Some(fz) = fz {
                z[o] = fz;
            }
            if let Some(fc) = fc {
                col[o] = fc.map(srgb_lin);
            } else {
                col[o] = [srgb_lin(122), srgb_lin(124), srgb_lin(112)];
            }
            from_fallback[o] = true;
        }
    }
    // Water surface per output pixel.
    let mut water = vec![f32::NAN; n];
    let local: Vec<&WaterQuad> = quads.near([west - MARGIN_M, b[1] - MARGIN_M, b[2] + MARGIN_M, north + MARGIN_M]);
    if !local.is_empty() {
        for oy in 0..OUT_W {
            let y = px_y(oy);
            for ox in 0..OUT_W {
                let x = px_x(ox);
                let mut top = f32::NAN;
                for q in &local {
                    if q.covers(x, y) && !(top >= q.z) {
                        top = q.z;
                    }
                }
                water[oy * OUT_W + ox] = top;
            }
        }
    }
    // Visible surface height for occlusion and shadows.
    let surface: Vec<f32> = (0..n).map(|o| {
        let s = if z[o].is_finite() { z[o] } else { 0.0 };
        if water[o].is_finite() && water[o] > s { water[o] } else { s }
    }).collect();
    let mut rgb = vec![0u8; TILE_PX * TILE_PX * 3];
    let mut pick_h = vec![0u16; TILE_PX * TILE_PX];
    let mut pick_id = vec![0u32; TILE_PX * TILE_PX];
    let (mut land_px, mut water_px) = (0usize, 0usize);
    const DIRS: [(f32, f32); 8] = [
        (1.0, 0.0), (0.7071, 0.7071), (0.0, 1.0), (-0.7071, 0.7071),
        (-1.0, 0.0), (-0.7071, -0.7071), (0.0, -1.0), (0.7071, -0.7071),
    ];
    // Toward the sun in pixel space (west = -x, north = -y).
    let sun_dir = {
        let (dx, dy) = (SUN[0] as f32, -(SUN[1] as f32));
        let l = (dx * dx + dy * dy).sqrt();
        (dx / l, dy / l)
    };
    let sun_tan = (SUN[2] / (SUN[0] * SUN[0] + SUN[1] * SUN[1]).sqrt()) as f32;
    let at = |x: i32, y: i32| -> f32 {
        let x = x.clamp(0, OUT_W as i32 - 1) as usize;
        let y = y.clamp(0, OUT_W as i32 - 1) as usize;
        surface[y * OUT_W + x]
    };
    let mpp = OUT_MPP as f32;
    for oy in MARGIN_PX..MARGIN_PX + TILE_PX {
        for ox in MARGIN_PX..MARGIN_PX + TILE_PX {
            let o = oy * OUT_W + ox;
            let s = surface[o];
            // Ambient occlusion: mean horizon elevation over 8 directions, 3 radii.
            let mut occ = 0.0f32;
            for (dx, dy) in DIRS {
                let mut worst = 0.0f32;
                for r in [2.0f32, 6.0, 16.0] {
                    let q = at(ox as i32 + (dx * r).round() as i32, oy as i32 + (dy * r).round() as i32);
                    let slope = (q - s - 0.15) / (r * mpp);
                    worst = worst.max(slope);
                }
                occ += (worst.atan() / std::f32::consts::FRAC_PI_2).clamp(0.0, 1.0);
            }
            let ao = 1.0 - 0.75 * (occ / 8.0);
            // Contact shadow: march toward the sun over 24 m.
            let mut shadow = 0.0f32;
            let mut t = 1.0f32;
            while t <= 48.0 {
                let q = at(ox as i32 + (sun_dir.0 * t).round() as i32, oy as i32 + (sun_dir.1 * t).round() as i32);
                let rise = q - s - t * mpp * sun_tan;
                if rise > 0.1 {
                    shadow = shadow.max((rise / 1.5).min(1.0));
                    if shadow >= 1.0 {
                        break;
                    }
                }
                t += if t < 8.0 { 1.0 } else { 2.0 };
            }
            let mut c = col[o].map(|v| v * ao * (1.0 - 0.38 * shadow));
            let ground = if z[o].is_finite() { z[o] } else { f32::NEG_INFINITY };
            let is_water = water[o].is_finite() && water[o] > ground + 0.02 && pid[o] == 0;
            if is_water {
                let depth = (water[o] - ground).min(60.0);
                let shallow = [srgb_lin(104), srgb_lin(170), srgb_lin(170)];
                let deep = [srgb_lin(22), srgb_lin(72), srgb_lin(96)];
                let k = 1.0 - (-depth / 5.0).exp();
                let see = (-depth / 1.2).exp() * 0.45;
                c = std::array::from_fn(|i| {
                    let tint = shallow[i] * (1.0 - k) + deep[i] * k;
                    tint * (1.0 - see) + col[o][i] * see
                });
                if depth < 0.35 {
                    let foam = 1.0 - depth / 0.35;
                    c = c.map(|v| v * (1.0 - 0.45 * foam) + 0.80 * 0.45 * foam);
                }
                water_px += 1;
            } else {
                land_px += 1;
            }
            // Gentle grade: lift texture averages that read dull from above.
            let luma = 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
            c = c.map(|v| (luma + (v - luma) * 1.18).max(0.0) * 1.08);
            let out = (oy - MARGIN_PX) * TILE_PX + (ox - MARGIN_PX);
            for k in 0..3 {
                rgb[out * 3 + k] = lin_srgb(c[k]);
            }
            if from_fallback[o] {
                if z[o].is_finite() || !is_water {
                    fallback_px += 1;
                }
                if !z[o].is_finite() && !is_water {
                    hole_px += 1;
                }
            }
            pick_h[out] = (h[o] * 100.0).round().clamp(0.0, 65535.0) as u16;
            pick_id[out] = pid[o];
        }
    }
    TileOut { x: tx, y: ty, rgb, pick_h, pick_id, land_px, hole_px, fallback_px, water_px }
}
