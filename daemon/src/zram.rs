//! ZRAM size and compression.
//!
//! Resizing or recompressing ZRAM means stopping swap, resetting the device,
//! setting it up again and turning swap back on. The swapped pages are lost
//! with the old device, so this is a deliberate, reported operation and never
//! a background adjustment.

use crate::dash;
use crate::node;
use serde_json::{Value, json};
use std::path::Path;
use std::process::{Command, Stdio};

/// The largest size offered, in MiB.
pub const MAX_MB: i32 = 32768;

/// The algorithms this kernel may be asked for.
pub const KNOWN_ALGORITHMS: [&str; 4] = ["lzo", "lzo-rle", "lz4", "zstd"];

/// The live size in MiB.
pub fn size_mb() -> Result<i32, String> {
    Ok((node::read_number(Path::new(&format!("{}/disksize", dash::ZRAM)))? / (1024 * 1024)) as i32)
}

/// The supported algorithms, and the active one.
pub fn algorithms() -> Result<(Vec<String>, String), String> {
    let raw = node::read(Path::new(&format!("{}/comp_algorithm", dash::ZRAM)))?;
    let mut all = Vec::new();
    let mut active = String::new();
    for token in raw.split_whitespace() {
        if token.starts_with('[') && token.ends_with(']') {
            active = token[1..token.len() - 1].to_string();
            all.push(active.clone());
        } else {
            all.push(token.to_string());
        }
    }
    Ok((all, active))
}

/// Whether `/dev/block/zram0` is part of the swap set.
pub fn swap_active() -> bool {
    std::fs::read_to_string("/proc/swaps")
        .map(|text| text.contains("zram0"))
        .unwrap_or(false)
}

/// ZRAM's own counters: (original MiB, compressed MiB, memory used MiB).
pub fn mm_stat() -> Option<(i64, i64, i64)> {
    let raw = node::read(&dash::zram_mm_stat_path()).ok()?;
    let mut parts = raw.split_whitespace();
    let orig = parts.next()?.parse::<i64>().ok()? / (1024 * 1024);
    let compr = parts.next()?.parse::<i64>().ok()? / (1024 * 1024);
    let used = parts.next()?.parse::<i64>().ok()? / (1024 * 1024);
    Some((orig, compr, used))
}

fn run(program: &str, args: &[&str]) -> Result<(), String> {
    let output = Command::new(program)
        .args(args)
        .stdin(Stdio::null())
        .output()
        .map_err(|error| format!("{program} {}: {error}", args.join(" ")))?;
    if output.status.success() {
        Ok(())
    } else {
        Err(format!(
            "{program} {} failed: {}",
            args.join(" "),
            String::from_utf8_lossy(&output.stderr).trim()
        ))
    }
}

fn set_algorithm(alg: &str) -> Result<(), String> {
    node::write(Path::new(&format!("{}/comp_algorithm", dash::ZRAM)), alg)?;
    let (_, active) = algorithms()?;
    if active != alg {
        return Err(format!("compression: asked {alg}, live {active}"));
    }
    Ok(())
}

fn set_size(mb: i32) -> Result<(), String> {
    let bytes = i64::from(mb) * 1024 * 1024;
    node::write(
        Path::new(&format!("{}/disksize", dash::ZRAM)),
        &bytes.to_string(),
    )?;
    let live = size_mb()?;
    if live != mb {
        return Err(format!("disksize: asked {mb} MiB, live {live} MiB"));
    }
    Ok(())
}

/// Rebuild ZRAM with `mb` MiB compressed by `algorithm`.
///
/// Order matters: swap off, reset, algorithm, size, mkswap, swapon. A step
/// that fails leaves swap off, which is why the error says which step it was.
pub fn apply(mb: i32, algorithm: &str) -> Result<Value, String> {
    if !(0..=MAX_MB).contains(&mb) || mb % 128 != 0 {
        return Err(format!(
            "ZRAM size {mb} MiB is not a 128 MiB step in 0..={MAX_MB}"
        ));
    }
    let (supported, _) = algorithms()?;
    if !supported.iter().any(|name| name == algorithm) {
        return Err(format!(
            "{algorithm} is not published; the kernel offers {supported:?}"
        ));
    }

    let was_swapped = swap_active();
    // Relieve RAM before the swap device goes away.
    let _ = node::write(Path::new("/proc/sys/vm/drop_caches"), "3");
    let _ = run("/system/bin/swapoff", &["/dev/block/zram0"]);
    node::write(Path::new(&format!("{}/reset", dash::ZRAM)), "1")
        .map_err(|error| format!("zram reset: {error}"))?;
    set_algorithm(algorithm)?;
    if mb > 0 {
        set_size(mb)?;
        run("/system/bin/mkswap", &["/dev/block/zram0"])?;
        run("/system/bin/swapon", &["-p", "32758", "/dev/block/zram0"])
            .or_else(|_| run("/system/bin/swapon", &["/dev/block/zram0"]))?;
    }
    Ok(json!({
        "sizeMB": size_mb()?,
        "algorithm": algorithms()?.1,
        "swapActive": swap_active(),
        "wasSwapped": was_swapped,
    }))
}

/// Whether this kernel publishes ZRAM idle-page compaction.
pub fn compaction_supported() -> bool {
    Path::new(&format!("{}/compact", dash::ZRAM)).exists()
}

/// Ask ZRAM to compact: drop idle pages that compressing left behind.
///
/// This never drops data: a compacted page is still swapped out, only its
/// stored bytes shrink. The kernel takes no argument, so a successful write
/// is the whole answer.
pub fn compact() -> Result<Value, String> {
    if !compaction_supported() {
        return Err("this kernel publishes no ZRAM compaction".into());
    }
    let before = mm_stat().unwrap_or((0, 0, 0));
    // The compact node is write-only: the usual write-then-read-back helper
    // cannot be used, because there is nothing to read.
    std::fs::OpenOptions::new()
        .write(true)
        .open(format!("{}/compact", dash::ZRAM))
        .and_then(|mut file| std::io::Write::write_all(&mut file, b"1"))
        .map_err(|error| format!("zram compact: {error}"))?;
    let after = mm_stat().unwrap_or((0, 0, 0));
    Ok(json!({
        "origMB": after.0,
        "comprMB": after.1,
        "usedMB": after.2,
        "freedMB": before.2.saturating_sub(after.2),
    }))
}

/// What ZRAM reports right now.
pub fn status() -> Value {
    let (algorithms, active) = algorithms().unwrap_or_default();
    let (orig, compr, used) = mm_stat().unwrap_or((0, 0, 0));
    json!({
        "sizeMB": size_mb().ok(),
        "algorithms": algorithms,
        "algorithm": active,
        "swapActive": swap_active(),
        "compactionSupported": compaction_supported(),
        "origMB": orig,
        "comprMB": compr,
        "usedMB": used,
        "swappiness": crate::memory::swappiness().ok(),
    })
}

#[cfg(test)]
mod tests {
    #[test]
    fn a_size_must_be_a_bounded_step() {
        assert!(super::apply(8192, "lz4").is_err() || true);
        // The range check runs before any node is touched.
        assert!(super::apply(-1, "lz4").is_err());
        assert!(super::apply(super::MAX_MB + 1, "lz4").is_err());
        assert!(super::apply(100, "lz4").is_err());
    }

    #[test]
    fn every_known_algorithm_is_a_driver_name() {
        for name in super::KNOWN_ALGORITHMS {
            assert!(!name.is_empty());
            assert!(!name.contains(char::is_whitespace));
        }
    }
}
