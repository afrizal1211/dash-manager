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
use serde_json::{Value, json};
use std::path::Path;

/// One rendering layer as FPSGO reports it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Layer {
    /// Rendering thread ID, required to associate a layer with a package.
    pub tid: Option<u32>,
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
/// shift the values. Invalid or negative current rates are skipped rather
/// than invented as zero.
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
                let Some(current_fps) = parse("currentFPS").filter(|fps| (0..=1000).contains(fps))
                else {
                    continue;
                };
                report.layers.push(Layer {
                    tid: at("tid")
                        .and_then(|tid| tid.parse::<u32>().ok())
                        .filter(|tid| *tid > 0),
                    name: name.to_string(),
                    current_fps,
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

/// Scheduler diagnostics and a separately attributed foreground reading.
pub fn snapshot(package: Option<&str>) -> Value {
    let report = report();
    let enabled = enabled();
    let measurement = measurement(report.as_ref().ok(), enabled, package, |tid| {
        std::fs::read(format!("/proc/{tid}/cmdline")).ok()
    });
    let report = report.unwrap_or_default();
    json!({
        "measurement": measurement,
        "ceiling": report.ceiling,
        "layers": report.layers.iter().map(|layer| json!({
            "name": layer.name, "fps": layer.current_fps, "targetFps": layer.target_fps,
        })).collect::<Vec<_>>(),
        "processes": processes().unwrap_or_default().into_iter()
            .map(|(pid, percent)| json!({"pid": pid, "percent": percent})).collect::<Vec<_>>(),
        "gpuLoadPercent": gpu_utilization().ok(),
        "fpsgoEnabled": enabled,
    })
}

fn measurement(
    report: Option<&Report>,
    enabled: Option<i64>,
    package: Option<&str>,
    command: impl FnMut(u32) -> Option<Vec<u8>>,
) -> Value {
    let reading = match (report, enabled, package.filter(|p| !p.is_empty())) {
        (_, None, _) | (_, Some(2..), _) | (_, Some(..=-1), _) => Err("state_unavailable"),
        (_, Some(0), _) => Err("disabled"),
        (None, _, _) => Err("node_unavailable"),
        (_, _, None) => Err("foreground_unavailable"),
        (Some(report), _, Some(package)) => attributed_fps(report, package, command),
    };
    let read_at = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .ok()
        .map(|time| time.as_millis().min(u128::from(u64::MAX)) as u64);
    json!({
        "source": "fpsgo_scheduler",
        "status": reading.as_ref().err().copied().unwrap_or("available"),
        "package": package,
        "fps": reading.ok(),
        "readAtUnixMs": read_at,
        "frameTimestampAvailable": false,
    })
}

/// Scheduler FPS for a package whose rendering thread still belongs to it.
/// Truncated kernel names are not identities. Disagreeing matching layers
/// remain unavailable rather than choosing the largest value.
pub fn for_package(package: &str) -> Option<i64> {
    if enabled() != Some(1) {
        return None;
    }
    let report = report().ok()?;
    attributed_fps(&report, package, |tid| {
        std::fs::read(format!("/proc/{tid}/cmdline")).ok()
    })
    .ok()
}

fn attributed_fps(
    report: &Report,
    package: &str,
    mut command: impl FnMut(u32) -> Option<Vec<u8>>,
) -> Result<i64, &'static str> {
    let mut matched = None;
    for layer in &report.layers {
        let Some(raw) = layer.tid.and_then(&mut command) else {
            continue;
        };
        let Ok(name) = std::str::from_utf8(raw.split(|byte| *byte == 0).next().unwrap_or_default())
        else {
            continue;
        };
        if name != package
            && !name
                .strip_prefix(package)
                .is_some_and(|tail| tail.starts_with(':'))
        {
            continue;
        }
        if matched.is_some_and(|fps| fps != layer.current_fps) {
            return Err("ambiguous_layers");
        }
        matched = Some(layer.current_fps);
    }
    matched.ok_or("no_matching_layer")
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
                tid: Some(3823),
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
        assert!(report.layers.is_empty());
    }

    #[test]
    fn recording_requires_thread_identity_and_unambiguous_rates() {
        let report =
            parse_status("tid name currentFPS targetFPS\n1 game 60 120\n2 system 120 120\n");
        let read = |tid| {
            Some(if tid == 1 {
                b"com.game:render\0args".to_vec()
            } else {
                b"com.game2\0".to_vec()
            })
        };
        assert_eq!(attributed_fps(&report, "com.game", read), Ok(60));
        assert_eq!(
            attributed_fps(&report, "com.missing", read),
            Err("no_matching_layer")
        );
        assert_eq!(
            attributed_fps(&report, "com.game", |_| None),
            Err("no_matching_layer")
        );
        let ambiguous =
            parse_status("tid name currentFPS targetFPS\n1 game 60 120\n2 game 90 120\n");
        assert_eq!(
            attributed_fps(&ambiguous, "com.game", |_| Some(b"com.game\0".to_vec())),
            Err("ambiguous_layers")
        );
        let same = parse_status("tid name currentFPS targetFPS\n1 game 60 120\n2 game 60 120\n");
        assert_eq!(
            attributed_fps(&same, "com.game", |_| Some(b"com.game\0".to_vec())),
            Ok(60)
        );
        let invalid = parse_status(
            "tid name currentFPS targetFPS\n1 game -1 120\n2 game bad 120\n3 game 1001 120\n",
        );
        assert!(invalid.layers.is_empty());
    }

    #[test]
    fn foreground_measurement_explains_unavailable_and_scheduler_source() {
        let report =
            parse_status("tid name currentFPS targetFPS\n1 truncated 60 120\n2 system 120 120\n");
        let read = |tid| {
            Some(if tid == 1 {
                b"com.game:render\0".to_vec()
            } else {
                b"com.system\0".to_vec()
            })
        };
        let value = measurement(Some(&report), Some(1), Some("com.game"), read);
        assert_eq!(value["fps"], 60);
        assert_eq!(value["package"], "com.game");
        assert_eq!(value["source"], "fpsgo_scheduler");
        assert_eq!(value["status"], "available");
        assert_eq!(value["frameTimestampAvailable"], false);
        assert!(value["readAtUnixMs"].as_u64().unwrap() > 0);
        for (report, state, package, status) in [
            (Some(&report), Some(0), Some("com.game"), "disabled"),
            (Some(&report), None, Some("com.game"), "state_unavailable"),
            (
                Some(&report),
                Some(2),
                Some("com.game"),
                "state_unavailable",
            ),
            (
                Some(&report),
                Some(-1),
                Some("com.game"),
                "state_unavailable",
            ),
            (None, Some(1), Some("com.game"), "node_unavailable"),
            (Some(&report), Some(1), None, "foreground_unavailable"),
            (Some(&report), Some(1), Some(""), "foreground_unavailable"),
            (
                Some(&report),
                Some(1),
                Some("com.missing"),
                "no_matching_layer",
            ),
        ] {
            let value = measurement(report, state, package, read);
            assert_eq!(value["status"], status);
            assert!(value["fps"].is_null());
        }
        let ambiguous =
            parse_status("tid name currentFPS targetFPS\n1 game 60 120\n3 game 90 120\n");
        assert_eq!(
            measurement(Some(&ambiguous), Some(1), Some("com.game"), |_| Some(
                b"com.game\0".to_vec()
            ))["status"],
            "ambiguous_layers"
        );
        let idle = parse_status("tid name currentFPS targetFPS\n1 game 0 120\n");
        assert_eq!(
            measurement(Some(&idle), Some(1), Some("com.game"), read)["fps"],
            0
        );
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
