//! Compact per-resource mesh cache. One sixng model folder is reduced to the
//! geometry the map needs: RAGE-local positions (node transforms applied),
//! a per-vertex RGBA colour from the material's texture averages, and a
//! per-triangle layer (opaque surface or blended decal). The raw export can
//! then be deleted; the cache file is a few percent of its size.

use super::glbx::{self, Glb};
use super::texavg::TexCache;
use crate::{Result, invalid};
use serde::Deserialize;
use serde_json::Value;
use std::collections::HashMap;
use std::fs::{self, File};
use std::io::{BufReader, Read, Write};
use std::path::Path;

pub const LAYER_OPAQUE: u8 = 0;
pub const LAYER_DECAL: u8 = 1;
const MAGIC: &[u8; 4] = b"TMC1";

#[derive(Clone, Copy, Default)]
pub struct Vert {
    pub p: [f32; 3],
    pub rgba: [u8; 4],
}

pub struct Member {
    pub name: String,
    pub verts: Vec<Vert>,
    /// Triangles as vertex indices plus a layer byte.
    pub tris: Vec<([u32; 3], u8)>,
    pub min: [f32; 3],
    pub max: [f32; 3],
}

pub struct Resource {
    pub members: Vec<Member>,
}

/// What the reduction saw, for the ingest report.
#[derive(Default)]
pub struct ReduceStats {
    pub triangles: usize,
    pub skipped_prims: usize,
    pub missing_textures: usize,
    pub node_transforms: usize,
}

#[derive(Deserialize)]
struct Description {
    name: String,
    source: SourceId,
    drawable: Drawable,
    #[serde(default)]
    meshes: Vec<ExportedMesh>,
}

#[derive(Deserialize)]
struct SourceId {
    id: String,
}

#[derive(Deserialize)]
struct Drawable {
    #[serde(default)]
    members: Vec<String>,
    #[serde(default)]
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

/// Blend curve of the two-layer terrain shader (materials.json, "simple"):
/// w = saturate(sharpen(c) * intensity + offset), sharpen(c) = c / (c + k(1-c)).
#[derive(Clone, Copy)]
struct Blend {
    k: f32,
    intensity: f32,
    offset: f32,
}

impl Blend {
    fn weight(&self, c: f32) -> f32 {
        let c = c.clamp(0.0, 1.0);
        let s = (c / (c + self.k * (1.0 - c)).max(0.01)).clamp(0.0, 1.0);
        (s * self.intensity + self.offset).clamp(0.0, 1.0)
    }
}

enum Shade {
    Skip,
    Flat { rgb: [u8; 3], a: u8, layer: u8 },
    TwoLayer { c0: [u8; 3], c1: [u8; 3], blend: Blend },
}

fn texture_for<'a>(extras: &'a Value, wanted: &[&str]) -> Option<(&'a str, &'a str)> {
    let list = extras.get("textures")?.as_array()?;
    for name in wanted {
        for t in list {
            if t.get("param_name").and_then(Value::as_str) == Some(name) {
                if let (Some(hash), Some(dds)) = (
                    t.get("hash64").and_then(Value::as_str),
                    t.get("dds").and_then(Value::as_str),
                ) {
                    return Some((hash, dds));
                }
            }
        }
    }
    None
}

fn base_colour_texture(extras: &Value) -> Option<(&str, &str)> {
    let list = extras.get("textures")?.as_array()?;
    for t in list {
        let role = t.get("slot_role").and_then(Value::as_str).unwrap_or("");
        let guess = t.get("role_guess").and_then(Value::as_str).unwrap_or("");
        let name = t.get("param_name").and_then(Value::as_str).unwrap_or("");
        if (role.starts_with("base_color") || guess == "base_color" || name == "diffusetex")
            && !name.contains("dirt")
        {
            if let (Some(hash), Some(dds)) = (
                t.get("hash64").and_then(Value::as_str),
                t.get("dds").and_then(Value::as_str),
            ) {
                return Some((hash, dds));
            }
        }
    }
    None
}

fn material_shade(
    material: &glbx::Material,
    params: Option<&Value>,
    root: &Path,
    textures: &TexCache,
    stats: &mut ReduceStats,
) -> Shade {
    let extras = &material.extras;
    let class = extras.pointer("/classification/class").and_then(Value::as_str).unwrap_or("");
    let alpha = material.alpha_mode.as_deref().unwrap_or("OPAQUE");
    let factor = material.pbr.as_ref().and_then(|p| p.base_color_factor).unwrap_or([1.0; 4]);
    let mut avg = |found: Option<(&str, &str)>| -> Option<texavg_rgb::Pair> {
        let (hash, dds) = found?;
        match textures.get(hash, &root.join(dds)) {
            Some(a) => Some((a.rgb, a.a)),
            None => {
                stats.missing_textures += 1;
                None
            }
        }
    };
    let tint = |rgb: [u8; 3]| -> [u8; 3] {
        std::array::from_fn(|i| (rgb[i] as f64 * factor[i].clamp(0.0, 1.0)).round() as u8)
    };
    if class == "terrain_multilayer" {
        let c0 = avg(texture_for(extras, &["lyr0diffusetex"])).map(|(c, _)| c).unwrap_or([120, 118, 104]);
        let c1 = avg(texture_for(extras, &["lyr1diffusetex"])).map(|(c, _)| c).unwrap_or(c0);
        let p = |key: &str, default: f64| -> f32 {
            params.and_then(|v| v.get(key)).and_then(Value::as_f64).unwrap_or(default) as f32
        };
        let softness = p("blendsoftness", 1.0);
        let blend = Blend {
            k: 1.0 / (softness * softness).max(0.001),
            intensity: p("blendintensity", 1.0),
            offset: p("blendoffset", 0.0),
        };
        return Shade::TwoLayer { c0, c1, blend };
    }
    if class == "decal" || alpha == "BLEND" {
        if class != "decal" {
            return Shade::Skip; // glass, water planes, glows: not map surfaces
        }
        let Some((rgb, a)) = avg(base_colour_texture(extras)) else { return Shade::Skip };
        let a = (a as f64 * factor[3].clamp(0.0, 1.0)).round() as u8;
        if a < 8 {
            return Shade::Skip;
        }
        return Shade::Flat { rgb: tint(rgb), a, layer: LAYER_DECAL };
    }
    if alpha == "MASK" {
        return Shade::Skip; // foliage cards, fences: read as noise from above
    }
    let rgb = match avg(base_colour_texture(extras)) {
        Some((rgb, _)) => tint(rgb),
        None => tint([180, 180, 176]),
    };
    Shade::Flat { rgb, a: 255, layer: LAYER_OPAQUE }
}

mod texavg_rgb {
    pub type Pair = ([u8; 3], u8);
}

/// Reduce one sixng model folder. `root` is the sixng output root (texture
/// paths in the GLB are relative to it).
pub fn reduce(folder: &Path, root: &Path, textures: &TexCache, stats: &mut ReduceStats) -> Result<(String, Resource)> {
    let description: Description =
        serde_json::from_reader(BufReader::new(File::open(folder.join("model.json"))?))?;
    let materials_json: Option<Value> = File::open(folder.join("materials.json")).ok()
        .and_then(|f| serde_json::from_reader(BufReader::new(f)).ok());
    let mut blend_params: HashMap<usize, Value> = HashMap::new();
    if let Some(list) = materials_json.as_ref().and_then(|v| v.get("materials")).and_then(Value::as_array) {
        for (i, m) in list.iter().enumerate() {
            let index = m.get("index").and_then(Value::as_u64).map_or(i, |v| v as usize);
            if let Some(p) = m.pointer("/multilayer/blend/params") {
                blend_params.insert(index, p.clone());
            }
        }
    }
    let mut member_of_mesh: HashMap<&str, &str> = HashMap::new();
    for mesh in &description.meshes {
        if mesh.lod.is_some_and(|l| l != 0) {
            continue;
        }
        let member = if description.drawable.members.is_empty() {
            Some(description.name.as_str())
        } else {
            description.drawable.models.get(mesh.model).and_then(|m| m.member)
                .and_then(|i| description.drawable.members.get(i)).map(String::as_str)
        };
        if let Some(member) = member {
            member_of_mesh.insert(mesh.name.as_str(), member);
        }
    }
    let glb = Glb::read(&folder.join("model.glb"))?;
    let shades: Vec<Shade> = glb.gltf.materials.iter().enumerate()
        .map(|(i, m)| material_shade(m, blend_params.get(&i), root, textures, stats))
        .collect();
    let mut members: Vec<Member> = Vec::new();
    let mut index_of: HashMap<&str, usize> = HashMap::new();
    for (node_index, matrix) in glb.mesh_nodes() {
        let node = &glb.gltf.nodes[node_index];
        let Some(name) = node.name.as_deref() else { continue };
        let Some(&member) = member_of_mesh.get(name) else { continue };
        if matrix != glbx::IDENTITY {
            stats.node_transforms += 1;
        }
        let slot = *index_of.entry(member).or_insert_with(|| {
            members.push(Member {
                name: member.to_owned(), verts: Vec::new(), tris: Vec::new(),
                min: [f32::INFINITY; 3], max: [f32::NEG_INFINITY; 3],
            });
            members.len() - 1
        });
        let out = &mut members[slot];
        let mesh = glb.gltf.meshes.get(node.mesh.unwrap()).ok_or_else(|| invalid("Invalid mesh index"))?;
        for prim in &mesh.primitives {
            if prim.mode.is_some_and(|m| m != 4) {
                stats.skipped_prims += 1;
                continue;
            }
            let shade = prim.material.and_then(|m| shades.get(m)).unwrap_or(&Shade::Skip);
            if matches!(shade, Shade::Skip) {
                stats.skipped_prims += 1;
                continue;
            }
            let Some(&pos) = prim.attributes.get("POSITION") else { continue };
            let (positions, comps) = glb.floats(pos)?;
            if comps != 3 {
                return Err(invalid("POSITION must be VEC3").into());
            }
            let count = positions.len() / 3;
            let blend_channel = match shade {
                Shade::TwoLayer { .. } => prim.attributes.get("_COLOR1").map(|&a| glb.floats(a)).transpose()?,
                _ => None,
            };
            let vertex_alpha = match shade {
                Shade::Flat { layer: LAYER_DECAL, .. } => prim.attributes.get("COLOR_0").map(|&a| glb.floats(a)).transpose()?,
                _ => None,
            };
            let base = out.verts.len() as u32;
            for v in 0..count {
                let g = [positions[v * 3] as f64, positions[v * 3 + 1] as f64, positions[v * 3 + 2] as f64];
                let m = glbx::apply(&matrix, g);
                // glb(x, y, z) = rage(x, z, -y)  =>  rage = (x, -z, y)
                let p = [m[0] as f32, -m[2] as f32, m[1] as f32];
                for i in 0..3 {
                    out.min[i] = out.min[i].min(p[i]);
                    out.max[i] = out.max[i].max(p[i]);
                }
                let rgba = match shade {
                    Shade::TwoLayer { c0, c1, blend } => {
                        let c = blend_channel.as_ref().map_or(0.0, |(vals, n)| vals[v * n]);
                        let w = blend.weight(c);
                        let mix = |i: usize| (c0[i] as f32 * (1.0 - w) + c1[i] as f32 * w).round() as u8;
                        [mix(0), mix(1), mix(2), 255]
                    }
                    Shade::Flat { rgb, a, .. } => {
                        let va = vertex_alpha.as_ref().map_or(1.0, |(vals, n)| if *n == 4 { vals[v * 4 + 3] } else { 1.0 });
                        [rgb[0], rgb[1], rgb[2], (*a as f32 * va).round() as u8]
                    }
                    Shade::Skip => unreachable!(),
                };
                out.verts.push(Vert { p, rgba });
            }
            let layer = match shade {
                Shade::Flat { layer, .. } => *layer,
                _ => LAYER_OPAQUE,
            };
            let indices = match prim.indices {
                Some(i) => glb.indices(i)?,
                None => (0..count as u32).collect(),
            };
            for t in indices.chunks_exact(3) {
                if t.iter().any(|&i| i as usize >= count) {
                    return Err(invalid("Vertex index out of range").into());
                }
                out.tris.push(([base + t[0], base + t[1], base + t[2]], layer));
            }
            stats.triangles += indices.len() / 3;
        }
    }
    members.retain(|m| !m.tris.is_empty());
    Ok((description.source.id, Resource { members }))
}

pub fn write(path: &Path, resource: &Resource) -> Result<()> {
    let mut raw = Vec::new();
    raw.extend_from_slice(MAGIC);
    raw.extend_from_slice(&(resource.members.len() as u32).to_le_bytes());
    for m in &resource.members {
        raw.extend_from_slice(&(m.name.len() as u16).to_le_bytes());
        raw.extend_from_slice(m.name.as_bytes());
        raw.extend_from_slice(&(m.verts.len() as u32).to_le_bytes());
        raw.extend_from_slice(&(m.tris.len() as u32).to_le_bytes());
        // Planar layout compresses better than interleaved.
        for axis in 0..3 {
            for v in &m.verts {
                raw.extend_from_slice(&v.p[axis].to_le_bytes());
            }
        }
        for v in &m.verts {
            raw.extend_from_slice(&v.rgba);
        }
        for (t, _) in &m.tris {
            for i in t {
                raw.extend_from_slice(&i.to_le_bytes());
            }
        }
        for (_, layer) in &m.tris {
            raw.push(*layer);
        }
    }
    let packed = zstd::bulk::compress(&raw, 9)?;
    let tmp = path.with_extension("tmp");
    let mut f = File::create(&tmp)?;
    f.write_all(&(raw.len() as u64).to_le_bytes())?;
    f.write_all(&packed)?;
    drop(f);
    fs::rename(tmp, path)?;
    Ok(())
}

pub fn read(path: &Path) -> Result<Resource> {
    let mut f = File::open(path)?;
    let mut len = [0u8; 8];
    f.read_exact(&mut len)?;
    let mut packed = Vec::new();
    f.read_to_end(&mut packed)?;
    let raw = zstd::bulk::decompress(&packed, u64::from_le_bytes(len) as usize)?;
    let mut at = 0usize;
    let mut take = |n: usize| -> Result<&[u8]> {
        let s = raw.get(at..at + n).ok_or_else(|| invalid("Truncated mesh cache"))?;
        at += n;
        Ok(s)
    };
    if take(4)? != MAGIC {
        return Err(invalid("Not a mesh cache file").into());
    }
    let count = u32::from_le_bytes(take(4)?.try_into()?) as usize;
    let mut members = Vec::with_capacity(count);
    for _ in 0..count {
        let name_len = u16::from_le_bytes(take(2)?.try_into()?) as usize;
        let name = String::from_utf8(take(name_len)?.to_vec())?;
        let nv = u32::from_le_bytes(take(4)?.try_into()?) as usize;
        let nt = u32::from_le_bytes(take(4)?.try_into()?) as usize;
        let mut verts = vec![Vert::default(); nv];
        let (mut min, mut max) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
        for axis in 0..3 {
            let bytes = take(nv * 4)?;
            for (v, b) in verts.iter_mut().zip(bytes.chunks_exact(4)) {
                v.p[axis] = f32::from_le_bytes(b.try_into()?);
                min[axis] = min[axis].min(v.p[axis]);
                max[axis] = max[axis].max(v.p[axis]);
            }
        }
        let colours = take(nv * 4)?;
        for (v, c) in verts.iter_mut().zip(colours.chunks_exact(4)) {
            v.rgba = c.try_into()?;
        }
        let idx = take(nt * 12)?;
        let mut tris: Vec<([u32; 3], u8)> = idx.chunks_exact(12).map(|c| {
            ([
                u32::from_le_bytes(c[0..4].try_into().unwrap()),
                u32::from_le_bytes(c[4..8].try_into().unwrap()),
                u32::from_le_bytes(c[8..12].try_into().unwrap()),
            ], 0)
        }).collect();
        for (t, l) in tris.iter_mut().zip(take(nt)?) {
            t.1 = *l;
        }
        members.push(Member { name, verts, tris, min, max });
    }
    Ok(Resource { members })
}
