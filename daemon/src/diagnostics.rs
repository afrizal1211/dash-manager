//! Health telemetry and the daemon's own error log.
//!
//! Two different questions live here. The health report is a snapshot of the
//! device *now*: thermals, memory, battery. The log answers *why* a control
//! did not take effect, by keeping the refusals and failures the daemon has
//! already reported to the app, so a user can see them after the error banner
//! is gone.

use crate::charging;
use crate::dash;
use crate::node;
use serde_json::{Value, json};
use std::collections::VecDeque;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

/// The log areas, matching the controls a failure can come from.
pub const AREA_CONTROL: &str = "control";
pub const AREA_TOUCH: &str = "touch";
pub const AREA_DISPLAY: &str = "display";

/// How many entries are kept. Older ones are dropped first.
const CAPACITY: usize = 200;

/// The log file inside the state directory. The log used to live only in
/// memory, so a daemon restart (or a reboot) silently lost every failure the
/// user was about to read.
const LOG_FILE: &str = "diagnostics.json";

/// One recorded failure.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Entry {
    pub area: &'static str,
    pub level: &'static str,
    pub code: &'static str,
    pub message: String,
}

static LOG: Mutex<VecDeque<Entry>> = Mutex::new(VecDeque::new());

/// The log file in the current state directory.
fn log_path() -> PathBuf {
    crate::store::state_dir().join(LOG_FILE)
}

/// Read one stored entry back. The area, level and code are small fixed
/// vocabularies, so an unknown value becomes a static fallback rather than
/// being kept as a leaked string.
fn parse_entry(value: &Value) -> Option<Entry> {
    let field = |key: &str| value.get(key).and_then(Value::as_str);
    Some(Entry {
        area: match field("area")? {
            AREA_CONTROL => AREA_CONTROL,
            AREA_TOUCH => AREA_TOUCH,
            AREA_DISPLAY => AREA_DISPLAY,
            _ => "other",
        },
        level: match field("level")? {
            "error" => "error",
            "warn" => "warn",
            _ => "info",
        },
        code: match field("code")? {
            "request" => "request",
            "persist" => "persist",
            "selftest" => "selftest",
            "thermal.guard" => "thermal.guard",
            "route.vendor" => "route.vendor",
            _ => "other",
        },
        message: field("message")?.to_string(),
    })
}

/// Load the log from `path`, ignoring a missing or corrupt file: a broken
/// log must never stop the daemon from starting.
pub fn load_from(path: &Path) -> VecDeque<Entry> {
    let Ok(raw) = std::fs::read_to_string(path) else {
        return VecDeque::new();
    };
    let Ok(values) = serde_json::from_str::<Vec<Value>>(&raw) else {
        return VecDeque::new();
    };
    let mut loaded: VecDeque<Entry> = values.iter().filter_map(parse_entry).collect();
    while loaded.len() > CAPACITY {
        loaded.pop_front();
    }
    loaded
}

/// Atomically write the log to `path`: temporary file then rename, so a
/// crash never leaves a half-written log.
pub fn save_to(path: &Path, entries: &VecDeque<Entry>) -> Result<(), String> {
    let parent = path
        .parent()
        .ok_or_else(|| format!("{}: no parent directory", path.display()))?;
    std::fs::create_dir_all(parent).map_err(|error| format!("{}: {error}", parent.display()))?;
    let temporary = path.with_extension("json.tmp");
    let payload: Vec<Value> = entries
        .iter()
        .map(|entry| {
            json!({
                "area": entry.area,
                "level": entry.level,
                "code": entry.code,
                "message": entry.message,
            })
        })
        .collect();
    let raw = serde_json::to_string(&payload).map_err(|error| error.to_string())?;
    std::fs::write(&temporary, raw).map_err(|error| format!("{}: {error}", temporary.display()))?;
    std::fs::rename(&temporary, path).map_err(|error| {
        let _ = std::fs::remove_file(&temporary);
        format!("{}: {error}", path.display())
    })
}

/// Persist the current log to its file.
fn persist(entries: &VecDeque<Entry>) {
    let _ = save_to(&log_path(), entries);
}

/// Load a previously persisted log into memory. Called when the daemon starts.
pub fn load() {
    let loaded = load_from(&log_path());
    if let Ok(mut log) = LOG.lock() {
        *log = loaded;
    }
}

/// Record one failure. The oldest entry goes when the log is full.
pub fn record(area: &'static str, level: &'static str, code: &'static str, message: &str) {
    // Keep the message bounded: a log is a diagnostic, not a transcript.
    let message: String = message.chars().take(400).collect();
    let Ok(mut log) = LOG.lock() else {
        return;
    };
    if log.len() == CAPACITY {
        log.pop_front();
    }
    log.push_back(Entry {
        area,
        level,
        code,
        message,
    });
    persist(&log);
}

/// The recorded entries, oldest first.
pub fn entries() -> Vec<Entry> {
    LOG.lock()
        .map(|log| log.iter().cloned().collect())
        .unwrap_or_default()
}

/// Drop every recorded entry.
pub fn clear() {
    if let Ok(mut log) = LOG.lock() {
        log.clear();
        persist(&log);
    }
}

/// The hottest thermal zone, with its name and temperature.
fn hottest_zone() -> (Option<String>, Option<i64>) {
    let mut hottest: Option<(String, i64)> = None;
    let Ok(dir) = std::fs::read_dir("/sys/class/thermal") else {
        return (None, None);
    };
    for entry in dir.flatten() {
        let name = entry.file_name().to_string_lossy().to_string();
        if !name.starts_with("thermal_zone") {
            continue;
        }
        let base = entry.path();
        let Ok(zone_type) = node::read(&base.join("type")) else {
            continue;
        };
        let Ok(millis) = node::read_number(&base.join("temp")) else {
            continue;
        };
        // A sensor that reports a placeholder (apu does, at -274000) is not
        // a temperature and must not win the comparison.
        if !(-40_000..=150_000).contains(&millis) {
            continue;
        }
        if hottest.as_ref().is_none_or(|(_, best)| millis > *best) {
            hottest = Some((zone_type, millis));
        }
    }
    match hottest {
        Some((name, millis)) => (Some(name), Some(millis / 1000)),
        None => (None, None),
    }
}

/// The hottest thermal zone and its temperature in degrees Celsius.
pub fn hottest() -> (Option<String>, Option<i64>) {
    hottest_zone()
}

/// The hottest thermal zone temperature in degrees Celsius.
pub fn hottest_celsius() -> Option<i64> {
    hottest_zone().1
}

/// Memory in kilobytes, from `/proc/meminfo`.
fn memory() -> (Option<i64>, Option<i64>) {
    let Ok(text) = std::fs::read_to_string("/proc/meminfo") else {
        return (None, None);
    };
    let field = |name: &str| -> Option<i64> {
        text.lines()
            .find(|line| line.starts_with(name))
            .and_then(|line| line.split_whitespace().nth(1))
            .and_then(|value| value.parse().ok())
    };
    (field("MemTotal:"), field("MemAvailable:"))
}

/// Every thermal zone with its name, type and temperature in Celsius.
fn zones() -> Vec<Value> {
    let mut zones = Vec::new();
    let Ok(dir) = std::fs::read_dir("/sys/class/thermal") else {
        return zones;
    };
    let mut paths: Vec<_> = dir.flatten().map(|entry| entry.path()).collect();
    paths.sort();
    for base in paths {
        let name = base
            .file_name()
            .unwrap_or_default()
            .to_string_lossy()
            .to_string();
        if !name.starts_with("thermal_zone") {
            continue;
        }
        let zone_type = node::read(&base.join("type")).unwrap_or_default();
        let Some(millis) = node::read_number(&base.join("temp")).ok() else {
            continue;
        };
        if !(-40_000..=150_000).contains(&millis) {
            continue;
        }
        zones.push(json!({
            "name": name,
            "type": zone_type,
            "celsius": millis / 1000,
        }));
    }
    zones
}

/// The health snapshot and the log.
pub fn status() -> Value {
    let (hottest_name, hottest_c) = hottest_zone();
    let (total, available) = memory();
    json!({
        "hottestC": hottest_c,
        "hottestName": hottest_name,
        "memTotalKB": total,
        "memAvailableKB": available,
        "batteryCapacity": charging::capacity().ok(),
        "fccUA": charging::fcc_ua().ok(),
        "kernel": node::read(Path::new("/proc/sys/kernel/osrelease")).ok(),
        "swappiness": crate::memory::swappiness().ok(),
        "touchRate": crate::touch::effective_rate(),
        "zramMB": crate::zram::size_mb().ok(),
        "thermalZones": zones(),
        "log": entries()
            .into_iter()
            .map(|entry| json!({
                "area": entry.area,
                "level": entry.level,
                "code": entry.code,
                "message": entry.message,
            }))
            .collect::<Vec<_>>(),
    })
}

/// The device identity the diagnostics report starts with.
pub fn device() -> Value {
    json!({
        "device": "dash",
        "policies": dash::CPU_POLICIES,
        "cores": dash::CPU_CORES,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The log is process-wide, so the tests that use it run one at a time.
    fn log_guard() -> std::sync::MutexGuard<'static, ()> {
        crate::store::test_lock()
    }

    /// A temp state dir for tests that persist the log.
    fn temp_state(name: &str) -> PathBuf {
        let dir =
            std::env::temp_dir().join(format!("dash-diagnostics-{}-{name}", std::process::id()));
        std::fs::remove_dir_all(&dir).ok();
        std::fs::create_dir_all(&dir).unwrap();
        // SAFETY: log_guard serializes every test that touches the log and
        // the state dir override within this test binary.
        unsafe { std::env::set_var("DASH_MANAGER_STATE_DIR", &dir) };
        dir
    }

    #[test]
    fn a_recorded_failure_is_listed_and_cleared() {
        let _guard = log_guard();
        let dir = temp_state("record");
        clear();
        record(
            AREA_DISPLAY,
            "warn",
            "route.vendor",
            "the vendor display service did not answer",
        );
        let listed = entries();
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].area, AREA_DISPLAY);
        assert_eq!(listed[0].code, "route.vendor");
        clear();
        assert!(entries().is_empty());
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn the_log_survives_a_restart() {
        let _guard = log_guard();
        let dir = temp_state("restart");
        clear();
        record(AREA_CONTROL, "error", "request", "brightness failed");
        record(AREA_TOUCH, "warn", "route.vendor", "touch node busy");
        // Simulate a fresh process: memory is empty, only the file remains.
        if let Ok(mut log) = LOG.lock() {
            log.clear();
        }
        assert!(entries().is_empty());
        load();
        let listed = entries();
        assert_eq!(listed.len(), 2, "{listed:?}");
        assert_eq!(listed[0].message, "brightness failed");
        assert_eq!(listed[1].area, AREA_TOUCH);
        clear();
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn a_corrupt_log_file_loads_as_empty() {
        let _guard = log_guard();
        let dir = temp_state("corrupt");
        std::fs::write(log_path(), "not json").unwrap();
        load();
        assert!(entries().is_empty());
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn the_log_drops_the_oldest_entry_when_full() {
        let _guard = log_guard();
        let dir = temp_state("capacity");
        clear();
        for index in 0..CAPACITY + 5 {
            record(
                AREA_CONTROL,
                "error",
                "request",
                &format!("failure {index}"),
            );
        }
        let listed = entries();
        assert_eq!(listed.len(), CAPACITY);
        assert_eq!(listed[0].message, "failure 5");
        clear();
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn a_long_message_is_bounded() {
        let _guard = log_guard();
        let dir = temp_state("bounded");
        clear();
        record(AREA_CONTROL, "error", "request", &"x".repeat(1000));
        assert_eq!(entries()[0].message.len(), 400);
        clear();
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn the_health_report_has_every_field_the_app_reads() {
        let report = status();
        for key in [
            "hottestC",
            "memTotalKB",
            "memAvailableKB",
            "thermalZones",
            "log",
        ] {
            assert!(report.get(key).is_some(), "missing {key}");
        }
    }
}
