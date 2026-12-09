//! Bake a north-up elevation tile from the archive's overview terrain geometry.

use crate::overview::cell_and_detail;
use crate::world_terrain::TerrainPlacement;
use crate::{Material, Position, Result, invalid, read_glb, visit_mesh_faces};
use image::{ImageBuffer, Luma};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};
use std::fs::{self, File};
use std::io::{BufReader, BufWriter, Write};
use std::path::{Path, PathBuf};

const HEIGHT_BIAS: f64 = 32768.0;
const HEIGHT_CODES_PER_METRE: f64 = 10.0;

#[derive(Clone, Copy)]
pub(crate) struct Bounds {
    pub west: f64,
    pub south: f64,
    pub east: f64,
    pub north: f64,
}

impl Bounds {
    pub fn parse(argument: &Path) -> Result<Self> {
        let raw: Vec<f64> = argument.to_str().ok_or_else(|| invalid("Invalid tile bounds"))?
            .split(',').map(str::parse).collect::<std::result::Result<_, _>>()?;
        let [west, south, east, north] = raw.as_slice() else {
            return Err(invalid("Expected west,south,east,north in game metres").into());
        };
        if raw.iter().any(|value| !value.is_finite()) || west >= east || south >= north {
            return Err(invalid("Tile bounds must have positive width and height").into());
        }
        Ok(Self { west: *west, south: *south, east: *east, north: *north })
    }

    fn contains_part_of(self, cell: &str) -> Result<bool> {
        let (ns, ew) = cell.split_once('_').ok_or_else(|| invalid("Invalid terrain cell"))?;
        let center = |axis: &str| -> Result<f64> {
            let magnitude = (axis[1..].parse::<f64>()? - 0.5) * 512.0;
            Ok(if axis.starts_with(['n', 'e']) { magnitude } else { -magnitude })
        };
        let (x, y) = (center(ew)?, center(ns)?);
        Ok(self.west < x + 256.0 && self.east > x - 256.0
            && self.south < y + 256.0 && self.north > y - 256.0)
    }
}

#[derive(Deserialize)]
struct Inputs {
    placements: Vec<TerrainPlacement>,
}

struct TerrainTile {
    bounds: Bounds,
    metres_per_sample: f64,
    width: u32,
    height: u32,
    elevations: Vec<f64>,
}

impl TerrainTile {
    fn new(bounds: Bounds, metres_per_sample: f64) -> Result<Self> {
        if !metres_per_sample.is_finite() || metres_per_sample <= 0.0 {
            return Err(invalid("Sample spacing must be positive").into());
        }
        let columns = (bounds.east - bounds.west) / metres_per_sample;
        let rows = (bounds.north - bounds.south) / metres_per_sample;
        if columns.round() < 1.0 || rows.round() < 1.0
            || (columns.round() - columns).abs() > 1e-6 || (rows.round() - rows).abs() > 1e-6
        {
            return Err(invalid("Sample spacing must divide the requested tile bounds").into());
        }
        if columns * rows > 4_194_304.0 {
            return Err(invalid("Bake a smaller region per tile to stay below 4 million samples").into());
        }
        let (width, height) = (columns.round() as u32, rows.round() as u32);
        Ok(Self {
            bounds, metres_per_sample, width, height,
            elevations: vec![f64::NEG_INFINITY; (width * height) as usize],
        })
    }

    fn paint_triangle(&mut self, world: [Position; 3]) {
        let points = world.map(|[x, y, z]| [
            (x - self.bounds.west) / self.metres_per_sample,
            (self.bounds.north - y) / self.metres_per_sample,
            z,
        ]);
        let [a, b, c] = points;
        let [bx, by] = [b[0] - a[0], b[1] - a[1]];
        let [cx, cy] = [c[0] - a[0], c[1] - a[1]];
        let cross = bx * cy - by * cx;
        if cross.abs() < 1e-10 {
            return;
        }
        let axis = |i: usize, count: u32| {
            let first = (a[i].min(b[i]).min(c[i]) - 0.5).ceil().max(0.0) as u32;
            let last = ((a[i].max(b[i]).max(c[i]) - 0.5).floor() + 1.0)
                .clamp(0.0, count as f64) as u32;
            first..last
        };
        let columns = axis(0, self.width);
        let rows = axis(1, self.height);
        for y in rows {
            let dy = y as f64 + 0.5 - a[1];
            for x in columns.clone() {
                let dx = x as f64 + 0.5 - a[0];
                let u = (dx * cy - dy * cx) / cross;
                let v = (bx * dy - by * dx) / cross;
                if u >= -1e-9 && v >= -1e-9 && u + v <= 1.0 + 1e-9 {
                    let z = a[2] + u * (b[2] - a[2]) + v * (c[2] - a[2]);
                    let sample = &mut self.elevations[(y * self.width + x) as usize];
                    // Take the top surface where terrain pieces overlap at their skirts.
                    *sample = sample.max(z);
                }
            }
        }
    }

    fn save(&self, folder: &Path, members: &BTreeSet<&str>) -> Result<()> {
        #[derive(Serialize)]
        struct Header<'a> {
            bounds: [f64; 4],
            size: [u32; 2],
            metres_per_sample: f64,
            origin: &'static str,
            height_bias: f64,
            height_codes_per_metre: f64,
            no_data: u16,
            covered_samples: usize,
            members: &'a BTreeSet<&'a str>,
        }

        let mut codes = Vec::with_capacity(self.elevations.len());
        let mut covered_samples = 0;
        for &z in &self.elevations {
            if z == f64::NEG_INFINITY {
                codes.push(0);
            } else {
                let code = (HEIGHT_BIAS + z * HEIGHT_CODES_PER_METRE).round();
                if !(1.0..=65535.0).contains(&code) {
                    return Err(invalid(format!("Elevation {z} m is outside the tile format")).into());
                }
                codes.push(code as u16);
                covered_samples += 1;
            }
        }

        let image = ImageBuffer::<Luma<u16>, _>::from_raw(self.width, self.height, codes)
            .ok_or_else(|| invalid("Elevation tile has the wrong length"))?;
        fs::create_dir_all(folder)?;
        image.save(folder.join("terrain-height.png"))?;
        let header = Header {
            bounds: [self.bounds.west, self.bounds.south, self.bounds.east, self.bounds.north],
            size: [self.width, self.height],
            metres_per_sample: self.metres_per_sample,
            origin: "north-west; samples at pixel centres",
            height_bias: HEIGHT_BIAS,
            height_codes_per_metre: HEIGHT_CODES_PER_METRE,
            no_data: 0,
            covered_samples,
            members,
        };
        let mut out = BufWriter::new(File::create(folder.join("terrain-height.json"))?);
        serde_json::to_writer_pretty(&mut out, &header)?;
        out.flush()?;
        println!("{}×{} terrain samples, {covered_samples} covered, {} members",
            self.width, self.height, members.len());
        Ok(())
    }
}

#[derive(Deserialize)]
struct Description {
    name: String,
    source: ExportedSource,
    drawable: Drawable,
    meshes: Vec<ExportedMesh>,
}

#[derive(Deserialize)]
struct ExportedSource {
    id: String,
}

#[derive(Deserialize)]
struct Drawable {
    members: Vec<String>,
    models: Vec<DrawableModel>,
}

#[derive(Deserialize)]
struct DrawableModel {
    member: Option<usize>,
}

#[derive(Deserialize)]
struct ExportedMesh {
    name: String,
    model: usize,
    lod: Option<u8>,
}

fn models_in_bounds(manifest: &Inputs, bounds: Bounds) -> Result<BTreeMap<&str, Vec<&TerrainPlacement>>> {
    let mut sources: BTreeMap<_, Vec<_>> = BTreeMap::new();
    for placement in &manifest.placements {
        let (cell, _) = cell_and_detail(&placement.member)
            .ok_or_else(|| invalid(format!("Invalid terrain member {}", placement.member)))?;
        if bounds.contains_part_of(cell)? {
            sources.entry(placement.resource.as_str()).or_default().push(placement);
        }
    }
    Ok(sources)
}

fn from_manifest(path: &Path) -> Result<Inputs> {
    Ok(serde_json::from_reader(BufReader::new(File::open(path)?))?)
}

pub fn write_asset_ids(manifest: &Path, bounds: Bounds, mut out: impl Write) -> Result<()> {
    let inputs = from_manifest(manifest)?;
    for id in models_in_bounds(&inputs, bounds)?.keys() {
        writeln!(out, "{id}")?;
    }
    Ok(())
}

pub fn bake(
    manifest: &Path, exports: &Path, bounds: Bounds, metres_per_sample: f64, out: &Path,
) -> Result<()> {
    let inputs = from_manifest(manifest)?;
    let sources = models_in_bounds(&inputs, bounds)?;
    let mut paths = BTreeMap::<String, PathBuf>::new();
    for entry in fs::read_dir(exports.join("models/levels"))? {
        let entry = entry?;
        let name = entry.file_name();
        let Some((_, offset)) = name.to_str().and_then(|name| name.rsplit_once('_')) else {
            continue;
        };
        let key = format!("levels.rpf@{offset}");
        if sources.contains_key(key.as_str()) && paths.insert(key, entry.path()).is_some() {
            return Err(invalid(format!("Duplicate terrain export at {offset}")).into());
        }
    }

    let mut tile = TerrainTile::new(bounds, metres_per_sample)?;
    let mut painted = BTreeSet::new();
    for (resource, placements) in sources {
        let folder = paths.get(resource)
            .ok_or_else(|| invalid(format!("Missing terrain export {resource}")))?;
        visit_resource(folder, resource, &placements, |triangle, _| tile.paint_triangle(triangle))?;
        painted.extend(placements.iter().map(|p| p.member.as_str()));
    }
    tile.save(out, &painted)
}

pub(crate) fn visit_resource(
    folder: &Path,
    resource: &str,
    placements: &[&TerrainPlacement],
    mut emit: impl FnMut([Position; 3], &Material),
) -> Result<()> {
    let description: Description =
        serde_json::from_reader(BufReader::new(File::open(folder.join("model.json"))?))?;
    if description.source.id != resource {
        return Err(invalid(format!("Wrong archive resource for {}", folder.display())).into());
    }
    let by_name: BTreeMap<_, _> = placements.iter().map(|p| (p.member.as_str(), *p)).collect();
    let mut by_mesh = BTreeMap::new();
    for mesh in &description.meshes {
        if mesh.lod != Some(0) {
            continue;
        }
        let name = if description.drawable.members.is_empty() {
            description.name.as_str()
        } else {
            let member = description.drawable.models.get(mesh.model).and_then(|model| model.member)
                .and_then(|index| description.drawable.members.get(index))
                .ok_or_else(|| invalid(format!("Missing member for mesh {} inside {resource}", mesh.name)))?;
            member.as_str()
        };
        if let Some(placement) = by_name.get(name) {
            by_mesh.insert(mesh.name.as_str(), *placement);
        }
    }

    let path = folder.join("model.glb");
    let (data, gltf, binary_offset) = read_glb(&path)?;
    if gltf.nodes.iter().any(|node| {
        node.matrix.is_some() || node.translation.is_some() || node.rotation.is_some() || node.scale.is_some()
    }) {
        return Err(invalid(format!("Unexpected local node transform in {resource}")).into());
    }
    let mut seen = BTreeSet::new();
    for node in &gltf.nodes {
        let Some(placement) = node.name.as_deref().and_then(|name| by_mesh.get(name)) else { continue };
        let Some(mesh) = node.mesh else { continue };
        visit_mesh_faces(&gltf, &data[binary_offset..], mesh, |triangle, material| {
            emit(triangle.map(|point| placed_vertex(point, placement)), material);
        })?;
        seen.insert(placement.member.as_str());
    }
    for member in by_name.keys() {
        if !seen.contains(member) {
            return Err(invalid(format!("No geometry for required member {member} inside {resource}")).into());
        }
    }
    Ok(())
}

pub(crate) fn cross([a, b, c]: Position, [x, y, z]: Position) -> Position {
    [b * z - c * y, c * x - a * z, a * y - b * x]
}

pub(crate) fn placed_vertex_pub(point: Position, placement: &TerrainPlacement) -> Position {
    placed_vertex(point, placement)
}

fn placed_vertex([x, y, z]: Position, placement: &TerrainPlacement) -> Position {
    let local = [x * placement.scale_xy, -z * placement.scale_xy, y * placement.scale_z];
    let [qx, qy, qz, qw] = placement.rotation_world;
    let vector = [qx, qy, qz];
    let twice_cross = cross(vector, local).map(|value| value * 2.0);
    let twist = cross(vector, twice_cross);
    std::array::from_fn(|i| {
        placement.position[i] + local[i] + qw * twice_cross[i] + twist[i]
    })
}


/// Independent validation: cast a vertical ray at exact pixel centres against
/// the original placed triangles (Moller-style barycentric test, written
/// separately from the rasterizer) and report the top hit and its source.
pub fn ray_check(
    manifest: &Path, exports: &Path, bounds: Bounds, metres_per_sample: f64, samples: &str,
) -> Result<()> {
    let inputs = from_manifest(manifest)?;
    let sources = models_in_bounds(&inputs, bounds)?;
    let mut paths = BTreeMap::<String, PathBuf>::new();
    for entry in fs::read_dir(exports.join("models/levels"))? {
        let entry = entry?;
        let name = entry.file_name();
        let Some((_, offset)) = name.to_str().and_then(|name| name.rsplit_once('_')) else {
            continue;
        };
        let key = format!("levels.rpf@{offset}");
        if sources.contains_key(key.as_str()) {
            paths.insert(key, entry.path());
        }
    }
    for sample in samples.split(';').filter(|s| !s.trim().is_empty()) {
        let (col, row) = sample.split_once(',')
            .ok_or_else(|| invalid(format!("Invalid sample {sample}")))?;
        let col: u32 = col.trim().parse()?;
        let row: u32 = row.trim().parse()?;
        let x = bounds.west + (f64::from(col) + 0.5) * metres_per_sample;
        let y = bounds.north - (f64::from(row) + 0.5) * metres_per_sample;
        let mut best: Option<(f64, &str, &str)> = None;
        for (resource, placements) in &sources {
            let folder = paths.get(*resource)
                .ok_or_else(|| invalid(format!("Missing terrain export {resource}")))?;
            for placement in placements {
                visit_resource(folder, resource, &[placement], |triangle, _| {
                    let [a, b, c] = triangle;
                    let denom = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1]);
                    if denom.abs() < 1e-12 {
                        return;
                    }
                    let u = ((b[1] - c[1]) * (x - c[0]) + (c[0] - b[0]) * (y - c[1])) / denom;
                    let v = ((c[1] - a[1]) * (x - c[0]) + (a[0] - c[0]) * (y - c[1])) / denom;
                    let w = 1.0 - u - v;
                    if u >= -1e-9 && v >= -1e-9 && w >= -1e-9 {
                        let z = u * a[2] + v * b[2] + w * c[2];
                        if best.is_none_or(|(bz, _, _)| z > bz) {
                            best = Some((z, resource, placement.member.as_str()));
                        }
                    }
                })?;
            }
        }
        match best {
            Some((z, resource, member)) => println!(
                "{{\"col\":{col},\"row\":{row},\"x\":{x:.3},\"y\":{y:.3},\"height\":{z:.4},\"resource\":\"{resource}\",\"member\":\"{member}\"}}"
            ),
            None => println!(
                "{{\"col\":{col},\"row\":{row},\"x\":{x:.3},\"y\":{y:.3},\"height\":null}}"
            ),
        }
    }
    Ok(())
}

fn read_height_tile(dir: &Path) -> Result<(crate::terrain_art::Grid, Vec<u16>, u32, u32)> {
    let (grid, image) = crate::terrain_art::read_tile(dir)?;
    let (w, h) = (image.width(), image.height());
    Ok((grid, image.into_raw(), w, h))
}

/// Compare a combined height tile against four quadrant tiles on the same
/// lattice. Quadrants may split the combined bounds at any lattice line.
/// Any differing sample fails the gate.
pub fn stitch_check(combined: &Path, quadrants: [&Path; 4]) -> Result<()> {
    let (grid, codes, w, h) = read_height_tile(combined)?;
    let spacing = grid.metres_per_sample;
    let mut tiles = Vec::new();
    for dir in quadrants {
        let (qgrid, qcodes, qw, qh) = read_height_tile(dir)?;
        if qgrid.metres_per_sample != spacing || qgrid.height_bias != grid.height_bias
            || qgrid.height_codes_per_metre != grid.height_codes_per_metre
        {
            return Err(invalid(format!("Quadrant {} uses a different lattice", dir.display())).into());
        }
        tiles.push((qgrid, qcodes, qw, qh));
    }
    let mut differing = 0usize;
    let mut uncovered = 0usize;
    let mut first: Vec<String> = Vec::new();
    for row in 0..h {
        for col in 0..w {
            let x = grid.bounds[0] + (f64::from(col) + 0.5) * spacing;
            let y = grid.bounds[3] - (f64::from(row) + 0.5) * spacing;
            let mut found = false;
            for (qgrid, qcodes, qw, _) in &tiles {
                let qc = ((x - qgrid.bounds[0]) / spacing - 0.5).round();
                let qr = ((qgrid.bounds[3] - y) / spacing - 0.5).round();
                if qc < 0.0 || qr < 0.0 || qc >= f64::from(*qw) || qr >= f64::from(qgrid.size[1]) {
                    continue;
                }
                if ((x - qgrid.bounds[0]) / spacing - 0.5 - qc).abs() > 1e-6
                    || ((qgrid.bounds[3] - y) / spacing - 0.5 - qr).abs() > 1e-6
                {
                    continue;
                }
                found = true;
                let a = codes[(row * w + col) as usize];
                let b = qcodes[(qr as u32 * qw + qc as u32) as usize];
                if a != b {
                    differing += 1;
                    if first.len() < 5 {
                        first.push(format!("col {col} row {row}: combined {a} vs quadrant {b}"));
                    }
                }
                break;
            }
            if !found {
                uncovered += 1;
            }
        }
    }
    println!("stitch-check: {} samples, {} differing, {} not covered by quadrants", w * h, differing, uncovered);
    for line in &first {
        println!("  {line}");
    }
    if differing > 0 || uncovered > 0 {
        return Err(invalid(format!("{differing} differing, {uncovered} uncovered samples")).into());
    }
    Ok(())
}

/// Compare two height tiles that must share one grid, pixel for pixel.
pub fn tile_diff(a_dir: &Path, b_dir: &Path) -> Result<()> {
    let (agrid, acodes, w, h) = read_height_tile(a_dir)?;
    let (bgrid, bcodes, _, _) = read_height_tile(b_dir)?;
    if agrid != bgrid {
        return Err(invalid("Tiles do not share a grid").into());
    }
    let differing = acodes.iter().zip(&bcodes).filter(|(a, b)| a != b).count();
    println!("tile-diff: {} samples, {} differing", w * h, differing);
    if differing > 0 {
        return Err(invalid(format!("{differing} samples differ")).into());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn placement(position: [f64; 3], rotation: [f64; 4], scale_xy: f64, scale_z: f64) -> TerrainPlacement {
        serde_json::from_value(serde_json::json!({
            "resource": "levels.rpf@0",
            "member": "s01_w06_001_hd",
            "map_resource": "levels.rpf@1",
            "placement_index": 0,
            "guid": "0",
            "position": position,
            "rotation_world": rotation,
            "scale_xy": scale_xy,
            "scale_z": scale_z,
        })).unwrap()
    }

    #[test]
    fn glb_axes_convert_with_identity_placement() {
        // GLB (x, y, z) maps to local (x, -z, y) before the world transform.
        let p = placement([10.0, 20.0, 30.0], [0.0, 0.0, 0.0, 1.0], 1.0, 1.0);
        let out = placed_vertex([1.0, 2.0, 3.0], &p);
        assert_eq!(out, [11.0, 17.0, 32.0]);
    }

    #[test]
    fn scale_applies_per_axis_group() {
        let p = placement([0.0, 0.0, 0.0], [0.0, 0.0, 0.0, 1.0], 2.0, 3.0);
        let out = placed_vertex([1.0, 2.0, 3.0], &p);
        assert_eq!(out, [2.0, -6.0, 6.0]);
    }

    #[test]
    fn quarter_turn_about_z_rotates_xy() {
        let s = std::f64::consts::FRAC_1_SQRT_2;
        let p = placement([0.0, 0.0, 0.0], [0.0, 0.0, s, s], 1.0, 1.0);
        let out = placed_vertex([1.0, 0.0, 0.0], &p);
        assert!(out[0].abs() < 1e-9 && (out[1] - 1.0).abs() < 1e-9 && out[2].abs() < 1e-9, "{out:?}");
    }

    #[test]
    fn bounds_parse_and_reject() {
        let b = Bounds::parse(Path::new("-2752,-640,-2368,-320")).unwrap();
        assert_eq!((b.west, b.south, b.east, b.north), (-2752.0, -640.0, -2368.0, -320.0));
        assert!(Bounds::parse(Path::new("1,2,3")).is_err());
        assert!(Bounds::parse(Path::new("5,0,4,9")).is_err());
    }

    #[test]
    fn pixel_centre_sample_uses_top_surface() {
        let bounds = Bounds { west: 0.0, south: 0.0, east: 16.0, north: 16.0 };
        let mut tile = TerrainTile::new(bounds, 8.0).unwrap();
        // Flat quad at z=5 over the whole tile, two triangles.
        tile.paint_triangle([[0.0, 0.0, 5.0], [16.0, 0.0, 5.0], [16.0, 16.0, 5.0]]);
        tile.paint_triangle([[0.0, 0.0, 5.0], [16.0, 16.0, 5.0], [0.0, 16.0, 5.0]]);
        assert!(tile.elevations.iter().all(|z| *z == 5.0));
        // A higher overlapping triangle wins at its samples only.
        tile.paint_triangle([[10.0, 2.0, 9.0], [16.0, 2.0, 9.0], [16.0, 10.0, 9.0]]);
        assert_eq!(tile.elevations[3], 9.0);
        assert_eq!(tile.elevations[0], 5.0);
    }
}

/// Print decoded baked heights at the requested samples, for ray-check diffs.
pub fn sample_tile(dir: &Path, samples: &str) -> Result<()> {
    let (grid, codes, w, h) = read_height_tile(dir)?;
    for sample in samples.split(';').filter(|s| !s.trim().is_empty()) {
        let (col, row) = sample.split_once(',')
            .ok_or_else(|| invalid(format!("Invalid sample {sample}")))?;
        let col: u32 = col.trim().parse()?;
        let row: u32 = row.trim().parse()?;
        if col >= w || row >= h {
            return Err(invalid(format!("Sample {sample} outside the tile")).into());
        }
        let code = codes[(row * w + col) as usize];
        let height = if code == 0 {
            "null".to_string()
        } else {
            format!("{:.4}", (f64::from(code) - grid.height_bias) / grid.height_codes_per_metre)
        };
        println!("{{\"col\":{col},\"row\":{row},\"height\":{height}}}");
    }
    Ok(())
}

/// Probe terrain + water tiles at game coordinates (pixel-centre samples).
pub fn probe(terrain_dir: &Path, water_dir: &Path, points: &str) -> Result<()> {
    let (tgrid, tcodes, tw, th) = read_height_tile(terrain_dir)?;
    let (wgrid, wcodes, _, _) = read_height_tile(water_dir)?;
    if tgrid.bounds != wgrid.bounds || tgrid.metres_per_sample != wgrid.metres_per_sample {
        return Err(invalid("Probe tiles do not share a lattice").into());
    }
    let spacing = tgrid.metres_per_sample;
    let decode = |code: u16| -> Option<f64> {
        if code == 0 { None } else { Some((f64::from(code) - tgrid.height_bias) / tgrid.height_codes_per_metre) }
    };
    for point in points.split(';').filter(|s| !s.trim().is_empty()) {
        let (xs, ys) = point.split_once(',').ok_or_else(|| invalid(format!("Invalid point {point}")))?;
        let (x, y): (f64, f64) = (xs.trim().parse()?, ys.trim().parse()?);
        let col = ((x - tgrid.bounds[0]) / spacing).floor() as i64;
        let row = ((tgrid.bounds[3] - y) / spacing).floor() as i64;
        if col < 0 || row < 0 || col >= i64::from(tw) || row >= i64::from(th) {
            println!("{{\"x\":{x},\"y\":{y},\"error\":\"outside tile\"}}");
            continue;
        }
        let i = (row as u32 * tw + col as u32) as usize;
        let fmt = |v: Option<f64>| v.map_or("null".to_string(), |z| format!("{z:.3}"));
        println!("{{\"x\":{x},\"y\":{y},\"col\":{col},\"row\":{row},\"terrain_z\":{},\"water_z\":{}}}",
            fmt(decode(tcodes[i])), fmt(decode(wcodes[i])));
    }
    Ok(())
}
