//! Authoritative water from sixng's water quads (rects and half-rect
//! triangles with a surface height), with a coarse spatial index.

use crate::Result;
use serde::Deserialize;
use std::fs::File;
use std::io::BufReader;
use std::path::Path;

#[derive(Deserialize, Clone)]
pub struct WaterQuad {
    pub min_x: f64,
    pub min_y: f64,
    pub max_x: f64,
    pub max_y: f64,
    pub z: f32,
    pub shape: String,
}

impl WaterQuad {
    pub fn covers(&self, x: f64, y: f64) -> bool {
        if x < self.min_x || x > self.max_x || y < self.min_y || y > self.max_y {
            return false;
        }
        let (w, h) = (self.max_x - self.min_x, self.max_y - self.min_y);
        if self.shape == "rect" || w <= 0.0 || h <= 0.0 {
            return self.shape == "rect";
        }
        let u = (x - self.min_x) / w;
        let v = (y - self.min_y) / h;
        match self.shape.as_str() {
            "tri_ne" => u + v >= 1.0,
            "tri_sw" => u + v <= 1.0,
            "tri_nw" => v >= u,
            "tri_se" => v <= u,
            _ => true,
        }
    }
}

#[derive(Deserialize)]
struct WaterFile {
    quads: Vec<WaterQuad>,
}

const CELL: f64 = 512.0;

pub struct Quads {
    quads: Vec<WaterQuad>,
    west: f64,
    south: f64,
    cols: usize,
    rows: usize,
    cells: Vec<Vec<u32>>,
    pub hash: u64,
}

impl Quads {
    pub fn load(path: &Path) -> Result<Self> {
        let bytes = std::fs::read(path)?;
        let file: WaterFile = serde_json::from_reader(BufReader::new(File::open(path)?))?;
        let (west, south) = (super::grid::WEST, super::grid::SOUTH);
        let cols = ((super::grid::EAST - west) / CELL).ceil() as usize;
        let rows = ((super::grid::NORTH - south) / CELL).ceil() as usize;
        let mut cells = vec![Vec::new(); cols * rows];
        for (i, q) in file.quads.iter().enumerate() {
            let cx0 = (((q.min_x - west) / CELL).floor().max(0.0) as usize).min(cols - 1);
            let cx1 = (((q.max_x - west) / CELL).floor().max(0.0) as usize).min(cols - 1);
            let cy0 = (((q.min_y - south) / CELL).floor().max(0.0) as usize).min(rows - 1);
            let cy1 = (((q.max_y - south) / CELL).floor().max(0.0) as usize).min(rows - 1);
            for cy in cy0..=cy1 {
                for cx in cx0..=cx1 {
                    cells[cy * cols + cx].push(i as u32);
                }
            }
        }
        Ok(Self { quads: file.quads, west, south, cols, rows, cells, hash: super::hash_bytes(&bytes) })
    }

    pub fn near(&self, b: [f64; 4]) -> Vec<&WaterQuad> {
        let cx0 = (((b[0] - self.west) / CELL).floor().max(0.0) as usize).min(self.cols - 1);
        let cx1 = (((b[2] - self.west) / CELL).floor().max(0.0) as usize).min(self.cols - 1);
        let cy0 = (((b[1] - self.south) / CELL).floor().max(0.0) as usize).min(self.rows - 1);
        let cy1 = (((b[3] - self.south) / CELL).floor().max(0.0) as usize).min(self.rows - 1);
        let mut ids: Vec<u32> = Vec::new();
        for cy in cy0..=cy1 {
            for cx in cx0..=cx1 {
                ids.extend(&self.cells[cy * self.cols + cx]);
            }
        }
        ids.sort_unstable();
        ids.dedup();
        ids.into_iter().map(|i| &self.quads[i as usize])
            .filter(|q| q.max_x >= b[0] && q.min_x <= b[2] && q.max_y >= b[1] && q.min_y <= b[3])
            .collect()
    }
}
