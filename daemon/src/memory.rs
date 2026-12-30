//! Kernel swap aggressiveness and ZRAM.
//!
//! Swappiness is a policy knob: writing it never touches the swap device, so
//! the pages already swapped stay where they are. The ZRAM size is a
//! different matter and belongs to the device profile, not to a live change.

use crate::dash;
use crate::node;
use std::path::Path;

/// Apply a swappiness value, verified against the kernel.
pub fn set_swappiness(value: i64) -> Result<i64, String> {
    if !(0..=200).contains(&value) {
        return Err(format!("swappiness {value} is outside 0..=200"));
    }
    let live = node::write(Path::new(dash::SWAPPINESS), &format!("{value}\n"))?;
    let actual: i64 = live
        .parse()
        .map_err(|_| format!("swappiness readback {live:?} is not numeric"))?;
    if actual != value {
        return Err(format!("swappiness: asked {value}, live {actual}"));
    }
    Ok(actual)
}

/// The live swappiness.
pub fn swappiness() -> Result<i64, String> {
    node::read_number(Path::new(dash::SWAPPINESS))
}

/// The memory DVFS controller's frequency steps in hertz, highest first.
///
/// `mtk-dvfsrc-devfreq` is the DDR controller: its floor is the minimum
/// memory clock, its ceiling the maximum. The kernel publishes them as
/// `available_frequencies`; a board without the controller reports none.
pub fn dvfs_steps() -> Result<Vec<u64>, String> {
    let raw = node::read(Path::new(&format!(
        "{}/available_frequencies",
        dash::MEMORY_ROOT
    )))?;
    let mut steps: Vec<u64> = raw
        .split_whitespace()
        .filter_map(|token| token.parse().ok())
        .filter(|hz| *hz > 0)
        .collect();
    steps.sort_unstable_by(|a, b| b.cmp(a));
    steps.dedup();
    if steps.is_empty() {
        return Err("memory DVFS publishes no frequencies".into());
    }
    Ok(steps)
}

/// The live memory DVFS window in hertz: (minimum, maximum).
pub fn dvfs_range() -> Result<(u64, u64), String> {
    let base = Path::new(dash::MEMORY_ROOT);
    let min = node::read_number(&base.join("min_freq"))?.max(0) as u64;
    let max = node::read_number(&base.join("max_freq"))?.max(0) as u64;
    Ok((min, max))
}

/// Apply a memory DVFS window, verified against the controller.
///
/// The range must be two published steps in order. The floor is written
/// first and the ceiling second, so no intermediate window is invalid.
pub fn set_dvfs_range(min_hz: u64, max_hz: u64) -> Result<(u64, u64), String> {
    let steps = dvfs_steps()?;
    if !steps.contains(&min_hz) || !steps.contains(&max_hz) {
        return Err(format!(
            "memory {min_hz}/{max_hz} is not a pair of steps {steps:?}"
        ));
    }
    if min_hz > max_hz {
        return Err("memory minimum is above maximum".into());
    }
    let base = Path::new(dash::MEMORY_ROOT);
    node::write(&base.join("min_freq"), &format!("{}\n", min_hz))?;
    node::write(&base.join("max_freq"), &format!("{}\n", max_hz))?;
    let live = dvfs_range()?;
    let asked = format!("{}..{}", min_hz, max_hz);
    if live != (min_hz, max_hz) {
        return Err(format!("memory DVFS: asked {asked}, live {live:?}"));
    }
    Ok(live)
}

/// The ZRAM device size in bytes.
pub fn zram_size() -> Result<i64, String> {
    node::read_number(Path::new(&format!("{}/disksize", dash::ZRAM)))
}

/// The compression algorithms the device supports, with the active one.
pub fn zram_algorithms() -> Result<(Vec<String>, String), String> {
    let raw = node::read(Path::new(&format!("{}/comp_algorithm", dash::ZRAM)))?;
    let active = raw
        .split_whitespace()
        .find(|entry| entry.starts_with('[') && entry.ends_with(']'))
        .map(|entry| entry.trim_matches(|c| c == '[' || c == ']').to_string())
        .unwrap_or_default();
    let all = raw
        .split_whitespace()
        .map(|entry| entry.trim_matches(|c| c == '[' || c == ']').to_string())
        .collect();
    Ok((all, active))
}

#[cfg(test)]
mod tests {
    #[test]
    fn swappiness_bounds_are_enforced() {
        assert!(super::set_swappiness(201).is_err());
        assert!(super::set_swappiness(-1).is_err());
    }
}
