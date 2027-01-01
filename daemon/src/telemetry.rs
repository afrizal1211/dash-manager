//! A one-shot hardware snapshot for the in-app monitors and the overlay.
//!
//! Everything here is read-only and comes from files the kernel already
//! publishes: cpufreq and devfreq nodes, `/proc/meminfo`, `/proc/stat`,
//! `/proc/loadavg`, the charger's power supply and the thermal zones. Nothing
//! is written, so this module can never change device state.
//!
//! A missing node is reported as `null` for that metric, never as a made-up
//! number: the UI has to be able to tell "0%" from "not supported".

use crate::dash;
use crate::diagnostics;
use crate::node;
use serde_json::{Value, json};
use std::path::Path;

/// One `cpu` line of `/proc/stat`, split into busy and total jiffies.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct CpuTimes {
    /// Time spent doing work: user, nice, system, irq, softirq, steal.
    pub busy: u64,
    /// Every field but idle and iowait.
    pub total: u64,
}

/// Parse `/proc/stat` into one entry per CPU, index 0 being the aggregate
/// `cpu` line and index n the `cpuN` line.
///
/// Fields are `user nice system idle iowait irq softirq steal guest
/// guest_nice`; guest time is already counted in user and nice, so it is
/// ignored rather than double counted.
pub fn parse_cpu_times(text: &str) -> Vec<CpuTimes> {
    let mut rows = Vec::new();
    for line in text.lines() {
        let mut fields = line.split_whitespace();
        let Some(label) = fields.next() else { continue };
        if !label.starts_with("cpu") {
            continue;
        }
        let values: Vec<u64> = fields.filter_map(|field| field.parse().ok()).collect();
        if values.len() < 4 {
            continue;
        }
        let total: u64 = values.iter().take(8).sum();
        let idle = values[3] + values.get(4).copied().unwrap_or(0);
        rows.push(CpuTimes {
            busy: total.saturating_sub(idle),
            total,
        });
    }
    rows
}

/// Busy percentage between two samples, or `None` when no time passed.
pub fn busy_percent(before: CpuTimes, after: CpuTimes) -> Option<i64> {
    let total = after.total.checked_sub(before.total)?;
    if total == 0 {
        return None;
    }
    let busy = after.busy.saturating_sub(before.busy);
    Some(((busy as u128 * 100) / total as u128) as i64)
}

/// Used RAM as a percentage of the total, or `None` without a total.
pub fn memory_percent(total_kb: i64, available_kb: i64) -> Option<i64> {
    if total_kb <= 0 {
        return None;
    }
    let used = total_kb.saturating_sub(available_kb).max(0);
    Some((used as u128 * 100 / total_kb as u128) as i64)
}

fn read_i64(path: &Path) -> Option<i64> {
    node::read_number(path).ok()
}

/// The memory counters the monitors show, in kilobytes.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct MemInfo {
    pub total_kb: Option<i64>,
    pub available_kb: Option<i64>,
    pub swap_total_kb: Option<i64>,
    pub swap_free_kb: Option<i64>,
}

/// Parse the `/proc/meminfo` fields the snapshot reports; a missing field
/// stays `None` so the UI can hide that number instead of inventing it.
pub fn parse_meminfo(text: &str) -> MemInfo {
    let field = |name: &str| {
        text.lines()
            .find(|line| line.starts_with(name))
            .and_then(|line| line.split_whitespace().nth(1))
            .and_then(|value| value.parse::<i64>().ok())
    };
    MemInfo {
        total_kb: field("MemTotal:"),
        available_kb: field("MemAvailable:"),
        swap_total_kb: field("SwapTotal:"),
        swap_free_kb: field("SwapFree:"),
    }
}

fn meminfo() -> MemInfo {
    match node::read(Path::new("/proc/meminfo")) {
        Ok(raw) => parse_meminfo(&raw),
        Err(_) => MemInfo::default(),
    }
}

/// Battery power in milliwatts from current and voltage: µA × µV, scaled.
///
/// The sign is the battery driver's: positive while charging, negative
/// while draining, and the overlay shows that sign instead of hiding it.
pub fn battery_power_mw(current_ua: i64, voltage_uv: i64) -> i64 {
    ((current_ua as i128 * voltage_uv as i128) / 1_000_000_000) as i64
}

fn loadavg() -> (Option<f64>, Option<i64>) {
    let Ok(raw) = node::read(Path::new("/proc/loadavg")) else {
        return (None, None);
    };
    let mut fields = raw.split_whitespace();
    let one = fields.next().and_then(|field| field.parse::<f64>().ok());
    let threads = raw
        .split_whitespace()
        .nth(3)
        .and_then(|pair| pair.split('/').nth(1))
        .and_then(|count| count.parse::<i64>().ok());
    (one, threads)
}

/// The current frequency of one cpufreq policy in kHz.
fn policy_freq(policy: i32) -> Option<i64> {
    read_i64(&dash::policy_dir(policy).join("scaling_cur_freq"))
}

/// The current CPU busy percentage.
///
/// `/proc/stat` only accumulates, so a percentage needs two samples. This
/// one takes both a tenth of a second apart, which is short enough that a
/// caller polling once a second does not notice.
pub fn cpu_busy_percent() -> Option<i64> {
    let first = parse_cpu_times(&node::read(Path::new("/proc/stat")).ok()?)
        .first()
        .copied()?;
    std::thread::sleep(std::time::Duration::from_millis(100));
    let second = parse_cpu_times(&node::read(Path::new("/proc/stat")).ok()?)
        .first()
        .copied()?;
    busy_percent(first, second)
}

/// The live hardware snapshot: every metric the UI can honestly show.
pub fn snapshot() -> Value {
    let memory = meminfo();
    let (load1, threads) = loadavg();
    let temps = diagnostics::temps();
    let gpu_utilization = node::read(Path::new(dash::GPU_UTILIZATION))
        .ok()
        .and_then(|raw| crate::fps::parse_utilization(&raw));
    let battery_current_ua = crate::charging::current_ua();
    let battery_voltage_uv = crate::charging::voltage_uv();

    json!({
        "cpuPercent": cpu_busy_percent(),
        "cpuTempC": temps.cpu_c,
        "gpuTempC": temps.gpu_c,
        "npuTempC": temps.npu_c,
        "socTempC": temps.soc_c,
        "load1": load1,
        "threads": threads,
        "clusters": dash::CPU_POLICIES
            .iter()
            .map(|policy| json!({
                "policy": policy,
                "curKHz": policy_freq(*policy),
            }))
            .collect::<Vec<Value>>(),
        "gpuHz": read_i64(&Path::new(dash::GPU_ROOT).join("cur_freq")),
        "gpuLoadPercent": gpu_utilization,
        "memTotalKB": memory.total_kb,
        "memAvailableKB": memory.available_kb,
        "ramUsedKB": match (memory.total_kb, memory.available_kb) {
            (Some(total), Some(available)) => Some(total.saturating_sub(available).max(0)),
            _ => None,
        },
        "memUsedPercent": match (memory.total_kb, memory.available_kb) {
            (Some(total), Some(available)) => memory_percent(total, available),
            _ => None,
        },
        "swapTotalKB": memory.swap_total_kb,
        "swapFreeKB": memory.swap_free_kb,
        "swapUsedKB": match (memory.swap_total_kb, memory.swap_free_kb) {
            (Some(total), Some(free)) => Some(total.saturating_sub(free).max(0)),
            _ => None,
        },
        "swapUsedPercent": match (memory.swap_total_kb, memory.swap_free_kb) {
            (Some(total), Some(free)) => memory_percent(total, free),
            _ => None,
        },
        "zramMB": crate::zram::size_mb().ok(),
        "batteryPercent": crate::charging::capacity().ok(),
        "batteryTempC": crate::charging::temperature_tenths().map(|tenths| tenths as f64 / 10.0),
        "batteryCurrentUA": battery_current_ua,
        "batteryVoltageUV": battery_voltage_uv,
        "batteryPowerMW": match (battery_current_ua, battery_voltage_uv) {
            (Some(current), Some(voltage)) => Some(battery_power_mw(current, voltage)),
            _ => None,
        },
        "batteryStatus": crate::charging::status(),
        "hottestC": temps.hottest_c,
        "hottestName": temps.hottest_name,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cpu_lines_become_busy_and_total() {
        let rows =
            parse_cpu_times("cpu  100 0 100 800 0 0 0 0 0 0\ncpu0 50 0 50 400 0 0 0 0 0 0\n");
        assert_eq!(rows.len(), 2);
        assert_eq!(
            rows[0],
            CpuTimes {
                busy: 200,
                total: 1000
            }
        );
        assert_eq!(rows[1].total, 500);
    }

    #[test]
    fn guest_time_is_not_counted_twice() {
        // user already includes guest, so the total ignores the last two.
        let rows = parse_cpu_times("cpu  10 0 10 80 0 0 0 0 40 0\n");
        assert_eq!(rows[0].total, 100);
        assert_eq!(rows[0].busy, 20);
    }

    #[test]
    fn a_busy_share_needs_two_samples() {
        let before = CpuTimes {
            busy: 100,
            total: 200,
        };
        let after = CpuTimes {
            busy: 150,
            total: 300,
        };
        // 50 busy of 100 elapsed jiffies.
        assert_eq!(busy_percent(before, after), Some(50));
        assert_eq!(busy_percent(before, before), None);
    }

    #[test]
    fn memory_share_is_used_over_total() {
        assert_eq!(memory_percent(1000, 250), Some(75));
        assert_eq!(memory_percent(0, 0), None);
        // Available above total is nonsense, so used never goes negative.
        assert_eq!(memory_percent(1000, 1200), Some(0));
    }

    #[test]
    fn meminfo_fields_become_memory_and_swap() {
        let info = parse_meminfo(
            "MemTotal:       11076424 kB\nMemAvailable:    3089252 kB\n\
             SwapTotal:      12582908 kB\nSwapFree:        8766724 kB\n",
        );
        assert_eq!(info.total_kb, Some(11_076_424));
        assert_eq!(info.available_kb, Some(3_089_252));
        assert_eq!(info.swap_total_kb, Some(12_582_908));
        assert_eq!(info.swap_free_kb, Some(8_766_724));
        // A kernel without swap fields reports absence, not zero.
        assert_eq!(parse_meminfo("MemTotal: 100 kB\n").swap_total_kb, None);
    }

    #[test]
    fn battery_power_keeps_the_driver_sign() {
        // Discharging at 137 mA on a 4.463 V pack is about -611 mW.
        assert_eq!(battery_power_mw(-137_000, 4_463_000), -611);
        assert_eq!(battery_power_mw(500_000, 4_200_000), 2100);
        assert_eq!(battery_power_mw(0, 4_200_000), 0);
    }
}
