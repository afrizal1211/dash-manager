//! Touch report rate.
//!
//! Dash's panel reports at 120 or 240 Hz through `/proc/xm_htc_report_rate`
//! (reads back `report_rate: <hz>`). 1000 Hz is an output mode, not a panel
//! rate: the panel is held at 240 Hz and `touch_resampler` interpolates each
//! finger to a 1 ms event stream on the same input device. The Xiaomi
//! TouchFeature HAL is used for that 1000 Hz output mode, and its profile is
//! put back to the native one when the mode is released.

use crate::dash;
use crate::touch_resampler;
use crate::vendor_binder;
use std::io::Read;
use std::path::Path;
use std::sync::Mutex;
use std::time::{Duration, Instant};

/// The rates a Dash profile may ask for.
pub const RATES: [i32; 3] = [120, 240, 1000];

/// One TouchFeature HAL write: (mode, value, required).
type HalStep = (i32, i32, bool);

/// The HAL sequence for the native panel rate (profile 0 in the vendor
/// TouchFeature API).
const HAL_NATIVE_STEPS: [HalStep; 13] = [
    (10001, 0, false),
    (10002, 0, false),
    (10003, 0, false),
    (10004, 0, false),
    (202, 0, true),
    (0, 0, true),
    (1, 0, true),
    (2, 3, false),
    (3, 2, false),
    (4, 2, false),
    (5, 2, false),
    (6, 2, false),
    (7, 0, false),
];

/// The HAL sequence for the 240 Hz panel class (profile 2 in the vendor
/// TouchFeature API). Super report is last so the game-mode write cannot
/// return the report pipeline to the 240 Hz base path.
const HAL_240_STEPS: [HalStep; 13] = [
    (10001, 0, false),
    (10002, 0, false),
    (10003, 0, false),
    (10004, 0, false),
    (0, 1, true),
    (1, 1, true),
    (2, 4, false),
    (3, 4, false),
    (4, 4, false),
    (5, 4, false),
    (6, 0, false),
    (7, 0, false),
    (202, 1, true),
];

/// Serializes every access to the touch driver, the HAL and the 1000 Hz
/// worker.
///
/// `/proc/xm_htc_report_rate` is not safe to open twice in a row from this
/// process: it has been seen to crash the process on the second read (and on
/// concurrent reads from several threads), while a single read is fine. The
/// app refreshes every endpoint in parallel, so all touch reads and writes
/// are held under one lock, and a rate is reused for a moment so a burst of
/// requests opens the node once.
static NODE: Mutex<()> = Mutex::new(());
static LAST_RATE: Mutex<Option<(Instant, Option<i32>)>> = Mutex::new(None);
const RATE_TTL: Duration = Duration::from_secs(2);

/// One read of the rate node, with the label stripped.
///
/// The node answers `report_rate: 120`, so only the number after the label is
/// used, and a partial line is reported as unknown rather than 0.
///
/// The driver ignores the requested count and writes its whole line, so every
/// read is one call into a fixed buffer large enough for any answer. A growing
/// buffer (`read_to_string`) asks for fewer bytes on its second read and the
/// driver overruns it, which crashes the process. An empty answer happens
/// (mostly right after boot), so it is retried a few times.
fn read_rate() -> Option<i32> {
    for _ in 0..3 {
        let Some(value) = read_rate_once() else {
            continue;
        };
        return Some(value);
    }
    None
}

/// One attempt at the rate read.
fn read_rate_once() -> Option<i32> {
    let mut file = std::fs::File::open(dash::TOUCH_REPORT_RATE).ok()?;
    let mut buffer = [0u8; 256];
    let got = file.read(&mut buffer).ok()?;
    let raw = std::str::from_utf8(&buffer[..got]).ok()?.trim();
    raw.rsplit(':')
        .next()?
        .trim()
        .parse::<i32>()
        .ok()
        .filter(|hz| (60..=1000).contains(hz))
}

/// The panel's rate from the rate node, in hertz.
///
/// While the 1000 Hz output mode is on this is the panel rate (240), not the
/// output rate; `touch_resampler::ready_hz()` tells whether the output mode is
/// attached.
pub fn rate() -> Option<i32> {
    let _guard = NODE.lock().ok()?;
    let mut last = LAST_RATE.lock().ok()?;
    if let Some((at, value)) = *last
        && at.elapsed() < RATE_TTL
    {
        return value;
    }
    let value = read_rate();
    *last = Some((Instant::now(), value));
    value
}

/// The rate the user ends up with, in hertz.
///
/// 1000 while the resampler is attached, otherwise the panel's own rate.
pub fn effective_rate() -> Option<i32> {
    if touch_resampler::ready_hz() == touch_resampler::OUTPUT_HZ {
        Some(touch_resampler::OUTPUT_HZ)
    } else {
        rate()
    }
}

/// Whether the touch boost switch is on.
pub fn boost() -> Option<bool> {
    // The boost switch lives in the same driver as the rate node, so it is
    // read under the same lock.
    let _guard = NODE.lock().ok()?;
    let mut file = std::fs::File::open(dash::TOUCH_BOOST_ENABLE).ok()?;
    let mut buffer = [0u8; 256];
    let got = file.read(&mut buffer).ok()?;
    let raw = std::str::from_utf8(&buffer[..got]).ok()?.trim();
    raw.parse::<i64>().ok().map(|value| value != 0)
}

/// Whether this device publishes a touch rate node.
pub fn supported() -> bool {
    Path::new(dash::TOUCH_REPORT_RATE).exists()
}

/// Why 480 Hz is refused: the panel would silently clamp it to 240.
pub fn unsupported_480() -> String {
    format!(
        "touch rate 480 Hz is not supported: the panel tops out at {} Hz",
        touch_resampler::PANEL_HZ
    )
}

/// Enable the touch boost switch, the same one the stock stack sets for the
/// 1000 Hz output mode.
fn enable_touch_boost() {
    if let Ok(mut file) = std::fs::OpenOptions::new()
        .write(true)
        .open(dash::TOUCH_BOOST_ENABLE)
    {
        let _ = std::io::Write::write_all(&mut file, b"1\n");
    }
}

/// Write one rate to the panel node at `path` and verify by readback.
///
/// The node clamps silently, so a readback that differs from the request is
/// an error and not a success.
fn apply_panel_rate(path: &Path, hz: i32, read: impl Fn() -> Option<i32>) -> Result<(), String> {
    // Write directly instead of through node::write: its readback uses
    // fs::read_to_string, whose first read goes into a 32-byte stack probe,
    // while the driver ignores the requested count and copies its whole
    // 64-byte line into the buffer, smashing the stack and killing the
    // daemon. The readback below uses a fixed 256-byte buffer.
    std::fs::OpenOptions::new()
        .write(true)
        .open(path)
        .and_then(|mut file| std::io::Write::write_all(&mut file, format!("{hz}\n").as_bytes()))
        .map_err(|error| format!("{}: {error}", path.display()))?;
    // The output is produced per read, so a read that lands during the
    // change can be partial. The rate is read a few times instead of being
    // judged on the first read.
    let mut live = read();
    for _ in 0..5 {
        if live == Some(hz) {
            break;
        }
        std::thread::sleep(Duration::from_millis(20));
        live = read();
    }
    if live == Some(hz) {
        Ok(())
    } else {
        Err(format!("touch rate: asked {hz}, live {live:?}"))
    }
}

/// Apply one TouchFeature HAL sequence.
fn apply_hal_steps(steps: &[HalStep]) -> Result<(), String> {
    let mut failed = Vec::new();
    for (mode, value, required) in steps {
        if !vendor_binder::set_touch_mode(0, *mode, *value) && *required {
            failed.push(*mode);
        }
    }
    if failed.is_empty() {
        Ok(())
    } else {
        Err(format!("touch HAL rejected required modes {failed:?}"))
    }
}

/// Put the vendor touch HAL back to its native profile.
fn restore_hal() {
    if let Err(error) = apply_hal_steps(&HAL_NATIVE_STEPS) {
        eprintln!("dashd: touch HAL restore: {error}");
    }
}

/// Apply one rate.
///
/// 120 and 240 write the panel node directly; if the 1000 Hz output mode was
/// on it is stopped and the vendor HAL is put back to its native profile.
/// 1000 holds the panel at 240 Hz, applies the 240 Hz HAL profile, attaches
/// the resampler and enables touch boost.
pub fn apply(hz: i32) -> Result<i32, String> {
    // A rate the panel cannot deliver is refused with its own name instead of
    // a generic list, because 480 Hz is the one people ask for and the node
    // would silently clamp it to 240.
    if hz == 480 {
        return Err(unsupported_480());
    }
    if !RATES.contains(&hz) {
        return Err(format!("touch rate {hz} is not one of {RATES:?}"));
    }
    let path = Path::new(dash::TOUCH_REPORT_RATE);
    if !path.exists() {
        return Err("no touch report rate node is published".into());
    }
    // The write, its readback and the 1000 Hz switch share the lock with
    // every reader: the touch driver crashes on repeated or concurrent access.
    let _guard = NODE
        .lock()
        .map_err(|_| "touch node lock poisoned".to_string())?;
    // Stop the 1000 Hz output before the panel pipeline is reconfigured.
    let resampled = touch_resampler::target_hz() != 0;
    if resampled {
        touch_resampler::set_target_hz(0)?;
    }
    let output = hz == touch_resampler::OUTPUT_HZ;
    // Leaving the 1000 Hz output: put the vendor HAL back first, because the
    // native HAL profile writes the panel rate (120 Hz) itself.
    if resampled && !output {
        restore_hal();
    }
    let panel_hz = if output {
        touch_resampler::PANEL_HZ
    } else {
        hz
    };
    let applied = apply_panel_rate(path, panel_hz, read_rate);
    if let Ok(mut last) = LAST_RATE.lock() {
        *last = Some((Instant::now(), read_rate()));
    }
    applied?;
    if output {
        apply_hal_steps(&HAL_240_STEPS)?;
        if let Err(error) = touch_resampler::set_target_hz(touch_resampler::OUTPUT_HZ) {
            restore_hal();
            return Err(error);
        }
        enable_touch_boost();
    }
    Ok(hz)
}

#[cfg(test)]
mod tests {
    #[test]
    fn only_the_rates_the_panel_can_deliver_are_accepted() {
        assert!(super::RATES.contains(&120));
        assert!(super::RATES.contains(&240));
        assert!(super::RATES.contains(&1000));
        assert!(super::apply(480).is_err());
        assert!(super::apply(0).is_err());
    }

    #[test]
    fn the_unsupported_480_is_named_with_the_real_ceiling() {
        let error = super::apply(480).unwrap_err();
        assert!(error.contains("480 Hz is not supported"));
        assert!(error.contains("240 Hz"));
    }

    #[test]
    fn the_hal_240_profile_ends_with_super_report() {
        assert_eq!(super::HAL_240_STEPS.last(), Some(&(202, 1, true)));
        // Native profile resets super report before the game mode.
        let native = super::HAL_NATIVE_STEPS;
        let super_report = native.iter().position(|step| step.0 == 202).unwrap();
        let game_mode = native.iter().position(|step| step.0 == 0).unwrap();
        assert!(super_report < game_mode);
        assert!(native[native.len() - 1].0 == 7);
        assert_eq!(native[native.len() - 1], (7, 0, false));
    }

    #[test]
    fn the_panel_rate_is_verified_against_readback() {
        let dir = std::env::temp_dir().join(format!("dash-touch-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("report_rate");
        std::fs::write(&path, "").unwrap();
        let ok = super::apply_panel_rate(&path, 240, || Some(240));
        assert!(ok.is_ok(), "{ok:?}");
        assert_eq!(std::fs::read_to_string(&path).unwrap(), "240\n");
        // A clamped readback (the panel tops out at 240) is an error, not a
        // success.
        let clamped = super::apply_panel_rate(&path, 480, || Some(240));
        assert_eq!(
            clamped.unwrap_err(),
            "touch rate: asked 480, live Some(240)"
        );
        let _ = std::fs::remove_dir_all(&dir);
    }
}
