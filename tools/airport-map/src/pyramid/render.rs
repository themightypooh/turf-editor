//! Render one 512 m block (2x2 level-ZMAX tiles) of the oblique map, in the
//! clean style of the original airport preview: a small ground palette
//! (concrete, apron, asphalt, grass with a light edge, sand, water), light
//! roofs over cool grey walls, and a soft shadow down and away from the sun.
//!
//! Projection: terrain is drawn top-down; a structure point h metres above
//! the structure's base is drawn at xy + roof_shift() * h, exactly the shift
//! the picker inverts. Along one projection ray the camera sees the highest
//! h first, so the depth rule is "structures over terrain, then larger h";
//! between terrain pieces the higher surface wins (skirts overlap).
//!
//! Each tile is rasterized at 2x supersampling over its area plus a margin,
//! downsampled, then shaded at output resolution. Holes are filled from the
//! coarse 8 m layer so no pixel is ever transparent.

use super::cache::{self, LAYER_DECAL, LAYER_WATER, LookMap, NO_LOOK};
use super::grid::{self, TILE_PX};
use super::placements::{Kind, Placement};
use super::water::{Quads, WaterQuad};
use std::collections::HashMap;
use std::path::Path;
use std::sync::{Arc, Mutex};

pub const SS: usize = 2;
pub const MARGIN_M: f64 = 24.0;
const OUT_MPP: f64 = grid::MAX_MPP;
const RASTER_MPP: f64 = OUT_MPP / SS as f64;
pub const OUT_W: usize = TILE_PX + 2 * (MARGIN_M / OUT_MPP) as usize; // 608
pub(super) const RAS_W: usize = OUT_W * SS;
pub(super) const MARGIN_PX: usize = (MARGIN_M / OUT_MPP) as usize; // 48
/// Direction toward the sun, world (east, north, up): from the north-west.
pub(super) const SUN: [f64; 3] = [-0.42, 0.52, 0.744];
const STRUCTURE_KEY: f32 = 1.0e6;
const NONE: u32 = u32::MAX;

/// The airport preview's palette.
pub(super) mod style {
    pub const CONCRETE: [u8; 3] = [162, 169, 166];
    pub const APRON: [u8; 3] = [141, 151, 153];
    pub const ASPHALT: [u8; 3] = [112, 121, 124];
    pub const GRASS: [u8; 3] = [127, 151, 130];
    pub const GRASS_DARK: [u8; 3] = [112, 139, 117];
    pub const GRASS_EDGE: [u8; 3] = [173, 186, 166];
    pub const SAND: [u8; 3] = [178, 175, 156];
    pub const DIRT: [u8; 3] = [152, 153, 136];
    /// Wet sand at the waterline (3D terrain only).
    pub const WET_SAND: [u8; 3] = [160, 155, 137];
    pub const WATER_SHALLOW: [u8; 3] = [128, 168, 172];
    pub const WATER_DEEP: [u8; 3] = [88, 131, 146];
    pub const SHORE: [u8; 3] = [196, 208, 200];
    pub const SHADOW: [u8; 3] = [32, 58, 65];
    pub const UNKNOWN: [u8; 3] = [150, 158, 152];
}

/// Snap a material's average colour to the palette, so ground reads as a
/// few clean surfaces instead of photographic texture.
pub fn style_ground(c: [u8; 3]) -> [u8; 3] {
    let [r, g, b] = c.map(i32::from);
    let max = r.max(g).max(b);
    let min = r.min(g).min(b);
    let sat = max - min;
    let luma = (2126 * r + 7152 * g + 722 * b) / 10000;
    if g - r.max(b) > 3 && sat > 10 {
        return if luma < 72 { style::GRASS_DARK } else { style::GRASS };
    }
    // Olive (dry grass, scrub) reads as lawn; only clearly warm colours are sand.
    if g >= b && sat > 14 && r - g < 14 {
        return if luma < 72 { style::GRASS_DARK } else { style::GRASS };
    }
    if r >= g && g >= b && sat > 20 {
        return if luma > 110 { style::SAND } else { style::DIRT };
    }
    if luma < 70 {
        style::ASPHALT
    } else if luma < 118 {
        style::APRON
    } else {
        style::CONCRETE
    }
}

/// Terrain material layers: pale beige layers are beach sand or dunes even
/// though their hue sits near olive. Olive grass and scrub are far darker with
/// much less blue. Map-art fallback colours keep [style_ground], where pale
/// beige marks urban ground rather than sand.
pub fn style_terrain(c: [u8; 3]) -> [u8; 3] {
    let [r, g, b] = c.map(i32::from);
    let luma = (2126 * r + 7152 * g + 722 * b) / 10000;
    let sat = r.max(g).max(b) - r.min(g).min(b);
    if r >= g && g >= b && luma > 150 && sat >= 14 && b * 100 >= r * 80 {
        return style::SAND;
    }
    // Darker warm beige with plenty of blue is wet sand or packed dirt, not
    // olive lawn; neutral grey pavement (low saturation) is left alone.
    if r >= g && g >= b && luma > 100 && sat >= 24 && b * 100 >= r * 70 {
        return style::WET_SAND;
    }
    style_ground(c)
}

pub(super) fn roof_colour(light: f64) -> [u8; 3] {
    let s = (196.0 + 26.0 * light).clamp(168.0, 222.0) as u8;
    [s, s - 2, s - 7]
}

/// Walls: cool grey, darker toward the foot (t = height fraction).
pub(super) fn wall_colour(t: f64) -> [u8; 3] {
    let s = (118.0 + 30.0 * t.clamp(0.0, 1.0)).round() as u8;
    [s - 10, s + 4, s + 9]
}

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
    uv: [[f32; 2]; 3],
    /// Index into the block's looks, or NONE.
    look: u32,
    pub(super) light: f32,
    layer: u8,
    pid: u32,
    /// Roof of a structure, kept at its footprint: walls are synthesized from it.
    roof: bool,
}

impl PTri {
    /// Diagnostic: a kept ground decal as "x y r g b a area" (TURF_DECAL_DUMP).
    pub(super) fn decal_row(&self) -> Option<String> {
        (self.layer == LAYER_DECAL).then(|| {
            let area = ((self.x[1] - self.x[0]) * (self.y[2] - self.y[0]) - (self.x[2] - self.x[0]) * (self.y[1] - self.y[0])).abs() * 0.5;
            let [r, g, b] = self.rgb[0];
            format!("{:.1} {:.1} {r} {g} {b} {} {area:.3}", (self.x[0] + self.x[1] + self.x[2]) / 3.0,
                (self.y[0] + self.y[1] + self.y[2]) / 3.0, self.alpha.iter().max().unwrap_or(&0))
        })
    }

    pub(super) fn prepare_preview_ground(&mut self) -> bool {
        self.light = 1.0;
        if self.layer != LAYER_DECAL {
            return true;
        }
        let [r, g, b] = self.rgb[0].map(u32::from);
        let luma = (2126 * r + 7152 * g + 722 * b) / 10000;
        // Pure white is an untinted mask texture (tyre and mowing marks,
        // foam), not paint: it drew bright scribbles across lots and lawns.
        // Beige-tinted pale decals (warm but barely saturated) are tyre
        // scribbles, scuffs and dirt over lots and verges; paint is neutral
        // white or a strongly saturated yellow.
        let (hi, lo) = (r.max(g).max(b), r.min(g).min(b));
        let beige = r >= b + 9 && hi - lo <= 40;
        luma >= 165 && !beige && self.alpha.iter().copied().max().unwrap_or(0) >= 80
            && self.rgb.iter().any(|c| *c != [255, 255, 255])
    }
}

/// A four-layer terrain material ready to draw: weights map and its four
/// layer colours in the palette, linear.
pub struct BlockLook {
    map: Arc<LookMap>,
    colours: [[f32; 3]; 4],
    /// Which layers are grass: any real share of grass reads as lawn.
    grass: [bool; 4],
}

fn is_grass(c: [u8; 3]) -> bool {
    c == style::GRASS || c == style::GRASS_DARK
}

/// Lookup maps shared by every block of a build.
#[derive(Default)]
pub struct LookStore {
    maps: Mutex<HashMap<String, Option<Arc<LookMap>>>>,
}

impl LookStore {
    fn get(&self, cache_dir: &Path, hash: &str) -> Option<Arc<LookMap>> {
        if let Some(found) = self.maps.lock().unwrap().get(hash) {
            return found.clone();
        }
        let map = cache::read_look(&cache::look_path(cache_dir, hash)).ok().map(|m| Arc::new(m.smoothed(2)));
        self.maps.lock().unwrap().insert(hash.to_owned(), map.clone());
        map
    }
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
    pub(super) fn sample(&self, x: f64, y: f64) -> (Option<f32>, Option<[u8; 3]>) {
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

impl Fallback {
    /// Ground colour in the palette, linear: each of the four lattice
    /// samples is snapped to the palette first and the results blend, so
    /// palette classes fade into each other instead of switching along the
    /// straight lines of the 8 m lattice.
    pub(super) fn sample_styled(&self, x: f64, y: f64) -> [f32; 3] {
        let fx = ((x - self.west) / self.spacing - 0.5).clamp(0.0, (self.width - 1) as f64);
        let fy = ((self.north - y) / self.spacing - 0.5).clamp(0.0, (self.height - 1) as f64);
        let (x0, y0) = (fx.floor() as usize, fy.floor() as usize);
        let (x1, y1) = ((x0 + 1).min(self.width - 1), (y0 + 1).min(self.height - 1));
        let (tx, ty) = ((fx - x0 as f64) as f32, (fy - y0 as f64) as f32);
        let mut sum = [0.0f32; 3];
        let mut weight = 0.0;
        for (x, y, w) in [(x0, y0, (1.0 - tx) * (1.0 - ty)), (x1, y0, tx * (1.0 - ty)), (x0, y1, (1.0 - tx) * ty), (x1, y1, tx * ty)] {
            let c = self.rgba[y * self.width + x];
            if c[3] == 0 || w <= 0.0 {
                continue;
            }
            let styled = style_ground([c[0], c[1], c[2]]).map(srgb_lin);
            for k in 0..3 {
                sum[k] += styled[k] * w;
            }
            weight += w;
        }
        if weight < 0.01 {
            return style::UNKNOWN.map(srgb_lin);
        }
        sum.map(|v| v / weight)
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

fn unit(n: [f64; 3]) -> Option<[f64; 3]> {
    let len = (n[0] * n[0] + n[1] * n[1] + n[2] * n[2]).sqrt();
    (len > 0.0).then(|| n.map(|v| v / len))
}

/// Gentle sun on terrain: hills read, flat ground stays its palette colour.
fn ground_light(n: [f64; 3]) -> f32 {
    let Some(n) = unit(n) else { return 1.0 };
    let ndl = (n[0] * SUN[0] + n[1] * SUN[1] + n[2] * SUN[2]).max(0.0);
    (0.70 + 0.30 * ndl / SUN[2]).clamp(0.55, 1.12) as f32
}

/// Transform every placement's member triangles into projected game space
/// and bin them to the block's tiles (with margin).
pub fn prepare_block(
    tiles: &[(u32, u32)],
    placements: &[&Placement],
    cache_dir: &Path,
    store: &LookStore,
    resources: &mut HashMap<String, Option<Arc<cache::Resource>>>,
) -> (Vec<Vec<PTri>>, Vec<BlockLook>, BlockStats) {
    let mut bins: Vec<Vec<PTri>> = vec![Vec::new(); tiles.len()];
    let mut looks: Vec<BlockLook> = Vec::new();
    let mut look_index: HashMap<String, u32> = HashMap::new();
    let tile_boxes: Vec<[f64; 4]> = tiles.iter().map(|&(x, y)| {
        let b = grid::bounds(grid::ZMAX, x, y);
        [b[0] - MARGIN_M, b[1] - MARGIN_M, b[2] + MARGIN_M, b[3] + MARGIN_M]
    }).collect();
    let mut stats = BlockStats { placements: 0, triangles: 0, missing_members: Vec::new() };
    let roof = grid::roof_shift();
    let lin = |c: [u8; 3]| c.map(srgb_lin);
    for p in placements {
        let offset = p.resource.rsplit_once('@').map_or(p.resource.as_str(), |(_, o)| o);
        let res = resources.entry(p.resource.clone()).or_insert_with(|| {
            super::prof::time(12, || cache::read(&cache_dir.join(format!("{offset}.tmc"))).ok().map(Arc::new))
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
        // This resource's looks as block looks.
        let res_looks: Vec<u32> = res.looks.iter().map(|l| {
            *look_index.entry(l.hash.clone()).or_insert_with(|| match super::prof::time(13, || store.get(cache_dir, &l.hash)) {
                Some(map) => {
                    let styled = l.colours.map(style_terrain);
                    looks.push(BlockLook { map, colours: styled.map(lin), grass: styled.map(is_grass) });
                    (looks.len() - 1) as u32
                }
                None => NONE,
            })
        }).collect();
        let world: Vec<[f64; 3]> = member.verts.iter().map(|v| p.place(v.p)).collect();
        let base = if structure {
            world.iter().map(|w| w[2]).fold(f64::INFINITY, f64::min)
        } else {
            0.0
        };
        for &(t, layer, look) in &member.tris {
            // Water on a structure (a hotel or rooftop pool) is drawn with
            // its meshes; only ground-level pools and ponds go in the raster.
            if layer == LAYER_WATER && structure {
                continue;
            }
            // Of the decals only bright ground paint stays (parking bays, taxi
            // lines); stains, tyre marks, grime and anything on a structure go.
            if layer == LAYER_DECAL {
                let c = member.verts[t[0] as usize].rgba;
                let luma = (2126 * u32::from(c[0]) + 7152 * u32::from(c[1]) + 722 * u32::from(c[2])) / 10000;
                if structure || luma < 150 {
                    continue;
                }
            }
            let w = t.map(|i| world[i as usize]);
            let ab = [w[1][0] - w[0][0], w[1][1] - w[0][1], w[1][2] - w[0][2]];
            let ac = [w[2][0] - w[0][0], w[2][1] - w[0][1], w[2][2] - w[0][2]];
            let mut n = [ab[1] * ac[2] - ab[2] * ac[1], ab[2] * ac[0] - ab[0] * ac[2], ab[0] * ac[1] - ab[1] * ac[0]];
            if n[2] < 0.0 && !structure {
                n = n.map(|v| -v);
            }
            let h = w.map(|v| if structure { (v[2] - base).max(0.0) } else { 0.0 });
            // Only roofs of structures are drawn; their walls come from paint_buildings.
            let len = (n[0] * n[0] + n[1] * n[1] + n[2] * n[2]).sqrt();
            if structure && (len <= 0.0 || n[2].abs() / len <= 0.45) {
                continue;
            }
            let x: [f64; 3] = std::array::from_fn(|i| w[i][0]);
            let y: [f64; 3] = std::array::from_fn(|i| w[i][1]);
            let (minx, maxx) = (x[0].min(x[1]).min(x[2]), x[0].max(x[1]).max(x[2]));
            let (miny, maxy) = (y[0].min(y[1]).min(y[2]), y[0].max(y[1]).max(y[2]));
            // Drawn extent: a roof is drawn up to roof_shift * h away from its footprint.
            let hmax = h[0].max(h[1]).max(h[2]);
            let (maxx, maxy) = (maxx + roof[0] * hmax, maxy + roof[1] * hmax);
            let area2 = (x[1] - x[0]) * (y[2] - y[0]) - (x[2] - x[0]) * (y[1] - y[0]);
            if area2.abs() < 1e-8 {
                continue;
            }
            let v = t.map(|i| member.verts[i as usize]);
            let (rgb, light): ([[u8; 3]; 3], f32) = if structure {
                let n = if n[2] < 0.0 { n.map(|c| -c) } else { n };
                ([roof_colour((-n[0] * 0.28 + n[1] * 0.40 + n[2] * 0.68) / len); 3], 1.0)
            } else if layer == LAYER_DECAL {
                (v.map(|v| [v.rgba[0], v.rgba[1], v.rgba[2]]), 1.0)
            } else {
                (v.map(|v| style_ground([v.rgba[0], v.rgba[1], v.rgba[2]])), ground_light(n))
            };
            let tri = PTri {
                x: x.map(|v| v as f32),
                y: y.map(|v| v as f32),
                key: std::array::from_fn(|i| if structure { STRUCTURE_KEY + h[i] as f32 } else { w[i][2] as f32 }),
                z: w.map(|v| v[2] as f32),
                h: h.map(|v| v as f32),
                rgb,
                alpha: v.map(|v| v.rgba[3]),
                uv: v.map(|v| v.uv),
                look: if look == NO_LOOK || structure { NONE } else { res_looks.get(look as usize).copied().unwrap_or(NONE) },
                light,
                layer,
                pid: if structure { p.pid } else { 0 },
                roof: structure && layer != LAYER_WATER,
            };
            for (bin, b) in bins.iter_mut().zip(&tile_boxes) {
                if maxx >= b[0] && minx <= b[2] && maxy >= b[1] && miny <= b[3] {
                    bin.push(tri);
                }
            }
            stats.triangles += 1;
        }
    }
    (bins, looks, stats)
}

pub(super) struct Raster {
    key: Vec<f32>,
    pub(super) z: Vec<f32>,
    h: Vec<f32>,
    /// Linear colour.
    pub(super) col: Vec<[f32; 3]>,
    pid: Vec<u32>,
    /// Surface height of pool, fountain and pond water (-inf where none).
    pub(super) water: Vec<f32>,
}

#[inline]
fn edge(ax: f32, ay: f32, bx: f32, by: f32, px: f32, py: f32) -> f32 {
    (bx - ax) * (py - ay) - (by - ay) * (px - ax)
}

pub(super) fn rasterize(tris: &[PTri], looks: &[BlockLook], west: f64, north: f64) -> Raster {
    let n = RAS_W * RAS_W;
    let mut r = Raster {
        key: vec![f32::NEG_INFINITY; n],
        z: vec![f32::NAN; n],
        h: vec![0.0; n],
        col: vec![[0.0; 3]; n],
        pid: vec![0; n],
        water: vec![f32::NEG_INFINITY; n],
    };
    let ox = (west - MARGIN_M) as f32;
    let oy = (north + MARGIN_M) as f32;
    let inv = (1.0 / RASTER_MPP) as f32;
    let grass_lin = [style::GRASS, style::GRASS_DARK].map(|g| g.map(srgb_lin));
    let on_grass = |c: [f32; 3]| grass_lin.iter().any(|g| (0..3).map(|i| (c[i] - g[i] * 1.12).abs().min((c[i] - g[i] * 0.55).abs()).min((c[i] - g[i]).abs())).sum::<f32>() < 0.05);
    let mut order: Vec<&PTri> = tris.iter().collect();
    // Opaque first, decals after (they blend onto what is visible).
    order.sort_by_key(|t| t.layer);
    for t in order.into_iter().filter(|t| !t.roof) {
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
        let rgb_lin = t.rgb.map(|c| c.map(srgb_lin));
        let look = (t.look != NONE).then(|| &looks[t.look as usize]);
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
                if t.layer == LAYER_WATER {
                    r.water[i] = r.water[i].max(z);
                    continue;
                }
                let src: [f32; 3] = std::array::from_fn(|c| w0 * rgb_lin[0][c] + w1 * rgb_lin[1][c] + w2 * rgb_lin[2][c]);
                if decal {
                    if !r.z[i].is_finite() || (z - r.z[i]).abs() > 0.35 || r.pid[i] != 0 || on_grass(r.col[i]) {
                        continue;
                    }
                    let a = (w0 * t.alpha[0] as f32 + w1 * t.alpha[1] as f32 + w2 * t.alpha[2] as f32) / 255.0;
                    let a = a.clamp(0.0, 1.0) * 0.85;
                    for c in 0..3 {
                        r.col[i][c] = r.col[i][c] * (1.0 - a) + src[c] * t.light * a;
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
                let base = match look {
                    Some(l) => {
                        let u = w0 * t.uv[0][0] + w1 * t.uv[1][0] + w2 * t.uv[2][0];
                        let v = w0 * t.uv[0][1] + w1 * t.uv[1][1] + w2 * t.uv[2][1];
                        // The dominant layer wins, softly: clean surfaces, no streaks.
                        let raw = l.map.weights(u, v);
                        let grass: f32 = (0..4).filter(|&j| l.grass[j]).map(|j| raw[j]).sum();
                        // Lawn wherever grass has a real share, else the dominant other layer.
                        let lawn = ((grass - 0.28) / 0.14).clamp(0.0, 1.0);
                        let mix = |grassy: bool| -> [f32; 3] {
                            let k: [f32; 4] = std::array::from_fn(|j| if l.grass[j] == grassy { raw[j].max(0.0).powi(6) } else { 0.0 });
                            let sum = k.iter().sum::<f32>();
                            if sum < 1e-9 {
                                return l.colours[(0..4).find(|&j| l.grass[j] == grassy).unwrap_or(0)];
                            }
                            std::array::from_fn(|c| (0..4).map(|j| k[j] * l.colours[j][c]).sum::<f32>() / sum)
                        };
                        let (g, o) = (mix(true), mix(false));
                        std::array::from_fn(|c| g[c] * lawn + o[c] * (1.0 - lawn))
                    }
                    None => src,
                };
                r.col[i] = base.map(|c| c * t.light);
            }
        }
    }
    r
}

fn srgb_lin_exact(v: u8) -> f32 {
    let c = v as f32 / 255.0;
    if c <= 0.04045 { c / 12.92 } else { ((c + 0.055) / 1.055).powf(2.4) }
}

fn lin_srgb_exact(c: f32) -> u8 {
    let c = c.clamp(0.0, 1.0);
    let v = if c <= 0.0031308 { c * 12.92 } else { 1.055 * c.powf(1.0 / 2.4) - 0.055 };
    (v * 255.0).round() as u8
}

/// `srgb_lin_exact` for every byte: the bake calls these per pixel, and
/// `powf` dominated the ground passes.
static SRGB_LIN: std::sync::LazyLock<[f32; 256]> =
    std::sync::LazyLock::new(|| std::array::from_fn(|v| srgb_lin_exact(v as u8)));

/// `LIN_SRGB[k - 1]` is the smallest f32 in [0, 1] that `lin_srgb_exact`
/// maps to `k` or more. The function is monotonic, so the byte for any `c`
/// is the number of thresholds at or below it (checked for every f32 in
/// [0, 1] by `lin_srgb_table_matches_powf`).
static LIN_SRGB: std::sync::LazyLock<[f32; 255]> = std::sync::LazyLock::new(|| {
    std::array::from_fn(|k| {
        let want = k as u8 + 1;
        let (mut lo, mut hi) = (0u32, 1f32.to_bits());
        while lo < hi {
            let mid = lo + (hi - lo) / 2;
            if lin_srgb_exact(f32::from_bits(mid)) >= want { hi = mid } else { lo = mid + 1 }
        }
        f32::from_bits(lo)
    })
});

pub fn srgb_lin(v: u8) -> f32 {
    SRGB_LIN[v as usize]
}

pub fn lin_srgb(c: f32) -> u8 {
    if c.is_nan() {
        return lin_srgb_exact(c);
    }
    let c = c.clamp(0.0, 1.0);
    LIN_SRGB.partition_point(|&t| t <= c) as u8
}

/// Separable min (erode) or max (dilate) filter of radius r over a w x h field.
fn morph(field: &[f32], w: usize, h: usize, r: usize, max: bool) -> Vec<f32> {
    let pick = |a: f32, b: f32| if max { a.max(b) } else { a.min(b) };
    let mut tmp = field.to_vec();
    for y in 0..h {
        for x in 0..w {
            let mut v = field[y * w + x];
            for c in x.saturating_sub(r)..(x + r + 1).min(w) {
                v = pick(v, field[y * w + c]);
            }
            tmp[y * w + x] = v;
        }
    }
    let mut out = tmp.clone();
    for y in 0..h {
        for x in 0..w {
            let mut v = tmp[y * w + x];
            for c in y.saturating_sub(r)..(y + r + 1).min(h) {
                v = pick(v, tmp[c * w + x]);
            }
            out[y * w + x] = v;
        }
    }
    out
}

/// Buildings as in the airport preview: roofs rasterized at their footprint,
/// small rooftop bumps smoothed away (an opening of the height field), then
/// each roof pixel drawn at footprint + roof_shift * h with a plain wall swept
/// down to the next lower surface on its south and west sides.
fn paint_buildings(tris: &[PTri], ras: &mut Raster, west: f64, north: f64) {
    let roofs: Vec<&PTri> = tris.iter().filter(|t| t.roof).collect();
    if roofs.is_empty() {
        return;
    }
    let [rx, ry] = grid::roof_shift();
    let hmax = roofs.iter().flat_map(|t| t.h).fold(0.0f32, f32::max) as f64;
    // The roof buffer reaches further west and south than the tile: tall
    // buildings standing there are drawn into it.
    let ex = (rx * hmax / RASTER_MPP).ceil() as usize + 2;
    let es = (ry * hmax / RASTER_MPP).ceil() as usize + 2;
    let (bw, bh) = (RAS_W + ex, RAS_W + es);
    let ox = (west - MARGIN_M - ex as f64 * RASTER_MPP) as f32;
    let oy = (north + MARGIN_M) as f32;
    let inv = (1.0 / RASTER_MPP) as f32;
    let n = bw * bh;
    let mut rh = vec![f32::NEG_INFINITY; n];
    let mut rbase = vec![0.0f32; n];
    let mut rcol = vec![[0.0f32; 3]; n];
    let mut rpid = vec![0u32; n];
    for t in &roofs {
        let px = t.x.map(|v| (v - ox) * inv);
        let py = t.y.map(|v| (oy - v) * inv);
        let area = edge(px[0], py[0], px[1], py[1], px[2], py[2]);
        if area.abs() < 1e-6 {
            continue;
        }
        let x0 = (px[0].min(px[1]).min(px[2]) - 0.5).ceil().max(0.0) as usize;
        let x1 = ((px[0].max(px[1]).max(px[2]) - 0.5).floor() + 1.0).clamp(0.0, bw as f32) as usize;
        let y0 = (py[0].min(py[1]).min(py[2]) - 0.5).ceil().max(0.0) as usize;
        let y1 = ((py[0].max(py[1]).max(py[2]) - 0.5).floor() + 1.0).clamp(0.0, bh as f32) as usize;
        let inv_area = 1.0 / area;
        let col = t.rgb[0].map(srgb_lin);
        for yy in y0..y1 {
            for xx in x0..x1 {
                let (cx, cy) = (xx as f32 + 0.5, yy as f32 + 0.5);
                let w0 = edge(px[1], py[1], px[2], py[2], cx, cy) * inv_area;
                let w1 = edge(px[2], py[2], px[0], py[0], cx, cy) * inv_area;
                let w2 = 1.0 - w0 - w1;
                if w0 < -1e-5 || w1 < -1e-5 || w2 < -1e-5 {
                    continue;
                }
                let i = yy * bw + xx;
                let h = w0 * t.h[0] + w1 * t.h[1] + w2 * t.h[2];
                if h <= rh[i] {
                    continue;
                }
                rh[i] = h;
                rbase[i] = w0 * (t.z[0] - t.h[0]) + w1 * (t.z[1] - t.h[1]) + w2 * (t.z[2] - t.h[2]);
                rcol[i] = col;
                rpid[i] = t.pid;
            }
        }
    }
    // Opening: features narrower than about 2 m (vents, plant, railings) go.
    let ground: Vec<f32> = rh.iter().map(|&v| v.max(0.0)).collect();
    let opened = morph(&morph(&ground, bw, bh, 4, false), bw, bh, 4, true);
    let flat = roof_colour(0.68).map(srgb_lin);
    let order = {
        let mut o: Vec<usize> = (0..n).filter(|&i| rh[i] > 0.3).collect();
        o.sort_by(|&a, &b| opened[a].total_cmp(&opened[b]));
        o
    };
    for i in order {
        let h = opened[i].min(rh[i]);
        if h <= 0.3 {
            continue;
        }
        let col = if h < rh[i] - 0.3 { flat } else { rcol[i] };
        let (bx, by) = (i % bw, i / bw);
        // Lowest surface just south and west: the wall shows down to it.
        let below = |dx: i32, dy: i32| -> f32 {
            let (x, y) = (bx as i32 + dx, by as i32 + dy);
            if x < 0 || y < 0 || x >= bw as i32 || y >= bh as i32 { 0.0 } else { opened[y as usize * bw + x as usize].min(rh[y as usize * bw + x as usize].max(0.0)) }
        };
        let foot = below(-1, 0).min(below(0, 1)).min(below(-1, 1));
        let from = if h - foot > 0.3 { foot / h } else { 1.0 };
        let (sx, sy) = (rx as f32 * h * inv, ry as f32 * h * inv);
        let steps = ((sx.abs().max(sy.abs())) * (1.0 - from)).ceil().max(1.0) as usize;
        for s in 0..=steps {
            let t = if from >= 1.0 { 1.0 } else { from + (1.0 - from) * s as f32 / steps as f32 };
            let tx = bx as f32 + 0.5 + sx * t - ex as f32;
            let ty = by as f32 + 0.5 - sy * t;
            if tx < 0.0 || ty < 0.0 || tx >= RAS_W as f32 || ty >= RAS_W as f32 {
                continue;
            }
            let j = ty as usize * RAS_W + tx as usize;
            let key = STRUCTURE_KEY + h * t;
            if key <= ras.key[j] {
                continue;
            }
            ras.key[j] = key;
            ras.z[j] = rbase[i] + h * t;
            ras.h[j] = h * t;
            ras.pid[j] = rpid[i];
            ras.col[j] = if t >= 1.0 { col } else { wall_colour(f64::from(t)).map(srgb_lin) };
        }
    }
}

/// Separable box blur of a scalar field, radius r, edges clamped.
fn blur(field: &[f32], w: usize, r: usize) -> Vec<f32> {
    let pass = |src: &[f32], horizontal: bool| -> Vec<f32> {
        let mut out = vec![0.0f32; src.len()];
        for a in 0..w {
            for b in 0..w {
                let mut sum = 0.0;
                for d in -(r as i32)..=(r as i32) {
                    let c = (b as i32 + d).clamp(0, w as i32 - 1) as usize;
                    sum += if horizontal { src[a * w + c] } else { src[c * w + a] };
                }
                let i = if horizontal { a * w + b } else { b * w + a };
                out[i] = sum / (2 * r + 1) as f32;
            }
        }
        out
    };
    pass(&pass(field, true), false)
}

pub(super) fn water_colour(depth: f32, k: f32) -> [f32; 3] {
    let shallow = style::WATER_SHALLOW.map(srgb_lin);
    let deep = style::WATER_DEEP.map(srgb_lin);
    let mut colour = std::array::from_fn(|i| shallow[i] * (1.0 - k) + deep[i] * k);
    if depth < 0.6 {
        let shore = style::SHORE.map(srgb_lin);
        let f = 1.0 - depth / 0.6;
        colour = std::array::from_fn(|i| colour[i] * (1.0 - f) + shore[i] * f);
    }
    colour
}

pub(super) fn near_grass_colour(colour: [f32; 3], grass: [f32; 3]) -> bool {
    (0..3).map(|c| (colour[c] - grass[c]).abs()).sum::<f32>() < 0.06
}

pub(super) fn grass_edge_neighbours(x: usize, y: usize, width: usize, step: usize) -> [usize; 4] {
    let i = y * width + x;
    [i + step, i - step, i + step * width, i - step * width]
}

/// Shade one tile from its binned triangles.
pub fn render_tile(
    (tx, ty): (u32, u32),
    tris: &[PTri],
    looks: &[BlockLook],
    quads: &Quads,
    fallback: &Fallback,
) -> TileOut {
    let b = grid::bounds(grid::ZMAX, tx, ty);
    let (west, north) = (b[0], b[3]);
    let mut ras = rasterize(tris, looks, west, north);
    paint_buildings(tris, &mut ras, west, north);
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
                        sum[c] += ras.col[i][c];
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
            col[o] = fc.map_or(style::UNKNOWN, style_ground).map(srgb_lin);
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
    let is_water = |o: usize| {
        let ground = if z[o].is_finite() { z[o] } else { f32::NEG_INFINITY };
        water[o].is_finite() && water[o] > ground + 0.02 && pid[o] == 0
    };
    // Visible surface height for occlusion and shadows.
    let surface: Vec<f32> = (0..n).map(|o| {
        let s = if z[o].is_finite() { z[o] } else { 0.0 };
        if water[o].is_finite() && water[o] > s { water[o] } else { s }
    }).collect();
    let at = |x: i32, y: i32| -> f32 {
        let x = x.clamp(0, OUT_W as i32 - 1) as usize;
        let y = y.clamp(0, OUT_W as i32 - 1) as usize;
        surface[y * OUT_W + x]
    };
    let mpp = OUT_MPP as f32;
    // Soft shadow: march toward the sun, then blur so edges stay gentle.
    let sun_dir = {
        let (dx, dy) = (SUN[0] as f32, -(SUN[1] as f32));
        let l = (dx * dx + dy * dy).sqrt();
        (dx / l, dy / l)
    };
    let sun_tan = (SUN[2] / (SUN[0] * SUN[0] + SUN[1] * SUN[1]).sqrt()) as f32;
    let mut shadow = vec![0.0f32; n];
    for oy in 0..OUT_W {
        for ox in 0..OUT_W {
            let s = surface[oy * OUT_W + ox];
            let mut t = 1.0f32;
            while t <= 48.0 {
                let q = at(ox as i32 + (sun_dir.0 * t).round() as i32, oy as i32 + (sun_dir.1 * t).round() as i32);
                if q - s - t * mpp * sun_tan > 0.4 {
                    shadow[oy * OUT_W + ox] = 1.0;
                    break;
                }
                t += if t < 8.0 { 1.0 } else { 2.0 };
            }
        }
    }
    let shadow = blur(&shadow, OUT_W, 3);
    // Grass edges: a light line where grass meets another surface.
    let grass_lin = style::GRASS.map(srgb_lin);
    let grassy: Vec<bool> = (0..n).map(|o| {
        pid[o] == 0 && !is_water(o) && near_grass_colour(col[o], grass_lin)
    }).collect();
    let mut rgb = vec![0u8; TILE_PX * TILE_PX * 3];
    let mut pick_h = vec![0u16; TILE_PX * TILE_PX];
    let mut pick_id = vec![0u32; TILE_PX * TILE_PX];
    let (mut land_px, mut water_px) = (0usize, 0usize);
    const DIRS: [(f32, f32); 8] = [
        (1.0, 0.0), (0.7071, 0.7071), (0.0, 1.0), (-0.7071, 0.7071),
        (-1.0, 0.0), (-0.7071, -0.7071), (0.0, -1.0), (0.7071, -0.7071),
    ];
    let shadow_lin = style::SHADOW.map(srgb_lin);
    let edge_lin = style::GRASS_EDGE.map(srgb_lin);
    for oy in MARGIN_PX..MARGIN_PX + TILE_PX {
        for ox in MARGIN_PX..MARGIN_PX + TILE_PX {
            let o = oy * OUT_W + ox;
            let s = surface[o];
            let mut c = col[o];
            if grassy[o] {
                let near_other = grass_edge_neighbours(ox, oy, OUT_W, 2).into_iter()
                    .any(|q| !grassy[q] && pid[q] == 0 && !is_water(q));
                if near_other {
                    c = edge_lin;
                }
            }
            // Light ambient occlusion: creases and wall feet only.
            let mut occ = 0.0f32;
            for (dx, dy) in DIRS {
                let mut worst = 0.0f32;
                for r in [2.0f32, 6.0] {
                    let q = at(ox as i32 + (dx * r).round() as i32, oy as i32 + (dy * r).round() as i32);
                    worst = worst.max((q - s - 0.3) / (r * mpp));
                }
                occ += (worst.atan() / std::f32::consts::FRAC_PI_2).clamp(0.0, 1.0);
            }
            let ao = 1.0 - 0.15 * (occ / 8.0);
            let water_here = is_water(o);
            if water_here {
                let ground = if z[o].is_finite() { z[o] } else { f32::NEG_INFINITY };
                let depth = (water[o] - ground).min(60.0);
                let k = 1.0 - (-depth / 6.0).exp();
                c = water_colour(depth, k);
                water_px += 1;
            } else {
                c = c.map(|v| v * ao);
                land_px += 1;
            }
            let sh = shadow[o] * 0.32;
            c = std::array::from_fn(|i| c[i] * (1.0 - sh) + shadow_lin[i] * sh);
            let out = (oy - MARGIN_PX) * TILE_PX + (ox - MARGIN_PX);
            for k in 0..3 {
                rgb[out * 3 + k] = lin_srgb(c[k]);
            }
            if from_fallback[o] {
                if z[o].is_finite() || !water_here {
                    fallback_px += 1;
                }
                if !z[o].is_finite() && !water_here {
                    hole_px += 1;
                }
            }
            pick_h[out] = (h[o] * 100.0).round().clamp(0.0, 65535.0) as u16;
            pick_id[out] = pid[o];
        }
    }
    TileOut { x: tx, y: ty, rgb, pick_h, pick_id, land_px, hole_px, fallback_px, water_px }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn srgb_lin_table_matches_powf() {
        assert!((0..=255u8).all(|v| srgb_lin(v).to_bits() == srgb_lin_exact(v).to_bits()));
    }

    /// Every f32 in [0, 1] (about 1.07e9 values), plus out-of-range and NaN.
    #[test]
    #[ignore = "exhaustive, ~1 min in release: cargo test --release -- --ignored"]
    fn lin_srgb_table_matches_powf() {
        use rayon::prelude::*;
        let bad = (0..=1f32.to_bits()).into_par_iter()
            .filter(|&b| lin_srgb(f32::from_bits(b)) != lin_srgb_exact(f32::from_bits(b))).count();
        assert_eq!(bad, 0);
        for c in [-1.0, -0.0, 1.5, f32::INFINITY, f32::NEG_INFINITY, f32::NAN, f32::MIN_POSITIVE] {
            assert_eq!(lin_srgb(c), lin_srgb_exact(c), "{c}");
        }
    }
    use super::{style, style_ground, style_terrain};

    #[test]
    fn beach_sand_is_not_lawn() {
        for c in [[208, 201, 189], [213, 202, 189], [200, 187, 174], [194, 183, 168]] {
            assert_eq!(style_terrain(c), style::SAND, "{c:?}");
            assert_ne!(style_ground(c), style::SAND, "map art keeps its old meaning {c:?}");
        }
        for c in [[145, 141, 109], [126, 111, 93]] {
            assert_eq!(style_terrain(c), style::WET_SAND, "wet sand {c:?}");
        }
        for c in [[133, 127, 117], [126, 124, 118], [158, 156, 150]] {
            assert_eq!(style_terrain(c), style_ground(c), "pavement {c:?}");
        }
        for c in [[99, 112, 59], [107, 108, 60], [106, 117, 65], [128, 123, 84]] {
            let styled = style_terrain(c);
            assert!(styled == style::GRASS || styled == style::GRASS_DARK, "{c:?}");
        }
    }
}
