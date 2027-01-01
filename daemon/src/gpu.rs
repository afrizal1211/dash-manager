//! GPU control for the Mali Immortalis-G925 on Dash.
//!
//! Two ladders describe the same GPU. The Mali devfreq driver publishes the
//! frequencies it may pick, and MediaTek's `gpufreqv2` publishes the operating
//! points (with voltage) that its GED index nodes address. The two do not have
//! the same length: `gpufreqv2` repeats an operating point per binning segment,
//! so an index is only meaningful against the `gpufreqv2` table. A request is
//! therefore resolved against that table, and an index it cannot satisfy is an
//! error rather than a guess that moves the floor somewhere unrelated.

use crate::dash;
use crate::node;
use std::path::Path;

/// The selected physical GPU OPP in Hz, not GED's DCS-scaled virtual frequency.
///
/// Dash's generic devfreq `cur_freq` can retain an old value (for example
/// 910 MHz). GED marks the real OPP in its residency table. This is the last
/// selected OPP, not a measurement of a powered-off clock. Missing telemetry
/// stays unavailable instead of falling back to the stale devfreq value.
pub fn current_hz() -> Option<i64> {
    node::read(Path::new(dash::GPU_OPP_LOGS))
        .ok()
        .and_then(|raw| parse_current_hz(&raw))
}

fn parse_current_hz(raw: &str) -> Option<i64> {
    if !raw
        .lines()
        .any(|line| line.split_whitespace().eq(["GPU", "Freq(MHz)", "Time(ms)"]))
    {
        return None;
    }
    let mut marked = raw
        .lines()
        .filter_map(|line| line.trim_start().strip_prefix('*'));
    let row = marked.next()?;
    if marked.next().is_some() {
        return None;
    }
    let mut fields = row.split_whitespace();
    let mhz = fields.next()?.parse::<i64>().ok()?;
    fields.next()?.parse::<u64>().ok()?;
    if mhz <= 0 || fields.next().is_some() {
        return None;
    }
    mhz.checked_mul(1_000_000)
}

/// The GPU ladder in Hz, fastest first, as the GED index nodes address it.
pub fn ladder_hz() -> Result<Vec<u64>, String> {
    let raw = node::read(Path::new(dash::GPU_OPP_LADDER))?;
    let mut values: Vec<u64> = Vec::new();
    for line in raw.lines() {
        // Each row reads `[00] freq: 1612000, volt: 83750, ...`, in kHz.
        let Some((_, rest)) = line.split_once("freq:") else {
            continue;
        };
        let khz = rest
            .split(|character: char| !character.is_ascii_digit())
            .find(|value| !value.is_empty())
            .and_then(|value| value.parse::<u64>().ok());
        if let Some(khz) = khz {
            values.push(khz * 1000);
        }
    }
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
    node::write(Path::new(dash::GPU_GED_BOOST), &(floor.to_string() + "\n"))?;
    node::write(
        Path::new(dash::GPU_GED_UPBOUND),
        &(ceiling.to_string() + "\n"),
    )?;
    Ok((floor, ceiling))
}

/// Release both bounds to the driver's own policy.
pub fn release() -> Result<(), String> {
    node::write(Path::new(dash::GPU_GED_BOOST), "0\n")?;
    node::write(Path::new(dash::GPU_GED_UPBOUND), "0\n")?;
    Ok(())
}

/// The live floor and ceiling as frequency, for readback in the app.
///
/// GED writes 0 for "no bound", which is the widest end of the ladder on that
/// side, not the fastest step. An index past the table is also reported as
/// "no bound" instead of failing the whole read.
pub fn live() -> Result<(u64, u64), String> {
    let ladder = ladder_hz()?;
    let slowest = ladder.last().copied().unwrap_or(0);
    let fastest = ladder.first().copied().unwrap_or(0);
    let floor_index = node::read_first_number(Path::new(dash::GPU_GED_BOOST))?.max(0) as usize;
    let ceiling_index = node::read_first_number(Path::new(dash::GPU_GED_UPBOUND))?.max(0) as usize;
    let floor = match floor_index {
        0 => slowest,
        index => ladder.get(index).copied().unwrap_or(slowest),
    };
    let ceiling = match ceiling_index {
        0 => fastest,
        index => ladder.get(index).copied().unwrap_or(fastest),
    };
    Ok((floor.min(ceiling), ceiling))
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
        &(name.to_string() + "\n"),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_starred_real_opp_is_reported_in_hertz() {
        // Captured table format from Dash. Residency time is not frequency.
        let raw =
            "Last TS: 1798843454329\nGPU Freq(MHz)  Time(ms)\n 1612 1\n 910 53968\n* 338 4104547\n";
        assert_eq!(parse_current_hz(raw), Some(338_000_000));
        assert_eq!(
            parse_current_hz(&raw.replace("* 338 4104547", "*1352 24")),
            Some(1_352_000_000)
        );
    }

    #[test]
    fn missing_or_malformed_opp_telemetry_stays_unavailable() {
        let header = "GPU Freq(MHz)  Time(ms)\n";
        for row in [
            "",
            "338 10",
            "*",
            "*0 10",
            "*-1 10",
            "*abc 10",
            "*338",
            "*338 abc",
            "*338 10 extra",
            "*338 1\n*910 2",
            "*9223372036854775807 1",
        ] {
            assert_eq!(parse_current_hz(&format!("{header}{row}")), None, "{row}");
        }
        assert_eq!(parse_current_hz("Not Supported.\n"), None);
        assert_eq!(parse_current_hz("GPU Freq(kHz) Time(ms)\n*338000 1"), None);
    }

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
    fn the_ged_ladder_is_parsed_from_the_opp_table_rows() {
        let raw = "[00] freq: 1612000, volt:  83750, vsram:  83750\n\
[01] freq: 1612000, volt:  83750, vsram:  83750\n\
[02] freq:  338000, volt:  49375, vsram:  75000\n";
        let values: Vec<u64> = raw
            .lines()
            .filter_map(|line| line.split_once("freq:"))
            .filter_map(|(_, rest)| {
                rest.split(|character: char| !character.is_ascii_digit())
                    .find(|value| !value.is_empty())
                    .and_then(|value| value.parse::<u64>().ok())
            })
            .map(|khz| khz * 1000)
            .collect();
        assert_eq!(values, vec![1_612_000_000, 1_612_000_000, 338_000_000]);
    }

    #[test]
    fn a_zero_ged_index_is_the_widest_end_of_the_ladder() {
        // The live read treats 0 as "no bound": slowest floor, fastest ceiling.
        let ladder = ladder();
        let floor_index = 0usize;
        let ceiling_index = 0usize;
        let floor = if floor_index == 0 {
            ladder[ladder.len() - 1]
        } else {
            ladder[floor_index]
        };
        let ceiling = if ceiling_index == 0 {
            ladder[0]
        } else {
            ladder[ceiling_index]
        };
        assert_eq!(floor, 936_000_000);
        assert_eq!(ceiling, 1_612_000_000);
    }

    #[test]
    fn an_inverted_window_is_refused() {
        let error = apply_range(1_612_000_000, 936_000_000).unwrap_err();
        assert!(error.contains("above maximum"), "{error}");
    }
}
