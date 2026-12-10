//! Compact per-resource mesh cache. One sixng model folder is reduced to the
//! geometry the map needs: RAGE-local positions (node transforms applied),
//! a per-vertex RGBA colour from the material's texture averages, and a
//! per-triangle layer (opaque surface or blended decal). The raw export can
//! then be deleted; the cache file is a few percent of its size.
//!
//! Four-layer terrain takes its layer weights from a lookup texture laid over
//! its 512 m section (UV0). Those maps are stored once per texture hash under
//! `<cache>/look/`; triangles refer to them through the resource's looks.

use super::glbx::{self, Glb};
use super::texavg::{self, TexCache};
use crate::{Result, invalid};
use serde::Deserialize;
use serde_json::Value;
use std::collections::HashMap;
use std::fs::{self, File};
use std::io::{BufReader, Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};

pub const LAYER_OPAQUE: u8 = 0;
pub const LAYER_DECAL: u8 = 1;
pub const LAYER_GLASS: u8 = 2;
/// Still water planes inside models (pools, fountains, ponds). Blended in the
/// game; kept so the ground and the meshes can draw them as water. Files
/// reduced before this layer existed simply have none; the island ingest
/// re-pulls resources with pool or water members on `TURF_REFRESH_WATER`.
pub const LAYER_WATER: u8 = 3;
pub const NO_LOOK: u16 = u16::MAX;
/// TMC4: building window shaders (interior-mapped curtain walls,
/// architectural glass) moved from clay to the glass layer. The layout is
/// TMC3's, so older files still read; ingest re-pulls them for their glass.
pub const MAGIC: &[u8; 4] = b"TMC4";
const MAGIC_OLD: [&[u8; 4]; 2] = [b"TMC3", b"TMC2"];
/// Lookup maps are kept at up to this many texels a side (2 m on a 512 m section).
const LOOK_SIDE: usize = 256;

#[derive(Clone, Copy, Default)]
pub struct Vert {
    pub p: [f32; 3],
    pub rgba: [u8; 4],
    /// TEXCOORD_0; only read for triangles with a look.
    pub uv: [f32; 2],
}

pub struct Member {
    pub name: String,
    pub verts: Vec<Vert>,
    /// Vertex indices, layer, and index into the resource's looks (NO_LOOK for none).
    pub tris: Vec<([u32; 3], u8, u16)>,
    pub min: [f32; 3],
    pub max: [f32; 3],
}

/// A four-layer terrain material: its lookup map (by texture hash) and the
/// average colour of each layer (layer 3 takes the remainder weight).
#[derive(Clone)]
pub struct Look {
    pub hash: String,
    pub colours: [[u8; 3]; 4],
}

pub struct Resource {
    pub members: Vec<Member>,
    pub looks: Vec<Look>,
}

/// Decoded lookup map: r, g, b weights of layers 0..2 per texel.
pub struct LookMap {
    pub w: usize,
    pub h: usize,
    pub rgb: Vec<[u8; 3]>,
}

impl LookMap {
    /// Box-blurred copy (radius r texels, wrapping): the style wants broad
    /// surfaces, not the speckle the shader breaks up with detail maps.
    pub fn smoothed(&self, r: i64) -> LookMap {
        let (w, h) = (self.w as i64, self.h as i64);
        let pass = |src: &[[u8; 3]], dx: i64, dy: i64| -> Vec<[u8; 3]> {
            (0..h * w).map(|i| {
                let (x, y) = (i % w, i / w);
                let mut s = [0u32; 3];
                for d in -r..=r {
                    let q = ((y + d * dy).rem_euclid(h) * w + (x + d * dx).rem_euclid(w)) as usize;
                    for c in 0..3 {
                        s[c] += u32::from(src[q][c]);
                    }
                }
                s.map(|v| (v / (2 * r as u32 + 1)) as u8)
            }).collect()
        };
        LookMap { w: self.w, h: self.h, rgb: pass(&pass(&self.rgb, 1, 0), 0, 1) }
    }

    /// Layer weights at a UV (bilinear, wrapping like the shader's sampler).
    pub fn weights(&self, u: f32, v: f32) -> [f32; 4] {
        let fx = u * self.w as f32 - 0.5;
        let fy = v * self.h as f32 - 0.5;
        let (x0, y0) = (fx.floor(), fy.floor());
        let (tx, ty) = (fx - x0, fy - y0);
        let at = |x: f32, y: f32| -> [f32; 3] {
            let xi = (x as i64).rem_euclid(self.w as i64) as usize;
            let yi = (y as i64).rem_euclid(self.h as i64) as usize;
            self.rgb[yi * self.w + xi].map(|c| c as f32 / 255.0)
        };
        let (a, b, c, d) = (at(x0, y0), at(x0 + 1.0, y0), at(x0, y0 + 1.0), at(x0 + 1.0, y0 + 1.0));
        let w: [f32; 3] = std::array::from_fn(|i| {
            (a[i] * (1.0 - tx) + b[i] * tx) * (1.0 - ty) + (c[i] * (1.0 - tx) + d[i] * tx) * ty
        });
        let sum = (w[0] + w[1] + w[2]).min(1.0);
        [w[0], w[1], w[2], 1.0 - sum]
    }
}

pub fn look_path(cache_dir: &Path, hash: &str) -> PathBuf {
    cache_dir.join("look").join(format!("{hash}.lkp"))
}

pub fn read_look(path: &Path) -> Result<LookMap> {
    let data = fs::read(path)?;
    if data.len() < 4 {
        return Err(invalid("Truncated lookup map").into());
    }
    let w = u16::from_le_bytes([data[0], data[1]]) as usize;
    let h = u16::from_le_bytes([data[2], data[3]]) as usize;
    let raw = zstd::bulk::decompress(&data[4..], w * h * 3)?;
    if raw.len() != w * h * 3 {
        return Err(invalid("Lookup map has the wrong size").into());
    }
    Ok(LookMap { w, h, rgb: raw.chunks_exact(3).map(|c| [c[0], c[1], c[2]]).collect() })
}

/// Decode a lookup texture into the store unless it is already there.
fn store_look(path: &Path, dds: &Path) -> Result<()> {
    if path.is_file() {
        return Ok(());
    }
    let (sw, sh, pitch, rgba, _) = texavg::decode_dds(dds, LOOK_SIDE)?;
    // Textures without mips come back at full size: box-reduce to LOOK_SIDE.
    let f = sw.max(sh).div_ceil(LOOK_SIDE).max(1);
    let (w, h) = ((sw / f).max(1), (sh / f).max(1));
    let mut raw = Vec::with_capacity(w * h * 3);
    for y in 0..h {
        for x in 0..w {
            for c in 0..3 {
                let mut sum = 0u32;
                for dy in 0..f {
                    for dx in 0..f {
                        sum += u32::from(rgba[((y * f + dy) * pitch + x * f + dx) * 4 + c]);
                    }
                }
                raw.push((sum / (f * f) as u32) as u8);
            }
        }
    }
    let mut out = Vec::with_capacity(4 + raw.len() / 2);
    out.extend_from_slice(&(w as u16).to_le_bytes());
    out.extend_from_slice(&(h as u16).to_le_bytes());
    out.extend_from_slice(&zstd::bulk::compress(&raw, 9)?);
    fs::create_dir_all(path.parent().unwrap())?;
    let tmp = path.with_extension("tmp");
    fs::write(&tmp, out)?;
    fs::rename(tmp, path)?;
    Ok(())
}

/// What the reduction saw, for the ingest report.
#[derive(Default)]
pub struct ReduceStats {
    pub triangles: usize,
    pub skipped_prims: usize,
    pub missing_textures: usize,
    pub node_transforms: usize,
    pub missing_looks: usize,
    pub glass_triangles: usize,
}

#[derive(Deserialize)]
struct Description {
    name: String,
    source: SourceId,
    #[serde(default)]
    drawable: Drawable,
    #[serde(default)]
    meshes: Vec<ExportedMesh>,
}

#[derive(Deserialize)]
struct SourceId {
    id: String,
}

#[derive(Deserialize, Default)]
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
    Lookup { look: u16, mean: [u8; 3] },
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
        if (role.starts_with("base_color") || guess == "base_color" || name == "diffusetex" || name == "lyr0diffusetex")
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

struct Ctx<'a> {
    root: &'a Path,
    cache_dir: &'a Path,
    textures: &'a TexCache,
}

/// Building window shaders. Curtain walls are mostly interior-mapped windows
/// (`standard_2lyr_interior` and kin: fake rooms behind the pane), drawn
/// opaque in the game, so the alpha mode alone files them as clay.
/// Vehicle glass is never a map surface.
fn is_window_shader(shader: &str) -> bool {
    !shader.contains("vehicle")
        && (shader.ends_with("_interior") || shader == "standard_interior" || shader.starts_with("standard_glass"))
}

fn material_shade(
    material: &glbx::Material,
    params: Option<&Value>,
    ctx: &Ctx,
    looks: &mut Vec<Look>,
    stats: &mut ReduceStats,
) -> Shade {
    let extras = &material.extras;
    let class = extras.pointer("/classification/class").and_then(Value::as_str).unwrap_or("");
    let alpha = material.alpha_mode.as_deref().unwrap_or("OPAQUE");
    let factor = material.pbr.as_ref().and_then(|p| p.base_color_factor).unwrap_or([1.0; 4]);
    let mut avg = |found: Option<(&str, &str)>| -> Option<([u8; 3], u8)> {
        let (hash, dds) = found?;
        match ctx.textures.get(hash, &ctx.root.join(dds)) {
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
    let glass_of = |found: Option<([u8; 3], u8)>| -> [u8; 3] {
        let glass = [118u8, 138, 150];
        match found {
            Some((rgb, _)) => {
                let t = tint(rgb);
                std::array::from_fn(|i| ((u16::from(t[i]) + u16::from(glass[i])) / 2) as u8)
            }
            None => glass,
        }
    };
    let shader = extras.pointer("/classification/shader").and_then(Value::as_str).unwrap_or("");
    if class != "decal" && is_window_shader(shader) {
        return Shade::Flat { rgb: glass_of(avg(base_colour_texture(extras))), a: 255, layer: LAYER_GLASS };
    }
    if class == "terrain_multilayer" {
        if let Some((hash, dds)) = texture_for(extras, &["lookuptexture"]) {
            let colours: [[u8; 3]; 4] = std::array::from_fn(|k| {
                avg(texture_for(extras, &[&format!("diffusetexture_layer{k}")])).map_or([140, 142, 132], |(c, _)| c)
            });
            let mean = std::array::from_fn(|i| (colours.iter().map(|c| c[i] as u32).sum::<u32>() / 4) as u8);
            let path = look_path(ctx.cache_dir, hash);
            if store_look(&path, &ctx.root.join(dds)).is_err() {
                stats.missing_looks += 1;
                return Shade::Flat { rgb: mean, a: 255, layer: LAYER_OPAQUE };
            }
            let look = looks.iter().position(|l| l.hash == hash).unwrap_or_else(|| {
                looks.push(Look { hash: hash.to_owned(), colours });
                looks.len() - 1
            });
            return Shade::Lookup { look: look as u16, mean };
        }
        let c0 = avg(texture_for(extras, &["lyr0diffusetex"])).map(|(c, _)| c).unwrap_or([140, 142, 132]);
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
            // Glass is kept as an opaque surface so glass towers have a skin;
            // water planes and glows are still not map surfaces.
            let words = [
                material.name.as_str(),
                extras.pointer("/shader_name").and_then(Value::as_str).unwrap_or(""),
                extras.pointer("/classification/shader").and_then(Value::as_str).unwrap_or(""),
                extras.pointer("/classification/family").and_then(Value::as_str).unwrap_or(""),
            ].join(" ").to_lowercase();
            let emissive = ["/emissive_source", "/emissive_strength"].iter()
                .any(|p| extras.pointer(p).is_some_and(|v| !v.is_null()));
            let glows = emissive || ["glow", "emissive", "light", "neon", "fire"].iter().any(|k| words.contains(k));
            if !glows && words.contains("water") {
                // The colour is the ground's water palette, set where it is drawn.
                return Shade::Flat { rgb: [0, 0, 0], a: 255, layer: LAYER_WATER };
            }
            if glows || words.contains("water") {
                return Shade::Skip;
            }
            return Shade::Flat { rgb: glass_of(avg(base_colour_texture(extras))), a: 255, layer: LAYER_GLASS };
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

/// Reduce one sixng model folder. `root` is the sixng output root (texture
/// paths in the GLB are relative to it); lookup maps go to `<cache_dir>/look`.
pub fn reduce(folder: &Path, root: &Path, cache_dir: &Path, textures: &TexCache, stats: &mut ReduceStats) -> Result<(String, Resource)> {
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
    let ctx = Ctx { root, cache_dir, textures };
    let mut looks = Vec::new();
    let shades: Vec<Shade> = glb.gltf.materials.iter().enumerate()
        .map(|(i, m)| material_shade(m, blend_params.get(&i), &ctx, &mut looks, stats))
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
            let uvs = match shade {
                Shade::Lookup { .. } => prim.attributes.get("TEXCOORD_0").map(|&a| glb.floats(a)).transpose()?,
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
                    Shade::Lookup { mean, .. } => [mean[0], mean[1], mean[2], 255],
                    Shade::Skip => unreachable!(),
                };
                let uv = uvs.as_ref().map_or([0.0; 2], |(vals, n)| [vals[v * n], vals[v * n + 1]]);
                out.verts.push(Vert { p, rgba, uv });
            }
            let (layer, look) = match shade {
                Shade::Flat { layer, .. } => (*layer, NO_LOOK),
                Shade::Lookup { look, .. } if uvs.is_some() => (LAYER_OPAQUE, *look),
                _ => (LAYER_OPAQUE, NO_LOOK),
            };
            let indices = match prim.indices {
                Some(i) => glb.indices(i)?,
                None => (0..count as u32).collect(),
            };
            for t in indices.chunks_exact(3) {
                if t.iter().any(|&i| i as usize >= count) {
                    return Err(invalid("Vertex index out of range").into());
                }
                out.tris.push(([base + t[0], base + t[1], base + t[2]], layer, look));
            }
            stats.triangles += indices.len() / 3;
            if layer == LAYER_GLASS {
                stats.glass_triangles += indices.len() / 3;
            }
        }
    }
    members.retain(|m| !m.tris.is_empty());
    Ok((description.source.id, Resource { members, looks }))
}

pub fn write(path: &Path, resource: &Resource) -> Result<()> {
    let mut raw = Vec::new();
    raw.extend_from_slice(MAGIC);
    raw.extend_from_slice(&(resource.looks.len() as u32).to_le_bytes());
    for l in &resource.looks {
        raw.extend_from_slice(&(l.hash.len() as u16).to_le_bytes());
        raw.extend_from_slice(l.hash.as_bytes());
        for c in &l.colours {
            raw.extend_from_slice(c);
        }
    }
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
        for axis in 0..2 {
            for v in &m.verts {
                raw.extend_from_slice(&v.uv[axis].to_le_bytes());
            }
        }
        for (t, _, _) in &m.tris {
            for i in t {
                raw.extend_from_slice(&i.to_le_bytes());
            }
        }
        for (_, layer, _) in &m.tris {
            raw.push(*layer);
        }
        for (_, _, look) in &m.tris {
            raw.extend_from_slice(&look.to_le_bytes());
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

/// The MAGIC of a cache file without decoding it all: the magic sits at the
/// start of the zstd payload, after the 8-byte raw-length header. None when
/// the file is absent, short, or not a readable cache file.
pub fn version(path: &Path) -> Option<[u8; 4]> {
    let mut f = File::open(path).ok()?;
    f.seek(SeekFrom::Start(8)).ok()?;
    let mut decoder = zstd::stream::read::Decoder::new(f).ok()?;
    let mut magic = [0u8; 4];
    decoder.read_exact(&mut magic).ok()?;
    Some(magic)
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
    let magic = take(4)?;
    if magic != MAGIC && !MAGIC_OLD.iter().any(|m| magic == *m) {
        return Err(invalid("Not a current mesh cache file").into());
    }
    let nlooks = u32::from_le_bytes(take(4)?.try_into()?) as usize;
    let mut looks = Vec::with_capacity(nlooks);
    for _ in 0..nlooks {
        let n = u16::from_le_bytes(take(2)?.try_into()?) as usize;
        let hash = String::from_utf8(take(n)?.to_vec())?;
        let c = take(12)?;
        looks.push(Look { hash, colours: std::array::from_fn(|k| [c[k * 3], c[k * 3 + 1], c[k * 3 + 2]]) });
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
        for axis in 0..2 {
            let bytes = take(nv * 4)?;
            for (v, b) in verts.iter_mut().zip(bytes.chunks_exact(4)) {
                v.uv[axis] = f32::from_le_bytes(b.try_into()?);
            }
        }
        let idx = take(nt * 12)?;
        let mut tris: Vec<([u32; 3], u8, u16)> = idx.chunks_exact(12).map(|c| {
            ([
                u32::from_le_bytes(c[0..4].try_into().unwrap()),
                u32::from_le_bytes(c[4..8].try_into().unwrap()),
                u32::from_le_bytes(c[8..12].try_into().unwrap()),
            ], LAYER_OPAQUE, NO_LOOK)
        }).collect();
        for (t, l) in tris.iter_mut().zip(take(nt)?) {
            t.1 = *l;
        }
        for (t, l) in tris.iter_mut().zip(take(nt * 2)?.chunks_exact(2)) {
            t.2 = u16::from_le_bytes([l[0], l[1]]);
        }
        members.push(Member { name, verts, tris, min, max });
    }
    Ok(Resource { members, looks })
}
