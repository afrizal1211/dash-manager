//! Charging limits and bypass charging.
//!
//! Two knobs, both verified against the kernel:
//!
//! - a fast-charge current cap (FCC) in the 0..=90 tiers Dash Essential
//!   publishes, where 90 is the full Dash ceiling and 0 releases the ROM's;
//! - bypass charging, which feeds the phone from the charger without pushing
//!   the current through the battery.
//!
//! Bypass is a threshold policy: above the selected level the charge is
//! paused, below it the battery charges again. The policy is deliberately
//! stateless here: every call re-reads the battery level, so no stale timer
//! can leave the phone silently not charging.

use crate::node;
use std::path::{Path, PathBuf};

/// The Dash full-charge ceiling Dash Essential uses, in microamps.
pub const MAX_FCC_UA: i64 = 22_000_000;

/// Bypass thresholds Dash Essential publishes. 0 means "pause now".
pub const BYPASS_THRESHOLDS: [i32; 5] = [0, 20, 40, 80, 90];

/// Fast-charge tiers, as the app's percentage labels.
pub const CHARGE_PROFILES: [i32; 6] = [0, 25, 33, 65, 85, 90];

const BYPASS_PATHS: [&str; 2] = [
    "/sys/class/power_supply/battery/bypass_charging",
    "/sys/class/power_supply/battery/bypass_charge",
];

const FCC_PATHS: [&str; 2] = [
    "/sys/class/power_supply/battery/constant_charge_current",
    "/sys/class/power_supply/bms/constant_charge_current",
];

/// The vendor smart-charging battery level ceiling. 0 clears it, 50..=100
/// stops the charger at that level and resumes when the level drops again.
pub const SOC_LIMIT_PATH: &str = "/sys/class/power_supply/usb/soc_limit";
pub const SOC_LIMIT_OFF: i32 = 0;
pub const SOC_LIMIT_MIN: i32 = 50;
pub const SOC_LIMIT_MAX: i32 = 100;

const CAPACITY_PATH: &str = "/sys/class/power_supply/battery/capacity";

fn first_existing(paths: &[&str]) -> Option<PathBuf> {
    paths.iter().map(PathBuf::from).find(|path| path.exists())
}

/// The FCC node, when the battery driver publishes one.
pub fn fcc_path() -> Option<PathBuf> {
    first_existing(&FCC_PATHS)
}

/// The bypass node, when the kernel supports bypass charging.
///
/// The capability node is honoured when present: a kernel can publish the
/// path and still say it does not support the feature.
pub fn bypass_path() -> Option<PathBuf> {
    let capability = Path::new("/sys/class/power_supply/battery/bypass_charging_supported");
    if let Ok(raw) = node::read(capability)
        && !matches!(raw.as_str(), "1" | "y" | "yes" | "true" | "on")
    {
        return None;
    }
    first_existing(&BYPASS_PATHS)
}

/// The FCC cap one profile tier asks for, or `None` for the released tier.
pub fn profile_fcc_ua(profile: i32) -> Option<i64> {
    match profile {
        25 => Some(6_111_000),
        33 => Some(8_067_000),
        65 => Some(15_889_000),
        85 => Some(20_778_000),
        90 => Some(MAX_FCC_UA),
        _ => None,
    }
}

/// Apply one charging tier. 0 releases the cap back to the full ceiling.
pub fn set_profile(profile: i32) -> Result<i64, String> {
    if !CHARGE_PROFILES.contains(&profile) {
        return Err(format!(
            "charging profile {profile} is not one of {CHARGE_PROFILES:?}"
        ));
    }
    let path = fcc_path().ok_or_else(|| "no charging current node is published".to_string())?;
    let target = profile_fcc_ua(profile).unwrap_or(MAX_FCC_UA);
    let live = node::write(&path, &format!("{target}\n"))?;
    let actual: i64 = live
        .parse()
        .map_err(|_| format!("charging current readback {live:?} is not numeric"))?;
    // A lower readback is the battery or charger tapering, which is normal.
    // A higher one means the cap did not take.
    if actual > target {
        return Err(format!(
            "charging current: asked at most {target} uA, live {actual} uA"
        ));
    }
    Ok(actual)
}

/// The current FCC cap in microamps.
pub fn fcc_ua() -> Result<i64, String> {
    node::read_number(
        &fcc_path().ok_or_else(|| "no charging current node is published".to_string())?,
    )
}

/// Battery current in microamps: positive while charging, negative while
/// draining. The sign convention is the battery driver's.
pub fn current_ua() -> Option<i64> {
    node::read_number(Path::new("/sys/class/power_supply/battery/current_now")).ok()
}

/// Battery terminal voltage in microvolts.
pub fn voltage_uv() -> Option<i64> {
    node::read_number(Path::new("/sys/class/power_supply/battery/voltage_now")).ok()
}

/// Charging state as the battery driver words it (`Charging`, `Discharging`,
/// `Full`, `Not charging`).
pub fn status() -> Option<String> {
    node::read(Path::new("/sys/class/power_supply/battery/status")).ok()
}

/// Battery temperature in tenths of a degree Celsius.
pub fn temperature_tenths() -> Option<i64> {
    node::read_number(Path::new("/sys/class/power_supply/battery/temp")).ok()
}

/// The battery level, 0..=100.
pub fn capacity() -> Result<i32, String> {
    let value = node::read_number(Path::new(CAPACITY_PATH))?;
    i32::try_from(value)
        .ok()
        .filter(|level| (0..=100).contains(level))
        .ok_or_else(|| format!("battery capacity {value} is outside 0..=100"))
}

/// Whether bypass charging is live, or `None` when unsupported.
pub fn bypass_active() -> Option<bool> {
    let path = bypass_path()?;
    let raw = node::read(&path).ok()?;
    Some(matches!(
        raw.to_ascii_lowercase().as_str(),
        "1" | "y" | "yes" | "true" | "on"
    ))
}

/// Whether bypass should be on for this battery level.
///
/// `held` keeps it on until the level drops two points below the threshold,
/// so a level that hovers on the boundary does not flap the charger.
pub fn bypass_target(
    enabled: bool,
    threshold: i32,
    capacity: Option<i32>,
    held: bool,
) -> Result<bool, String> {
    if !BYPASS_THRESHOLDS.contains(&threshold) {
        return Err(format!(
            "bypass threshold {threshold} is not one of {BYPASS_THRESHOLDS:?}"
        ));
    }
    if !enabled {
        return Ok(false);
    }
    if threshold == 0 {
        return Ok(true);
    }
    let level = capacity
        .filter(|value| (0..=100).contains(value))
        .ok_or_else(|| "battery level unavailable for the bypass threshold".to_string())?;
    Ok(if held {
        level > threshold - 2
    } else {
        level >= threshold
    })
}

/// Whether the kernel publishes the charge-limit node.
pub fn charge_limit_supported() -> bool {
    Path::new(SOC_LIMIT_PATH).exists()
}

/// Validate a charge limit: 0 (off) or 50..=100.
pub fn validate_charge_limit(percent: i32) -> Result<(), String> {
    if percent == SOC_LIMIT_OFF || (SOC_LIMIT_MIN..=SOC_LIMIT_MAX).contains(&percent) {
        Ok(())
    } else {
        Err(format!(
            "charge limit must be {SOC_LIMIT_OFF} or {SOC_LIMIT_MIN}..={SOC_LIMIT_MAX}"
        ))
    }
}

/// The live charge limit in percent, 0 when off, or `None` when unsupported.
pub fn charge_limit() -> Option<i32> {
    node::read_number(Path::new(SOC_LIMIT_PATH))
        .ok()
        .and_then(|value| i32::try_from(value).ok())
}

/// Apply a charge limit through the vendor smart-charging vote node.
///
/// The vendor thermal service stops the charger at the limit and restarts it
/// when the level drops or the limit is cleared to 0. The write is verified
/// by readback.
pub fn set_charge_limit(percent: i32) -> Result<i32, String> {
    validate_charge_limit(percent)?;
    if !charge_limit_supported() {
        return Err("no charge limit node is published".to_string());
    }
    let live = node::write(Path::new(SOC_LIMIT_PATH), &format!("{percent}\n"))?;
    let actual: i32 = live
        .parse()
        .map_err(|_| format!("charge limit readback {live:?} is not numeric"))?;
    if actual != percent {
        return Err(format!("charge limit: asked {percent}, live {actual}"));
    }
    Ok(actual)
}

/// Turn bypass charging on or off, verified against the node.
///
/// A repeated write is skipped: the OEM driver restarts its settling interval
/// on every write, even when the value does not change.
pub fn set_bypass(enabled: bool) -> Result<bool, String> {
    let path = bypass_path().ok_or_else(|| "bypass charging is not supported".to_string())?;
    let live = bypass_active();
    if live == Some(enabled) {
        return Ok(enabled);
    }
    let requested = if enabled { "1" } else { "0" };
    let readback = node::write(&path, &format!("{requested}\n"))?;
    let actual = matches!(
        readback.to_ascii_lowercase().as_str(),
        "1" | "y" | "yes" | "true" | "on"
    );
    if actual != enabled {
        return Err(format!(
            "bypass charging: asked {}, live {readback:?}",
            i32::from(enabled)
        ));
    }
    Ok(actual)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_tier_maps_to_a_cap_at_or_below_the_dash_ceiling() {
        assert_eq!(profile_fcc_ua(0), None);
        assert_eq!(profile_fcc_ua(90), Some(MAX_FCC_UA));
        for profile in CHARGE_PROFILES {
            if let Some(ua) = profile_fcc_ua(profile) {
                assert!(ua <= MAX_FCC_UA, "{profile}: {ua}");
            }
        }
        assert!(set_profile(50).unwrap_err().contains("not one of"));
    }

    #[test]
    fn bypass_pauses_at_the_threshold_and_holds_a_two_point_band() {
        // Below the threshold the battery charges.
        assert_eq!(bypass_target(true, 80, Some(79), false), Ok(false));
        // Crossing it pauses immediately.
        assert_eq!(bypass_target(true, 80, Some(80), false), Ok(true));
        // Once held, a one-point dip does not resume charging.
        assert_eq!(bypass_target(true, 80, Some(79), true), Ok(true));
        assert_eq!(bypass_target(true, 80, Some(78), true), Ok(false));
        // Threshold 0 pauses regardless of the level.
        assert_eq!(bypass_target(true, 0, None, false), Ok(true));
        // Disabled always charges.
        assert_eq!(bypass_target(false, 80, Some(100), true), Ok(false));
        // A threshold without a level is refused, not guessed.
        assert!(bypass_target(true, 80, None, false).is_err());
        assert!(bypass_target(true, 50, Some(50), false).is_err());
    }

    #[test]
    fn the_charge_limit_accepts_off_or_50_to_100() {
        assert!(validate_charge_limit(0).is_ok());
        assert!(validate_charge_limit(50).is_ok());
        assert!(validate_charge_limit(80).is_ok());
        assert!(validate_charge_limit(100).is_ok());
        for bad in [-1, 1, 49, 101, 150] {
            assert!(validate_charge_limit(bad).is_err(), "{bad}");
        }
    }
}
