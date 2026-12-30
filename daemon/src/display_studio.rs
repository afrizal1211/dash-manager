//! Display Studio: colour mode, white balance, feature toggles, calibration.
//!
//! Every control here is a `(case, mode, cookie)` transaction to Xiaomi's
//! `IDisplayFeature` HAL. The cases are the ones Dash Essential drives on
//! this panel:
//!
//! | case | meaning                         | cookie |
//! |------|---------------------------------|--------|
//! | 2    | colour mode                     | 255    |
//! | 23   | colour temperature              | 255    |
//! | 12   | sunlight readability            | 255    |
//! | 57   | silky rendering                 | 255    |
//! | 27   | video enhancement               | 255    |
//! | 44   | Dolby Vision                    | 255    |
//! | 26   | expert calibration (mode=channel) | gamut/channel |
//!
//! The HAL has no portable "read the original" transaction, so a release
//! gives ownership up instead of guessing a mode: the daemon stops writing
//! and the ROM owns future changes.

use crate::node;
use crate::vendor_binder;
use serde_json::{Value, json};

const CASE_COLOR: i32 = 2;
const CASE_TEMP: i32 = 23;
const CASE_SUNLIGHT: i32 = 12;
const CASE_SILKY: i32 = 57;
const CASE_VIDEO: i32 = 27;
const CASE_DOLBY: i32 = 44;
const CASE_EXPERT: i32 = 26;
const COOKIE: i32 = 255;

/// Colour modes: -1 gives ownership back, 0 is Original PRO, 2 calibrates.
pub const COLOR_MODES: [i32; 4] = [-1, 0, 1, 2];
/// White-balance modes: -1 gives ownership back, 1 cool, 2 neutral, 3 warm.
pub const TEMPERATURES: [i32; 4] = [-1, 1, 2, 3];

/// The default calibration, in Dash Essential's channel order.
pub const EXPERT_DEFAULTS: [i32; 8] = [255, 255, 255, 0, 0, 0, 50, 262];

/// The accepted range of each calibration channel.
pub fn expert_bounds() -> Value {
    json!({
        "1": [0, 255],
        "2": [0, 255],
        "3": [0, 255],
        "4": [0, 255],
        "5": [-40, 50],
        "6": [-240, 255],
        "7": [0, 100],
        "8": [254, 270],
    })
}

/// The accepted range of one calibration channel.
pub fn channel_bounds(channel: i32) -> Option<(i32, i32)> {
    match channel {
        1..=4 => Some((0, 255)),
        5 => Some((-40, 50)),
        6 => Some((-240, 255)),
        7 => Some((0, 100)),
        8 => Some((254, 270)),
        _ => None,
    }
}

/// Whether the display HAL can be reached.
pub fn supported() -> bool {
    vendor_binder::display_available()
}

fn require_hal() -> Result<(), String> {
    if !supported() {
        return Err("the Xiaomi display HAL is not reachable".into());
    }
    Ok(())
}

fn write_case(case: i32, mode: i32, cookie: i32) -> Result<(), String> {
    require_hal()?;
    if vendor_binder::set_display_feature(case, mode, cookie) {
        Ok(())
    } else {
        Err(format!(
            "display HAL rejected case {case} mode {mode} cookie {cookie}"
        ))
    }
}

fn color_case(mode: i32) -> Result<i32, String> {
    match mode {
        0 => Ok(2),
        1 => Ok(0),
        2 => Ok(1),
        other => Err(format!("display colour {other} is not a Dash mode")),
    }
}

/// Apply a colour mode.
pub fn set_color(mode: i32) -> Result<i32, String> {
    if !COLOR_MODES.contains(&mode) {
        return Err(format!("display colour {mode} is not a Dash mode"));
    }
    if mode == -1 {
        return Ok(-1);
    }
    write_case(CASE_COLOR, color_case(mode)?, COOKIE)?;
    Ok(mode)
}

/// Apply a white-balance mode.
pub fn set_temp(mode: i32) -> Result<i32, String> {
    if !TEMPERATURES.contains(&mode) {
        return Err(format!("display temperature {mode} is not a Dash mode"));
    }
    if mode == -1 {
        return Ok(-1);
    }
    write_case(CASE_TEMP, mode, COOKIE)?;
    Ok(mode)
}

/// Whether a feature toggle is a known one.
pub fn toggle_case(name: &str) -> Option<i32> {
    match name {
        "sunlight" => Some(CASE_SUNLIGHT),
        "silky" => Some(CASE_SILKY),
        "video" => Some(CASE_VIDEO),
        "dolby" => Some(CASE_DOLBY),
        _ => None,
    }
}

/// Apply a feature toggle.
pub fn set_toggle(name: &str, enabled: bool) -> Result<bool, String> {
    let case = toggle_case(name).ok_or_else(|| format!("unknown display feature {name}"))?;
    write_case(case, i32::from(enabled), COOKIE)?;
    Ok(enabled)
}

/// Apply one expert-calibration channel, refusing a value out of range.
///
/// The HAL requires Original PRO: calibration is only meaningful while the
/// panel runs the mode it calibrates.
pub fn set_expert_channel(channel: i32, value: i32, original_pro: bool) -> Result<(), String> {
    if !original_pro {
        return Err("expert calibration requires Original PRO colour mode".into());
    }
    let (min, max) = channel_bounds(channel).ok_or("invalid expert channel")?;
    if !(min..=max).contains(&value) {
        return Err(format!(
            "expert channel {channel} out of range {min}..={max}: {value}"
        ));
    }
    write_case(CASE_EXPERT, value, channel)
}

/// Apply the gamut and every channel of a calibration.
pub fn set_expert(gamut: i32, channels: &[i32], original_pro: bool) -> Result<(), String> {
    if !original_pro {
        return Err("expert calibration requires Original PRO colour mode".into());
    }
    if !(1..=3).contains(&gamut) {
        return Err(format!("expert gamut {gamut} is outside 1..=3"));
    }
    if channels.len() != EXPERT_DEFAULTS.len() {
        return Err(format!(
            "expert calibration needs {} channels, got {}",
            EXPERT_DEFAULTS.len(),
            channels.len()
        ));
    }
    write_case(CASE_EXPERT, gamut, 0)?;
    for (index, value) in channels.iter().enumerate() {
        set_expert_channel(index as i32 + 1, *value, original_pro)?;
    }
    Ok(())
}

/// What the HAL route reports right now.
pub fn status() -> Value {
    json!({
        "supported": supported(),
        "colorModes": COLOR_MODES,
        "temperatures": TEMPERATURES,
        "expertDefaults": EXPERT_DEFAULTS,
        "expertBounds": expert_bounds(),
        "brightness": crate::display::level().ok(),
        "backlight": backlight_raw(),
    })
}

fn backlight_raw() -> Option<i64> {
    crate::display::backlight_node()
        .ok()
        .and_then(|path| node::read_number(&path).ok())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_colour_mode_maps_to_its_case() {
        assert_eq!(color_case(0), Ok(2));
        assert_eq!(color_case(1), Ok(0));
        assert_eq!(color_case(2), Ok(1));
        assert!(color_case(9).is_err());
    }

    #[test]
    fn a_channel_outside_its_range_is_refused_before_the_hal() {
        // The range check runs before any HAL call, so it holds even where
        // the HAL cannot be reached.
        assert!(set_expert_channel(5, 60, true).unwrap_err().contains("-40"));
        assert!(set_expert_channel(8, 100, true).is_err());
        assert!(set_expert_channel(9, 0, true).is_err());
        assert!(
            set_expert_channel(1, 128, false)
                .unwrap_err()
                .contains("Original PRO")
        );
    }

    #[test]
    fn a_calibration_needs_every_channel() {
        assert!(set_expert(1, &[1, 2, 3], true).is_err());
        assert!(set_expert(9, &EXPERT_DEFAULTS, true).is_err());
    }

    #[test]
    fn every_toggle_has_a_case() {
        assert_eq!(toggle_case("sunlight"), Some(12));
        assert_eq!(toggle_case("silky"), Some(57));
        assert_eq!(toggle_case("video"), Some(27));
        assert_eq!(toggle_case("dolby"), Some(44));
        assert_eq!(toggle_case("magic"), None);
    }
}
