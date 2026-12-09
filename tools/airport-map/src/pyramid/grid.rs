//! Tile grid shared by the renderer and the Godot picker (app/map_tiles.gd).
//! North-up, origin at the north-west corner of the Leonida bounds.
//! Level ZMAX is 0.5 m per pixel; each level up halves the resolution.

pub const WEST: f64 = -10240.0;
pub const SOUTH: f64 = -8704.0;
pub const EAST: f64 = 3584.0;
pub const NORTH: f64 = 10240.0;
pub const TILE_PX: usize = 512;
pub const ZMAX: u32 = 7;
pub const MAX_MPP: f64 = 0.5;

/// The picker's view: the north-up map plane turned by HEADING_DEG, then
/// squashed vertically by PITCH_SCALE (the sine of the camera elevation).
/// Both go into manifest.json; the picker reads them from there.
pub const HEADING_DEG: f64 = -23.0;
pub const PITCH_SCALE: f64 = 0.68;

/// Game XY metres per metre of height: a point h metres above its base is
/// drawn at xy + roof_shift() * h, which the view shows straight up. Picking
/// subtracts the same shift.
pub fn roof_shift() -> [f64; 2] {
    let a = HEADING_DEG.to_radians();
    let r = (1.0 - PITCH_SCALE * PITCH_SCALE).sqrt() / PITCH_SCALE;
    [-a.sin() * r, a.cos() * r]
}

pub fn mpp(z: u32) -> f64 {
    MAX_MPP * f64::from(1u32 << (ZMAX - z))
}

pub fn tile_metres(z: u32) -> f64 {
    mpp(z) * TILE_PX as f64
}

pub fn cols(z: u32) -> u32 {
    ((EAST - WEST) / tile_metres(z)).ceil() as u32
}

pub fn rows(z: u32) -> u32 {
    ((NORTH - SOUTH) / tile_metres(z)).ceil() as u32
}

/// [west, south, east, north] of tile (x, y) at level z.
pub fn bounds(z: u32, x: u32, y: u32) -> [f64; 4] {
    let m = tile_metres(z);
    let west = WEST + f64::from(x) * m;
    let north = NORTH - f64::from(y) * m;
    [west, north - m, west + m, north]
}

/// Level-ZMAX tiles touched by a game-metre box.
pub fn tiles_touching(b: [f64; 4]) -> impl Iterator<Item = (u32, u32)> {
    let m = tile_metres(ZMAX);
    let x0 = ((b[0] - WEST) / m).floor().max(0.0) as u32;
    let x1 = (((b[2] - WEST) / m).floor().max(0.0) as u32).min(cols(ZMAX) - 1);
    let y0 = ((NORTH - b[3]) / m).floor().max(0.0) as u32;
    let y1 = (((NORTH - b[1]) / m).floor().max(0.0) as u32).min(rows(ZMAX) - 1);
    (y0..=y1).flat_map(move |y| (x0..=x1).map(move |x| (x, y)))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn levels() {
        assert_eq!(cols(ZMAX), 54);
        assert_eq!(rows(ZMAX), 74);
        assert_eq!(tile_metres(ZMAX), 256.0);
        assert_eq!(cols(0), 1);
        assert_eq!(rows(0), 1);
        assert_eq!(bounds(ZMAX, 0, 0), [-10240.0, 9984.0, -9984.0, 10240.0]);
    }

    #[test]
    fn roof_shift_is_vertical_in_the_view() {
        let [sx, sy] = roof_shift();
        assert!((sx - 0.4213).abs() < 1e-3 && (sy - 0.9925).abs() < 1e-3);
        // Screen x of a pure rise is zero: cos(a)*x + sin(a)*y over the north-up plane (x, -y).
        let a = HEADING_DEG.to_radians();
        assert!((a.cos() * sx + a.sin() * sy).abs() < 1e-12);
    }

    #[test]
    fn touching() {
        let t: Vec<_> = tiles_touching([-10240.0, 9990.0, -9990.0, 10240.0]).collect();
        assert_eq!(t, vec![(0, 0)]);
        let t: Vec<_> = tiles_touching([-10000.0, 9900.0, -9900.0, 10000.0]).collect();
        assert_eq!(t, vec![(0, 0), (1, 0), (0, 1), (1, 1)]);
    }
}
