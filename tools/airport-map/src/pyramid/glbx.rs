//! Full GLB reader for the map pyramid: node hierarchy with local
//! transforms (matrix or TRS), per-primitive attributes and material extras.
//! Unlike the flat reader in main.rs, it never rejects a model because a
//! node carries a transform; the transform is applied.

use crate::{Result, invalid};
use serde::Deserialize;
use serde_json::Value;
use std::collections::HashMap;
use std::fs;
use std::path::Path;

pub type Mat4 = [f64; 16]; // column-major, as glTF stores it

pub const IDENTITY: Mat4 = [
    1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0,
];

#[derive(Deserialize)]
pub struct Gltf {
    #[serde(default)]
    pub scenes: Vec<Scene>,
    #[serde(default)]
    pub nodes: Vec<Node>,
    #[serde(default)]
    pub meshes: Vec<Mesh>,
    #[serde(default)]
    pub materials: Vec<Material>,
    #[serde(default)]
    pub accessors: Vec<Accessor>,
    #[serde(default, rename = "bufferViews")]
    pub buffer_views: Vec<View>,
}

#[derive(Deserialize)]
pub struct Scene {
    #[serde(default)]
    pub nodes: Vec<usize>,
}

#[derive(Deserialize)]
pub struct Node {
    pub name: Option<String>,
    pub mesh: Option<usize>,
    #[serde(default)]
    pub children: Vec<usize>,
    pub matrix: Option<[f64; 16]>,
    pub translation: Option<[f64; 3]>,
    pub rotation: Option<[f64; 4]>,
    pub scale: Option<[f64; 3]>,
}

#[derive(Deserialize)]
pub struct Mesh {
    pub primitives: Vec<Primitive>,
}

#[derive(Deserialize)]
pub struct Primitive {
    pub attributes: HashMap<String, usize>,
    pub indices: Option<usize>,
    pub material: Option<usize>,
    pub mode: Option<u32>,
}

#[derive(Deserialize)]
pub struct Material {
    #[serde(default)]
    pub name: String,
    #[serde(rename = "alphaMode")]
    pub alpha_mode: Option<String>,
    #[serde(rename = "pbrMetallicRoughness")]
    pub pbr: Option<Pbr>,
    #[serde(default)]
    pub extras: Value,
}

#[derive(Deserialize)]
pub struct Pbr {
    #[serde(rename = "baseColorFactor")]
    pub base_color_factor: Option<[f64; 4]>,
}

#[derive(Deserialize)]
pub struct Accessor {
    #[serde(rename = "bufferView")]
    pub buffer_view: Option<usize>,
    #[serde(default, rename = "byteOffset")]
    pub byte_offset: usize,
    pub count: usize,
    #[serde(rename = "componentType")]
    pub component_type: u32,
    #[serde(rename = "type")]
    pub kind: String,
}

#[derive(Deserialize)]
pub struct View {
    #[serde(default, rename = "byteOffset")]
    pub byte_offset: usize,
    #[serde(rename = "byteStride")]
    pub byte_stride: Option<usize>,
}

pub struct Glb {
    pub data: Vec<u8>,
    pub gltf: Gltf,
    pub bin: usize,
}

impl Glb {
    pub fn read(path: &Path) -> Result<Self> {
        let data = fs::read(path)?;
        if data.len() < 28 || &data[..4] != b"glTF" || &data[16..20] != b"JSON" {
            return Err(invalid(format!("Invalid GLB header in {}", path.display())).into());
        }
        let json_end = 20 + u32::from_le_bytes(data[12..16].try_into()?) as usize;
        let gltf: Gltf = serde_json::from_slice(
            data.get(20..json_end).ok_or_else(|| invalid("Truncated GLB JSON"))?,
        )?;
        let bin = json_end + 8;
        if bin > data.len() || data.get(json_end + 4..bin) != Some(b"BIN\0") {
            return Err(invalid("Missing GLB binary chunk").into());
        }
        Ok(Self { data, gltf, bin })
    }

    fn binary(&self) -> &[u8] {
        &self.data[self.bin..]
    }

    /// Rows of one accessor as raw byte slices of `width` bytes each.
    fn rows(&self, index: usize) -> Result<(&Accessor, usize, usize, usize)> {
        let info = self.gltf.accessors.get(index).ok_or_else(|| invalid("Invalid GLB accessor"))?;
        let view_index = info.buffer_view.ok_or_else(|| invalid("Sparse accessors are not supported"))?;
        let view = self.gltf.buffer_views.get(view_index).ok_or_else(|| invalid("Invalid GLB view"))?;
        let comps = match info.kind.as_str() {
            "SCALAR" => 1,
            "VEC2" => 2,
            "VEC3" => 3,
            "VEC4" => 4,
            other => return Err(invalid(format!("Unsupported accessor type {other}")).into()),
        };
        let size = match info.component_type {
            5120 | 5121 => 1,
            5122 | 5123 => 2,
            5125 | 5126 => 4,
            other => return Err(invalid(format!("Unsupported component type {other}")).into()),
        };
        let width = comps * size;
        let first = view.byte_offset + info.byte_offset;
        let stride = view.byte_stride.unwrap_or(width);
        if stride < width
            || (info.count > 0 && first + stride * (info.count - 1) + width > self.binary().len())
        {
            return Err(invalid("Invalid GLB accessor range").into());
        }
        Ok((info, first, stride, comps))
    }

    /// Read an accessor as f32 components (normalized integers scaled to 0..1).
    pub fn floats(&self, index: usize) -> Result<(Vec<f32>, usize)> {
        let (info, first, stride, comps) = self.rows(index)?;
        let bin = self.binary();
        let mut out = Vec::with_capacity(info.count * comps);
        for i in 0..info.count {
            let row = first + stride * i;
            for c in 0..comps {
                let v = match info.component_type {
                    5126 => f32::from_le_bytes(bin[row + c * 4..row + c * 4 + 4].try_into()?),
                    // Integer attributes read here are colours; treat them as normalized.
                    5121 => bin[row + c] as f32 / 255.0,
                    5123 => u16::from_le_bytes(bin[row + c * 2..row + c * 2 + 2].try_into()?) as f32 / 65535.0,
                    5120 => (bin[row + c] as i8) as f32 / 127.0,
                    5122 => i16::from_le_bytes(bin[row + c * 2..row + c * 2 + 2].try_into()?) as f32 / 32767.0,
                    5125 => u32::from_le_bytes(bin[row + c * 4..row + c * 4 + 4].try_into()?) as f32,
                    _ => unreachable!(),
                };
                out.push(v);
            }
        }
        Ok((out, comps))
    }

    pub fn indices(&self, index: usize) -> Result<Vec<u32>> {
        let (info, first, stride, comps) = self.rows(index)?;
        if comps != 1 {
            return Err(invalid("Index accessor must be SCALAR").into());
        }
        let bin = self.binary();
        let mut out = Vec::with_capacity(info.count);
        for i in 0..info.count {
            let row = first + stride * i;
            out.push(match info.component_type {
                5121 => bin[row] as u32,
                5123 => u16::from_le_bytes(bin[row..row + 2].try_into()?) as u32,
                5125 => u32::from_le_bytes(bin[row..row + 4].try_into()?),
                other => return Err(invalid(format!("Unsupported index type {other}")).into()),
            });
        }
        Ok(out)
    }

    /// Every mesh-bearing node with its accumulated world (model-space)
    /// matrix, walking the scene hierarchy from its roots.
    pub fn mesh_nodes(&self) -> Vec<(usize, Mat4)> {
        let mut out = Vec::new();
        let roots: Vec<usize> = match self.gltf.scenes.first() {
            Some(scene) if !scene.nodes.is_empty() => scene.nodes.clone(),
            _ => {
                // No scene: every node that is nobody's child is a root.
                let mut child = vec![false; self.gltf.nodes.len()];
                for node in &self.gltf.nodes {
                    for &c in &node.children {
                        if c < child.len() {
                            child[c] = true;
                        }
                    }
                }
                (0..self.gltf.nodes.len()).filter(|&i| !child[i]).collect()
            }
        };
        let mut stack: Vec<(usize, Mat4, u32)> = roots.into_iter().map(|r| (r, IDENTITY, 0)).collect();
        while let Some((index, parent, depth)) = stack.pop() {
            let Some(node) = self.gltf.nodes.get(index) else { continue };
            if depth > 64 {
                continue; // malformed cycle guard
            }
            let world = mul(&parent, &local_matrix(node));
            if node.mesh.is_some() {
                out.push((index, world));
            }
            for &c in &node.children {
                stack.push((c, world, depth + 1));
            }
        }
        out
    }
}

pub fn local_matrix(node: &Node) -> Mat4 {
    if let Some(m) = node.matrix {
        return m;
    }
    let t = node.translation.unwrap_or([0.0; 3]);
    let [x, y, z, w] = node.rotation.unwrap_or([0.0, 0.0, 0.0, 1.0]);
    let s = node.scale.unwrap_or([1.0; 3]);
    let r = [
        1.0 - 2.0 * (y * y + z * z), 2.0 * (x * y + z * w), 2.0 * (x * z - y * w),
        2.0 * (x * y - z * w), 1.0 - 2.0 * (x * x + z * z), 2.0 * (y * z + x * w),
        2.0 * (x * z + y * w), 2.0 * (y * z - x * w), 1.0 - 2.0 * (x * x + y * y),
    ];
    [
        r[0] * s[0], r[1] * s[0], r[2] * s[0], 0.0,
        r[3] * s[1], r[4] * s[1], r[5] * s[1], 0.0,
        r[6] * s[2], r[7] * s[2], r[8] * s[2], 0.0,
        t[0], t[1], t[2], 1.0,
    ]
}

pub fn mul(a: &Mat4, b: &Mat4) -> Mat4 {
    let mut out = [0.0; 16];
    for col in 0..4 {
        for row in 0..4 {
            out[col * 4 + row] = (0..4).map(|k| a[k * 4 + row] * b[col * 4 + k]).sum();
        }
    }
    out
}

pub fn apply(m: &Mat4, p: [f64; 3]) -> [f64; 3] {
    [
        m[0] * p[0] + m[4] * p[1] + m[8] * p[2] + m[12],
        m[1] * p[0] + m[5] * p[1] + m[9] * p[2] + m[13],
        m[2] * p[0] + m[6] * p[1] + m[10] * p[2] + m[14],
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn trs_matches_translation_and_quarter_turn() {
        let s = std::f64::consts::FRAC_1_SQRT_2;
        let node = Node {
            name: None, mesh: Some(0), children: vec![], matrix: None,
            translation: Some([10.0, 0.0, 0.0]), rotation: Some([0.0, s, 0.0, s]), scale: Some([2.0, 2.0, 2.0]),
        };
        let p = apply(&local_matrix(&node), [1.0, 0.0, 0.0]);
        // 90 degrees about +Y sends +X to -Z, then scale 2, then translate.
        assert!((p[0] - 10.0).abs() < 1e-9 && p[1].abs() < 1e-9 && (p[2] + 2.0).abs() < 1e-9, "{p:?}");
    }

    #[test]
    fn hierarchy_multiplies_parent_first() {
        let parent = [1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 5.0, 0.0, 0.0, 1.0];
        let child = [2.0, 0.0, 0.0, 0.0, 0.0, 2.0, 0.0, 0.0, 0.0, 0.0, 2.0, 0.0, 0.0, 1.0, 0.0, 1.0];
        let p = apply(&mul(&parent, &child), [1.0, 1.0, 1.0]);
        assert_eq!(p, [7.0, 3.0, 2.0]);
    }
}
