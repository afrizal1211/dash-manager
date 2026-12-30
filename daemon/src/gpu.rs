//! GPU control for the Mali Immortalis-G925 on Dash.
//!
//! Mali publishes a devfreq ladder. MediaTek's GED nodes carry an index into
//! that existing ladder rather than a frequency, so a request is resolved
//! against the ladder the driver publishes. An index the ladder cannot
//! satisfy is an error, because a guessed index moves the floor somewhere
//! unrelated.

use crate::dash;
use crate::node;
use std::path::Path;

/// The GPU ladder in Hz, fastest first.
pub fn ladder_hz() -> Result<Vec<u64>, String> {
    let raw = node::read(Path::new(&format!(
        "{}/available_frequencies",
        dash::GPU_ROOT
    )))?;
    let mut values: Vec<u64> = raw
        .split_whitespace()
        .filter_map(|value| value.parse().ok())
        .collect();
    values.sort_unstable_by(|a, b| b.cmp(a));
    if values.is_empty() {
        return Err("GPU ladder is empty".into());
    }
    Ok(values)
}

/// The ladder index for a floor: the fastest step that still meets the
/// request. A higher index is a slower step, so this is the slowest index
/// whose frequency is at or above `target_hz`.
pub fn index_for_floor(target_hz: u64, ladder: &[u64]) -> Option<usize> {
    ladder.iter().rposition(|step| *step >= target_hz)
}

/// The ladder index for a ceiling: the fastest step that stays at or below
/// the request, which is the lowest such index.
pub fn index_for_ceiling(target_hz: u64, ladder: &[u64]) -> Option<usize> {
    ladder.iter().position(|step| *step <= target_hz)
}

/// Publish a floor and ceiling pair through the GED index nodes.
///
/// The floor is a boost the GPU may not go below, the ceiling the upper
/// bound. Both are written because the vendor service re-publishes each one
/// independently.
pub fn apply_range(min_hz: u64, max_hz: u64) -> Result<(usize, usize), String> {
    if min_hz > max_hz {
        return Err(format!("minimum {min_hz} Hz is above maximum {max_hz} Hz"));
    }
    let ladder = ladder_hz()?;
    let floor = index_for_floor(min_hz, &ladder)
        .ok_or_else(|| format!("the GPU ladder has no step at or above {min_hz} Hz"))?;
    let ceiling = index_for_ceiling(max_hz, &ladder)
        .ok_or_else(|| format!("the GPU ladder has no step at or below {max_hz} Hz"))?;
    node::write(Path::new(dash::GPU_GED_BOOST), &format!("{floor}\n"))?;
    node::write(Path::new(dash::GPU_GED_UPBOUND), &format!("{ceiling}\n"))?;
    Ok((floor, ceiling))
}

/// Release both bounds to the driver's own policy.
pub fn release() -> Result<(), String> {
    node::write(Path::new(dash::GPU_GED_BOOST), "0\n")?;
    node::write(Path::new(dash::GPU_GED_UPBOUND), "0\n")?;
    Ok(())
}

/// The live floor and ceiling as frequency, for readback in the app.
pub fn live() -> Result<(u64, u64), String> {
    let ladder = ladder_hz()?;
    let floor_index = node::read_first_number(Path::new(dash::GPU_GED_BOOST))?.max(0) as usize;
    let ceiling_index = node::read_first_number(Path::new(dash::GPU_GED_UPBOUND))?.max(0) as usize;
    let floor = ladder.get(floor_index).copied().unwrap_or(0);
    let ceiling = ladder.get(ceiling_index).copied().unwrap_or(0);
    Ok((floor, ceiling))
}

/// The GPU governor the Mali devfreq driver publishes, with its choices.
pub fn governor() -> Result<(Vec<String>, String), String> {
    let root = Path::new(dash::GPU_ROOT);
    let active = node::read(&root.join("governor"))?;
    let choices = node::read(&root.join("available_governors"))?
        .split_whitespace()
        .map(str::to_owned)
        .collect();
    Ok((choices, active))
}

/// Set the GPU devfreq governor, if the driver publishes it.
pub fn set_governor(name: &str) -> Result<String, String> {
    let (choices, _) = governor()?;
    if !choices.iter().any(|known| known == name) {
        return Err(format!("the GPU does not offer the {name} governor"));
    }
    node::write(
        &Path::new(dash::GPU_ROOT).join("governor"),
        &format!("{name}\n"),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ladder() -> Vec<u64> {
        vec![1_612_000_000, 1_300_000_000, 988_000_000, 936_000_000]
    }

    #[test]
    fn a_floor_resolves_to_the_step_at_or_above_it() {
        let ladder = ladder();
        assert_eq!(index_for_floor(1_612_000_000, &ladder), Some(0));
        assert_eq!(index_for_floor(1_300_000_000, &ladder), Some(1));
        assert_eq!(index_for_floor(1_000_000_000, &ladder), Some(1));
        assert_eq!(index_for_floor(1_500_000_000, &ladder), Some(0));
        // Below the slowest step every step satisfies the floor: the slowest
        // one is the tightest answer.
        assert_eq!(index_for_floor(500_000_000, &ladder), Some(3));
    }

    #[test]
    fn a_ceiling_resolves_to_the_step_at_or_below_it() {
        let ladder = ladder();
        assert_eq!(index_for_ceiling(1_612_000_000, &ladder), Some(0));
        assert_eq!(index_for_ceiling(1_500_000_000, &ladder), Some(1));
        assert_eq!(index_for_ceiling(1_000_000_000, &ladder), Some(2));
        assert_eq!(index_for_ceiling(1_700_000_000, &ladder), Some(0));
        assert_eq!(index_for_ceiling(500_000_000, &ladder), None);
    }

    #[test]
    fn an_inverted_window_is_refused() {
        let error = apply_range(1_612_000_000, 936_000_000).unwrap_err();
        assert!(error.contains("above maximum"), "{error}");
    }
}
