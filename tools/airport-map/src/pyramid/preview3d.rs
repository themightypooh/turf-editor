//! Airport-scale real-time preview assets. Game XY stays in metres; mesh
//! vertices are tile-local x, north-to-south distance, and world elevation.

use super::build::{load_fallback, write_webp, OCEAN_RGB};
use super::cache::{self, LAYER_DECAL, LAYER_WATER};
use super::grid::{self, TILE_PX, ZMAX};
use super::placements::{self, Kind, Placement};
use super::render::{self, Fallback, LookStore, MARGIN_M, MARGIN_PX, OUT_W, RAS_W, SS, style};
use super::water::{Quads, WaterQuad};
use crate::{Result, invalid};
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

const AIRPORT: [f64; 4] = [-2752.0, -640.0, -2368.0, -320.0];
const HEIGHT_STEP: usize = 2;
pub(super) const GROUND_GUTTER: usize = 4;
pub(super) const ISLAND_GROUND_SCALE: usize = 2;
const HEIGHT_SIDE: usize = TILE_PX / (HEIGHT_STEP * 2) + 1;
const MIN_ROOF_AREA: f64 = 10.0;
const MIN_PLANT_AREA: f64 = 2.0;
const MIN_PARAPET_AREA: f64 = 1.2;
/// Procedural street detail drawn from the source lane graph: a light curb
/// edge, white lane dividers and a yellow centre line in muted paint tones.
const CURB: [u8; 3] = [168, 176, 172];
const STREET: [u8; 3] = [107, 115, 120];
const PAINT_WHITE: [u8; 3] = [222, 226, 222];
const PAINT_YELLOW: [u8; 3] = [216, 190, 108];
pub(super) type Point = [f64; 3];
pub(super) type Face = [Point; 3];
type VertexKey = [i64; 3];
type Edge = (VertexKey, VertexKey);

fn intersects(a: [f64; 4], b: [f64; 4]) -> bool {
    a[0] <= b[2] && a[2] >= b[0] && a[1] <= b[3] && a[3] >= b[1]
}

fn parse_region(coordinates: &Path) -> Result<[f64; 4]> {
    let text = coordinates.to_str().ok_or_else(|| invalid("Invalid region"))?;
    let values = text.split(',').map(str::parse).collect::<std::result::Result<Vec<f64>, _>>()?;
    let [w, s, e, n]: [f64; 4] = values.try_into().map_err(|_| invalid("Use --region west,south,east,north"))?;
    if ![w, s, e, n].into_iter().all(f64::is_finite) || w >= e || s >= n {
        return Err(invalid("Map bounds must be finite and in west,south,east,north order").into());
    }
    Ok([w, s, e, n])
}

pub fn build(args: &[PathBuf]) -> Result<()> {
    if let Some((flag, rest)) = args.split_first()
        && flag.as_os_str() == "--audit"
    {
        return super::audit3d::audit(rest);
    }
    if let Some((flag, rest)) = args.split_first()
        && flag.as_os_str() == "--payload"
    {
        return payload_regions(rest);
    }
    if let Some((flag, world_args)) = args.split_first()
        && flag.as_os_str() == "--island"
    {
        return match world_args {
            [] => super::world3d::render_island(&[]),
            [flag, rest @ ..] if flag.as_os_str() == "--payload" => payload_regions(rest),
            [flag, rest @ ..] if flag.as_os_str() == "--tree" => {
                if rest.len() % 2 != 0 || !rest.chunks_exact(2).all(|r| r[0].as_os_str() == "--region") {
                    return Err(invalid("Usage: --map-3d --island --tree [--region west,south,east,north]...").into());
                }
                let bounds = rest.chunks_exact(2).map(|r| parse_region(&r[1])).collect::<Result<Vec<_>>>()?;
                super::island::bake(&bounds)
            }
            [flag] if flag.as_os_str() == "--repack" => super::world3d::repack_island(),
            [flag, region, out, rest @ ..] if flag.as_os_str() == "--placement-check" && rest.len() <= 1 => {
                let ppm = match rest.first() {
                    Some(v) => v.to_str().and_then(|v| v.parse().ok()).ok_or_else(|| invalid("Invalid px_per_m"))?,
                    None => 1.0,
                };
                super::placecheck::check(parse_region(region)?, out, ppm)
            }
            regions if regions.len() % 2 == 0 && regions.chunks_exact(2).all(|r| r[0].as_os_str() == "--region") => {
                let bounds = regions.chunks_exact(2).map(|r| parse_region(&r[1])).collect::<Result<Vec<_>>>()?;
                super::world3d::render_island(&bounds)
            }
            [flag, rest @ ..] if flag.as_os_str() == "--ingest-only" => super::world3d::ingest_island(rest),
            _ => Err(invalid("Usage: --map-3d --island [--region west,south,east,north]").into()),
        };
    }
    let region = match args {
        [] => AIRPORT,
        [flag, coordinates] if flag.as_os_str() == "--region" => parse_region(coordinates)?,
        _ => return Err(invalid("Usage: --map-3d [--region west,south,east,north] or --map-3d --island").into()),
    };
    if region != AIRPORT {
        return Err(invalid("--map-3d is limited to the airport: -2752,-640,-2368,-320").into());
    }
    let start = Instant::now();
    let table = placements::build(Path::new("library/area-cache"), 8.0)?;
    let tiles: Vec<_> = grid::tiles_touching(region).collect();
    let mut bounds = [f64::INFINITY, f64::INFINITY, f64::NEG_INFINITY, f64::NEG_INFINITY];
    for &(x, y) in &tiles {
        let b = grid::bounds(ZMAX, x, y);
        bounds = [bounds[0].min(b[0]), bounds[1].min(b[1]), bounds[2].max(b[2]), bounds[3].max(b[3])];
    }
    let m = MARGIN_M;
    let reach = [bounds[0] - m, bounds[1] - m, bounds[2] + m, bounds[3] + m];
    let relevant: Vec<_> = table.placements.iter().filter(|p| intersects(p.footprint(), reach)).collect();
    let (ground, buildings): (Vec<_>, Vec<_>) = relevant.into_iter().partition(|p| p.kind == Kind::Terrain);
    let inputs = Path::new("source/map-inputs/leonida-map");
    let fallback = load_fallback(&inputs.join("tiles/world-combined"), Path::new("assets/map/leonida_relief.png"))?;
    let water = Quads::load(&inputs.join("world-data/water_quads/water_quads.json"))?;
    let cache_dir = Path::new("build/map/cache");
    let mut cached = HashMap::new();
    for &p in ground.iter().chain(&buildings) {
        cached.entry(cache_path(cache_dir, p)).or_insert_with(|| p.resource.as_str());
    }
    let mut missing: Vec<_> = cached.into_iter().filter_map(|(path, id)| (!path.is_file()).then_some(id)).collect();
    if !missing.is_empty() {
        missing.sort_unstable();
        return Err(invalid(format!("{} airport resources are absent from the mesh cache: {}", missing.len(), missing.join(", "))).into());
    }
    let out = Path::new("map3d");
    fs::create_dir_all(out)?;
    fs::write(out.join(".gdignore"), [])?;
    let looks = LookStore::default();
    let rows: Vec<_> = tiles.iter().map(|&(x, y)| -> Result<_> {
        let b = grid::bounds(ZMAX, x, y);
        let here = |p: &&Placement| {
            let [px, py, _] = p.position;
            // Whole buildings are owned by the nearest tile, including a base
            // just outside the preview whose roof reaches into the bounds.
            let dx = px.clamp(bounds[0], bounds[2] - 0.001);
            let dy = py.clamp(bounds[1] + 0.001, bounds[3]);
            dx >= b[0] && dx < b[2] && dy > b[1] && dy <= b[3]
        };
        let (mut bins, materials, stats) = render::prepare_block(&[(x, y)], &ground, cache_dir, &looks, &mut HashMap::new());
        if !stats.missing_members.is_empty() {
            return Err(invalid(format!("Missing ground members: {}", stats.missing_members.join(", "))).into());
        }
        bins[0].retain_mut(render::PTri::prepare_preview_ground);
        let raster = render::rasterize(&bins[0], &materials, b[0], b[3]);
        let quads = water.near([b[0] - m, b[1] - m, b[2] + m, b[3] + m]);
        let (rgb, heights) = ground_tile(&raster, &fallback, &quads, b, None, 1);
        let (vertices, roofs, walls, skipped) = building_tile(buildings.iter().copied().filter(here), cache_dir, b, bounds, true, None, None)?;
        let name = format!("{x}_{y}");
        let texture = format!("{name}.webp");
        let height_file = format!("{name}.height");
        let mesh_file = format!("{name}.mesh");
        write_webp(&out.join(&texture), &rgb, TILE_PX, 86.0)?;
        write_packed(&out.join(&height_file), &heights)?;
        write_packed(&out.join(&mesh_file), &vertices)?;
        Ok(serde_json::json!({
            "bounds": b, "ground": texture, "height": height_file, "blocks": mesh_file,
            "skipped_without_surfaces": skipped, "roof_triangles": roofs, "wall_triangles": walls, "terrain_triangles": 2 * (HEIGHT_SIDE - 1).pow(2),
        }))
    }).collect::<Result<_>>()?;
    let manifest = serde_json::json!({
        "version": 1, "bounds": bounds, "region": region, "tiles": rows,
        "height_side": HEIGHT_SIDE, "height_step": HEIGHT_STEP,
        "heading_deg": grid::HEADING_DEG, "pitch_scale": grid::PITCH_SCALE,
        "sun": render::SUN, "ocean_rgb": OCEAN_RGB,
        "height_format": "u32 bytes, zstd(f32 elevation[129*129]), north-west to south-east",
        "blocks_format": "u32 bytes, zstd(triangle vertices with f32 east, south, elevation; u8 r,g,b,a)",
    });
    fs::write(out.join("manifest.json"), serde_json::to_vec_pretty(&manifest)?)?;
    let bytes = fs::read_dir(out)?.try_fold(0, |sum, file| Ok::<_, std::io::Error>(sum + file?.metadata()?.len()))?;
    println!("MAP-3D: {} tiles, {} cached terrain placements, {} cached structures, {bytes} bytes, {:.2}s",
        tiles.len(), ground.len(), buildings.len(), start.elapsed().as_secs_f64());
    Ok(())
}

/// `--payload [--region west,south,east,north]...`: manifest v3 bake.
/// TURF_MAP3D_OUT is honoured inside render_payload like render_island.
fn payload_regions(args: &[PathBuf]) -> Result<()> {
    if args.len() % 2 != 0 || !args.chunks_exact(2).all(|r| r[0].as_os_str() == "--region") {
        return Err(invalid("Usage: --map-3d --payload [--region west,south,east,north]").into());
    }
    let bounds = args.chunks_exact(2).map(|r| parse_region(&r[1])).collect::<Result<Vec<_>>>()?;
    super::world3d::render_payload(&bounds)
}

pub(super) fn cache_path(cache_dir: &Path, p: &Placement) -> PathBuf {
    let offset = p.resource.rsplit('@').next().unwrap_or(&p.resource);
    cache_dir.join(format!("{offset}.tmc"))
}

pub(super) fn write_packed(path: &Path, data: &[u8]) -> Result<()> {
    let mut packed = (data.len() as u32).to_le_bytes().to_vec();
    zstd::stream::copy_encode(data, &mut packed, 5)?;
    fs::write(path, packed)?;
    Ok(())
}

fn water_at(quads: &[&WaterQuad], x: f64, y: f64) -> f32 {
    quads.iter().filter(|q| q.covers(x, y)).map(|q| q.z).fold(f32::NEG_INFINITY, f32::max)
}

/// How far above the ground under it a pool or fountain surface may sit and
/// still be painted on that ground.
const POOL_REACH: f32 = 3.0;

pub(super) fn ground_tile(
    raster: &render::Raster, fallback: &Fallback, quads: &[&WaterQuad], b: [f64; 4],
    roads: Option<&super::roads3d::Roads>, scale: usize,
) -> (Vec<u8>, Vec<u8>) {
    let out_mpp = grid::MAX_MPP / scale as f64;
    let out_w = OUT_W * scale;
    // Raster samples under output pixel i along one axis. Past the raster's
    // resolution (scale above SS) neighbouring pixels share one sample.
    let span = |i: usize| (i * SS / scale)..((i + 1) * SS / scale).max(i * SS / scale + 1);
    let margin_px = MARGIN_PX * scale;
    let tile_px = TILE_PX * scale;
    let feather = FEATHER_PX * scale as u32;
    let island = roads.is_some();
    let gutter = if island { GROUND_GUTTER * scale } else { 0 };
    let mut colours = vec![[0.0; 3]; out_w * out_w];
    let mut wet = vec![false; out_w * out_w];
    let road_colour = STREET.map(render::srgb_lin);
    let shoulder_colour = CURB.map(render::srgb_lin);
    let lot_colour = [141, 150, 150].map(render::srgb_lin);
    let white_colour = PAINT_WHITE.map(render::srgb_lin);
    let yellow_colour = PAINT_YELLOW.map(render::srgb_lin);
    let road_pixels = roads.map(|roads| roads.tile(
        b[0] - MARGIN_M, b[3] + MARGIN_M, out_w, out_mpp,
    )).unwrap_or_default();
    // Where the detailed terrain raster has no sample the 8 m fallback
    // fills in; on the island its colour fades into the raster over a few
    // metres instead of meeting it in a hard straight seam.
    let covered: Vec<bool> = (0..out_w * out_w).map(|i| {
        let (x, y) = (i % out_w, i / out_w);
        span(y).any(|sy| span(x).any(|sx| raster.z[sy * RAS_W + sx].is_finite()))
    }).collect();
    let gap = if island { distance_to(&covered, false, out_w, feather) } else { vec![feather; out_w * out_w] };
    for y in 0..out_w {
        for x in 0..out_w {
            let i = y * out_w + x;
            let world_x = b[0] - MARGIN_M + (x as f64 + 0.5) * out_mpp;
            let world_y = b[3] + MARGIN_M - (y as f64 + 0.5) * out_mpp;
            let mut z = f32::NEG_INFINITY;
            let mut pool = f32::NEG_INFINITY;
            let mut count = 0;
            for sy in span(y) {
                for sx in span(x) {
                    let j = sy * RAS_W + sx;
                    pool = pool.max(raster.water[j]);
                    if raster.z[j].is_finite() {
                        z = z.max(raster.z[j]);
                        for c in 0..3 {
                            colours[i][c] += raster.col[j][c];
                        }
                        count += 1;
                    }
                }
            }
            if count > 0 {
                colours[i] = colours[i].map(|v| v / count as f32);
                if gap[i] < feather {
                    let t = gap[i] as f32 / feather as f32;
                    let coarse = fallback.sample_styled(world_x, world_y);
                    colours[i] = std::array::from_fn(|c| coarse[c] * (1.0 - t) + colours[i][c] * t);
                }
            } else if island {
                z = fallback.sample(world_x, world_y).0.unwrap_or(f32::NEG_INFINITY);
                colours[i] = fallback.sample_styled(world_x, world_y);
            } else {
                let (fz, fc) = fallback.sample(world_x, world_y);
                z = fz.unwrap_or(f32::NEG_INFINITY);
                colours[i] = fc.map_or(style::UNKNOWN, render::style_ground).map(render::srgb_lin);
            }
            // A pool or fountain counts where it sits just above the ground
            // here; a plane far above it is not lying on this ground.
            let pool = if pool <= z + POOL_REACH { pool } else { f32::NEG_INFINITY };
            let water = water_at(quads, world_x, world_y).max(pool);
            if water.is_finite() && water > z + 0.02 {
                wet[i] = true;
                let depth = (water - z).min(60.0);
                colours[i] = render::water_colour(depth, 1.0 - (-depth / 6.0).exp());
            } else if let Some(road) = road_pixels.get(i).and_then(|road| road.ground_layer(z)) {
                // Strong source paint stays visible on the simplified asphalt.
                let [r, g, b] = colours[i];
                if 0.2126 * r + 0.7152 * g + 0.0722 * b < 0.49 {
                    let (coat, contrast) = if road.parking_access { (lot_colour, 0.47) } else { (road_colour, 1.0) };
                    let asphalt = f32::from(road.road) / 255.0 * contrast;
                    let shoulder = f32::from(road.shoulder - road.road) / 255.0 * 0.63 * contrast;
                    // A quiet aggregate finish in world coordinates keeps
                    // wide pavements readable without seams or texture assets.
                    let grain = ((world_x * 1.19 + world_y * 0.69).sin()
                        * (world_y * 1.05 - world_x * 0.48).cos()) as f32 * 0.019 + 1.0;
                    for c in 0..3 {
                        colours[i][c] = colours[i][c] * (1.0 - asphalt - shoulder)
                            + coat[c] * asphalt * grain + shoulder_colour[c] * shoulder;
                    }
                    let white = f32::from(road.white) / 255.0 * 0.99;
                    let yellow = f32::from(road.yellow) / 255.0 * 0.95;
                    for c in 0..3 {
                        colours[i][c] = colours[i][c] * (1.0 - white) + white_colour[c] * white;
                        colours[i][c] = colours[i][c] * (1.0 - yellow) + yellow_colour[c] * yellow;
                    }
                }
            }
        }
    }
    let sand = style::SAND.map(render::srgb_lin);
    let grass = style::GRASS.map(render::srgb_lin);
    let grassy: Vec<_> = colours.iter().zip(&wet)
        .map(|(&colour, &water)| !water && render::near_grass_colour(colour, grass)).collect();
    // The pale lawn edge belongs where a lawn meets pavement. On the island
    // it follows a smoothed lawn mask and only borders paved ground, so
    // mottled scrub, dunes and verges no longer get doodled outlines.
    let (lawn, paved) = if island {
        let lawn = majority(&grassy, out_w, 2 * scale);
        let paved: Vec<bool> = colours.iter().zip(&wet).map(|(&c, &water)| {
            let s = c.map(render::lin_srgb);
            let (hi, lo) = (s.iter().copied().max().unwrap_or(0), s.iter().copied().min().unwrap_or(0));
            !water && hi - lo <= 16 && !render::near_grass_colour(c, grass)
        }).collect();
        (lawn, paved)
    } else {
        (grassy.clone(), vec![true; out_w * out_w])
    };
    // The pale lawn edge keeps its width in metres at any resolution.
    let edge = 2 * (scale / 2).max(1);
    let size = tile_px + 2 * gutter;
    let mut rgb = Vec::with_capacity(size * size * 3);
    for y in margin_px - gutter..margin_px + tile_px + gutter {
        for x in margin_px - gutter..margin_px + tile_px + gutter {
            let i = y * out_w + x;
            let z = raster.z[span(y).start * RAS_W + span(x).start];
            if grassy[i] && lawn[i] && (!island || z < 34.0)
                && render::grass_edge_neighbours(x, y, out_w, edge).into_iter().any(|j| !lawn[j] && !wet[j] && paved[j]) {
                rgb.extend_from_slice(&style::GRASS_EDGE);
            } else {
                let mut colour = colours[i];
                if !wet[i] {
                    // Suppress low-contrast sub-metre speckle without blurring
                    // lawn edges or bright taxi markings into the apron.
                    let mut count = 1.0;
                    for j in render::grass_edge_neighbours(x, y, out_w, edge).into_iter()
                        .chain([i - 1, i + 1, i - out_w, i + out_w])
                    {
                        if !wet[j] && colours[j].iter().zip(colours[i]).all(|(a, b)| (a - b).abs() < 0.09) {
                            for (sum, neighbour) in colour.iter_mut().zip(colours[j]) {
                                *sum += neighbour;
                            }
                            count += 1.0;
                        }
                    }
                    colour = colour.map(|c| c / count);
                    if island {
                        let wx = b[0] - MARGIN_M + (x as f64 + 0.5) * out_mpp;
                        let wy = b[3] + MARGIN_M - (y as f64 + 0.5) * out_mpp;
                        if colour.iter().zip(sand).map(|(a, b)| (a - b).abs()).sum::<f32>() < 0.075 {
                            let grain = ((wx * 0.13 + wy * 0.04).sin() * (wy * 0.16 - wx * 0.07).cos()) as f32;
                            let waterline = water_at(quads, wx, wy);
                            let damp = if waterline.is_finite() { (1.0 - (z - waterline) / 1.15).clamp(0.0, 1.0) } else { 0.0 };
                            colour = colour.map(|c| c * (1.018 + 0.041 * grain - 0.13 * damp));
                        }
                    }
                }
                rgb.extend_from_slice(&colour.map(render::lin_srgb));
            }
        }
    }

    let mut bytes = Vec::with_capacity(HEIGHT_SIDE * HEIGHT_SIDE * 4);
    for y in 0..HEIGHT_SIDE {
        for x in 0..HEIGHT_SIDE {
            let wx = b[0] + (x * HEIGHT_STEP) as f64;
            let wy = b[3] - (y * HEIGHT_STEP) as f64;
            let stride = 2 * SS * HEIGHT_STEP;
            let ix = MARGIN_PX * SS + x * stride;
            let iy = MARGIN_PX * SS + y * stride;
            let samples = [(ix - 1, iy - 1), (ix, iy - 1), (ix - 1, iy), (ix, iy)];
            let (sum, count) = samples.into_iter().map(|(x, y)| raster.z[y * RAS_W + x])
                .filter(|z| z.is_finite()).fold((0.0f32, 0), |(sum, n), z| (sum + z, n + 1));
            let z = if count > 0 { sum / count as f32 } else { fallback.sample(wx, wy).0.unwrap_or(0.0) };
            bytes.extend_from_slice(&z.max(water_at(quads, wx, wy)).to_le_bytes());
        }
    }
    (rgb, bytes)
}

/// Ground pixels over which the fallback colour fades into the raster (6 m).
const FEATHER_PX: u32 = 12;

/// City-block distance, in pixels and capped at `cap`, from each pixel to
/// the nearest pixel whose mask value is `target`.
fn distance_to(mask: &[bool], target: bool, width: usize, cap: u32) -> Vec<u32> {
    let mut d: Vec<u32> = mask.iter().map(|&m| if m == target { 0 } else { cap }).collect();
    let height = mask.len() / width;
    for y in 0..height {
        for x in 0..width {
            let i = y * width + x;
            if x > 0 { d[i] = d[i].min(d[i - 1] + 1); }
            if y > 0 { d[i] = d[i].min(d[i - width] + 1); }
        }
    }
    for y in (0..height).rev() {
        for x in (0..width).rev() {
            let i = y * width + x;
            if x + 1 < width { d[i] = d[i].min(d[i + 1] + 1); }
            if y + 1 < height { d[i] = d[i].min(d[i + width] + 1); }
        }
    }
    d
}

/// A mask with each pixel set to the majority of its (2r+1)² window.
fn majority(mask: &[bool], width: usize, r: usize) -> Vec<bool> {
    let height = mask.len() / width;
    let mut sum = vec![0u32; (width + 1) * (height + 1)];
    for y in 0..height {
        for x in 0..width {
            sum[(y + 1) * (width + 1) + x + 1] = u32::from(mask[y * width + x])
                + sum[y * (width + 1) + x + 1] + sum[(y + 1) * (width + 1) + x] - sum[y * (width + 1) + x];
        }
    }
    (0..mask.len()).map(|i| {
        let (x, y) = (i % width, i / width);
        let (x0, y0, x1, y1) = (x.saturating_sub(r), y.saturating_sub(r), (x + r + 1).min(width), (y + r + 1).min(height));
        let n = sum[y1 * (width + 1) + x1] + sum[y0 * (width + 1) + x0] - sum[y0 * (width + 1) + x1] - sum[y1 * (width + 1) + x0];
        2 * n > ((x1 - x0) * (y1 - y0)) as u32
    }).collect()
}

fn key(p: Point) -> VertexKey {
    p.map(|v| (v * 20.0).round() as i64)
}

fn edges(face: Face) -> [(Edge, Point, Point); 3] {
    [(face[0], face[1]), (face[1], face[2]), (face[2], face[0])].map(|(a, b)| {
        let (ka, kb) = (key(a), key(b));
        ((ka.min(kb), ka.max(kb)), a, b)
    })
}

fn root(parents: &mut [usize], mut i: usize) -> usize {
    while parents[i] != i {
        parents[i] = parents[parents[i]];
        i = parents[i];
    }
    i
}

fn keep_roofs(faces: &[(Face, f64, Point)]) -> Vec<bool> {
    let mut parents: Vec<_> = (0..faces.len()).collect();
    let mut owners: HashMap<Edge, Vec<usize>> = HashMap::new();
    for (i, &(face, _, normal)) in faces.iter().enumerate() {
        for (edge, _, _) in edges(face) {
            let adjoining = owners.entry(edge).or_default();
            for &j in adjoining.iter() {
                let agreement: f64 = normal.into_iter().zip(faces[j].2).map(|(a, b)| a * b).sum();
                if agreement >= 0.96 {
                    let a = root(&mut parents, i);
                    let b = root(&mut parents, j);
                    parents[a] = b;
                }
            }
            adjoining.push(i);
        }
    }
    let mut areas = vec![0.0; faces.len()];
    let mut height = vec![0.0; faces.len()];
    let mut level = vec![0.0; faces.len()];
    let mut spans = vec![[f64::INFINITY, f64::INFINITY, f64::NEG_INFINITY, f64::NEG_INFINITY]; faces.len()];
    let components: Vec<_> = (0..faces.len()).map(|i| root(&mut parents, i)).collect();
    for (&component, &(face, area, normal)) in components.iter().zip(faces) {
        areas[component] += area;
        height[component] += area * (face[0][2] + face[1][2] + face[2][2]) / 3.0;
        level[component] += area * normal[2];
        let span = &mut spans[component];
        for [x, y, _] in face {
            *span = [span[0].min(x), span[1].min(y), span[2].max(x), span[3].max(y)];
        }
    }
    let mut main = vec![false; faces.len()];
    // Elevation of the highest main deck: thin ledges well below it are
    // cornices and awnings, whose broken tops read as specks, not roofs.
    let roof_z = (0..faces.len()).filter(|&i| areas[i] >= MIN_ROOF_AREA)
        .map(|i| height[i] / areas[i]).fold(f64::NEG_INFINITY, f64::max);
    let roof: Vec<_> = areas.iter().zip(&level).zip(spans).enumerate().map(|(i, ((&area, &level), [w, s, e, n]))| {
        let narrow = (e - w).min(n - s);
        let length = (e - w).hypot(n - s).max(1e-6);
        main[i] = area >= MIN_ROOF_AREA && narrow >= 0.6;
        // Main decks, small rooftop plant and penthouse boxes, and the flat
        // tops of parapets, ribs and copings (wider than a rail or pipe).
        let tier = super::proxy3d::detail_tier();
        let (plant, parapet, width) = match tier {
            0 => (MIN_PLANT_AREA, MIN_PARAPET_AREA, 0.18),
            1 | 2 => (1.0, 0.6, 0.15),
            _ => (0.5, 0.3, 0.10),
        };
        let narrow_min = if tier >= 3 { 0.3 } else { 0.6 };
        main[i]
            || area >= plant && narrow >= narrow_min
            || area >= parapet && area / length >= width && level >= 0.9 * area
                && (tier == 0 || area / length >= 0.3 || height[i] / area >= roof_z - 2.5)
    }).collect();
    // Members without any main deck (walls, kiosks, pipes) keep every facet.
    let has_main_roof = main.contains(&true);
    components.into_iter().map(|i| !has_main_roof || roof[i]).collect()
}

/// The cached LOD0 member a placement refers to.
pub(super) fn placed_member<'a>(mesh: &'a cache::Resource, p: &Placement) -> Option<&'a cache::Member> {
    mesh.members.iter().find(|m| m.name == p.member)
        .or_else(|| (mesh.members.len() == 1).then(|| &mesh.members[0]))
}

/// One placed member in world metres, split by the role each facet plays in
/// the proxy: retained upward roof facets, undersides (soffits, canopy and
/// deck bottoms, arcade ceilings) and every opaque facet for sections.
pub(super) struct Placed {
    pub base: f64,
    pub roofs: Vec<Face>,
    pub ceilings: Vec<Face>,
    pub solid: Vec<Face>,
}

pub(super) fn placed_faces(p: &Placement, member: &cache::Member) -> Placed {
    let points: Vec<_> = member.verts.iter().map(|v| p.place(v.p)).collect();
    let base = points.iter().map(|p| p[2]).fold(f64::INFINITY, f64::min);
    let mut faces = Vec::new();
    let mut ceilings = Vec::new();
    let mut solid = Vec::new();
    for &(triangle, layer, _) in &member.tris {
        if layer == LAYER_DECAL || layer == LAYER_WATER {
            continue;
        }
        let face = triangle.map(|i| points[i as usize]);
        solid.push(face);
        if face.iter().all(|p| p[2] <= base + 0.3) {
            continue;
        }
        let [a, b, c] = face;
        let ab: Point = std::array::from_fn(|i| b[i] - a[i]);
        let ac: Point = std::array::from_fn(|i| c[i] - a[i]);
        let n = [
            ab[1] * ac[2] - ab[2] * ac[1],
            ab[2] * ac[0] - ab[0] * ac[2],
            ab[0] * ac[1] - ab[1] * ac[0],
        ];
        let length = n[0].hypot(n[1]).hypot(n[2]);
        if length > 1e-7 && n[2] > 0.45 * length {
            faces.push((face, n[2] * 0.5, n.map(|v| v / length)));
        } else if length > 1e-7 && n[2] < -0.45 * length {
            ceilings.push(face);
        }
    }
    let keep = keep_roofs(&faces);
    let roofs = faces.into_iter().zip(keep).filter_map(|((face, _, _), keep)| keep.then_some(face)).collect();
    Placed { base, roofs, ceilings, solid }
}

pub(super) fn building_tile<'a>(
    placements: impl Iterator<Item = &'a Placement>, cache_dir: &Path, bounds: [f64; 4], clip: [f64; 4], strict: bool, terrain: Option<(&Fallback, &[&WaterQuad])>,
    roads: Option<&super::roads3d::Roads>,
) -> Result<(Vec<u8>, usize, usize, Vec<String>)> {
    let mut vertices = Vec::new();
    let (mut roofs, mut walls) = (0, 0);
    let mut skipped = Vec::new();
    let white = render::roof_colour(0.68);
    let top = render::wall_colour(1.0);
    let foot = render::wall_colour(0.0);
    for p in placements {
        if p.member.split('_').any(|part| matches!(part, "dtl" | "dtls" | "detail" | "details")) {
            continue;
        }
        let mesh = match cache::read(&cache_path(cache_dir, p)) {
            Ok(mesh) => mesh,
            Err(err) if strict => return Err(err),
            Err(_) => {
                skipped.push(p.member.clone());
                continue;
            }
        };
        if mesh.members.is_empty() {
            skipped.push(p.member.clone());
            continue;
        }
        let Some(member) = placed_member(&mesh, p) else {
            if strict {
                return Err(invalid(format!("Missing roof member {} ({})", p.member, p.resource)).into());
            }
            skipped.push(p.member.clone());
            continue;
        };
        let Placed { base, roofs: faces, ceilings, solid } = placed_faces(p, member);
        if let Some((fallback, water)) = terrain {
            let lanes = roads.and_then(|roads| super::proxy3d::Lanes::new(roads, &solid));
            let [r, w] = super::proxy3d::build(faces.into_iter(), &ceilings, &solid, base, p.position, fallback, water, &mut vertices, bounds, clip,
                super::world3d::transport_deck(p), lanes.as_ref());
            roofs += r;
            walls += w;
            continue;
        }
        let mut boundary = HashMap::new();
        for face in &faces {
            roofs += append_face(&mut vertices, *face, [white; 3], bounds, clip);
            for (key, a, b) in edges(*face) {
                let edge = boundary.entry(key).or_insert((0, a, b));
                edge.0 += 1;
            }
        }
        let mut boundary: Vec<_> = boundary.into_iter().collect();
        boundary.sort_unstable_by_key(|(key, _)| *key);
        for (_, (count, a, b)) in boundary {
            if count != 1 {
                continue;
            }
            let fa = [a[0], a[1], base];
            let fb = [b[0], b[1], base];
            if a[2] > base + 0.01 {
                walls += append_face(&mut vertices, [a, fa, b], [top, foot, top], bounds, clip);
            }
            if b[2] > base + 0.01 {
                walls += append_face(&mut vertices, [b, fa, fb], [top, foot, foot], bounds, clip);
            }
        }
    }
    Ok((vertices, roofs, walls, skipped))
}

type ColouredVertex = (Point, [u8; 3]);

/// Rewrites block-format bytes (per vertex: f32 east, south, elevation and
/// RGBA8, interleaved) as three runs Godot uploads without touching each
/// vertex: f32 positions in Godot axis order (east, elevation, south), flat
/// face normals as RGBA8 snorm (x, y, z, 0; Godot reads them as CUSTOM1),
/// then the RGBA8 colours. Snorm normals keep the file near the old size:
/// f32 normals doubled it.
pub(super) fn godot_layout(bytes: &[u8]) -> Vec<u8> {
    let vertices = bytes.len() / 16;
    let mut positions = Vec::with_capacity(vertices * 12);
    let mut normals = Vec::with_capacity(vertices * 4);
    let mut colours = Vec::with_capacity(vertices * 4);
    let f = |at: usize| f32::from_le_bytes(bytes[at..at + 4].try_into().unwrap());
    for face in 0..vertices / 3 {
        let p: [[f32; 3]; 3] = std::array::from_fn(|k| {
            let at = (face * 3 + k) * 16;
            [f(at), f(at + 8), f(at + 4)]
        });
        // Same as the GDScript decoder: (c - a) x (b - a), normalised.
        let (u, v) = (std::array::from_fn::<f32, 3, _>(|i| p[2][i] - p[0][i]), std::array::from_fn::<f32, 3, _>(|i| p[1][i] - p[0][i]));
        let n = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]];
        let length = (n[0] * n[0] + n[1] * n[1] + n[2] * n[2]).sqrt();
        let n = if length > 0.0 { n.map(|c| c / length) } else { [0.0, 1.0, 0.0] };
        let snorm = n.map(|c| (c * 127.0).round().clamp(-127.0, 127.0) as i8 as u8);
        for (k, q) in p.iter().enumerate() {
            for c in q {
                positions.extend_from_slice(&c.to_le_bytes());
            }
            normals.extend_from_slice(&[snorm[0], snorm[1], snorm[2], 0]);
            let at = (face * 3 + k) * 16 + 12;
            colours.extend_from_slice(&bytes[at..at + 4]);
        }
    }
    positions.extend_from_slice(&normals);
    positions.extend_from_slice(&colours);
    positions
}

pub(super) fn append_face(bytes: &mut Vec<u8>, face: Face, colour: [[u8; 3]; 3], b: [f64; 4], clip: [f64; 4]) -> usize {
    // A degenerate construction upstream can yield NaN corners; Godot then
    // warns on every one and the face draws nowhere useful.
    if face.iter().flatten().any(|v| !v.is_finite()) {
        return 0;
    }
    let [west, south, east, north] = clip;
    if face.iter().all(|p| p[0] >= west && p[0] <= east && p[1] >= south && p[1] <= north) {
        write_face(bytes, [(face[0], colour[0]), (face[1], colour[1]), (face[2], colour[2])], b);
        return 1;
    }
    if face.iter().all(|p| p[0] < west) || face.iter().all(|p| p[0] > east)
        || face.iter().all(|p| p[1] < south) || face.iter().all(|p| p[1] > north) {
        return 0;
    }
    let mut poly = vec![(face[0], colour[0]), (face[1], colour[1]), (face[2], colour[2])];
    for (axis, edge, sign) in [(0, west, 1.0), (0, east, -1.0), (1, south, 1.0), (1, north, -1.0)] {
        let mut clipped = Vec::new();
        let Some(&last) = poly.last() else { return 0 };
        let mut previous = last;
        for &current in &poly {
            let dp = sign * (previous.0[axis] - edge);
            let dc = sign * (current.0[axis] - edge);
            if (dp < 0.0) != (dc < 0.0) {
                let t = dp / (dp - dc);
                let mut p = std::array::from_fn(|i| previous.0[i] + (current.0[i] - previous.0[i]) * t);
                p[axis] = edge;
                let colour = std::array::from_fn(|i| {
                    let a = f64::from(previous.1[i]);
                    let b = f64::from(current.1[i]);
                    (a + (b - a) * t).round() as u8
                });
                clipped.push((p, colour));
            }
            if dc >= 0.0 {
                clipped.push(current);
            }
            previous = current;
        }
        poly = clipped;
    }
    for i in 1..poly.len().saturating_sub(1) {
        write_face(bytes, [poly[0], poly[i], poly[i + 1]], b);
    }
    poly.len().saturating_sub(2)
}

fn write_face(bytes: &mut Vec<u8>, face: [ColouredVertex; 3], b: [f64; 4]) {
    // Godot's front faces are clockwise.
    for (p, colour) in [face[0], face[2], face[1]] {
        for v in [p[0] - b[0], b[3] - p[1], p[2]] {
            bytes.extend_from_slice(&(v as f32).to_le_bytes());
        }
        bytes.extend_from_slice(&colour);
        bytes.push(255);
    }
}
