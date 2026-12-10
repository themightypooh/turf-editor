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
    let args: Vec<PathBuf> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    match args.first().and_then(|arg| arg.to_str()) {
        Some("--map-3d") => pyramid::preview3d::build(&args[1..]),
        Some("--map-build") => pyramid::build::cmd_build(&args[1..]),
        Some("--map-ingest") => pyramid::build::cmd_ingest(&args[1..]),
        Some("--map-reduce") => pyramid::cmd_reduce(&args[1..]),
        _ => Err(invalid("Usage: turf-airport-map --map-build, --map-reduce or --map-3d").into()),
    }
}
