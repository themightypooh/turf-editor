//! Build the tiled Open-area map or reduce extracted models into its mesh cache.

mod pyramid;

use std::error::Error;
use std::io::{self, ErrorKind};
use std::path::PathBuf;

type Result<T> = std::result::Result<T, Box<dyn Error>>;

fn invalid(message: impl Into<String>) -> io::Error {
    io::Error::new(ErrorKind::InvalidData, message.into())
}

fn main() -> Result<()> {
    let mut args: Vec<PathBuf> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    // `--cwd <dir>` first: TURF runs the map build from the player's TURF folder, where every
    // relative input (library/, source/map-inputs/, assets/map/) and output (map3d/) lives.
    if args.first().and_then(|a| a.to_str()) == Some("--cwd") {
        let dir = args.get(1).cloned().ok_or_else(|| invalid("--cwd needs a folder"))?;
        std::env::set_current_dir(&dir)?;
        args.drain(..2);
    }
    match args.first().and_then(|arg| arg.to_str()) {
        Some("--map-3d") => pyramid::preview3d::build(&args[1..]),
        Some("--map-build") => pyramid::build::cmd_build(&args[1..]),
        Some("--map-ingest") => pyramid::build::cmd_ingest(&args[1..]),
        Some("--map-reduce") => pyramid::cmd_reduce(&args[1..]),
        _ => Err(invalid("Usage: turf-airport-map --map-build, --map-reduce or --map-3d").into()),
    }
}
