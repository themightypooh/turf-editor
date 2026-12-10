//! Bake phase timers: summed thread time per phase, printed at the end of
//! the island bake. Off unless `TURF_BAKE_PROFILE` is set; never changes
//! output.

use std::sync::OnceLock;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Instant;

pub(super) const PHASES: [&str; 14] = [
    "ground.prepare_block", "ground.rasterize", "ground.tile", "ground.downsample",
    "payload.bake1", "payload.rebake", "(in bake) tmc.read", "write.t3", "write.webp",
    "write.height", "write.scenery", "node.lanes",
    "(in block) tmc.read", "(in block) looks",
];

static NANOS: [AtomicU64; PHASES.len()] = [const { AtomicU64::new(0) }; PHASES.len()];
static CALLS: [AtomicU64; PHASES.len()] = [const { AtomicU64::new(0) }; PHASES.len()];

fn on() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| std::env::var_os("TURF_BAKE_PROFILE").is_some())
}

pub(super) fn note(line: &str) {
    if on() {
        println!("PROFILE: {line}");
    }
}

pub(super) fn time<T>(phase: usize, f: impl FnOnce() -> T) -> T {
    if !on() {
        return f();
    }
    let start = Instant::now();
    let out = f();
    NANOS[phase].fetch_add(start.elapsed().as_nanos() as u64, Ordering::Relaxed);
    CALLS[phase].fetch_add(1, Ordering::Relaxed);
    out
}

pub(super) fn report(wall_s: f64) {
    if !on() {
        return;
    }
    // "(in ...)" phases are nested inside others.
    let total: u64 = NANOS.iter().enumerate().filter(|(i, _)| !PHASES[*i].starts_with('(')).map(|(_, n)| n.load(Ordering::Relaxed)).sum();
    println!("PROFILE: wall {wall_s:.1}s, {:.1}s thread time in phases ({} threads)", total as f64 / 1e9, rayon::current_num_threads());
    for (i, name) in PHASES.iter().enumerate() {
        let n = NANOS[i].load(Ordering::Relaxed) as f64 / 1e9;
        let c = CALLS[i].load(Ordering::Relaxed);
        if c > 0 {
            println!("PROFILE: {name:<22} {n:>9.1}s {:>5.1}%  {c:>7} calls  {:>8.1} ms/call", 100.0 * n * 1e9 / total.max(1) as f64, n * 1e3 / c as f64);
        }
    }
}

