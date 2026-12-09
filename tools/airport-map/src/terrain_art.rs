//! Shade north-up terrain samples. Zero stays transparent unless a fallback
//! contains a real triangle at the same sample.

use crate::terrain_tile::visit_resource;
use crate::world_terrain::TerrainPlacement;
use crate::{Face, HEIGHT, Result, SCALE, WIDTH, fill_z, invalid, paint_buildings};
use image::{ImageBuffer, Luma, Rgb, RgbImage, Rgba, RgbaImage, imageops};
use serde::Deserialize;
use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::BufReader;
use std::path::{Path, PathBuf};

type Heights = ImageBuffer<Luma<u16>, Vec<u16>>;

#[derive(Deserialize, PartialEq)]
pub(crate) struct Grid {
    pub bounds: [f64; 4],
    pub size: [u32; 2],
    pub metres_per_sample: f64,
    pub height_bias: f64,
    pub height_codes_per_metre: f64,
    pub no_data: u16,
}

pub(crate) fn read_tile(dir: &Path) -> Result<(Grid, Heights)> {
    let grid: Grid = serde_json::from_reader(BufReader::new(File::open(
        dir.join("terrain-height.json"),
    )?))?;
    let heights = image::open(dir.join("terrain-height.png"))?
        .into_luma16();
    if grid.size != [heights.width(), heights.height()] || grid.no_data != 0
        || grid.metres_per_sample <= 0.0 || grid.height_codes_per_metre <= 0.0
    {
        return Err(invalid("Invalid terrain height grid").into());
    }
    Ok((grid, heights))
}

fn mix(a: [u8; 3], b: [u8; 3], t: f64) -> [u8; 3] {
    std::array::from_fn(|i| (a[i] as f64 + (b[i] as f64 - a[i] as f64) * t).round() as u8)
}

fn shade(grid: &Grid, heights: &Heights, water: Option<&Heights>, x: u32, y: u32) -> Rgba<u8> {
    let code = heights[(x, y)][0];
    let decode = |n: u16| (f64::from(n) - grid.height_bias) / grid.height_codes_per_metre;
    // Authoritative water: a sixng water quad decides water, never elevation.
    if let Some(water) = water {
        let wcode = water[(x, y)][0];
        if wcode != 0 {
            let wz = decode(wcode);
            // A quad whose plane sits below the terrain is not the surface.
            if code != 0 && wz < decode(code) - 0.05 {
                // fall through to land shading
            } else {
            let tz = if code == 0 { wz - 2.0 } else { decode(code) };
            let depth = (wz - tz).max(0.0);
            let t = (-depth / 7.0).exp();
            let [r, g, b] = mix([66, 111, 120], [94, 140, 139], t);
            return Rgba([r, g, b, 255]);
            }
        }
    }
    if code == 0 {
        return Rgba([0, 0, 0, 0]);
    }
    let z = decode(code);
    if z <= 0.0 {
        // Below-sea dry land stays land; only water quads make water.
        let [r, g, b] = mix([148, 156, 133], [156, 165, 141], (1.0 + z / 20.0).clamp(0.0, 1.0));
        return Rgba([r, g, b, 255]);
    }
    let neighbour = |x, y| {
        let value = heights[(x, y)][0];
        if value == 0 { z } else { decode(value).max(0.0) }
    };
    let dx = (neighbour((x + 1).min(heights.width() - 1), y)
        - neighbour(x.saturating_sub(1), y)) / (2.0 * grid.metres_per_sample);
    let dy = (neighbour(x, (y + 1).min(heights.height() - 1))
        - neighbour(x, y.saturating_sub(1))) / (2.0 * grid.metres_per_sample);
    let light = (0.81 + 0.36 * dx + 0.46 * dy) / (1.0 + dx * dx + dy * dy).sqrt();
    let flat = mix([160, 169, 145], [103, 133, 109], (z / 18.0).clamp(0.0, 1.0));
    let base = mix(flat, [167, 159, 132], (z / 360.0).clamp(0.0, 1.0));
    let strength = 0.66 + 0.39 * light.max(0.0);
    let [r, g, b] = base.map(|v| (f64::from(v) * strength).round() as u8);
    Rgba([r, g, b, 255])
}

pub(crate) fn render(primary: &Path, fallbacks: &[impl AsRef<Path>]) -> Result<RgbaImage> {
    render_layers(primary, fallbacks, None, None, None)
}

/// Render terrain with an optional authoritative water tile (same lattice)
/// and an optional wide-zoom structure layer (manifest + sixng export root).
/// Road coverage (one byte per terrain sample, non-zero = road surface from
/// the navmesh export) as a muted asphalt tone over land, never over water.
const ROAD: [u8; 3] = [112, 114, 112];

fn read_roads(path: &Path, samples: usize) -> Result<Vec<u8>> {
    let raw = fs::read(path)?;
    if raw.len() != samples {
        return Err(invalid(format!("Road coverage {} has {} samples, the tile has {samples}", path.display(), raw.len())).into());
    }
    Ok(raw)
}

fn paint_roads(image: &mut RgbaImage, heights: &Heights, water: Option<&Heights>, roads: &[u8]) -> usize {
    let w = image.width();
    let mut painted = 0usize;
    for (i, &r) in roads.iter().enumerate() {
        let (x, y) = (i as u32 % w, i as u32 / w);
        if r == 0 || heights[(x, y)][0] == 0 {
            continue;
        }
        if let Some(water) = water {
            if water[(x, y)][0] != 0 && water[(x, y)][0] >= heights[(x, y)][0] {
                continue;
            }
        }
        let p = image[(x, y)];
        let [r2, g2, b2] = mix([p[0], p[1], p[2]], ROAD, 0.7);
        image.put_pixel(x, y, Rgba([r2, g2, b2, p[3]]));
        painted += 1;
    }
    painted
}

pub(crate) fn render_layers(
    primary: &Path,
    fallbacks: &[impl AsRef<Path>],
    water_dir: Option<&Path>,
    structures: Option<&Path>,
    roads: Option<&Path>,
) -> Result<RgbaImage> {
    let (grid, heights) = merged_heights(primary, fallbacks)?;
    let water = match water_dir {
        Some(dir) => {
            let (wgrid, wheights) = read_tile(dir)?;
            if wgrid != grid {
                return Err(invalid("Water tile must use the same pixel centres as the terrain tile").into());
            }
            Some(wheights)
        }
        None => None,
    };
    let mut image = shaded_image(&grid, &heights, water.as_ref());
    if let Some(path) = roads {
        let mask = read_roads(path, (heights.width() * heights.height()) as usize)?;
        println!("roads: {} pixels painted", paint_roads(&mut image, &heights, water.as_ref(), &mask));
    }
    if let Some(bin) = structures {
        paint_wide_structures(&mut image, &grid, &heights, bin)?;
    }
    Ok(image)
}

fn shaded_image(grid: &Grid, heights: &Heights, water: Option<&Heights>) -> RgbaImage {
    RgbaImage::from_fn(heights.width(), heights.height(), |x, y| shade(grid, heights, water, x, y))
}

/// Composite the precomputed wide-structure raster (exact roof triangles
/// rasterized offline by --classify) onto the wide atlas: height-aware
/// contact shadows first, then restrained roof colours.
fn paint_wide_structures(
    image: &mut RgbaImage,
    grid: &Grid,
    heights: &Heights,
    bin_path: &Path,
) -> Result<()> {
    let (w, h) = (heights.width(), heights.height());
    if grid.bounds != [-10240.0, -8704.0, 3584.0, 10240.0]
        || grid.metres_per_sample != 8.0 || (w, h) != (1728, 2368)
    {
        return Err(invalid("Wide structure raster only matches the 8 m atlas lattice").into());
    }
    let raw = fs::read(bin_path)?;
    let npix = (w * h) as usize;
    if raw.len() != npix * 7 {
        return Err(invalid("Wide structure raster has the wrong size").into());
    }
    let top = |i: usize| f32::from_le_bytes(raw[i * 4..i * 4 + 4].try_into().unwrap());
    let decode = |n: u16| (f64::from(n) - grid.height_bias) / grid.height_codes_per_metre;
    let mut painted = 0usize;
    for y in 0..h {
        for x in 0..w {
            let i = (y * w + x) as usize;
            let z = top(i);
            if !z.is_finite() {
                continue;
            }
            painted += 1;
            let ground = if heights[(x, y)][0] == 0 { 0.0 } else { decode(heights[(x, y)][0]) };
            let lift = (f64::from(z) - ground).clamp(0.0, 60.0);
            let off = 1 + (lift / 30.0) as u32;
            let (sx, sy) = (x + off, y + off);
            if sx < w && sy < h {
                let si = (sy * w + sx) as usize;
                if !top(si).is_finite() {
                    let p = image[(sx, sy)];
                    if p[3] > 0 {
                        image.put_pixel(sx, sy, Rgba([
                            (p[0] as f64 * 0.72 + 32.0 * 0.28) as u8,
                            (p[1] as f64 * 0.72 + 58.0 * 0.28) as u8,
                            (p[2] as f64 * 0.72 + 65.0 * 0.28) as u8,
                            p[3],
                        ]));
                    }
                }
            }
        }
    }
    for y in 0..h {
        for x in 0..w {
            let i = (y * w + x) as usize;
            if top(i).is_finite() {
                let o = npix * 4 + i * 3;
                image.put_pixel(x, y, Rgba([raw[o], raw[o + 1], raw[o + 2], 255]));
            }
        }
    }
    println!("wide structures: {painted} roof pixels composited");
    Ok(())
}


fn merged_heights(primary: &Path, fallbacks: &[impl AsRef<Path>]) -> Result<(Grid, Heights)> {
    let (grid, mut heights) = read_tile(primary)?;
    for path in fallbacks {
        let (other_grid, samples) = read_tile(path.as_ref())?;
        if grid != other_grid {
            return Err(invalid("Fallback terrain must use the same pixel centres").into());
        }
        let mut added = 0;
        for (height, &fallback) in heights.as_mut().iter_mut().zip(samples.as_raw()) {
            if *height == 0 && fallback != 0 {
                *height = fallback;
                added += 1;
            }
        }
        println!("{added} missing samples recovered from {}", path.as_ref().display());
    }
    Ok((grid, heights))
}

pub(crate) fn landmark(
    primary: &Path,
    manifest: &Path,
    exports: &Path,
    out: &Path,
    fallbacks: &[impl AsRef<Path>],
    surfaces: Option<(&Path, &Path)>,
    roads: Option<&Path>,
) -> Result<()> {
    let (grid, heights) = merged_heights(primary, fallbacks)?;
    let [west, south, east, north] = grid.bounds;
    if (east - west) * SCALE != WIDTH as f64 || (north - south) * SCALE != HEIGHT as f64 {
        return Err(invalid("Landmark render bounds must be 384 by 320 metres").into());
    }
    #[derive(Deserialize)]
    struct Buildings {
        placements: Vec<TerrainPlacement>,
    }
    let buildings: Buildings = serde_json::from_reader(BufReader::new(File::open(manifest)?))?;
    let mut paths = BTreeMap::<String, PathBuf>::new();
    for entry in fs::read_dir(exports.join("models/levels"))? {
        let entry = entry?;
        if let Some((_, offset)) = entry.file_name().to_str().and_then(|name| name.rsplit_once('_')) {
            paths.insert(format!("levels.rpf@{offset}"), entry.path());
        }
    }
    let mut roofs: Vec<Face> = Vec::new();
    for placement in &buildings.placements {
        let model = paths.get(&placement.resource)
            .ok_or_else(|| invalid(format!("Missing landmark export {}", placement.resource)))?;
        let base = nearby_ground(&grid, &heights, placement.position)
            .ok_or_else(|| invalid(format!("No sourced ground height near {}", placement.member)))?;
        visit_resource(model, &placement.resource, &[placement], |points, material| {
            let [a, b, c] = points;
            let ab = std::array::from_fn(|i| b[i] - a[i]);
            let ac = std::array::from_fn(|i| c[i] - a[i]);
            let normal = crate::terrain_tile::cross(ab, ac);
            let elevation = (a[2] + b[2] + c[2]) / 3.0;
            if let Some(light) = crate::roof_light(normal, elevation, material, base + 2.0) {
                roofs.push(Face {
                    points: points.map(|[x, y, _]| [(x - west) * SCALE, (north - y) * SCALE]),
                    elevation,
                    base,
                    swatch: crate::roof_color(light),
                });
            }
        })?;
    }
    if roofs.is_empty() {
        return Err(invalid("Landmark has no visible roof geometry").into());
    }

    let terrain = shaded_image(&grid, &heights, None);
    let ground = imageops::resize(&terrain, WIDTH, HEIGHT, imageops::FilterType::Triangle);
    let mut art = RgbImage::from_fn(WIDTH, HEIGHT, |x, y| {
        let Rgba([r, g, b, a]) = ground[(x, y)];
        Rgb(if a > 0 { [r, g, b] } else { [11, 42, 51] })
    });
    // Exact ground elevation per art pixel, for bases and surface z-buffering.
    let decode = |code: u16| (f64::from(code) - grid.height_bias) / grid.height_codes_per_metre;
    let mut ground_z = vec![f64::NEG_INFINITY; (WIDTH * HEIGHT) as usize];
    for y in 0..HEIGHT {
        for x in 0..WIDTH {
            let gx = west + (x as f64 + 0.5) / SCALE;
            let gy = north - (y as f64 + 0.5) / SCALE;
            let col = ((gx - west) / grid.metres_per_sample).floor() as i32;
            let row = ((north - gy) / grid.metres_per_sample).floor() as i32;
            if col >= 0 && row >= 0 && col < heights.width() as i32 && row < heights.height() as i32 {
                let code = heights[(col as u32, row as u32)][0];
                if code != 0 {
                    ground_z[(y * WIDTH + x) as usize] = decode(code);
                }
            }
        }
    }
    // Road coverage is baked on the art lattice itself (0.25 m over the landmark bounds).
    if let Some(path) = roads {
        let mask = read_roads(path, (WIDTH * HEIGHT) as usize)?;
        let mut painted = 0usize;
        for (i, &r) in mask.iter().enumerate() {
            let (x, y) = (i as u32 % WIDTH, i as u32 / WIDTH);
            if r != 0 && ground_z[i].is_finite() {
                let Rgb(p) = art[(x, y)];
                art.put_pixel(x, y, Rgb(mix(p, ROAD, 0.7)));
                painted += 1;
            }
        }
        println!("seashell roads: {painted} pixels painted");
    }
    if let Some((surface_manifest, surface_root)) = surfaces {
        paint_surfaces(&mut art, &mut ground_z, west, north, surface_manifest, surface_root)?;
    }
    let pick = paint_buildings(&mut art, roofs, 4.0, &ground_z);
    let art = RgbaImage::from_fn(WIDTH, HEIGHT, |x, y| {
        let [r, g, b] = art[(x, y)].0;
        let edge = x.min(WIDTH - 1 - x).min(y.min(HEIGHT - 1 - y));
        let fade = (edge * 255 / (12 * SCALE as u32)).min(255) as u8;
        let alpha = if pick[(x, y)][0] > 0 { 255 } else { ground[(x, y)][3] };
        Rgba([r, g, b, alpha.min(fade)])
    });
    fs::create_dir_all(out)?;
    imageops::resize(&art, WIDTH / 2, HEIGHT / 2, imageops::FilterType::Lanczos3)
        .save(out.join("seashell_preview.png"))?;
    imageops::resize(&pick, WIDTH / 2, HEIGHT / 2, imageops::FilterType::Nearest)
        .save(out.join("seashell_pick.png"))?;
    Ok(())
}

/// Rasterize exact source ground surfaces (roads, sidewalks, aprons, parking)
/// from a placement manifest over the terrain art, z-buffered per pixel.
fn paint_surfaces(
    art: &mut RgbImage,
    ground_z: &mut [f64],
    west: f64,
    north: f64,
    manifest: &Path,
    root: &Path,
) -> Result<()> {
    #[derive(Deserialize)]
    struct Surfaces {
        placements: Vec<TerrainPlacement>,
    }
    let surfaces: Surfaces = serde_json::from_reader(BufReader::new(File::open(manifest)?))?;
    let mut paths = BTreeMap::<String, PathBuf>::new();
    for entry in fs::read_dir(root.join("models/levels"))? {
        let entry = entry?;
        if let Some((_, offset)) = entry.file_name().to_str().and_then(|name| name.rsplit_once('_')) {
            paths.insert(format!("levels.rpf@{offset}"), entry.path());
        }
    }
    let mut painted = 0usize;
    for placement in &surfaces.placements {
        let Some(model) = paths.get(&placement.resource) else { continue };
        visit_resource(model, &placement.resource, &[placement], |points, material| {
            let [a, b, c] = points;
            let ab = std::array::from_fn(|i| b[i] - a[i]);
            let ac = std::array::from_fn(|i| c[i] - a[i]);
            let normal = crate::terrain_tile::cross(ab, ac);
            let length = normal.iter().map(|n| n * n).sum::<f64>().sqrt();
            if length <= 0.0 || normal[2].abs() / length < 0.5 {
                return;
            }
            if material.alpha_mode.as_deref().unwrap_or("OPAQUE") != "OPAQUE" {
                return;
            }
            let shader = material.name.rsplit('_').next().unwrap_or("");
            let swatch = match shader {
                "5ee453cc" | "ec8e6107" => return, // tyre marks and fine overlays
                "b637d50d" | "4f180c2f" => Rgb([151, 164, 151]),
                "76fcff28" => Rgb([125, 151, 130]),
                _ => {
                    let name = material.name.to_lowercase();
                    if name.contains("asphalt") || name.contains("road") || name.contains("tarmac") {
                        Rgb([105, 117, 119])
                    } else if name.contains("sidewalk") || name.contains("pavement") || name.contains("concrete") {
                        Rgb([155, 161, 154])
                    } else {
                        Rgb([150, 156, 150])
                    }
                }
            };
            let px = points.map(|[x, y, _]| [(x - west) * SCALE, (north - y) * SCALE]);
            fill_z(&px, [a[2], b[2], c[2]], |y, x, z| {
                let i = (y * WIDTH + x) as usize;
                if z >= ground_z[i] - 0.05 {
                    ground_z[i] = z;
                    art.put_pixel(x, y, swatch);
                    painted += 1;
                }
            });
        })?;
    }
    println!("seashell surfaces: {painted} pixels painted from {} placements", surfaces.placements.len());
    Ok(())
}

fn nearby_ground(grid: &Grid, heights: &Heights, [x, y, _]: [f64; 3]) -> Option<f64> {
    let [west, _, _, north] = grid.bounds;
    let x = ((x - west) / grid.metres_per_sample).floor() as i32;
    let y = ((north - y) / grid.metres_per_sample).floor() as i32;
    for limit in [16.0, 64.0] {
        let search = (limit / grid.metres_per_sample).ceil() as i32;
        let columns = (x - search).max(0)..=(x + search).min(heights.width() as i32 - 1);
        let rows = (y - search).max(0)..=(y + search).min(heights.height() as i32 - 1);
        let mut nearest: Option<(i32, f64)> = None;
        for row in rows {
            for col in columns.clone() {
                let code = heights[(col as u32, row as u32)][0];
                if code == 0 {
                    continue;
                }
                let distance = (col - x).pow(2) + (row - y).pow(2);
                let height = (f64::from(code) - grid.height_bias) / grid.height_codes_per_metre;
                if nearest.is_none_or(|(d, _)| distance < d) {
                    nearest = Some((distance, height));
                }
            }
        }
        if let Some((_, height)) = nearest {
            return Some(height);
        }
    }
    None
}
