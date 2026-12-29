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
