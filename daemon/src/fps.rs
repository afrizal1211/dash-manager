//! Frame rate and GPU load, read from what the kernel already publishes.
//!
//! MediaTek's FPSGO writes one row per rendering layer into
//! `fpsgo_status`: the layer name, its current and target frame rate, and how
//! the frame is scheduled. The same scheduler exposes a per-process list in
//! `minitop/list` with each process's share. GED publishes GPU loading as
//! `busy idle` percentages.
//!
//! Every file here is read-only. The daemon never writes these nodes.

use crate::dash;
use crate::node;
use std::path::Path;

/// One rendering layer as FPSGO reports it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Layer {
    /// The layer name as the compositor knows it, e.g. `com.game/com.game.MainActivity`.
    pub name: String,
    /// The frame rate the layer is delivering right now.
    pub current_fps: i64,
    /// The frame rate the scheduler aims for, usually the panel rate.
    pub target_fps: i64,
}

/// The frame rate picture at one instant.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Report {
    /// The panel's frame-rate ceiling, when FPSGO states it.
    pub ceiling: Option<i64>,
    /// One entry per rendering layer.
    pub layers: Vec<Layer>,
}

/// Parse the `fpsgo_status` table.
///
/// The first line is a header and the last line may be a `dfps_ceiling:`
/// trailer. Columns are found by name, so an extra or missing column does not
/// shift the values, and a row whose FPS cells are not numbers reads as 0
/// rather than failing the whole read.
pub fn parse_status(text: &str) -> Report {
    let mut report = Report::default();
    let mut columns: Option<Vec<String>> = None;
    for line in text.lines() {
        let line = line.trim_end();
        if line.trim().is_empty() {
            continue;
        }
        if let Some(value) = line.strip_prefix("dfps_ceiling:") {
            report.ceiling = value.trim().parse().ok();
            continue;
        }
        // The kernel pads columns with extra tabs, so the header and the
        // rows only line up when the fields are split on any whitespace.
        let fields: Vec<&str> = line.split_whitespace().collect();
        match &columns {
            None => {
                // The header names the columns this kernel actually prints.
                columns = Some(fields.iter().map(|name| name.to_string()).collect());
            }
            Some(names) => {
                let at = |column: &str| {
                    names
                        .iter()
                        .position(|name| name == column)
                        .and_then(|index| fields.get(index))
                        .copied()
                };
                let Some(name) = at("name").filter(|name| !name.is_empty()) else {
                    continue;
                };
                let parse = |column: &str| {
                    at(column)
                        .filter(|value| !value.is_empty())
                        .and_then(|value| value.parse::<i64>().ok())
                };
                report.layers.push(Layer {
                    name: name.to_string(),
                    current_fps: parse("currentFPS").unwrap_or(0),
                    target_fps: parse("targetFPS").unwrap_or(0),
                });
            }
        }
    }
    report
}

/// Parse `minitop/list`: one `pid percent% src-.. life-..` row per process.
///
/// The list is ordered by load, so the first row is the busiest process.
pub fn parse_minitop(text: &str) -> Vec<(u32, i64)> {
    text.lines()
        .filter_map(|line| {
            let mut fields = line.split_whitespace();
            let pid = fields.next()?.parse().ok()?;
            let percent = fields.next()?.trim_end_matches('%').parse().ok()?;
            Some((pid, percent))
        })
        .collect()
}

/// Parse GED `gpu_utilization` (`busy idle`) into the busy percentage.
///
/// A line that does not hold two numbers is refused: a wrong load number is
/// worse than none.
pub fn parse_utilization(text: &str) -> Option<i64> {
    let mut fields = text.split_whitespace();
    let busy: i64 = fields.next()?.parse().ok()?;
    let idle: i64 = fields.next()?.parse().ok()?;
    if busy < 0 || idle < 0 || busy + idle > 100 {
        return None;
    }
    Some(busy)
}

/// The live frame-rate report, or an error naming the unreadable node.
pub fn report() -> Result<Report, String> {
    let raw = node::read(Path::new(dash::FPSGO_STATUS))?;
    Ok(parse_status(&raw))
}

/// The live per-process share list, busiest first.
pub fn processes() -> Result<Vec<(u32, i64)>, String> {
    let raw = node::read(Path::new(dash::FPSGO_MINITOP))?;
    Ok(parse_minitop(&raw))
}

/// The live GPU busy percentage.
pub fn gpu_utilization() -> Result<i64, String> {
    let raw = node::read(Path::new(dash::GPU_UTILIZATION))?;
    parse_utilization(&raw).ok_or_else(|| format!("{}: not a load pair", dash::GPU_UTILIZATION))
}

/// Whether FPSGO is currently scheduling frames, from its enable switch.
///
/// This is a read of the switch, not a control: the FPSGO card owns writing.
pub fn enabled() -> Option<i64> {
    node::read_number(Path::new(dash::FPSGO_ENABLE)).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    const STATUS: &str = "tid\tbufID\t\tname\t\tcurrentFPS\ttargetFPS\tFPS_margin\tsbe_state\tHWUI\tt_gpu\t\tpolicy\n\
3823\t0xd6900000001\tndroid.systemui\t0\t\t120\t\t0\t\t0\t\t1\t556539\t\t(0,0,1)\n\
12626\t0x7bf900000003\t211.dashmanager\t120\t\t120\t\t0\t\t0\t\t2\t0\t\t(0,0,1)\n\
dfps_ceiling:120\n";

    #[test]
    fn a_status_table_becomes_one_layer_per_row() {
        let report = parse_status(STATUS);
        assert_eq!(report.ceiling, Some(120));
        assert_eq!(report.layers.len(), 2);
        assert_eq!(
            report.layers[0],
            Layer {
                name: "ndroid.systemui".into(),
                current_fps: 0,
                target_fps: 120,
            }
        );
        assert_eq!(report.layers[1].current_fps, 120);
    }

    #[test]
    fn an_empty_table_reports_no_layers() {
        let report = parse_status("tid\tname\n");
        assert_eq!(report, Report::default());
    }

    #[test]
    fn a_row_without_numbers_is_skipped_not_parsed_as_zero() {
        let report = parse_status("tid\tname\tcurrentFPS\ttargetFPS\n1\tgame\tn/a\t120\n");
        assert_eq!(report.layers.len(), 1);
        assert_eq!(report.layers[0].current_fps, 0);
        assert_eq!(report.layers[0].target_fps, 120);
    }

    #[test]
    fn minitop_rows_keep_pid_and_share() {
        let rows = parse_minitop(
            " 32229  76% src-0x 1 life-11 debnc-4/0/0\n 32102  92% src-0x 1 life-1\n",
        );
        assert_eq!(rows, vec![(32229, 76), (32102, 92)]);
    }

    #[test]
    fn a_utilization_pair_is_the_busy_share() {
        assert_eq!(parse_utilization("48 0 52"), Some(48));
        assert_eq!(parse_utilization("0 0 100"), Some(0));
        // Three numbers where the kernel means busy, something, idle: the
        // first is busy and the rest is bookkeeping.
        assert_eq!(parse_utilization("43 0 57"), Some(43));
    }

    #[test]
    fn a_broken_utilization_line_is_refused() {
        assert_eq!(parse_utilization("busy"), None);
        assert_eq!(parse_utilization("80 40"), None);
        assert_eq!(parse_utilization("-1 101"), None);
    }
}
