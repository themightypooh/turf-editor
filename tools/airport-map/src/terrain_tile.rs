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
    pub(crate) west: f64,
    pub(crate) south: f64,
    pub(crate) east: f64,
    pub(crate) north: f64,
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

fn cross([a, b, c]: Position, [x, y, z]: Position) -> Position {
    [b * z - c * y, c * x - a * z, a * y - b * x]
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

