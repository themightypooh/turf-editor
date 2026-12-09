//! Average colour of a DDS texture, read from one small mip level (no full
//! decode). Averages in linear light; sRGB textures are converted back.
//! A persistent cache keyed by the texture's 64-bit hash means each shared
//! texture is decoded once for the whole island; afterwards the extracted
//! file can be truncated to a 0-byte stub (sixng skips existing outputs).

use crate::{Result, invalid};
use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::{BufReader, BufWriter, Write};
use std::path::{Path, PathBuf};
use std::sync::Mutex;

/// Linear-light RGBA average plus the alpha-weighted RGB (for decals).
#[derive(Clone, Copy, Debug, serde::Serialize, serde::Deserialize, PartialEq)]
pub struct Avg {
    /// sRGB-encoded colour, weighted by texel alpha.
    pub rgb: [u8; 3],
    /// Mean alpha 0..255.
    pub a: u8,
}

pub struct TexCache {
    path: PathBuf,
    map: Mutex<BTreeMap<String, Avg>>,
}

impl TexCache {
    pub fn open(path: &Path) -> Result<Self> {
        let map = if path.is_file() {
            serde_json::from_reader(BufReader::new(File::open(path)?))?
        } else {
            BTreeMap::new()
        };
        Ok(Self { path: path.to_owned(), map: Mutex::new(map) })
    }

    pub fn len(&self) -> usize {
        self.map.lock().unwrap().len()
    }

    /// Average of the texture with this hash, decoding `file` if it is not
    /// cached yet. Returns None for an unreadable or missing texture.
    pub fn get(&self, hash: &str, file: &Path) -> Option<Avg> {
        if let Some(avg) = self.map.lock().unwrap().get(hash) {
            return Some(*avg);
        }
        let avg = average_dds(file).ok()?;
        self.map.lock().unwrap().insert(hash.to_owned(), avg);
        Some(avg)
    }

    pub fn save(&self) -> Result<()> {
        let tmp = self.path.with_extension("tmp");
        {
            let mut w = BufWriter::new(File::create(&tmp)?);
            serde_json::to_writer(&mut w, &*self.map.lock().unwrap())?;
            w.flush()?;
        }
        fs::rename(tmp, &self.path)?;
        Ok(())
    }
}

#[derive(Clone, Copy, PartialEq)]
enum Fmt {
    Bc1,
    Bc2,
    Bc3,
    Bc4,
    Bc5,
    Bc7,
    Rgba8,
    Bgra8,
}

fn format(data: &[u8]) -> Result<(Fmt, bool, usize)> {
    if data.len() < 128 || &data[..4] != b"DDS " {
        return Err(invalid("Not a DDS file").into());
    }
    let four = &data[84..88];
    let u32at = |o: usize| u32::from_le_bytes(data[o..o + 4].try_into().unwrap());
    if four == b"DX10" {
        if data.len() < 148 {
            return Err(invalid("Truncated DX10 header").into());
        }
        let (fmt, srgb) = match u32at(128) {
            70 | 71 => (Fmt::Bc1, false),
            72 => (Fmt::Bc1, true),
            73 | 74 => (Fmt::Bc2, false),
            75 => (Fmt::Bc2, true),
            76 | 77 => (Fmt::Bc3, false),
            78 => (Fmt::Bc3, true),
            79 | 80 | 81 => (Fmt::Bc4, false),
            82 | 83 | 84 => (Fmt::Bc5, false),
            97 | 98 => (Fmt::Bc7, false),
            99 => (Fmt::Bc7, true),
            27 | 28 => (Fmt::Rgba8, false),
            29 => (Fmt::Rgba8, true),
            87 | 88 => (Fmt::Bgra8, false),
            91 => (Fmt::Bgra8, true),
            other => return Err(invalid(format!("Unsupported DXGI format {other}")).into()),
        };
        return Ok((fmt, srgb, 148));
    }
    let fmt = match four {
        b"DXT1" => Fmt::Bc1,
        b"DXT2" | b"DXT3" => Fmt::Bc2,
        b"DXT4" | b"DXT5" => Fmt::Bc3,
        b"ATI1" | b"BC4U" => Fmt::Bc4,
        b"ATI2" | b"BC5U" => Fmt::Bc5,
        _ if u32at(88) == 32 => Fmt::Bgra8,
        _ => return Err(invalid("Unsupported DDS pixel format").into()),
    };
    Ok((fmt, false, 128))
}

fn srgb_to_linear(c: f64) -> f64 {
    if c <= 0.04045 { c / 12.92 } else { ((c + 0.055) / 1.055).powf(2.4) }
}

fn linear_to_srgb(c: f64) -> f64 {
    if c <= 0.0031308 { c * 12.92 } else { 1.055 * c.powf(1.0 / 2.4) - 0.055 }
}

/// Decode the first mip level no larger than `max_side` texels on its long
/// side. Returns (width, height, row pitch in pixels, RGBA8, sRGB flag).
pub fn decode_dds(path: &Path, max_side: usize) -> Result<(usize, usize, usize, Vec<u8>, bool)> {
    let data = fs::read(path)?;
    if data.is_empty() {
        return Err(invalid("Stub texture (already averaged elsewhere)").into());
    }
    let (fmt, srgb, offset) = format(&data)?;
    let height = u32::from_le_bytes(data[12..16].try_into()?) as usize;
    let width = u32::from_le_bytes(data[16..20].try_into()?) as usize;
    let mips = (u32::from_le_bytes(data[28..32].try_into()?) as usize).max(1);
    let block_bytes = match fmt {
        Fmt::Bc1 | Fmt::Bc4 => 8,
        Fmt::Bc2 | Fmt::Bc3 | Fmt::Bc5 | Fmt::Bc7 => 16,
        Fmt::Rgba8 | Fmt::Bgra8 => 0,
    };
    let level_bytes = |w: usize, h: usize| -> usize {
        if block_bytes == 0 { w * h * 4 } else { w.div_ceil(4) * h.div_ceil(4) * block_bytes }
    };
    // Walk to the first level no larger than max_side texels on its long side.
    let (mut w, mut h, mut at) = (width.max(1), height.max(1), offset);
    for _ in 1..mips {
        if w.max(h) <= max_side {
            break;
        }
        at += level_bytes(w, h);
        w = (w / 2).max(1);
        h = (h / 2).max(1);
    }
    let size = level_bytes(w, h);
    let level = data.get(at..at + size).ok_or_else(|| invalid("Truncated DDS level"))?;
    let (bw, bh) = (w.div_ceil(4) * 4, h.div_ceil(4) * 4);
    let mut rgba = vec![0u8; bw * bh * 4];
    if block_bytes == 0 {
        rgba[..size].copy_from_slice(level);
        if fmt == Fmt::Bgra8 {
            for px in rgba.chunks_exact_mut(4) {
                px.swap(0, 2);
            }
        }
    } else {
        let pitch = bw * 4;
        let mut tmp = vec![0u8; 16 * 4 * 4];
        for by in 0..h.div_ceil(4) {
            for bx in 0..w.div_ceil(4) {
                let block = &level[(by * w.div_ceil(4) + bx) * block_bytes..][..block_bytes];
                let dst = &mut rgba[(by * 4) * pitch + bx * 16..];
                match fmt {
                    Fmt::Bc1 => bcdec_rs::bc1(block, dst, pitch),
                    Fmt::Bc2 => bcdec_rs::bc2(block, dst, pitch),
                    Fmt::Bc3 => bcdec_rs::bc3(block, dst, pitch),
                    Fmt::Bc7 => bcdec_rs::bc7(block, dst, pitch),
                    Fmt::Bc4 => {
                        // One channel: decode then spread to grey.
                        bcdec_rs::bc4(block, &mut tmp, 4, false);
                        for y in 0..4 {
                            for x in 0..4 {
                                let v = tmp[y * 4 + x];
                                dst[y * pitch + x * 4..y * pitch + x * 4 + 4].copy_from_slice(&[v, v, v, 255]);
                            }
                        }
                    }
                    Fmt::Bc5 => {
                        bcdec_rs::bc5(block, &mut tmp, 8, false);
                        for y in 0..4 {
                            for x in 0..4 {
                                let (r, g) = (tmp[y * 8 + x * 2], tmp[y * 8 + x * 2 + 1]);
                                dst[y * pitch + x * 4..y * pitch + x * 4 + 4].copy_from_slice(&[r, g, 0, 255]);
                            }
                        }
                    }
                    Fmt::Rgba8 | Fmt::Bgra8 => unreachable!(),
                }
            }
        }
    }
    Ok((w, h, bw, rgba, srgb))
}

pub fn average_dds(path: &Path) -> Result<Avg> {
    let (w, h, bw, rgba, srgb) = decode_dds(path, 32)?;
    let (mut sum, mut weight, mut alpha) = ([0.0f64; 3], 0.0f64, 0.0f64);
    let mut count = 0.0;
    for y in 0..h {
        for x in 0..w {
            let px = &rgba[(y * bw + x) * 4..][..4];
            let a = px[3] as f64 / 255.0;
            for c in 0..3 {
                let v = px[c] as f64 / 255.0;
                sum[c] += a * if srgb { srgb_to_linear(v) } else { v };
            }
            weight += a;
            alpha += a;
            count += 1.0;
        }
    }
    let encode = |v: f64| -> u8 {
        let v = if srgb { linear_to_srgb(v) } else { v };
        (v.clamp(0.0, 1.0) * 255.0).round() as u8
    };
    let rgb = if weight > 1e-6 {
        [encode(sum[0] / weight), encode(sum[1] / weight), encode(sum[2] / weight)]
    } else {
        [128, 128, 128]
    };
    Ok(Avg { rgb, a: ((alpha / count) * 255.0).round() as u8 })
}
