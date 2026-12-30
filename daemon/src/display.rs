//! Panel backlight.
//!
//! Dash exposes `lcd-backlight` as an LED whose raw range is wider than the
//! 0..255 the app speaks, so the conversion lives here and the app only ever
//! sends a level it can show on a slider.

use crate::dash;
use crate::node;
use std::path::Path;

/// The raw maximum the panel publishes, read once per call.
pub fn max_raw() -> Result<i64, String> {
    node::read_number(Path::new("/sys/class/leds/lcd-backlight/max_brightness"))
}

/// Bring a 1..=255 level to the panel's raw scale.
pub fn to_raw(level: i64, max_raw: i64) -> i64 {
    if max_raw <= 0 {
        return 0;
    }
    // Round down so the top level is never over the panel maximum.
    (level.saturating_mul(max_raw) / 255).clamp(1, max_raw)
}

/// Bring a raw backlight back to the 1..=255 scale the app shows.
pub fn from_raw(raw: i64, max_raw: i64) -> i64 {
    if max_raw <= 0 {
        return 0;
    }
    (raw.saturating_mul(255) / max_raw).clamp(0, 255)
}

/// Apply a level through the panel node, verified against the readback.
pub fn set_level(level: i64) -> Result<i64, String> {
    if !(1..=255).contains(&level) {
        return Err(format!("brightness {level} is outside 1..=255"));
    }
    let max = max_raw()?;
    let raw = to_raw(level, max);
    let live = node::write(&backlight_node()?, &format!("{raw}\n"))?;
    let actual: i64 = live
        .parse()
        .map_err(|_| format!("backlight readback {live:?} is not numeric"))?;
    Ok(from_raw(actual, max))
}

/// The current level in the app's scale.
pub fn level() -> Result<i64, String> {
    let max = max_raw()?;
    let raw = node::read_number(&backlight_node()?)?;
    Ok(from_raw(raw, max))
}

/// The first backlight node the panel publishes.
pub fn backlight_node() -> Result<std::path::PathBuf, String> {
    dash::BACKLIGHT_NODES
        .iter()
        .map(std::path::PathBuf::from)
        .find(|path| path.exists())
        .ok_or_else(|| "no panel backlight node is published".to_string())
}

#[cfg(test)]
mod tests {
    #[test]
    fn a_level_maps_onto_the_panel_scale() {
        // The device publishes 16383 as its maximum.
        assert_eq!(super::to_raw(1, 16383), 64);
        assert_eq!(super::to_raw(128, 16383), 8223);
        assert_eq!(super::to_raw(255, 16383), 16383);
    }

    #[test]
    fn a_raw_value_maps_back_to_a_level() {
        assert_eq!(super::from_raw(16383, 16383), 255);
        assert_eq!(super::from_raw(16383, 16383), 255);
        assert_eq!(super::from_raw(0, 16383), 0);
    }

    #[test]
    fn a_non_positive_maximum_does_not_divide_by_zero() {
        assert_eq!(super::from_raw(10, 0), 0);
    }
}
