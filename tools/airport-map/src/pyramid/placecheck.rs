//! Placement check against the game's own road network, in 3D.
//!
//! The game's lanes (world space straight from its road data, each with its
//! own height, so stacked freeways and the streets under them stay apart)
//! are the reference. Our placed structures are tested face by face: a face
//! inside a lane's driving space at that lane's own height, that is not the
//! lane's road deck, blocks the lane. Correctly placed buildings almost never
//! do. Each structure is tested as the bake places it now and with the
//! stored (inverted) rotation used before the v20 fix.
//!
//! `turf-airport-map --map-3d --island --placement-check w,s,e,n out.png [px_per_m]`
//!
//! Image, top down: grey = game roads, red = our structures now, blue = with
//! the old rotation, purple = both; yellow dots = faces blocking a lane now,
//! cyan dots = faces that blocked a lane with the old rotation.

use super::cache;
use super::clay3d::{LaneGrid, LaneUse};
use super::placements::{self, Kind};
use super::preview3d::{Face, cache_path, placed_faces, placed_member};
use super::roads3d::Roads;
use super::world3d::{roof_detail, surface_clutter, transport_deck};
use crate::{Result, invalid};
use std::collections::HashMap;
use std::path::Path;

pub fn check(region: [f64; 4], out: &Path, ppm: f64) -> Result<()> {
    let [w, s, e, n] = region;
    let step = 1.0 / ppm;
    let width = ((e - w) * ppm).ceil() as usize;
    let height = ((n - s) * ppm).ceil() as usize;
    if width == 0 || height == 0 || width * height > 64_000_000 {
        return Err(invalid("Region empty or too large at this resolution").into());
    }
    let table = placements::build_island(Path::new("library/area-cache"))?;
    let roads = Roads::load()?;
    let road = roads.overview(w, n, width, height, step);
    let lanes = roads.lanes([w - 64.0, s - 64.0, e + 64.0, n + 64.0]);
    let lane_grid = LaneGrid::new(&lanes);
    // [now, old rotation]: what covers each pixel, and blocking faces.
    let mut low = [vec![false; width * height], vec![false; width * height]];
    let mut hits = [vec![false; width * height], vec![false; width * height]];
    // [straight, turned][now, old]: face area, and area blocking lanes.
    let mut total = [[0.0f64; 2]; 2];
    let mut blocked = [[0.0f64; 2]; 2];
    let mut per = Vec::new();
    let cache_dir = Path::new("build/map/cache");
    let mut meshes: HashMap<String, Option<cache::Resource>> = HashMap::new();
    let (mut placed, mut rotated) = (0, 0);
    for p in table.placements.iter().filter(|p| {
        p.kind == Kind::Structure && !roof_detail(p) && !surface_clutter(p) && !transport_deck(p)
    }) {
        let [x, y, _] = p.position;
        if x < w - p.reach || x > e + p.reach || y < s - p.reach || y > n + p.reach {
            continue;
        }
        let mesh = meshes.entry(p.resource.clone()).or_insert_with(|| cache::read(&cache_path(cache_dir, p)).ok());
        let Some(member) = mesh.as_ref().and_then(|m| placed_member(m, p)) else { continue };
        placed += 1;
        let [qx, qy, qz, qw] = p.rotation;
        let turned = usize::from(qw.abs() < 0.9995 && qw.abs() > 0.03);
        rotated += turned;
        let mut old = p.clone();
        old.rotation = [-qx, -qy, -qz, qw];
        let mut here = [0.0f64; 2];
        for (layer, q) in [p, &old].into_iter().enumerate() {
            for face in placed_faces(q, member).solid {
                fill(&mut low[layer], face, [w, n], step, width, height);
                let [a, b, c] = face;
                let ab: [f64; 3] = std::array::from_fn(|k| b[k] - a[k]);
                let ac: [f64; 3] = std::array::from_fn(|k| c[k] - a[k]);
                let nrm = [ab[1] * ac[2] - ab[2] * ac[1], ab[2] * ac[0] - ab[0] * ac[2], ab[0] * ac[1] - ab[1] * ac[0]];
                let length = nrm[0].hypot(nrm[1]).hypot(nrm[2]);
                let area = 0.5 * length;
                let centre: [f64; 3] = std::array::from_fn(|k| (a[k] + b[k] + c[k]) / 3.0);
                total[turned][layer] += area;
                if lane_grid.classify(centre, nrm[2] > 0.5 * length) == LaneUse::Cut {
                    blocked[turned][layer] += area;
                    here[layer] += area;
                    mark(&mut hits[layer], centre, [w, n], step, width, height);
                }
            }
        }
        if turned == 1 {
            per.push((here, p.member.clone(), p.position));
        }
    }
    let mut image = image::RgbImage::new(width as u32, height as u32);
    for i in 0..width * height {
        let r = road[i];
        let shade = 244.0 - 110.0 * (r.road.max(r.shoulder) as f32 / 255.0);
        let mut c = [shade; 3];
        for (layer, tint) in [[235.0, 40.0, 40.0], [40.0, 110.0, 235.0]].into_iter().enumerate() {
            if low[layer][i] {
                c = std::array::from_fn(|k| c[k] * 0.45 + tint[k] * 0.55);
            }
        }
        if hits[1][i] {
            c = [0.0, 220.0, 235.0];
        }
        if hits[0][i] {
            c = [255.0, 214.0, 0.0];
        }
        image.put_pixel((i % width) as u32, (i / width) as u32, image::Rgb(c.map(|v| v as u8)));
    }
    image.save(out).map_err(|err| invalid(format!("{}: {err}", out.display())))?;
    let share = |t: usize, l: usize| 100.0 * blocked[t][l] / total[t][l].max(1e-9);
    println!("PLACEMENT CHECK {w},{s},{e},{n}: {placed} structures ({rotated} turned), {} game lanes", lanes.len());
    println!("  share of face area blocking a game lane (3D, at the lane's own height):");
    println!("    turned structures:   now {:6.3}%   old rotation {:6.3}%", share(1, 0), share(1, 1));
    println!("    straight structures: now {:6.3}%   old rotation {:6.3}%", share(0, 0), share(0, 1));
    let better = per.iter().filter(|t| t.0[0] + 1.0 < t.0[1]).count();
    let worse = per.iter().filter(|t| t.0[0] > t.0[1] + 1.0).count();
    println!("    turned structures blocking less now: {better}, more now: {worse}, same: {}", per.len() - better - worse);
    per.sort_by(|a, b| b.0[0].total_cmp(&a.0[0]));
    println!("  turned structures blocking the most lane now (m2 now / old):");
    for (here, name, pos) in per.iter().take(10) {
        println!("    {:7.1} / {:7.1}  {name} at {:.0},{:.0},{:.0}", here[0], here[1], pos[0], pos[1], pos[2]);
    }
    println!("  image: {}", out.display());
    Ok(())
}

/// Marks the pixel under a point and its neighbours.
fn mark(hits: &mut [bool], p: [f64; 3], [west, north]: [f64; 2], step: f64, width: usize, height: usize) {
    let (x, y) = (((p[0] - west) / step) as i64, ((north - p[1]) / step) as i64);
    for dy in -1..=1 {
        for dx in -1..=1 {
            let (px, py) = (x + dx, y + dy);
            if px >= 0 && py >= 0 && (px as usize) < width && (py as usize) < height {
                hits[py as usize * width + px as usize] = true;
            }
        }
    }
}

/// Marks the pixel centres a face covers, seen from above.
fn fill(low: &mut [bool], face: Face, [west, north]: [f64; 2], step: f64, width: usize, height: usize) {
    let p = face.map(|v| [(v[0] - west) / step, (north - v[1]) / step]);
    let area = (p[1][0] - p[0][0]) * (p[2][1] - p[0][1]) - (p[2][0] - p[0][0]) * (p[1][1] - p[0][1]);
    if area.abs() < 1e-9 {
        return;
    }
    let x0 = p.iter().map(|v| v[0]).fold(f64::INFINITY, f64::min).floor().max(0.0) as usize;
    let x1 = (p.iter().map(|v| v[0]).fold(f64::NEG_INFINITY, f64::max).ceil() as i64).min(width as i64 - 1);
    let y0 = p.iter().map(|v| v[1]).fold(f64::INFINITY, f64::min).floor().max(0.0) as usize;
    let y1 = (p.iter().map(|v| v[1]).fold(f64::NEG_INFINITY, f64::max).ceil() as i64).min(height as i64 - 1);
    if x1 < 0 || y1 < 0 {
        return;
    }
    let edge = |a: [f64; 2], b: [f64; 2], x: f64, y: f64| (b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0]);
    for y in y0..=y1 as usize {
        for x in x0..=x1 as usize {
            let (cx, cy) = (x as f64 + 0.5, y as f64 + 0.5);
            let e = [edge(p[0], p[1], cx, cy), edge(p[1], p[2], cx, cy), edge(p[2], p[0], cx, cy)];
            if e.iter().all(|&v| v >= 0.0) || e.iter().all(|&v| v <= 0.0) {
                low[y * width + x] = true;
            }
        }
    }
}
