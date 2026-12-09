//! Generate the north-terminal artwork and its invisible roof-pick data from local
//! sixng model exports and the T.U.R.F. area cache.
//! cargo run --release -- <area-cache> <output-dir> <sixng-root> [<sixng-root> ...]
//! With a warm T.U.R.F. index, pass --list-models <area-cache> to print a regex
//! for the sixng extract --name filter. Use the full levels.rpf extractor index
//! and select --kind rageobj --rtype dr,ft --lod 0, with a scratch output root.

mod overview;
mod pyramid;
mod source_layers;
mod structures;
mod terrain_art;
mod terrain_tile;
mod world_terrain;

use image::{GrayImage, Luma, Rgb, RgbImage, imageops};
use serde::Deserialize;
use std::collections::{BTreeMap, HashMap};
use std::error::Error;
use std::fs::{self, File};
use std::io::{BufRead, BufReader, ErrorKind};
use std::path::{Path, PathBuf};
use std::time::Instant;

type Result<T> = std::result::Result<T, Box<dyn Error>>;
type Point = [f64; 2];
type Position = [f64; 3];

const WEST: f64 = -2752.0;
const SOUTH: f64 = -640.0;
const EAST: f64 = -2368.0;
const NORTH: f64 = -320.0;
const SCALE: f64 = 4.0;
const WIDTH: u32 = ((EAST - WEST) * SCALE) as u32;
const HEIGHT: u32 = ((NORTH - SOUTH) * SCALE) as u32;
const TIER_METRES: f64 = 3.0;
// Inverse of the picker's heading and pitch applied to a vertical shift.
// Screen/map Y increases south; the picker's world Y increases north.
const ROOF_RISE: Point = [0.4213, -0.9925];
const CELLS: [&str; 4] = ["w06_s01", "w06_s02", "w05_s01", "w05_s02"];
const BUILDINGS: [&str; 6] = [
    "ap_07_nterminalc01", "ap_07_nterminalc01_b", "ap_07_nterminalc01_b_02",
    "ap_07_nterminalc01_b_03", "ap_07_nterminalc01_c", "ap_07_nterminalc02",
];
const CONCRETE: Rgb<u8> = Rgb([162, 169, 166]);

#[derive(Deserialize)]
struct Placement {
    archetype: u32,
    position: Position,
    rotation: [f64; 4],
    scale: Point,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Gltf {
    nodes: Vec<Node>,
    meshes: Vec<Mesh>,
    materials: Vec<Material>,
    accessors: Vec<Accessor>,
    buffer_views: Vec<View>,
}

#[derive(Deserialize)]
struct Node {
    name: Option<String>,
    mesh: Option<usize>,
    matrix: Option<[f64; 16]>,
    translation: Option<Position>,
    rotation: Option<[f64; 4]>,
    scale: Option<Position>,
}

#[derive(Deserialize)]
struct Mesh {
    primitives: Vec<Primitive>,
}

#[derive(Deserialize)]
struct Primitive {
    attributes: HashMap<String, usize>,
    indices: usize,
    material: usize,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Material {
    name: String,
    alpha_mode: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Accessor {
    buffer_view: usize,
    #[serde(default)]
    byte_offset: usize,
    count: usize,
    component_type: u32,
    #[serde(rename = "type")]
    kind: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct View {
    #[serde(default)]
    byte_offset: usize,
    byte_stride: Option<usize>,
}

#[derive(Clone, Copy)]
struct Face {
    points: [Point; 3],
    elevation: f64,
    base: f64,
    swatch: Rgb<u8>,
}

type LocatedModel = (String, Placement);

struct AirportPlacements {
    buildings: Vec<LocatedModel>,
    terrain: Vec<LocatedModel>,
}

#[derive(Default)]
struct Tile {
    ground: Vec<Face>,
    roofs: Vec<Face>,
}

fn invalid(message: impl Into<String>) -> std::io::Error {
    std::io::Error::new(ErrorKind::InvalidData, message.into())
}

fn mesh_paths(roots: &[PathBuf]) -> Result<HashMap<String, PathBuf>> {
    let mut paths = HashMap::new();
    for root in roots {
        for entry in fs::read_dir(root.join("models/levels"))? {
            let entry = entry?;
            if let Some((name, _)) = entry.file_name().to_string_lossy().rsplit_once('_') {
                let path = entry.path().join("model.glb");
                if path.is_file() {
                    paths.insert(name.to_owned(), path);
                }
            }
        }
    }
    Ok(paths)
}

fn placements(cache: &Path) -> Result<AirportPlacements> {
    let names: HashMap<u32, String> = serde_json::from_reader(File::open(cache.join("names.json"))?)?;
    let mut buildings = Vec::new();
    let mut terrain = Vec::new();
    for cell in CELLS {
        let path = cache.join("blocks").join(format!("{cell}.jsonl"));
        for line in BufReader::new(File::open(path)?).lines() {
            let placement: Placement = serde_json::from_str(&line?)?;
            let Some(name) = names.get(&placement.archetype) else { continue };
            if BUILDINGS.contains(&name.as_str()) {
                buildings.push((name.clone(), placement));
                continue;
            }
            let [x, y, _] = placement.position;
            let is_terrain = name.ends_with("_hd")
                && ["s01_w05_", "s01_w06_", "s02_w05_", "s02_w06_"]
                    .iter().any(|prefix| name.starts_with(prefix));
            if is_terrain && x > WEST && x < EAST && y > SOUTH && y < NORTH {
                terrain.push((name.clone(), placement));
            }
        }
    }

    if terrain.len() != 30 || BUILDINGS.iter().any(|name| {
        buildings.iter().filter(|(found, _)| found.as_str() == *name).count() != 1
    }) {
        return Err(invalid("Expected six terminal buildings and thirty terrain placements").into());
    }

    Ok(AirportPlacements { buildings, terrain })
}

fn load_tile(cache: &Path, roots: &[PathBuf]) -> Result<Tile> {
    let AirportPlacements { buildings, terrain } = placements(cache)?;
    let meshes = mesh_paths(roots)?;
    let terrain_centres: Vec<Position> = terrain.iter().map(|(_, p)| p.position).collect();
    let mut tile = Tile::default();
    for (name, placement) in terrain.iter().chain(&buildings) {
        let path = meshes.get(name)
            .ok_or_else(|| invalid(format!("Missing sixng export for {name}")))?;
        let is_building = BUILDINGS.contains(&name.as_str());
        read_faces(path, placement, |triangle, material| {
            let [a, b, c] = triangle;
            let ab = std::array::from_fn::<_, 3, _>(|i| b[i] - a[i]);
            let ac = std::array::from_fn::<_, 3, _>(|i| c[i] - a[i]);
            let normal = [
                ab[1] * ac[2] - ab[2] * ac[1],
                ab[2] * ac[0] - ab[0] * ac[2],
                ab[0] * ac[1] - ab[1] * ac[0],
            ];
            let centre = std::array::from_fn::<_, 3, _>(|i| (a[i] + b[i] + c[i]) / 3.0);
            let points = triangle.map(|[x, y, _]| project([x, y]));
            if is_building {
                let Some(light) = roof_light(normal, centre[2], material, 6.5) else { return };
                let ground = terrain_centres.iter().min_by(|a, b| {
                    distance_xy(a, &centre).total_cmp(&distance_xy(b, &centre))
                }).expect("terrain is present");
                let swatch = roof_color(light);
                tile.roofs.push(Face { points, elevation: centre[2], base: ground[2], swatch });
            } else if normal[2].abs() > 0.22 {
                let shader = material.name.rsplit('_').next().unwrap_or("");
                let swatch = match shader {
                    "5ee453cc" | "ec8e6107" => return, // Skip tyre marks and fine overlays.
                    "b637d50d" | "4f180c2f" => Rgb([151, 164, 151]),
                    "76fcff28" => Rgb([125, 151, 130]),
                    _ => CONCRETE,
                };
                tile.ground.push(Face { points, elevation: centre[2], base: 0.0, swatch });
            }
        })?;
    }

    if tile.ground.is_empty() || tile.roofs.is_empty() {
        return Err(invalid("Airport data contains no ground or roofs").into());
    }
    Ok(tile)
}

fn roof_light(normal: Position, elevation: f64, material: &Material, minimum: f64) -> Option<f64> {
    let length = normal.iter().map(|n| n * n).sum::<f64>().sqrt();
    if material.alpha_mode.as_deref().unwrap_or("OPAQUE") != "OPAQUE"
        || length <= 0.6 || normal[2] <= length * 0.45 || elevation <= minimum
    {
        return None;
    }
    Some((-normal[0] * 0.28 + normal[1] * 0.40 + normal[2] * 0.68) / length)
}

fn roof_color(light: f64) -> Rgb<u8> {
    let shade = (196.0 + 26.0 * light).clamp(168.0, 222.0) as u8;
    Rgb([shade, shade - 2, shade - 7])
}

fn distance_xy(a: &Position, b: &Position) -> f64 {
    (a[0] - b[0]).powi(2) + (a[1] - b[1]).powi(2)
}

fn read_glb(path: &Path) -> Result<(Vec<u8>, Gltf, usize)> {
    let data = fs::read(path)?;
    if data.get(..4) != Some(b"glTF") || data.get(16..20) != Some(b"JSON") || data.len() < 28 {
        return Err(invalid(format!("Invalid GLB header in {}", path.display())).into());
    }
    let json_end = 20 + u32::from_le_bytes(data[12..16].try_into()?) as usize;
    let json = data.get(20..json_end).ok_or_else(|| invalid("Truncated GLB JSON"))?;
    let model = serde_json::from_slice(json)?;
    let binary_offset = json_end + 8;
    if binary_offset > data.len() || data.get(json_end + 4..binary_offset) != Some(b"BIN\0") {
        return Err(invalid("Missing GLB binary chunk").into());
    }
    Ok((data, model, binary_offset))
}

fn read_faces(
    path: &Path,
    placement: &Placement,
    mut emit: impl FnMut([Position; 3], &Material),
) -> Result<()> {
    let (data, model, binary_offset) = read_glb(path)?;
    if placement.rotation[..3].iter().any(|axis| axis.abs() > 1e-5)
        || (placement.rotation[3].abs() - 1.0).abs() > 1e-5
    {
        return Err(invalid(format!("Unexpected world rotation for {}", path.display())).into());
    }
    let [xy_scale, z_scale] = placement.scale;
    let [x, y, z] = placement.position;
    for node in &model.nodes {
        let Some(mesh) = node.mesh else { continue };
        if node.matrix.is_some() || node.translation.is_some()
            || node.rotation.is_some() || node.scale.is_some()
        {
            return Err(invalid(format!("Unexpected GLB node transform in {}", path.display())).into());
        }
        visit_mesh_faces(&model, &data[binary_offset..], mesh, |triangle, material| {
            let world = triangle.map(|[px, py, pz]| [
                x + px * xy_scale, y - pz * xy_scale, z + py * z_scale,
            ]);
            emit(world, material);
        })?;
    }
    Ok(())
}

fn visit_mesh_faces(
    model: &Gltf, binary: &[u8], mesh: usize, mut emit: impl FnMut([Position; 3], &Material),
) -> Result<()> {
    let mesh = model.meshes.get(mesh).ok_or_else(|| invalid("Invalid mesh index"))?;
    for primitive in &mesh.primitives {
        let material = model.materials.get(primitive.material)
            .ok_or_else(|| invalid("Invalid material index"))?;
        let positions = primitive.attributes.get("POSITION")
            .ok_or_else(|| invalid("Missing positions"))?;
        let (layout, rows) = accessor(model, binary, *positions, 12)?;
        if layout.kind != "VEC3" || layout.component_type != 5126 {
            return Err(invalid("Expected float VEC3 positions").into());
        }
        let mut vertices = Vec::with_capacity(layout.count);
        for row in rows {
            vertices.push([
                f32::from_le_bytes(row[0..4].try_into()?) as f64,
                f32::from_le_bytes(row[4..8].try_into()?) as f64,
                f32::from_le_bytes(row[8..12].try_into()?) as f64,
            ]);
        }

        let layout = model.accessors.get(primitive.indices).ok_or_else(|| invalid("Invalid indices"))?;
        let bytes = match layout.component_type {
            5123 => 2,
            5125 => 4,
            _ => return Err(invalid("Expected unsigned short or unsigned int indices").into()),
        };
        if layout.kind != "SCALAR" || layout.count % 3 != 0 {
            return Err(invalid("Expected triangle indices").into());
        }
        let (_, indices) = accessor(model, binary, primitive.indices, bytes)?;
        let mut triangle = [[0.0; 3]; 3];
        for (i, index) in indices.enumerate() {
            let vertex = if bytes == 2 {
                u16::from_le_bytes(index.try_into()?) as usize
            } else {
                u32::from_le_bytes(index.try_into()?) as usize
            };
            triangle[i % 3] = *vertices.get(vertex).ok_or_else(|| invalid("Invalid vertex index"))?;
            if i % 3 == 2 {
                emit(triangle, material);
            }
        }
    }
    Ok(())
}

fn accessor<'a>(
    model: &'a Gltf, binary: &'a [u8], index: usize, width: usize,
) -> Result<(&'a Accessor, impl Iterator<Item = &'a [u8]> + 'a)> {
    let info = model.accessors.get(index).ok_or_else(|| invalid("Invalid GLB accessor"))?;
    let view = model.buffer_views.get(info.buffer_view).ok_or_else(|| invalid("Invalid GLB view"))?;
    let first = view.byte_offset + info.byte_offset;
    let stride = view.byte_stride.unwrap_or(width);
    if stride < width || (info.count > 0 && first + stride * (info.count - 1) + width > binary.len()) {
        return Err(invalid("Invalid GLB accessor range").into());
    }
    let rows = (0..info.count).map(move |i| {
        let start = first + stride * i;
        &binary[start..start + width]
    });
    Ok((info, rows))
}

fn project([x, y]: Point) -> Point {
    [(x - WEST) * SCALE, (NORTH - y) * SCALE]
}

fn fill(points: &[Point], mut span: impl FnMut(u32, u32, u32)) {
    let top = points.iter().map(|p| p[1]).fold(f64::INFINITY, f64::min);
    let bottom = points.iter().map(|p| p[1]).fold(f64::NEG_INFINITY, f64::max);
    let mut edges = Vec::with_capacity(points.len());
    for y in (top - 0.5).ceil().max(0.0) as u32..((bottom - 0.5).ceil() as u32).min(HEIGHT) {
        let row = y as f64 + 0.5;
        edges.clear();
        for (&a, &b) in points.iter().zip(points.iter().cycle().skip(1)) {
            if (a[1] <= row && row < b[1]) || (b[1] <= row && row < a[1]) {
                edges.push(a[0] + (row - a[1]) * (b[0] - a[0]) / (b[1] - a[1]));
            }
        }
        edges.sort_unstable_by(f64::total_cmp);
        for edge in edges.chunks_exact(2) {
            let left = (edge[0] - 0.5).ceil().max(0.0) as u32;
            let right = ((edge[1] - 0.5).ceil() as u32).min(WIDTH);
            if right > left {
                span(y, left, right);
            }
        }
    }
}

fn paint(image: &mut RgbImage, points: &[Point], color: Rgb<u8>) {
    fill(points, |y, begin, end| {
        for x in begin..end {
            image.put_pixel(x, y, color);
        }
    });
}

fn stroke(image: &mut RgbImage, points: &[Point], width: f64, color: Rgb<u8>) {
    for pair in points.windows(2) {
        let [a, b] = [pair[0], pair[1]];
        let dx = b[0] - a[0];
        let dy = b[1] - a[1];
        let half_width = width * 0.5 / dx.hypot(dy);
        let [u, v] = [-dy * half_width, dx * half_width];
        paint(image, &[
            [a[0] + u, a[1] + v], [b[0] + u, b[1] + v],
            [b[0] - u, b[1] - v], [a[0] - u, a[1] - v],
        ], color);
    }
}

fn paint_taxiway(image: &mut RgbImage) {
    // Generalized outlines surveyed from the airport's light placement rows.
    let west_edge = [
        [-2752.0, -422.0], [-2709.0, -421.3], [-2648.5, -421.4], [-2557.8, -421.9],
    ].map(project);
    let east_edge = [
        [-2497.4, -422.2], [-2436.9, -422.6], [-2376.5, -423.0], [-2368.0, -423.0],
    ].map(project);
    let west_island = [
        [-2717.0, -379.6], [-2705.2, -367.4], [-2683.6, -358.6],
        [-2640.9, -356.2], [-2598.8, -358.1], [-2577.9, -366.8],
        [-2565.6, -378.1], [-2566.1, -391.3], [-2581.6, -397.6],
        [-2661.2, -399.2], [-2701.8, -397.9], [-2716.4, -390.6],
    ].map(project);
    let east_island = [
        [-2490.4, -376.2], [-2489.0, -363.6], [-2470.7, -357.2],
        [-2425.6, -357.2], [-2368.0, -357.2], [-2368.0, -399.0],
        [-2425.6, -399.0], [-2458.0, -397.7], [-2478.5, -389.1],
    ].map(project);
    let apron: Vec<_> = west_edge.into_iter().chain(east_edge)
        .chain([[EAST, NORTH], [WEST, NORTH]].map(project)).collect();
    paint(image, &apron, Rgb([141, 151, 153]));
    for edge in [west_edge, east_edge] {
        stroke(image, &edge, 5.0, Rgb([198, 194, 179]));
    }
    for island in [&west_island[..], &east_island[..]] {
        paint(image, island, Rgb([127, 151, 130]));
        let outline: Vec<_> = island.iter().copied().chain([island[0]]).collect();
        stroke(image, &outline, 4.0, Rgb([173, 186, 166]));
    }
}

// Per-pixel barycentric fill: calls span(y, x, z) for every covered pixel,
// where z is interpolated across the triangle from the vertex elevations.
pub(crate) fn fill_z(points: &[Point; 3], zs: [f64; 3], mut span: impl FnMut(u32, u32, f64)) {
    let [a, b, c] = *points;
    let cross = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]);
    if cross.abs() < 1e-12 {
        return;
    }
    let min_x = a[0].min(b[0]).min(c[0]);
    let max_x = a[0].max(b[0]).max(c[0]);
    let min_y = a[1].min(b[1]).min(c[1]);
    let max_y = a[1].max(b[1]).max(c[1]);
    let x0 = ((min_x - 0.5).ceil().max(0.0)) as u32;
    let x1 = ((max_x - 0.5).ceil() as u32).min(WIDTH);
    let y0 = ((min_y - 0.5).ceil().max(0.0)) as u32;
    let y1 = ((max_y - 0.5).ceil() as u32).min(HEIGHT);
    for y in y0..y1 {
        let py = y as f64 + 0.5;
        for x in x0..x1 {
            let px = x as f64 + 0.5;
            let u = ((px - a[0]) * (c[1] - a[1]) - (py - a[1]) * (c[0] - a[0])) / cross;
            let v = ((b[0] - a[0]) * (py - a[1]) - (b[1] - a[1]) * (px - a[0])) / cross;
            if u >= -1e-9 && v >= -1e-9 && u + v <= 1.0 + 1e-9 {
                span(y, x, zs[0] + u * (zs[2] - zs[0]) + v * (zs[1] - zs[0]));
            }
        }
    }
}

/// Paint buildings from exact per-pixel roof heights: no tiers, no mask
/// morphology. `ground_z` holds the baked ground elevation per pixel
/// (NEG_INFINITY where no ground surface exists); each roof pixel's base is
/// sampled there, falling back to the face's recorded base. Walls are drawn
/// along the picker's inverse projection, roofs last, with a per-pixel
/// surface-elevation buffer so taller structures correctly overlap shorter
/// ones. Returns the pick-height image (codes per metre as given).
fn paint_buildings(
    image: &mut RgbImage,
    roofs: Vec<Face>,
    height_codes_per_metre: f64,
    ground_z: &[f64],
) -> GrayImage {
    let npix = (WIDTH * HEIGHT) as usize;
    let mut top_z = vec![f64::NEG_INFINITY; npix];
    let mut top_col = vec![Rgb([0, 0, 0]); npix];
    let mut top_base = vec![0.0f64; npix];
    for face in &roofs {
        fill(&face.points, |y, begin, end| {
            for x in begin..end {
                let i = (y * WIDTH + x) as usize;
                if face.elevation > top_z[i] {
                    top_z[i] = face.elevation;
                    top_col[i] = face.swatch;
                    top_base[i] = face.base;
                }
            }
        });
    }
    // Local base per roof pixel: ground buffer first (exact surface), then the
    // face base, searched only within a small radius (no 64 m guesses).
    let base_at = |x: u32, y: u32, fallback: f64| -> f64 {
        let direct = ground_z[(y * WIDTH + x) as usize];
        if direct.is_finite() {
            return direct;
        }
        for radius in 1..=4i32 {
            let mut best: Option<f64> = None;
            for dy in -radius..=radius {
                for dx in -radius..=radius {
                    if dx.abs() != radius && dy.abs() != radius {
                        continue;
                    }
                    let (nx, ny) = (x as i32 + dx, y as i32 + dy);
                    if nx < 0 || ny < 0 || nx >= WIDTH as i32 || ny >= HEIGHT as i32 {
                        continue;
                    }
                    let z = ground_z[(ny as u32 * WIDTH + nx as u32) as usize];
                    if z.is_finite() {
                        best = Some(best.map_or(z, |b: f64| b.min(z)));
                    }
                }
            }
            if let Some(z) = best {
                return z;
            }
        }
        fallback
    };
    let mut heights = vec![0.0f64; npix];
    let mut pixels: Vec<(u32, u32)> = Vec::new();
    for y in 0..HEIGHT {
        for x in 0..WIDTH {
            let i = (y * WIDTH + x) as usize;
            if top_z[i].is_finite() {
                let base = base_at(x, y, top_base[i]);
                let h = top_z[i] - base;
                if h > 0.3 {
                    heights[i] = h;
                    pixels.push((x, y));
                }
            }
        }
    }
    // Neutral sourced-style ground under every footprint, so terrain holes
    // cannot show through as dark seams beneath walls.
    for &(x, y) in &pixels {
        let i = (y * WIDTH + x) as usize;
        if !ground_z[i].is_finite() {
            image.put_pixel(x, y, Rgb([148, 154, 148]));
        }
    }
    // Height-aware contact shadow: offset grows with building height.
    let mut shadow = GrayImage::new(WIDTH, HEIGHT);
    for &(x, y) in &pixels {
        let i = (y * WIDTH + x) as usize;
        let shift = [
            (0.4213 * heights[i] * SCALE * 0.22).round() as i32,
            (0.9925 * heights[i] * SCALE * 0.22).round() as i32,
        ];
        let (sx, sy) = (x as i32 + shift[0], y as i32 + shift[1]);
        if sx >= 0 && sy >= 0 && (sx as u32) < WIDTH && (sy as u32) < HEIGHT {
            shadow.put_pixel(sx as u32, sy as u32, Luma([255]));
        }
    }
    let shadow = imageops::blur(&shadow, 2.0);
    for (pixel, value) in image.pixels_mut().zip(shadow.pixels()) {
        let strength = value[0] as f64 / 255.0 * 0.30;
        for (channel, shade) in pixel.0.iter_mut().zip([32, 58, 65]) {
            *channel = (*channel as f64 * (1.0 - strength) + shade as f64 * strength) as u8;
        }
    }
    // Walls first, roofs last, ordered by the surface-elevation buffer.
    let mut pick = GrayImage::new(WIDTH, HEIGHT);
    let mut surface = vec![f64::NEG_INFINITY; npix];
    for y in 0..HEIGHT {
        for x in 0..WIDTH {
            let i = (y * WIDTH + x) as usize;
            if ground_z[i].is_finite() {
                surface[i] = ground_z[i];
            }
        }
    }
    let mut order = pixels.clone();
    order.sort_by(|&a, &b| {
        let ia = (a.1 * WIDTH + a.0) as usize;
        let ib = (b.1 * WIDTH + b.0) as usize;
        heights[ia].total_cmp(&heights[ib])
    });
    for (x, y) in order {
        let i = (y * WIDTH + x) as usize;
        let height = heights[i];
        let base = base_at(x, y, top_base[i]);
        let shift = ROOF_RISE.map(|axis| (axis * height * SCALE).round() as i32);
        let steps = shift[0].abs().max(shift[1].abs()).max(1);
        for step in 0..=steps {
            let t = step as f64 / steps as f64;
            let (sx, sy) = (
                (x as i32 + (shift[0] as f64 * t).round() as i32),
                (y as i32 + (shift[1] as f64 * t).round() as i32),
            );
            if sx < 0 || sy < 0 || sx >= WIDTH as i32 || sy >= HEIGHT as i32 {
                continue;
            }
            let si = (sy as u32 * WIDTH + sx as u32) as usize;
            let frag_z = base + height * t;
            if frag_z < surface[si] - 0.01 {
                continue;
            }
            surface[si] = frag_z;
            if step == steps {
                image.put_pixel(sx as u32, sy as u32, top_col[i]);
            } else {
                let shade = (118.0 + 30.0 * t).round() as u8;
                image.put_pixel(sx as u32, sy as u32, Rgb([shade - 10, shade + 4, shade + 9]));
            }
            let code = (height * t * height_codes_per_metre).round().clamp(0.0, 255.0) as u8;
            pick.put_pixel(sx as u32, sy as u32, Luma([code]));
        }
    }
    pick
}

fn render(tile: Tile) -> (RgbImage, GrayImage) {
    let npix = (WIDTH * HEIGHT) as usize;
    let mut ground_z = vec![f64::NEG_INFINITY; npix];
    let mut ground_col = vec![CONCRETE; npix];
    for face in &tile.ground {
        fill_z(&face.points, [face.elevation; 3], |y, x, z| {
            let i = (y * WIDTH + x) as usize;
            if z > ground_z[i] {
                ground_z[i] = z;
                ground_col[i] = face.swatch;
            }
        });
    }
    let mut image = RgbImage::from_fn(WIDTH, HEIGHT, |x, y| ground_col[(y * WIDTH + x) as usize]);
    let mut image = imageops::blur(&image, 2.4);
    paint_taxiway(&mut image);
    let heights = paint_buildings(&mut image, tile.roofs, 8.0, &ground_z);
    (
        imageops::resize(&image, WIDTH / 2, HEIGHT / 2, imageops::FilterType::Lanczos3),
        imageops::resize(&heights, WIDTH / 2, HEIGHT / 2, imageops::FilterType::Nearest),
    )
}

fn main() -> Result<()> {
    let args: Vec<PathBuf> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    if let Some(command) = args.first().and_then(|arg| arg.to_str()) {
        match command {
            "--map-reduce" => return pyramid::cmd_reduce(&args[1..]),
            "--map-build" => return pyramid::build::cmd_build(&args[1..]),
            "--seashell-art" => {
                if args.len() < 5 {
                    return Err(invalid(
                        "Usage: turf-airport-map --seashell-art <height-tile-dir> <placements.json> <sixng-root> <output-dir> [<fallback-tile-dir> ...] [--surfaces <manifest> <sixng-root>] [--roads <coverage.bin>]",
                    ).into());
                }
                let mut fallbacks: Vec<PathBuf> = Vec::new();
                let mut surfaces: Option<(PathBuf, PathBuf)> = None;
                let mut roads: Option<PathBuf> = None;
                let mut i = 5;
                while i < args.len() {
                    if args[i].to_str() == Some("--roads") && i + 1 < args.len() {
                        roads = Some(args[i + 1].clone());
                        i += 2;
                    } else if args[i].to_str() == Some("--surfaces") {
                        if i + 2 >= args.len() {
                            return Err(invalid("--surfaces needs a manifest and a sixng root").into());
                        }
                        surfaces = Some((args[i + 1].clone(), args[i + 2].clone()));
                        i += 3;
                    } else {
                        fallbacks.push(args[i].clone());
                        i += 1;
                    }
                }
                let surfaces_ref = surfaces.as_ref().map(|(a, b)| (a.as_path(), b.as_path()));
                return terrain_art::landmark(&args[1], &args[2], &args[3], &args[4], &fallbacks, surfaces_ref, roads.as_deref());
            }
            "--overview-terrain-art" => {
                if args.len() < 3 {
                    return Err(invalid(
                        "Usage: turf-airport-map --overview-terrain-art <height-tile-dir> <output.png> [--water <tile-dir>] [--roads <coverage.bin>] [--structures <wide-raster.bin>] [<fallback-tile-dir> ...]",
                    ).into());
                }
                let mut fallbacks: Vec<PathBuf> = Vec::new();
                let mut water: Option<PathBuf> = None;
                let mut roads: Option<PathBuf> = None;
                let mut structures: Option<(PathBuf, PathBuf)> = None;
                let mut i = 3;
                while i < args.len() {
                    match args[i].to_str() {
                        Some("--water") if i + 1 < args.len() => {
                            water = Some(args[i + 1].clone());
                            i += 2;
                        }
                        Some("--roads") if i + 1 < args.len() => {
                            roads = Some(args[i + 1].clone());
                            i += 2;
                        }
                        Some("--structures") if i + 1 < args.len() => {
                            structures = Some((args[i + 1].clone(), args[i + 1].clone()));
                            i += 2;
                        }
                        _ => {
                            fallbacks.push(args[i].clone());
                            i += 1;
                        }
                    }
                }
                let structures_ref = structures.as_ref().map(|(a, _)| a.as_path());
                let map = terrain_art::render_layers(
                    &args[1], &fallbacks, water.as_deref(), structures_ref, roads.as_deref(),
                )?;
                map.save(&args[2])?;
                return Ok(());
            }
            "--scan-candidates" => {
                if args.len() != 5 {
                    return Err(invalid(
                        "Usage: turf-airport-map --scan-candidates <area-cache> <min-reach> <out.json> <out-ids.txt>",
                    ).into());
                }
                let reach = args[2].to_str().ok_or_else(|| invalid("Invalid reach"))?.parse()?;
                return structures::scan_candidates(&args[1], reach, &args[3], &args[4]);
            }
            "--classify" => {
                if args.len() != 6 && args.len() != 7 {
                    return Err(invalid(
                        "Usage: turf-airport-map --classify <candidates.json> <sixng-root> <structures.json> <surfaces.json> <rejects.json> [<wide-raster.bin>]",
                    ).into());
                }
                return structures::classify(
                    &args[1], &args[2], &args[3], &args[4], &args[5],
                    args.get(6).map(PathBuf::as_path),
                );
            }
            "--combine-rasters" => {
                if args.len() != 4 {
                    return Err(invalid("Usage: turf-airport-map --combine-rasters <a.bin> <b.bin> <out.bin>").into());
                }
                return structures::combine_rasters(&args[1], &args[2], &args[3]);
            }
            "--ray-check" => {
                if args.len() != 6 {
                    return Err(invalid(
                        "Usage: turf-airport-map --ray-check <manifest> <sixng-root> <west,south,east,north> <metres-per-sample> <col,row;...>",
                    ).into());
                }
                let spacing = args[4].to_str().ok_or_else(|| invalid("Invalid sample spacing"))?.parse()?;
                let samples = args[5].to_str().ok_or_else(|| invalid("Invalid samples"))?;
                return terrain_tile::ray_check(
                    &args[1], &args[2], terrain_tile::Bounds::parse(&args[3])?, spacing, samples,
                );
            }
            "--stitch-check" => {
                if args.len() != 6 {
                    return Err(invalid(
                        "Usage: turf-airport-map --stitch-check <combined-tile-dir> <nw> <ne> <sw> <se>",
                    ).into());
                }
                return terrain_tile::stitch_check(&args[1], [&args[2], &args[3], &args[4], &args[5]]);
            }
            "--probe" => {
                if args.len() != 4 {
                    return Err(invalid("Usage: turf-airport-map --probe <terrain-tile-dir> <water-tile-dir> <x,y;...>").into());
                }
                let points = args[3].to_str().ok_or_else(|| invalid("Invalid points"))?;
                return terrain_tile::probe(&args[1], &args[2], points);
            }
            "--sample-tile" => {
                if args.len() != 3 {
                    return Err(invalid("Usage: turf-airport-map --sample-tile <tile-dir> <col,row;...>").into());
                }
                let samples = args[2].to_str().ok_or_else(|| invalid("Invalid samples"))?;
                return terrain_tile::sample_tile(&args[1], samples);
            }
            "--tile-diff" => {
                if args.len() != 3 {
                    return Err(invalid("Usage: turf-airport-map --tile-diff <tile-dir-a> <tile-dir-b>").into());
                }
                return terrain_tile::tile_diff(&args[1], &args[2]);
            }
            "--water-tile" => {
                if args.len() != 5 {
                    return Err(invalid(
                        "Usage: turf-airport-map --water-tile <water_quads.json> <west,south,east,north> <metres-per-sample> <output-dir>",
                    ).into());
                }
                let spacing = args[3].to_str().ok_or_else(|| invalid("Invalid sample spacing"))?.parse()?;
                return source_layers::water_tile(
                    &args[1], terrain_tile::Bounds::parse(&args[2])?, spacing, &args[4],
                );
            }
            "--overview-terrain-assets" => {
                if args.len() != 3 {
                    return Err(invalid(
                        "Usage: turf-airport-map --overview-terrain-assets <manifest> <west,south,east,north>",
                    ).into());
                }
                return terrain_tile::write_asset_ids(
                    &args[1], terrain_tile::Bounds::parse(&args[2])?, std::io::stdout().lock(),
                );
            }
            "--overview-terrain-tile" => {
                if args.len() != 6 {
                    return Err(invalid(
                        "Usage: turf-airport-map --overview-terrain-tile <manifest> <sixng-root> <west,south,east,north> <metres-per-sample> <output-dir>",
                    ).into());
                }
                let spacing = args[4].to_str().ok_or_else(|| invalid("Invalid sample spacing"))?.parse()?;
                return terrain_tile::bake(
                    &args[1], &args[2], terrain_tile::Bounds::parse(&args[3])?, spacing, &args[5],
                );
            }
            "--overview-terrain-metadata" | "--overview-terrain-placements" => {
                if args.len() != 3 {
                    return Err(invalid(format!(
                        "Usage: turf-airport-map {command} <levels.json> <input folder>",
                    )).into());
                }
                let index = overview::ArchiveIndex::read(&args[1])?;
                let out = std::io::stdout().lock();
                if command == "--overview-terrain-metadata" {
                    return world_terrain::write_metadata_candidates(&index, &args[2], out);
                }
                return world_terrain::write_world_placements(&index, &args[2], out);
            }
            _ => {}
        }
    }
    if args.first().is_some_and(|flag| flag == Path::new("--overview-terrain-sources")) {
        if args.len() != 2 {
            return Err(invalid("Usage: turf-airport-map --overview-terrain-sources <levels.json>").into());
        }
        return overview::write_sources(&args[1], std::io::stdout().lock());
    }
    if args.first().is_some_and(|flag| flag == Path::new("--list-models")) {
        if args.len() != 2 {
            return Err(invalid("Usage: turf-airport-map --list-models <area-cache>").into());
        }
        let placements = placements(&args[1])?;
        let mut names: Vec<String> = placements.buildings.into_iter()
            .chain(placements.terrain).map(|(name, _)| name).collect();
        names.sort_unstable();
        println!("^({})$", names.join("|"));
        return Ok(());
    }
    if args.len() < 3 {
        return Err(invalid("Usage: turf-airport-map <area-cache> <output-dir> <sixng-root> [<sixng-root> ...]").into());
    }
    let started = Instant::now();
    let tile = load_tile(&args[0], &args[2..])?;
    let (art, heights) = render(tile);
    fs::create_dir_all(&args[1])?;
    art.save(args[1].join("airport_preview.png"))?;
    heights.save(args[1].join("airport_pick.png"))?;
    println!("Rendered {}×{} airport tile and pick data in {:.2}s", art.width(), art.height(), started.elapsed().as_secs_f64());
    Ok(())
}

