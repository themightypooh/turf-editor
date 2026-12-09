//! Bake authoritative source layers (sixng water quads) onto the shared
//! north-up lattice used by the terrain tiles.

use crate::terrain_tile::Bounds;
use crate::{Result, invalid};
use image::{ImageBuffer, Luma};
use serde::{Deserialize, Serialize};
use std::fs::{self, File};
use std::io::{BufWriter, Write};
use std::path::Path;

const HEIGHT_BIAS: f64 = 32768.0;
const HEIGHT_CODES_PER_METRE: f64 = 10.0;

#[derive(Deserialize)]
struct WaterFile {
    quads: Vec<Quad>,
}

#[derive(Deserialize)]
struct Quad {
    min_x: f64,
    min_y: f64,
    max_x: f64,
    max_y: f64,
    z: f64,
    shape: String,
}

fn quad_covers(quad: &Quad, x: f64, y: f64) -> bool {
    if x < quad.min_x || x > quad.max_x || y < quad.min_y || y > quad.max_y {
        return false;
    }
    if quad.shape == "rect" {
        return true;
    }
    // Triangles: the named corner plus its two adjacent corners.
    let (cx, cy) = (quad.max_x - quad.min_x, quad.max_y - quad.min_y);
    if cx <= 0.0 || cy <= 0.0 {
        return false;
    }
    let u = (x - quad.min_x) / cx;
    let v = (y - quad.min_y) / cy;
    match quad.shape.as_str() {
        // Diagonal NW-SE: NE triangle is u + v >= 1, SW triangle u + v <= 1.
        "tri_ne" => u + v >= 1.0,
        "tri_sw" => u + v <= 1.0,
        // Diagonal NE-SW: NW triangle is v >= u, SE triangle v <= u.
        "tri_nw" => v >= u,
        "tri_se" => v <= u,
        _ => true,
    }
}

/// Rasterize water quads into a terrain-height-format tile: code 0 means no
/// water quad covers the sample; otherwise the code stores the water height.
pub fn water_tile(input: &Path, bounds: Bounds, metres_per_sample: f64, out: &Path) -> Result<()> {
    let data: WaterFile = serde_json::from_reader(std::io::BufReader::new(File::open(input)?))?;
    let columns = (bounds.east - bounds.west) / metres_per_sample;
    let rows = (bounds.north - bounds.south) / metres_per_sample;
    if columns.round() < 1.0 || rows.round() < 1.0
        || (columns.round() - columns).abs() > 1e-6 || (rows.round() - rows).abs() > 1e-6
    {
        return Err(invalid("Sample spacing must divide the requested tile bounds").into());
    }
    let (width, height) = (columns.round() as u32, rows.round() as u32);
    let mut codes = vec![0u16; (width * height) as usize];
    let mut covered = 0usize;
    for row in 0..height {
        let y = bounds.north - (f64::from(row) + 0.5) * metres_per_sample;
        for col in 0..width {
            let x = bounds.west + (f64::from(col) + 0.5) * metres_per_sample;
            let mut top: Option<f64> = None;
            for quad in &data.quads {
                if quad_covers(quad, x, y) {
                    top = Some(top.map_or(quad.z, |t: f64| t.max(quad.z)));
                }
            }
            if let Some(z) = top {
                let code = (HEIGHT_BIAS + z * HEIGHT_CODES_PER_METRE).round();
                if !(1.0..=65535.0).contains(&code) {
                    return Err(invalid(format!("Water height {z} m is outside the tile format")).into());
                }
                codes[(row * width + col) as usize] = code as u16;
                covered += 1;
            }
        }
    }
    #[derive(Serialize)]
    struct Header {
        bounds: [f64; 4],
        size: [u32; 2],
        metres_per_sample: f64,
        origin: &'static str,
        height_bias: f64,
        height_codes_per_metre: f64,
        no_data: u16,
        covered_samples: usize,
        members: Vec<String>,
    }
    let image = ImageBuffer::<Luma<u16>, _>::from_raw(width, height, codes)
        .ok_or_else(|| invalid("Water tile has the wrong length"))?;
    fs::create_dir_all(out)?;
    image.save(out.join("terrain-height.png"))?;
    let header = Header {
        bounds: [bounds.west, bounds.south, bounds.east, bounds.north],
        size: [width, height],
        metres_per_sample,
        origin: "north-west; samples at pixel centres",
        height_bias: HEIGHT_BIAS,
        height_codes_per_metre: HEIGHT_CODES_PER_METRE,
        no_data: 0,
        covered_samples: covered,
        members: vec!["sixng water-quads levels (WaterData 0xd61c731e)".to_string()],
    };
    let mut writer = BufWriter::new(File::create(out.join("terrain-height.json"))?);
    serde_json::to_writer_pretty(&mut writer, &header)?;
    writer.flush()?;
    println!("{width}×{height} water samples, {covered} covered by {} quads", data.quads.len());
    Ok(())
}
