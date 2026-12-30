//! Touch report rate.
//!
//! Dash's panel has one rate channel: `/proc/xm_htc_report_rate`, which takes
//! hertz and reads back `report_rate: <hz>`. The panel delivers at most
//! 240 Hz and the node clamps anything above it, so only 120 and 240 are
//! offered. The Xiaomi TouchFeature HAL is not used for the rate here: the
//! node is the same channel the stock ROM drives.

use crate::dash;
use std::io::Read;
use std::path::Path;
use std::sync::Mutex;
use std::time::{Duration, Instant};

/// The rates a Dash profile may ask for.
pub const RATES: [i32; 2] = [120, 240];

/// Serializes every access to the touch driver.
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

/// The rate the node currently holds, in hertz.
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

/// Why 480 Hz is refused: the node would silently clamp it to 240.
pub fn unsupported_480() -> String {
    format!(
        "touch rate 480 Hz is not supported: the panel tops out at {} Hz",
        RATES.iter().max().unwrap_or(&240)
    )
}

/// Apply one rate, verified against the node.
///
/// The node clamps silently, so a readback that differs from the request is
/// an error and not a success: the app must never claim 480 Hz on a panel
/// that cannot deliver it.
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
    // The write and its readback share the lock with every reader: the
    // touch driver crashes on repeated or concurrent access.
    let _guard = NODE
        .lock()
        .map_err(|_| "touch node lock poisoned".to_string())?;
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
    let mut live = read_rate();
    for _ in 0..5 {
        if live == Some(hz) {
            break;
        }
        std::thread::sleep(Duration::from_millis(20));
        live = read_rate();
    }
    if let Ok(mut last) = LAST_RATE.lock() {
        *last = Some((Instant::now(), live));
    }
    if live == Some(hz) {
        Ok(hz)
    } else {
        Err(format!("touch rate: asked {hz}, live {live:?}"))
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn only_the_rates_the_panel_can_deliver_are_accepted() {
        assert!(super::RATES.contains(&240));
        assert!(super::apply(480).is_err());
        assert!(super::apply(0).is_err());
    }

    #[test]
    fn the_unsupported_480_is_named_with_the_real_ceiling() {
        let error = super::apply(480).unwrap_err();
        assert!(error.contains("480 Hz is not supported"));
        assert!(error.contains("240 Hz"));
    }
}
