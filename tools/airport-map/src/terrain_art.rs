//! Shade north-up terrain samples. Zero stays transparent unless a fallback
//! contains a real triangle at the same sample.

use crate::terrain_tile::{Bounds, visit_resource};
use crate::world_terrain::TerrainPlacement;
use crate::{Face, HEIGHT, Result, SCALE, TIER_METRES, WIDTH, invalid, paint_buildings};
use image::{ImageBuffer, Luma, Rgb, RgbImage, Rgba, RgbaImage, imageops};
use serde::Deserialize;
use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::BufReader;
use std::path::Path;

type Heights = ImageBuffer<Luma<u16>, Vec<u16>>;

#[derive(Deserialize, PartialEq)]
struct Grid {
    bounds: [f64; 4],
    size: [u32; 2],
    metres_per_sample: f64,
    height_bias: f64,
    height_codes_per_metre: f64,
    no_data: u16,
}

fn read_tile(dir: &Path) -> Result<(Grid, Heights)> {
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

fn shade(grid: &Grid, heights: &Heights, x: u32, y: u32) -> Rgba<u8> {
    let code = heights[(x, y)][0];
    if code == 0 {
        return Rgba([0, 0, 0, 0]);
    }
    let decode = |n| (f64::from(n) - grid.height_bias) / grid.height_codes_per_metre;
    let z = decode(code);
    if z <= 0.0 {
        let [r, g, b] = mix([42, 82, 91], [68, 115, 121], (1.0 + z / 20.0).clamp(0.0, 1.0));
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
    let (grid, heights) = merged_heights(primary, fallbacks)?;
    Ok(shaded_image(&grid, &heights))
}

fn shaded_image(grid: &Grid, heights: &Heights) -> RgbaImage {
    RgbaImage::from_fn(heights.width(), heights.height(), |x, y| shade(grid, heights, x, y))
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
    placement: &Path,
    model: &Path,
    out: &Path,
    fallbacks: &[impl AsRef<Path>],
) -> Result<()> {
    let (grid, heights) = merged_heights(primary, fallbacks)?;
    let [west, south, east, north] = grid.bounds;
    let bounds = Bounds { west, south, east, north };
    if (bounds.east - bounds.west) * SCALE != WIDTH as f64
        || (bounds.north - bounds.south) * SCALE != HEIGHT as f64
    {
        return Err(invalid("Landmark render bounds must be 384 by 320 metres").into());
    }
    let placement: TerrainPlacement = serde_json::from_reader(BufReader::new(File::open(placement)?))?;
    let [x, y, _] = placement.position;
    if x < west || x >= east || y <= south || y > north {
        return Err(invalid("Landmark is outside its terrain tile").into());
    }
    let column = ((x - west) / grid.metres_per_sample) as u32;
    let row = ((north - y) / grid.metres_per_sample) as u32;
    let base = heights[(column, row)][0];
    if base == 0 {
        return Err(invalid("Landmark needs a sourced ground height at its origin").into());
    }
    let base = (f64::from(base) - grid.height_bias) / grid.height_codes_per_metre;
    let mut roofs = BTreeMap::<u32, Vec<Face>>::new();
    visit_resource(model, &placement.resource, &[&placement], |points, material| {
        let [a, b, c] = points;
        let ab: [f64; 3] = std::array::from_fn(|i| b[i] - a[i]);
        let ac: [f64; 3] = std::array::from_fn(|i| c[i] - a[i]);
        let normal = [
            ab[1] * ac[2] - ab[2] * ac[1],
            ab[2] * ac[0] - ab[0] * ac[2],
            ab[0] * ac[1] - ab[1] * ac[0],
        ];
        let length = normal.iter().map(|n| n * n).sum::<f64>().sqrt();
        let elevation = (a[2] + b[2] + c[2]) / 3.0;
        if material.alpha_mode.as_deref().unwrap_or("OPAQUE") != "OPAQUE"
            || length <= 0.6 || normal[2] <= length * 0.45 || elevation <= base + 2.0
        {
            return;
        }
        let tier = ((elevation - base) / TIER_METRES).round().clamp(1.0, 10.0) as u32;
        let light = (-normal[0] * 0.28 + normal[1] * 0.40 + normal[2] * 0.68) / length;
        let shade = (206.0 + 38.0 * light).clamp(183.0, 246.0) as u8;
        roofs.entry(tier).or_default().push(Face {
            points: points.map(|[x, y, _]| [(x - west) * SCALE, (north - y) * SCALE]),
            elevation,
            swatch: Rgb([shade, shade - 2, shade - 7]),
        });
    })?;
    if roofs.is_empty() {
        return Err(invalid("Landmark has no visible roof geometry").into());
    }

    let terrain = shaded_image(&grid, &heights);
    let ground = imageops::resize(&terrain, WIDTH, HEIGHT, imageops::FilterType::Triangle);
    let mut art = RgbImage::from_fn(WIDTH, HEIGHT, |x, y| {
        let Rgba([r, g, b, a]) = ground[(x, y)];
        Rgb(if a > 0 { [r, g, b] } else { [11, 42, 51] })
    });
    let pick = paint_buildings(&mut art, roofs);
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
