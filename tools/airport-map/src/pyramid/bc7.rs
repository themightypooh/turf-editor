//! BC7 for the island's opaque ground textures, compressed at bake time
//! (the exe cannot compress at load), with the whole mip chain, in a small
//! zstd container the runtime hands straight to the GPU.
//!
//! Two block modes cover flat painted ground: mode 6 (one colour line, 16
//! steps) for smooth or two-colour blocks, and mode 1 (two colour lines over
//! one of 64 shapes, 8 steps each) for blocks where a third colour meets
//! them, such as a white line on asphalt next to grass. Alpha is always 255.
//!
//! Shapes and anchors are the BC7 two-subset partition table (as in
//! bcdec_rs, MIT); bit 1 of a shape marks subset 1.

use std::io::Write;
use std::path::Path;

use rayon::prelude::*;

const SHAPES2: [u16; 64] = [
    0xcccc, 0x8888, 0xeeee, 0xecc8, 0xc880, 0xfeec, 0xfec8, 0xec80, 0xc800, 0xffec, 0xfe80, 0xe800, 0xffe8, 0xff00, 0xfff0, 0xf000,
    0xf710, 0x008e, 0x7100, 0x08ce, 0x008c, 0x7310, 0x3100, 0x8cce, 0x088c, 0x3110, 0x6666, 0x366c, 0x17e8, 0x0ff0, 0x718e, 0x399c,
    0xaaaa, 0xf0f0, 0x5a5a, 0x33cc, 0x3c3c, 0x55aa, 0x9696, 0xa55a, 0x73ce, 0x13c8, 0x324c, 0x3bdc, 0x6996, 0xc33c, 0x9966, 0x0660,
    0x0272, 0x04e4, 0x4e40, 0x2720, 0xc936, 0x936c, 0x39c6, 0x639c, 0x9336, 0x9cc6, 0x817e, 0xe718, 0xccf0, 0x0fcc, 0x7744, 0xee22,
];
/// Pixel holding subset 1's fix-up (anchor) index, per shape.
const ANCHOR2: [usize; 64] = [
    15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15,
    15, 2, 8, 2, 2, 8, 8, 15, 2, 8, 2, 2, 8, 8, 2, 2,
    15, 15, 6, 8, 2, 8, 15, 15, 2, 8, 2, 2, 2, 15, 15, 6,
    6, 2, 6, 8, 15, 15, 2, 2, 15, 15, 15, 15, 15, 2, 2, 15,
];
const WEIGHTS3: [u32; 8] = [0, 9, 18, 27, 37, 46, 55, 64];
const WEIGHTS4: [u32; 16] = [0, 4, 9, 13, 17, 21, 26, 30, 34, 38, 43, 47, 51, 55, 60, 64];
/// A mode 6 block this close (summed squared error over 16 pixels) is kept
/// without trying the two-subset shapes: it is within a step or so of exact.
const GOOD_ENOUGH: u32 = 16 * 6;
/// Shapes fully encoded after the quick ranking.
const SHAPE_TRIES: usize = 4;

pub(super) const MAGIC: &[u8; 4] = b"TGB7";

type Rgb = [u8; 3];

fn interpolate(e0: u32, e1: u32, w: u32) -> u32 {
    ((64 - w) * e0 + w * e1 + 32) >> 6
}

fn distance(a: [u32; 3], b: Rgb) -> u32 {
    (0..3).map(|c| {
        let d = a[c] as i32 - b[c] as i32;
        (d * d) as u32
    }).sum()
}

/// Least-squares colour line through `pixels`: mean and unit direction.
fn colour_line(pixels: &[Rgb]) -> ([f32; 3], [f32; 3]) {
    let n = pixels.len().max(1) as f32;
    let mut mean = [0.0f32; 3];
    for p in pixels {
        for c in 0..3 {
            mean[c] += p[c] as f32 / n;
        }
    }
    let mut cov = [[0.0f32; 3]; 3];
    for p in pixels {
        let d: [f32; 3] = std::array::from_fn(|c| p[c] as f32 - mean[c]);
        for i in 0..3 {
            for j in 0..3 {
                cov[i][j] += d[i] * d[j];
            }
        }
    }
    // Start along the widest channel range, then a few power iterations.
    let mut axis = [0.0f32; 3];
    let spans: [f32; 3] = std::array::from_fn(|c| {
        let (lo, hi) = pixels.iter().fold((255u8, 0u8), |(lo, hi), p| (lo.min(p[c]), hi.max(p[c])));
        hi.saturating_sub(lo) as f32
    });
    let widest = (0..3).max_by(|&a, &b| spans[a].total_cmp(&spans[b])).unwrap_or(0);
    axis[widest] = 1.0;
    for _ in 0..6 {
        let next: [f32; 3] = std::array::from_fn(|i| (0..3).map(|j| cov[i][j] * axis[j]).sum());
        let len = next.iter().map(|v| v * v).sum::<f32>().sqrt();
        if len < 1e-6 {
            break;
        }
        axis = next.map(|v| v / len);
    }
    (mean, axis)
}

/// Squared distance left over after the best line: a cheap ranking of how
/// well one subset fits one colour line.
fn line_residual(pixels: &[Rgb]) -> f32 {
    if pixels.len() < 2 {
        return 0.0;
    }
    let (mean, axis) = colour_line(pixels);
    pixels.iter().map(|p| {
        let d: [f32; 3] = std::array::from_fn(|c| p[c] as f32 - mean[c]);
        let t = d[0] * axis[0] + d[1] * axis[1] + d[2] * axis[2];
        d.iter().map(|v| v * v).sum::<f32>() - t * t
    }).sum()
}

/// One subset's encoding: quantised endpoints, their 8-bit values, indices.
#[derive(Clone, Copy, Default)]
struct Fit {
    /// Stored endpoint channels (7 bits in mode 6, 6 bits in mode 1).
    q: [[u32; 3]; 2],
    /// P-bit (mode 1 shares one per subset; mode 6 always 1).
    p: u32,
    error: u32,
}

/// Endpoint channel quantisers: stored value to its decoded 8-bit value.
fn expand6(q: u32, p: u32) -> u32 {
    let x = (q << 1) | p;
    (x << 1) | (x >> 6)
}
fn expand7(q: u32, p: u32) -> u32 {
    (q << 1) | p
}

/// Fits one subset given a line's two 8-bit end colours, for one mode.
fn fit_subset(pixels: &[Rgb], ends: [[f32; 3]; 2], six_bits: bool, weights: &[u32], indices: &mut [u8]) -> Fit {
    let pbits: &[u32] = if six_bits { &[0, 1] } else { &[1] };
    let max_q = if six_bits { 63 } else { 127 };
    let expand = |q: u32, p: u32| if six_bits { expand6(q, p) } else { expand7(q, p) };
    let mut best = Fit { error: u32::MAX, ..Fit::default() };
    let mut best_idx = [0u8; 16];
    for &p in pbits {
        let mut q = [[0u32; 3]; 2];
        for e in 0..2 {
            for c in 0..3 {
                let target = ends[e][c].clamp(0.0, 255.0);
                let guess = (target / if six_bits { 4.0 } else { 2.0 }) as i32;
                let mut pick = 0;
                let mut gap = f32::MAX;
                for cand in (guess - 1).max(0)..=(guess + 1).min(max_q as i32) {
                    let d = (expand(cand as u32, p) as f32 - target).abs();
                    if d < gap {
                        gap = d;
                        pick = cand as u32;
                    }
                }
                q[e][c] = pick;
            }
        }
        let e0: [u32; 3] = std::array::from_fn(|c| expand(q[0][c], p));
        let e1: [u32; 3] = std::array::from_fn(|c| expand(q[1][c], p));
        let palette: Vec<[u32; 3]> = weights.iter().map(|&w| std::array::from_fn(|c| interpolate(e0[c], e1[c], w))).collect();
        let mut error = 0;
        let mut idx = [0u8; 16];
        for (k, px) in pixels.iter().enumerate() {
            let (i, d) = palette.iter().enumerate().map(|(i, &c)| (i, distance(c, *px))).min_by_key(|&(_, d)| d).unwrap();
            idx[k] = i as u8;
            error += d;
        }
        if error < best.error {
            best = Fit { q, p, error };
            best_idx = idx;
        }
    }
    indices[..pixels.len()].copy_from_slice(&best_idx[..pixels.len()]);
    best
}

/// Best fit of one subset: the line's extremes, then one least-squares pass
/// of the endpoints over the chosen indices.
fn encode_subset(pixels: &[Rgb], six_bits: bool, indices: &mut [u8]) -> Fit {
    let weights: &[u32] = if six_bits { &WEIGHTS3 } else { &WEIGHTS4 };
    let (mean, axis) = colour_line(pixels);
    let (lo, hi) = pixels.iter().fold((f32::MAX, f32::MIN), |(lo, hi), p| {
        let t: f32 = (0..3).map(|c| (p[c] as f32 - mean[c]) * axis[c]).sum();
        (lo.min(t), hi.max(t))
    });
    let ends = [std::array::from_fn(|c| mean[c] + axis[c] * lo), std::array::from_fn(|c| mean[c] + axis[c] * hi)];
    let mut fit = fit_subset(pixels, ends, six_bits, weights, indices);
    if fit.error == 0 {
        return fit;
    }
    // Least squares for the two ends given the weights picked.
    let (mut aa, mut ab, mut bb) = (0.0f32, 0.0f32, 0.0f32);
    let mut ax = [0.0f32; 3];
    let mut bx = [0.0f32; 3];
    for (k, p) in pixels.iter().enumerate() {
        let w = weights[indices[k] as usize] as f32 / 64.0;
        let (a, b) = (1.0 - w, w);
        aa += a * a;
        ab += a * b;
        bb += b * b;
        for c in 0..3 {
            ax[c] += a * p[c] as f32;
            bx[c] += b * p[c] as f32;
        }
    }
    let det = aa * bb - ab * ab;
    if det.abs() > 1e-6 {
        let refined = [
            std::array::from_fn(|c| (ax[c] * bb - bx[c] * ab) / det),
            std::array::from_fn(|c| (bx[c] * aa - ax[c] * ab) / det),
        ];
        let mut again = [0u8; 16];
        let second = fit_subset(pixels, refined, six_bits, weights, &mut again);
        if second.error < fit.error {
            fit = second;
            indices[..pixels.len()].copy_from_slice(&again[..pixels.len()]);
        }
    }
    fit
}

/// Bits written least significant first, as BC7 lays them out.
struct Bits {
    value: u128,
    at: u32,
}

impl Bits {
    fn put(&mut self, v: u32, n: u32) {
        self.value |= u128::from(v & ((1u32 << n) - 1)) << self.at;
        self.at += n;
    }
}

fn mode6(pixels: &[Rgb; 16]) -> ([u8; 16], u32) {
    let mut idx = [0u8; 16];
    let mut fit = encode_subset(pixels, false, &mut idx);
    // Pixel 0's index loses its top bit: swap the ends if it is set.
    if idx[0] >= 8 {
        fit.q.swap(0, 1);
        for i in &mut idx {
            *i = 15 - *i;
        }
    }
    let mut bits = Bits { value: 0, at: 0 };
    bits.put(1 << 6, 7);
    for c in 0..3 {
        bits.put(fit.q[0][c], 7);
        bits.put(fit.q[1][c], 7);
    }
    bits.put(127, 7);
    bits.put(127, 7);
    bits.put(1, 1);
    bits.put(1, 1);
    for (k, &i) in idx.iter().enumerate() {
        bits.put(u32::from(i), if k == 0 { 3 } else { 4 });
    }
    debug_assert_eq!(bits.at, 128);
    (bits.value.to_le_bytes(), fit.error)
}

fn mode1(pixels: &[Rgb; 16], shape: usize) -> ([u8; 16], u32) {
    let mask = SHAPES2[shape];
    let mut subsets: [Vec<Rgb>; 2] = [Vec::with_capacity(16), Vec::with_capacity(16)];
    for (k, p) in pixels.iter().enumerate() {
        subsets[usize::from(mask >> k & 1 == 1)].push(*p);
    }
    let mut fits = [Fit::default(); 2];
    let mut sub_idx = [[0u8; 16]; 2];
    for s in 0..2 {
        fits[s] = encode_subset(&subsets[s], true, &mut sub_idx[s]);
    }
    let mut idx = [0u8; 16];
    let mut seen = [0usize; 2];
    for k in 0..16 {
        let s = usize::from(mask >> k & 1 == 1);
        idx[k] = sub_idx[s][seen[s]];
        seen[s] += 1;
    }
    for (s, anchor) in [(0usize, 0usize), (1, ANCHOR2[shape])] {
        if idx[anchor] >= 4 {
            fits[s].q.swap(0, 1);
            for k in 0..16 {
                if usize::from(mask >> k & 1 == 1) == s {
                    idx[k] = 7 - idx[k];
                }
            }
        }
    }
    let mut bits = Bits { value: 0, at: 0 };
    bits.put(0b10, 2);
    bits.put(shape as u32, 6);
    for c in 0..3 {
        for fit in &fits {
            bits.put(fit.q[0][c], 6);
            bits.put(fit.q[1][c], 6);
        }
    }
    bits.put(fits[0].p, 1);
    bits.put(fits[1].p, 1);
    for (k, &i) in idx.iter().enumerate() {
        bits.put(u32::from(i), if k == 0 || k == ANCHOR2[shape] { 2 } else { 3 });
    }
    debug_assert_eq!(bits.at, 128);
    (bits.value.to_le_bytes(), fits[0].error + fits[1].error)
}

/// One 4x4 block of opaque RGB to 16 BC7 bytes.
pub(super) fn encode_block(pixels: &[Rgb; 16]) -> [u8; 16] {
    let (block, error) = mode6(pixels);
    if error <= GOOD_ENOUGH {
        return block;
    }
    let mut ranked: Vec<(f32, usize)> = (0..64).map(|shape| {
        let mask = SHAPES2[shape];
        let split = |s: bool| pixels.iter().enumerate().filter(|&(k, _)| (mask >> k & 1 == 1) == s).map(|(_, p)| *p).collect::<Vec<_>>();
        (line_residual(&split(false)) + line_residual(&split(true)), shape)
    }).collect();
    ranked.sort_by(|a, b| a.0.total_cmp(&b.0));
    let mut best = (block, error);
    for &(_, shape) in ranked.iter().take(SHAPE_TRIES) {
        let tried = mode1(pixels, shape);
        if tried.1 < best.1 {
            best = tried;
        }
    }
    best.0
}

/// Mip sizes the runtime expects: halving to 1x1, each level padded to
/// whole 4x4 blocks (Godot's Image layout for BPTC with mipmaps).
pub(super) fn mip_sides(side: usize) -> Vec<usize> {
    let mut sides = vec![side];
    let mut s = side;
    while s > 1 {
        s = (s / 2).max(1);
        sides.push(s);
    }
    sides
}

/// Square sRGB image to BC7 blocks, row by row of blocks.
fn encode_level(rgb: &[u8], side: usize) -> Vec<u8> {
    let blocks = side.div_ceil(4);
    (0..blocks).into_par_iter().flat_map_iter(|by| {
        let mut row = Vec::with_capacity(blocks * 16);
        for bx in 0..blocks {
            let pixels: [Rgb; 16] = std::array::from_fn(|k| {
                let x = (bx * 4 + k % 4).min(side - 1);
                let y = (by * 4 + k / 4).min(side - 1);
                let at = (y * side + x) * 3;
                [rgb[at], rgb[at + 1], rgb[at + 2]]
            });
            row.extend_from_slice(&encode_block(&pixels));
        }
        row
    }).collect()
}

/// Half-size level, box-filtered in linear light like the parent grounds.
fn half(rgb: &[u8], side: usize, lin: &[f32]) -> Vec<u8> {
    let out = (side / 2).max(1);
    let mut next = Vec::with_capacity(out * out * 3);
    for y in 0..out {
        for x in 0..out {
            for c in 0..3 {
                let mut sum = 0.0;
                for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                    let (sx, sy) = ((2 * x + dx).min(side - 1), (2 * y + dy).min(side - 1));
                    sum += lin[rgb[(sy * side + sx) * 3 + c] as usize];
                }
                next.push(super::render::lin_srgb(sum * 0.25));
            }
        }
    }
    next
}

/// Every mip level of a square sRGB image as BC7, largest first.
pub(super) fn encode_mips(rgb: &[u8], side: usize) -> Vec<u8> {
    let lin: Vec<f32> = (0..=255u8).map(super::render::srgb_lin).collect();
    let mut out = Vec::new();
    let mut level = rgb.to_vec();
    for (i, &s) in mip_sides(side).iter().enumerate() {
        if i > 0 {
            level = half(&level, mip_sides(side)[i - 1], &lin);
        }
        out.extend(encode_level(&level, s));
    }
    out
}

/// Container: magic, side, mip levels and raw byte count (u32 LE each),
/// then one zstd frame of every level's blocks.
pub(super) fn write(path: &Path, rgb: &[u8], side: usize) -> std::io::Result<()> {
    let raw = encode_mips(rgb, side);
    let packed = zstd::bulk::compress(&raw, 15)?;
    let mut file = std::io::BufWriter::new(std::fs::File::create(path)?);
    file.write_all(MAGIC)?;
    for v in [side, mip_sides(side).len(), raw.len()] {
        file.write_all(&(v as u32).to_le_bytes())?;
    }
    file.write_all(&packed)?;
    file.flush()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn decode(block: &[u8; 16]) -> [Rgb; 16] {
        let mut out = [0u8; 64];
        bcdec_rs::bc7(block, &mut out, 16);
        std::array::from_fn(|k| [out[k * 4], out[k * 4 + 1], out[k * 4 + 2]])
    }

    fn alpha(block: &[u8; 16]) -> Vec<u8> {
        let mut out = [0u8; 64];
        bcdec_rs::bc7(block, &mut out, 16);
        (0..16).map(|k| out[k * 4 + 3]).collect()
    }

    fn error(a: &[Rgb; 16], b: &[Rgb; 16]) -> u32 {
        a.iter().zip(b).map(|(x, y)| distance(x.map(u32::from), *y)).sum()
    }

    #[test]
    fn flat_and_two_colour_blocks_come_back_within_a_step() {
        let flat = [[141, 150, 150]; 16];
        let back = decode(&encode_block(&flat));
        assert!(error(&flat, &back) <= 16 * 3, "{back:?}");
        let two: [Rgb; 16] = std::array::from_fn(|k| if k % 4 < 2 { [60, 62, 66] } else { [236, 236, 228] });
        let back = decode(&encode_block(&two));
        assert!(error(&two, &back) <= 16 * 3, "{back:?}");
        assert!(alpha(&encode_block(&two)).iter().all(|&a| a == 255));
    }

    #[test]
    fn white_line_between_asphalt_and_grass_keeps_all_three_colours() {
        // Asphalt left, a white line, grass on the right two columns.
        let px: [Rgb; 16] = std::array::from_fn(|k| match k % 4 {
            0 => [70, 72, 76],
            1 => [238, 238, 232],
            _ => [104, 140, 82],
        });
        let block = encode_block(&px);
        let back = decode(&block);
        for (k, (a, b)) in px.iter().zip(&back).enumerate() {
            let d = distance(a.map(u32::from), *b);
            assert!(d <= 3 * 6 * 6, "pixel {k}: {a:?} came back {b:?}");
        }
        assert!(alpha(&block).iter().all(|&a| a == 255));
    }

    #[test]
    fn gradients_and_noise_decode_close_to_the_source() {
        let mut seed = 7u32;
        let mut rand = || {
            seed = seed.wrapping_mul(1_103_515_245).wrapping_add(12345);
            (seed >> 16) as u8
        };
        for _ in 0..300 {
            let base = [rand(), rand(), rand()];
            let px: [Rgb; 16] = std::array::from_fn(|k| {
                let t = (k as u32 * 9) as u8;
                [base[0].saturating_add(t / 3), base[1].saturating_add(t / 4), base[2].saturating_add(rand() % 9)]
            });
            let back = decode(&encode_block(&px));
            // Mean channel error stays a few levels.
            let e = error(&px, &back) as f32 / 48.0;
            assert!(e < 30.0, "mean squared {e} for {px:?} -> {back:?}");
        }
    }

    #[test]
    fn mode_one_round_trips_every_shape() {
        for shape in 0..64 {
            let mask = SHAPES2[shape];
            let px: [Rgb; 16] = std::array::from_fn(|k| if mask >> k & 1 == 1 { [200, 40, 30] } else { [20, 90, 180] });
            let (block, _) = mode1(&px, shape);
            assert_eq!(block[0] & 0b11, 0b10, "mode 1 bits");
            let back = decode(&block);
            assert!(error(&px, &back) <= 16 * 12, "shape {shape}: {back:?}");
        }
    }

    #[test]
    fn mip_chain_matches_godot_bptc_layout() {
        assert_eq!(mip_sides(2080), vec![2080, 1040, 520, 260, 130, 65, 32, 16, 8, 4, 2, 1]);
        let bytes: usize = mip_sides(2080).iter().map(|s| s.div_ceil(4) * s.div_ceil(4) * 16).sum();
        let side = 8;
        let rgb = vec![90u8; side * side * 3];
        let raw = encode_mips(&rgb, side);
        assert_eq!(raw.len(), (4 + 1 + 1 + 1) * 16);
        assert!(bytes > 2080 * 2080);
    }
}

#[cfg(test)]
mod bench {
    use super::*;

    /// Synthetic 2080 px ground: grass with grain, roads with white and
    /// yellow lines, a pool. Prints speed and quality; run with --ignored.
    #[test]
    #[ignore]
    fn ground_sized_image_speed_and_quality() {
        let side = 2080;
        let mut rgb = vec![0u8; side * side * 3];
        for y in 0..side {
            for x in 0..side {
                let h = (x as u32).wrapping_mul(2_654_435_761) ^ (y as u32).wrapping_mul(2_246_822_519);
                let g = ((x as f32 * 0.37).sin() * (y as f32 * 0.29).cos() * 6.0) as i32 + (h >> 29) as i32 - 3;
                let mut c = [104 + g, 140 + g, 82 + g];
                let d = (x + y) % 400;
                if d < 80 { c = [96 + g / 2, 100 + g / 2, 104 + g / 2]; }
                if d == 40 || d == 41 { c = [236, 236, 228]; }
                if d == 10 { c = [222, 186, 64]; }
                if (x / 300) % 3 == 1 && (y / 300) % 4 == 2 { c = [128, 168, 172]; }
                for k in 0..3 { rgb[(y * side + x) * 3 + k] = c[k].clamp(0, 255) as u8; }
            }
        }
        let start = std::time::Instant::now();
        let raw = encode_level(&rgb, side);
        let took = start.elapsed();
        let mut sq = 0f64;
        let blocks = side / 4;
        for by in 0..blocks {
            for bx in 0..blocks {
                let block: [u8; 16] = raw[(by * blocks + bx) * 16..][..16].try_into().unwrap();
                let mut out = [0u8; 64];
                bcdec_rs::bc7(&block, &mut out, 16);
                for k in 0..16 {
                    let at = ((by * 4 + k / 4) * side + bx * 4 + k % 4) * 3;
                    for c in 0..3 { let d = out[k * 4 + c] as f64 - rgb[at + c] as f64; sq += d * d; }
                }
            }
        }
        let mse = sq / (side * side * 3) as f64;
        let mode1 = raw.chunks(16).filter(|b| b[0] & 0b11 == 0b10).count();
        let packed = zstd::bulk::compress(&raw, 15).unwrap();
        println!("2080 px level: {:?}, PSNR {:.1} dB, mode-1 blocks {mode1} of {}, zstd {} -> {} bytes",
            took, 10.0 * (255.0f64 * 255.0 / mse).log10(), raw.len() / 16, raw.len(), packed.len());
    }
}
