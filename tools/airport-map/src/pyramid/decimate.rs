//! Error-bounded decimation for detail tiles: half-edge collapses ranked by
//! quadric error (Garland and Heckbert), in place of the weld grid.
//!
//! The weld grid moves every corner to the mean of its 0.28 m cell, which
//! is what crushed poles and left boxes floating. Here a corner only ever
//! moves onto a neighbouring corner of the same model, and only while the
//! summed squared distance to every plane it has absorbed stays under
//! `limit` squared, so no absorbed face plane is ever more than `limit`
//! away. Open edges carry a perpendicular plane, so outlines hold too.
//!
//! Kept as they are: glass and other fixed faces (their corners never
//! move), and thin parts: a corner of a slender face (the shape fix's own
//! test) only moves along that face's length, never across it, so a pole
//! or a tube never loses its cross-section.
//!
//! Output faces keep their original corner order and colours; only corner
//! positions change, and every position is one of the model's own.

use std::collections::HashMap;
use std::hash::{BuildHasherDefault, Hasher};

/// Multiply-rotate hasher (the FxHash recipe) for integer keys: the
/// default SipHash was a quarter of decimation time.
#[derive(Default, Clone, Copy)]
pub(super) struct Fx(u64);

impl Hasher for Fx {
    fn write(&mut self, bytes: &[u8]) {
        for chunk in bytes.chunks(8) {
            let mut word = [0u8; 8];
            word[..chunk.len()].copy_from_slice(chunk);
            self.write_u64(u64::from_le_bytes(word));
        }
    }
    fn write_u64(&mut self, v: u64) {
        self.0 = (self.0.rotate_left(5) ^ v).wrapping_mul(0x51_7c_c1_b7_27_22_0a_95);
    }
    fn write_u32(&mut self, v: u32) {
        self.write_u64(u64::from(v));
    }
    fn write_i64(&mut self, v: i64) {
        self.write_u64(v as u64);
    }
    fn write_usize(&mut self, v: usize) {
        self.write_u64(v as u64);
    }
    fn finish(&self) -> u64 {
        self.0
    }
}

pub(super) type FxMap<K, V> = HashMap<K, V, BuildHasherDefault<Fx>>;

pub(super) type Point = [f64; 3];

/// Most faces one corner may end up with.
const MAX_FAN: usize = 24;

fn sub(a: Point, b: Point) -> Point {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}

fn dot(a: Point, b: Point) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

fn cross(a: Point, b: Point) -> Point {
    [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
}

fn len(a: Point) -> f64 {
    dot(a, a).sqrt()
}

/// Symmetric 4x4 quadric, upper triangle: a2 ab ac ad b2 bc bd c2 cd d2.
type Quadric = [f64; 10];

fn plane_quadric(n: Point, d: f64) -> Quadric {
    let [a, b, c] = n;
    [a * a, a * b, a * c, a * d, b * b, b * c, b * d, c * c, c * d, d * d]
}

fn add(q: &mut Quadric, r: &Quadric) {
    for i in 0..10 {
        q[i] += r[i];
    }
}

fn eval(q: &Quadric, [x, y, z]: Point) -> f64 {
    let v = q[0] * x * x + 2.0 * q[1] * x * y + 2.0 * q[2] * x * z + 2.0 * q[3] * x
        + q[4] * y * y + 2.0 * q[5] * y * z + 2.0 * q[6] * y
        + q[7] * z * z + 2.0 * q[8] * z + q[9];
    v.max(0.0)
}

/// Unit normal and plane offset of a face, or None when it has no area.
fn plane(a: Point, b: Point, c: Point) -> Option<(Point, f64)> {
    let n = cross(sub(b, a), sub(c, a));
    let l = len(n);
    (l > 1e-12).then(|| {
        let n = n.map(|v| v / l);
        (n, -dot(n, a))
    })
}


/// Simplifies one model. `pos` are its distinct corner positions (already
/// scaled to world metres), `tris` its faces, `fixed[f]` keeps face f
/// exact, `slender[f]` marks a thin-part face whose corners only move
/// along its length. Returns the surviving faces as
/// (original face index, corners), corners in the original order.
pub(super) fn simplify(pos: &[Point], tris: &[[u32; 3]], fixed: &[bool], slender: &[bool], limit: f64) -> Vec<(u32, [u32; 3])> {
    let n = pos.len();
    let mut faces: Vec<[u32; 3]> = tris.to_vec();
    let mut alive = vec![true; faces.len()];
    let mut around: Vec<Vec<u32>> = vec![Vec::new(); n];
    let mut quadric = vec![[0.0; 10]; n];
    let mut pinned = vec![false; n];
    let mut guarded = vec![false; n];
    for (f, t) in faces.iter().enumerate() {
        for &v in t {
            around[v as usize].push(f as u32);
        }
        if fixed[f] {
            t.iter().for_each(|&v| pinned[v as usize] = true);
        }
        if slender[f] {
            t.iter().for_each(|&v| guarded[v as usize] = true);
        }
        if let Some((normal, d)) = plane(pos[t[0] as usize], pos[t[1] as usize], pos[t[2] as usize]) {
            let q = plane_quadric(normal, d);
            t.iter().for_each(|&v| add(&mut quadric[v as usize], &q));
        }
    }
    // Edge use counts: one face is an open edge (outline plane), three or
    // more is a non-manifold seam, whose corners stay put.
    let mut edges: Vec<(u32, u32, u32)> = Vec::with_capacity(faces.len() * 3);
    for (f, t) in faces.iter().enumerate() {
        for k in 0..3 {
            let (a, b) = (t[k], t[(k + 1) % 3]);
            edges.push((a.min(b), a.max(b), f as u32));
        }
    }
    edges.sort_unstable();
    for run in edges.chunk_by(|x, y| (x.0, x.1) == (y.0, y.1)) {
        let (a, b, first) = run[0];
        if run.len() >= 3 {
            pinned[a as usize] = true;
            pinned[b as usize] = true;
        } else if run.len() == 1 {
            let t = faces[first as usize];
            let Some((normal, _)) = plane(pos[t[0] as usize], pos[t[1] as usize], pos[t[2] as usize]) else { continue };
            let along = sub(pos[b as usize], pos[a as usize]);
            let side = cross(along, normal);
            let l = len(side);
            if l > 1e-12 {
                let side = side.map(|v| v / l);
                let q = plane_quadric(side, -dot(side, pos[a as usize]));
                add(&mut quadric[a as usize], &q);
                add(&mut quadric[b as usize], &q);
            }
        }
    }
    drop(edges);

    let limit2 = limit * limit;
    // A thin-part corner moves only along the thin faces around it (within
    // about 25 degrees of each one's longest edge), never across them.
    let movable = |pinned: &[bool], guarded: &[bool], around: &[Vec<u32>], faces: &[[u32; 3]], from: u32, to: u32| {
        if pinned[from as usize] {
            return false;
        }
        if !guarded[from as usize] {
            return true;
        }
        let step = sub(pos[to as usize], pos[from as usize]);
        let l = len(step);
        l > 1e-12 && around[from as usize].iter().filter(|&&f| slender[f as usize]).all(|&f| {
            let t = faces[f as usize].map(|w| pos[w as usize]);
            let axis = (0..3).map(|k| sub(t[(k + 1) % 3], t[k])).max_by(|a, b| len(*a).total_cmp(&len(*b))).unwrap_or([0.0; 3]);
            dot(step, axis).abs() >= 0.9 * l * len(axis)
        })
    };

    // Passes: rank every allowed collapse by its error (ties: shortest edge
    // first), then take them in order, each corner at most once a pass, so
    // every cost taken is exact for the quadrics it was ranked with. A sort
    // per pass is far kinder to the cache than a heap of stale entries.
    //
    // Only the first pass ranks the whole model. A collapse u -> v changes
    // only v's quadric and the faces around v, so every test on an edge
    // (cost, fan size, link, folds, thin-part axis) can only change if one
    // of its faces has a corner in v's ring. Later passes rank just the
    // edges of faces with such a corner: the same collapses in the same
    // order as ranking everything, without rescanning the whole model each
    // pass (that was quadratic: a big model's long tail of a few collapses
    // a pass ran for hours).
    let mut mark = vec![0u32; n];
    let mut epoch = 0u32;
    let mut touched = vec![0u32; n];
    let mut pass = 0u32;
    let mut candidates: Vec<(u64, u64, u32, u32)> = Vec::new();
    let mut dirty: Vec<u32> = (0..n as u32).collect();
    let mut dirty_mark = vec![0u32; n];
    let mut face_mark = vec![0u32; faces.len()];
    let mut ranked: Vec<u32> = Vec::new();
    let mut took: Vec<u32> = Vec::new();
    let started = std::time::Instant::now();
    let mut said = 0u64;
    loop {
        pass += 1;
        let secs = started.elapsed().as_secs();
        if secs >= said + 5 {
            said = secs;
            let left = alive.iter().filter(|&&a| a).count();
            let widest = around.iter().map(Vec::len).max().unwrap_or(0);
            println!("DECIMATE PROGRESS {secs} s: {} faces, pass {pass}, {left} alive, last pass ranked {} took {}, widest fan {widest}", tris.len(), candidates.len(), took.len());
        }
        candidates.clear();
        ranked.clear();
        for &w in &dirty {
            // A hub wider than the fan limit can never take a collapse, and
            // any change to its faces' other edges also marks their corners
            // dirty, so its (possibly thousands of) faces need no ranking.
            if around[w as usize].len() > MAX_FAN + 2 {
                continue;
            }
            for &f in &around[w as usize] {
                if face_mark[f as usize] != pass {
                    face_mark[f as usize] = pass;
                    ranked.push(f);
                }
            }
        }
        for &f in &ranked {
            let t = faces[f as usize];
            if !alive[f as usize] {
                continue;
            }
            for k in 0..3 {
                let (a, b) = (t[k], t[(k + 1) % 3]);
                if around[a as usize].len() + around[b as usize].len() > MAX_FAN + 2 {
                    continue;
                }
                for (from, to) in [(a, b), (b, a)] {
                    if !movable(&pinned, &guarded, &around, &faces, from, to) {
                        continue;
                    }
                    let mut q = quadric[from as usize];
                    add(&mut q, &quadric[to as usize]);
                    let cost = eval(&q, pos[to as usize]);
                    if cost <= limit2 {
                        let length = len(sub(pos[to as usize], pos[from as usize]));
                        candidates.push((cost.to_bits(), length.to_bits(), from, to));
                    }
                }
            }
        }
        if candidates.is_empty() {
            break;
        }
        candidates.sort_unstable();
        took.clear();
        for &(_, _, from, to) in &candidates {
            let (u, v) = (from as usize, to as usize);
            // Cheap tests first: the fan limit below can never pass when the
            // two fans already exceed it by more than the two shared faces.
            if touched[u] == pass || touched[v] == pass || around[u].is_empty()
                || around[u].len() + around[v].len() > MAX_FAN + 2
                || !movable(&pinned, &guarded, &around, &faces, from, to) {
                continue;
            }
            // Faces on the edge, and the link condition: the two corners share
            // exactly the neighbours of those faces, or the collapse would
            // pinch the surface.
            let shared: Vec<u32> = around[u].iter().copied().filter(|&f| faces[f as usize].contains(&(v as u32))).collect();
            if shared.is_empty() || shared.len() > 2 {
                continue;
            }
            // Long thin fans render badly and make every later step around
            // that corner slow; a few more faces on a flat area cost nothing.
            if around[u].len() + around[v].len() > MAX_FAN + shared.len() {
                continue;
            }
            epoch += 2;
            for &f in &around[u] {
                for &w in &faces[f as usize] {
                    if w as usize != u {
                        mark[w as usize] = epoch;
                    }
                }
            }
            let mut common = 0;
            for &f in &around[v] {
                for &w in &faces[f as usize] {
                    if w as usize != v && mark[w as usize] == epoch {
                        mark[w as usize] = epoch + 1;
                        common += 1;
                    }
                }
            }
            if common != shared.len() {
                continue;
            }
            // No face around u may flip or fold over when u lands on v.
            let folds = around[u].iter().filter(|f| !shared.contains(f)).any(|&f| {
                let t = faces[f as usize];
                let p = t.map(|w| pos[w as usize]);
                let q = t.map(|w| if w as usize == u { pos[v] } else { pos[w as usize] });
                match (plane(p[0], p[1], p[2]), plane(q[0], q[1], q[2])) {
                    (Some((a, _)), Some((b, _))) => dot(a, b) < 0.2,
                    (_, None) => true,
                    (None, Some(_)) => false,
                }
            });
            if folds {
                continue;
            }
            for &f in &shared {
                alive[f as usize] = false;
            }
            let moved: Vec<u32> = around[u].iter().copied().filter(|f| alive[*f as usize]).collect();
            for &f in &moved {
                for w in faces[f as usize].iter_mut() {
                    if *w as usize == u {
                        *w = v as u32;
                    }
                }
            }
            for &f in &shared {
                for &w in &faces[f as usize] {
                    around[w as usize].retain(|&g| g != f);
                }
            }
            around[u].clear();
            around[v].extend(moved);
            let qu = quadric[u];
            add(&mut quadric[v], &qu);
            touched[u] = pass;
            touched[v] = pass;
            took.push(v as u32);
        }
        let collapsed = took.len();
        if collapsed == 0 {
            break;
        }
        // Next pass: every corner of a face around a corner that took a
        // collapse this pass.
        dirty.clear();
        for &v in &took {
            for &f in &around[v as usize] {
                for &w in &faces[f as usize] {
                    if dirty_mark[w as usize] != pass {
                        dirty_mark[w as usize] = pass;
                        dirty.push(w);
                    }
                }
            }
        }
    }
    faces.iter().enumerate().filter(|(f, _)| alive[*f]).map(|(f, t)| (f as u32, *t)).collect()
}

/// Closest distance from `p` to triangle `t` (Ericson, Real-Time Collision
/// Detection 5.1.5).
fn point_triangle(p: Point, [a, b, c]: [Point; 3]) -> f64 {
    let (ab, ac, ap) = (sub(b, a), sub(c, a), sub(p, a));
    let (d1, d2) = (dot(ab, ap), dot(ac, ap));
    if d1 <= 0.0 && d2 <= 0.0 {
        return len(ap);
    }
    let bp = sub(p, b);
    let (d3, d4) = (dot(ab, bp), dot(ac, bp));
    if d3 >= 0.0 && d4 <= d3 {
        return len(bp);
    }
    let vc = d1 * d4 - d3 * d2;
    if vc <= 0.0 && d1 >= 0.0 && d3 <= 0.0 {
        let v = d1 / (d1 - d3);
        return len(sub(p, [a[0] + v * ab[0], a[1] + v * ab[1], a[2] + v * ab[2]]));
    }
    let cp = sub(p, c);
    let (d5, d6) = (dot(ab, cp), dot(ac, cp));
    if d6 >= 0.0 && d5 <= d6 {
        return len(cp);
    }
    let vb = d5 * d2 - d1 * d6;
    if vb <= 0.0 && d2 >= 0.0 && d6 <= 0.0 {
        let w = d2 / (d2 - d6);
        return len(sub(p, [a[0] + w * ac[0], a[1] + w * ac[1], a[2] + w * ac[2]]));
    }
    let va = d3 * d6 - d5 * d4;
    if va <= 0.0 && (d4 - d3) >= 0.0 && (d5 - d6) >= 0.0 {
        let w = (d4 - d3) / ((d4 - d3) + (d5 - d6));
        let bc = sub(c, b);
        return len(sub(p, [b[0] + w * bc[0], b[1] + w * bc[1], b[2] + w * bc[2]]));
    }
    let denom = 1.0 / (va + vb + vc);
    let (v, w) = (vb * denom, vc * denom);
    len(sub(p, [a[0] + ab[0] * v + ac[0] * w, a[1] + ab[1] * v + ac[1] * w, a[2] + ab[2] * v + ac[2] * w]))
}

/// How far `from`'s surface strays from `to`'s: the distance from each
/// corner and centre of every `from` face to the nearest `to` face, capped
/// at `cap` (a face with nothing of `to` within `cap` counts as `cap`, which
/// is how a deleted part shows up).
pub(super) fn strays(from: &[[Point; 3]], to: &[[Point; 3]], cap: f64) -> Vec<f64> {
    // A bounding-box tree over `to`, searched nearest box first and pruned
    // by box distance: the exact nearest face (or `cap`), in about log time
    // however densely a model packs its faces. Serial on purpose: callers run
    // inside the sweep's parallel bakes and keep per-bake state in thread
    // locals, which a nested parallel loop would let another bake's work
    // interleave with (it panicked on a borrowed RefCell).
    let tree = Tree::new(to);
    let near = |t: &[Point; 3]| -> [f64; 4] {
        let centre: Point = std::array::from_fn(|k| (t[0][k] + t[1][k] + t[2][k]) / 3.0);
        [t[0], t[1], t[2], centre].map(|p| tree.nearest(p, to, cap))
    };
    from.iter().flat_map(near).collect()
}

/// Bounding-box tree over triangles: nodes in build order, leaves own a run
/// of `order`.
struct Tree {
    nodes: Vec<TreeNode>,
    order: Vec<u32>,
}

struct TreeNode {
    lo: Point,
    hi: Point,
    /// Leaf: first index into `order` and count. Inner: count 0, children
    /// at `start` and `start + 1`.
    start: u32,
    count: u32,
}

impl Tree {
    const LEAF: usize = 4;

    fn new(tris: &[[Point; 3]]) -> Tree {
        let mut order: Vec<u32> = (0..tris.len() as u32).collect();
        let centres: Vec<Point> = tris.iter().map(|t| std::array::from_fn(|k| (t[0][k] + t[1][k] + t[2][k]) / 3.0)).collect();
        let mut nodes = Vec::with_capacity(tris.len() / 2 + 1);
        if tris.is_empty() {
            return Tree { nodes, order };
        }
        let bound = |run: &[u32]| {
            let mut lo = [f64::INFINITY; 3];
            let mut hi = [f64::NEG_INFINITY; 3];
            for &i in run {
                for c in &tris[i as usize] {
                    for k in 0..3 {
                        lo[k] = lo[k].min(c[k]);
                        hi[k] = hi[k].max(c[k]);
                    }
                }
            }
            (lo, hi)
        };
        let (lo, hi) = bound(&order);
        nodes.push(TreeNode { lo, hi, start: 0, count: tris.len() as u32 });
        let mut todo = vec![0usize];
        while let Some(n) = todo.pop() {
            let (start, count) = (nodes[n].start as usize, nodes[n].count as usize);
            if count <= Self::LEAF {
                continue;
            }
            let run = &mut order[start..start + count];
            let mut clo = [f64::INFINITY; 3];
            let mut chi = [f64::NEG_INFINITY; 3];
            for &i in run.iter() {
                for k in 0..3 {
                    clo[k] = clo[k].min(centres[i as usize][k]);
                    chi[k] = chi[k].max(centres[i as usize][k]);
                }
            }
            let axis = (0..3).max_by(|&a, &b| (chi[a] - clo[a]).total_cmp(&(chi[b] - clo[b]))).unwrap_or(0);
            let half = count / 2;
            run.select_nth_unstable_by(half, |&a, &b| centres[a as usize][axis].total_cmp(&centres[b as usize][axis]));
            let first = nodes.len();
            for (s, c) in [(start, half), (start + half, count - half)] {
                let (lo, hi) = bound(&order[s..s + c]);
                nodes.push(TreeNode { lo, hi, start: s as u32, count: c as u32 });
                todo.push(nodes.len() - 1);
            }
            nodes[n].start = first as u32;
            nodes[n].count = 0;
        }
        Tree { nodes, order }
    }

    fn gap(node: &TreeNode, p: Point) -> f64 {
        let d: Point = std::array::from_fn(|k| (node.lo[k] - p[k]).max(p[k] - node.hi[k]).max(0.0));
        len(d)
    }

    /// Distance from `p` to the nearest triangle, at most `cap`.
    fn nearest(&self, p: Point, tris: &[[Point; 3]], cap: f64) -> f64 {
        let mut best = cap;
        if self.nodes.is_empty() {
            return best;
        }
        let mut stack: Vec<(u32, f64)> = Vec::with_capacity(64);
        stack.push((0, Self::gap(&self.nodes[0], p)));
        while let Some((n, gap)) = stack.pop() {
            if gap >= best {
                continue;
            }
            let node = &self.nodes[n as usize];
            if node.count > 0 {
                for &i in &self.order[node.start as usize..(node.start + node.count) as usize] {
                    best = best.min(point_triangle(p, tris[i as usize]));
                }
                continue;
            }
            let (a, b) = (node.start, node.start + 1);
            let (ga, gb) = (Self::gap(&self.nodes[a as usize], p), Self::gap(&self.nodes[b as usize], p));
            // Nearer child last, so it is searched first.
            if ga <= gb {
                stack.push((b, gb));
                stack.push((a, ga));
            } else {
                stack.push((a, ga));
                stack.push((b, gb));
            }
        }
        best
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A flat grid of `cells` x `cells` squares, `size` metres wide, at z.
    fn sheet(cells: u32, size: f64, z: f64) -> (Vec<Point>, Vec<[u32; 3]>) {
        let mut pos = Vec::new();
        for y in 0..=cells {
            for x in 0..=cells {
                pos.push([size * f64::from(x) / f64::from(cells), size * f64::from(y) / f64::from(cells), z]);
            }
        }
        let at = |x: u32, y: u32| y * (cells + 1) + x;
        let mut tris = Vec::new();
        for y in 0..cells {
            for x in 0..cells {
                tris.push([at(x, y), at(x + 1, y), at(x + 1, y + 1)]);
                tris.push([at(x, y), at(x + 1, y + 1), at(x, y + 1)]);
            }
        }
        (pos, tris)
    }

    /// An open eight-sided tube of radius `r` and `rings` rings along z.
    fn tube(r: f64, height: f64, rings: u32) -> (Vec<Point>, Vec<[u32; 3]>) {
        let sides = 8;
        let mut pos = Vec::new();
        for k in 0..rings {
            let z = height * f64::from(k) / f64::from(rings - 1);
            for s in 0..sides {
                let a = std::f64::consts::TAU * f64::from(s) / f64::from(sides);
                pos.push([r * a.cos(), r * a.sin(), z]);
            }
        }
        let mut tris = Vec::new();
        for k in 0..rings - 1 {
            for s in 0..sides {
                let (a, b) = (k * sides + s, k * sides + (s + 1) % sides);
                let (c, d) = (a + sides, b + sides);
                tris.push([a, b, d]);
                tris.push([a, d, c]);
            }
        }
        (pos, tris)
    }

    fn faces(pos: &[Point], kept: &[(u32, [u32; 3])]) -> Vec<[Point; 3]> {
        kept.iter().map(|(_, t)| t.map(|v| pos[v as usize])).collect()
    }

    fn all(pos: &[Point], tris: &[[u32; 3]]) -> Vec<[Point; 3]> {
        tris.iter().map(|t| t.map(|v| pos[v as usize])).collect()
    }

    #[test]
    fn a_flat_sheet_drops_to_a_few_faces_and_keeps_its_outline() {
        let (pos, tris) = sheet(40, 10.0, 2.0);
        let none = vec![false; tris.len()];
        let kept = simplify(&pos, &tris, &none, &none, 0.28);
        assert!(kept.len() <= 40, "{} faces left of {}", kept.len(), tris.len());
        // Same coverage both ways: no hole, nothing sticking out.
        let worst = |a: &[[Point; 3]], b: &[[Point; 3]]| strays(a, b, 2.0).into_iter().fold(0.0, f64::max);
        assert!(worst(&all(&pos, &tris), &faces(&pos, &kept)) < 1e-6);
        assert!(worst(&faces(&pos, &kept), &all(&pos, &tris)) < 1e-6);
    }

    #[test]
    fn a_bent_sheet_keeps_its_fold_within_the_limit() {
        // A 10 m sheet folded 30 cm up along a line: collapses across the
        // fold would cut it, so the worst stray stays under the limit.
        let (mut pos, tris) = sheet(30, 10.0, 0.0);
        for p in &mut pos {
            if p[0] > 5.0 {
                p[2] = 0.3 * (p[0] - 5.0) / 5.0 * 5.0;
            }
        }
        let none = vec![false; tris.len()];
        let kept = simplify(&pos, &tris, &none, &none, 0.1);
        assert!(kept.len() < tris.len() / 4);
        let worst = strays(&all(&pos, &tris), &faces(&pos, &kept), 2.0).into_iter().fold(0.0, f64::max);
        assert!(worst <= 0.1 + 1e-9, "worst {worst}");
    }

    #[test]
    fn a_thin_pole_keeps_its_cross_section() {
        // 15 cm pole, 6 m tall, rings 1.5 m apart: inside one weld cell
        // across, so the weld grid would crush it. Its faces are slender.
        let (pos, tris) = tube(0.075, 6.0, 5);
        let none = vec![false; tris.len()];
        let thin = vec![true; tris.len()];
        let kept = simplify(&pos, &tris, &none, &thin, 0.28);
        // Rings may go (the tube is straight), the eight sides may not.
        let worst = strays(&all(&pos, &tris), &faces(&pos, &kept), 2.0).into_iter().fold(0.0, f64::max);
        assert!(worst < 1e-6, "worst {worst}");
        assert!(kept.len() < tris.len(), "{} of {}", kept.len(), tris.len());
        let mut corners: Vec<u32> = kept.iter().flat_map(|(_, t)| *t).collect();
        corners.sort_unstable();
        corners.dedup();
        assert!(corners.len() >= 16, "{} corners", corners.len());
        // Unguarded, the same pole folds flat inside the limit.
        let crushed = simplify(&pos, &tris, &none, &none, 0.28);
        assert!(crushed.len() < kept.len());
    }

    #[test]
    fn fixed_faces_stay_exact() {
        let (pos, tris) = sheet(10, 5.0, 0.0);
        let fixed = vec![true; tris.len()];
        let none = vec![false; tris.len()];
        let kept = simplify(&pos, &tris, &fixed, &none, 0.28);
        assert_eq!(kept.len(), tris.len());
        assert!(kept.iter().all(|(f, t)| tris[*f as usize] == *t));
    }

    #[test]
    fn strays_finds_a_deleted_part() {
        let (pos, tris) = sheet(2, 1.0, 0.0);
        let near = all(&pos, &tris);
        let far: Vec<[Point; 3]> = near.iter().map(|t| t.map(|p| [p[0] + 50.0, p[1], p[2]])).collect();
        assert!(strays(&near, &near, 2.0).iter().all(|&d| d < 1e-9));
        assert!(strays(&near, &far, 2.0).iter().all(|&d| d == 2.0));
    }

    #[test]
    #[ignore]
    fn bench_dense_dome() {
        // 100 m sheet bent into a shallow dome (6 m rise): curved everywhere.
        let (mut pos, tris) = sheet(400, 100.0, 0.0);
        for p in &mut pos {
            let (x, y) = ((p[0] - 50.0) / 50.0, (p[1] - 50.0) / 50.0);
            p[2] = 6.0 * (1.0 - (x * x + y * y)).max(0.0);
        }
        let none = vec![false; tris.len()];
        let t = std::time::Instant::now();
        let kept = simplify(&pos, &tris, &none, &none, 0.28);
        let s = t.elapsed().as_secs_f64();
        let worst = strays(&all(&pos, &tris), &faces(&pos, &kept), 2.0).into_iter().fold(0.0, f64::max);
        println!("dome {} -> {} faces in {:.2}s, worst stray {:.3} m", tris.len(), kept.len(), s, worst);
    }

    #[test]
    #[ignore]
    fn bench_dense_sheet() {
        let (pos, tris) = sheet(400, 100.0, 0.0);
        let none = vec![false; tris.len()];
        let t = std::time::Instant::now();
        let kept = simplify(&pos, &tris, &none, &none, 0.28);
        println!("{} -> {} faces in {:.2}s", tris.len(), kept.len(), t.elapsed().as_secs_f64());
    }
}
