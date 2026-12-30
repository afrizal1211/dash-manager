//! Android's Material You palette, not display calibration.
//!
//! The theme lives in the secure setting
//! `theme_customization_overlay_packages`, a JSON object with one key per
//! role. A preset writes the seed and the style; following the wallpaper
//! writes the wallpaper source instead. The setting is read and written here;
//! `/system/bin/settings` runs as root, so it needs the daemon, unlike a
//! per-user write from the app.

use serde_json::{Map, Value};
use std::process::{Command, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

const SETTING: &str = "theme_customization_overlay_packages";
const PALETTE: &str = "android.theme.customization.system_palette";
const ACCENT: &str = "android.theme.customization.accent_color";
const SOURCE: &str = "android.theme.customization.color_source";
const STYLE: &str = "android.theme.customization.theme_style";
const TIMESTAMP: &str = "_applied_timestamp";
const CONTRAST: &str = "contrast_level";
const COLOR_KEYS: [&str; 8] = [
    PALETTE,
    ACCENT,
    SOURCE,
    STYLE,
    "android.theme.customization.dynamic_color",
    "android.theme.customization.color_index",
    "android.theme.customization.color_both",
    TIMESTAMP,
];
const STYLES: [&str; 7] = [
    "TONAL_SPOT",
    "VIBRANT",
    "EXPRESSIVE",
    "SPRITZ",
    "RAINBOW",
    "FRUIT_SALAD",
    "MONOCHROMATIC",
];

/// One palette choice.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Selection {
    /// Follow the home wallpaper, as Android does by default.
    Wallpaper,
    /// A fixed seed colour and style index.
    Custom { seed: u32, style: usize },
}

fn settings(args: &[&str]) -> Result<String, String> {
    let output = Command::new("/system/bin/settings")
        .args(args)
        .stdin(Stdio::null())
        .output()
        .map_err(|error| format!("settings {}: {error}", args.join(" ")))?;
    if output.status.success() {
        Ok(String::from_utf8_lossy(&output.stdout).trim().to_string())
    } else {
        Err(format!(
            "settings {} failed: {}",
            args.join(" "),
            String::from_utf8_lossy(&output.stderr).trim()
        ))
    }
}

/// The current setting, or `None` when it was never written.
pub fn read_setting() -> Result<Option<String>, String> {
    let value = settings(&["get", "secure", SETTING])?;
    Ok((value != "null").then_some(value))
}

/// The Android SDK level, which decides which palette keys exist.
fn sdk() -> i32 {
    std::fs::read_to_string("/system/build.prop")
        .ok()
        .and_then(|text| {
            text.lines()
                .find_map(|line| line.strip_prefix("ro.build.version.sdk="))
                .and_then(|value| value.trim().parse().ok())
        })
        .unwrap_or(34)
}

fn decode(raw: Option<&str>) -> Result<Map<String, Value>, String> {
    let Some(raw) = raw else {
        return Ok(Map::new());
    };
    if raw.len() > 16_384 {
        return Err("palette: existing theme setting is too large".into());
    }
    match serde_json::from_str(raw) {
        Ok(Value::Object(map)) => Ok(map),
        _ => Err("palette: existing theme JSON was left untouched".into()),
    }
}

fn encode(map: &Map<String, Value>) -> String {
    // Never delete the setting for an empty palette: AOSP keeps its previous
    // in-memory style on null, while {} resets it.
    Value::Object(map.clone()).to_string()
}

fn validate(selection: Selection, sdk: i32) -> Result<(), String> {
    if let Selection::Custom { seed, style } = selection {
        if seed > 0x00ff_ffff || style >= STYLES.len() {
            return Err("palette: invalid seed colour or style".into());
        }
        if (sdk < 33 && style != 0) || (sdk < 34 && style == 6) {
            return Err("palette: this style needs a newer Android".into());
        }
    }
    Ok(())
}

fn timestamp() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|elapsed| elapsed.as_secs())
        .unwrap_or(0)
}

/// The setting after [selection] is chosen, keeping every unrelated key.
fn next_setting(
    original: &Map<String, Value>,
    selection: Selection,
    sdk: i32,
    stamp: u64,
) -> Map<String, Value> {
    let mut next = original.clone();
    for key in COLOR_KEYS {
        next.remove(key);
    }
    match selection {
        Selection::Custom { seed, style } => {
            next.insert(PALETTE.into(), Value::String(format!("{seed:06X}")));
            next.insert(SOURCE.into(), Value::String("preset".into()));
            if sdk < 33 {
                // Android 12's SystemUI needs both legacy fields and knows
                // only the default Tonal Spot strategy.
                next.insert(ACCENT.into(), Value::String(format!("{seed:06X}")));
            } else {
                next.insert(STYLE.into(), Value::String(STYLES[style].into()));
            }
        }
        Selection::Wallpaper => {
            // Keeping the wallpaper source explicit lets SystemUI follow
            // later wallpaper changes instead of a fixed preset.
            next.insert(SOURCE.into(), Value::String("home_wallpaper".into()));
            if sdk >= 33 {
                next.insert(STYLE.into(), Value::String("TONAL_SPOT".into()));
            }
        }
    }
    next.insert(TIMESTAMP.into(), Value::from(stamp));
    next
}

/// The seed and style the setting currently holds.
fn describe_setting(setting: &Map<String, Value>) -> (Option<u32>, Option<String>, Option<String>) {
    let seed = setting
        .get(PALETTE)
        .and_then(Value::as_str)
        .and_then(|raw| u32::from_str_radix(raw.trim_start_matches('#'), 16).ok());
    let source = setting
        .get(SOURCE)
        .and_then(Value::as_str)
        .map(str::to_string);
    let style = setting
        .get(STYLE)
        .and_then(Value::as_str)
        .map(str::to_string);
    (seed, source, style)
}

/// What the palette looks like right now.
pub fn status() -> Result<Value, String> {
    let raw = read_setting()?;
    let setting = decode(raw.as_deref())?;
    let (seed, source, style) = describe_setting(&setting);
    let contrast = settings(&["get", "secure", CONTRAST])
        .ok()
        .filter(|value| value != "null")
        .and_then(|value| value.parse::<f64>().ok());
    Ok(serde_json::json!({
        "supported": true,
        "seed": seed,
        "source": source,
        "style": style,
        "styles": STYLES,
        "contrast": contrast,
        "raw": raw,
    }))
}

/// Plan a palette change: follow the wallpaper, or a seed and style.
///
/// The setting is not written here. Secure settings belong to the logged-in
/// user, so the app stores the returned `value` as that user; the daemon only
/// reads it back and validates the choice.
pub fn plan(selection: Selection) -> Result<Value, String> {
    let sdk = sdk();
    validate(selection, sdk)?;
    let original = decode(read_setting()?.as_deref())?;
    let next = next_setting(&original, selection, sdk, timestamp());
    Ok(serde_json::json!({
        "value": encode(&next),
        "seed": match selection {
            Selection::Custom { seed, .. } => Some(seed),
            Selection::Wallpaper => None,
        },
        "source": match selection {
            Selection::Custom { .. } => "preset",
            Selection::Wallpaper => "home_wallpaper",
        },
        "style": match selection {
            Selection::Custom { style, .. } => STYLES.get(style).copied(),
            Selection::Wallpaper => Some("TONAL_SPOT"),
        },
    }))
}

/// Validate a contrast level, -1.0..=1.0, and return what to store.
pub fn contrast_value(level: f64) -> Result<Value, String> {
    if !level.is_finite() || !(-1.0..=1.0).contains(&level) {
        return Err("contrast is outside Android's -1..1 range".into());
    }
    Ok(serde_json::json!({
        "value": level.to_string(),
        "contrast": (level * 1000.0).round() as i32,
    }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_preset_overwrites_only_the_palette_keys() {
        let original = serde_json::json!({
            "some.other.key": "keep",
            PALETTE: "111111",
            SOURCE: "home_wallpaper",
        })
        .as_object()
        .cloned()
        .unwrap();
        let next = next_setting(
            &original,
            Selection::Custom {
                seed: 0xff0000,
                style: 1,
            },
            34,
            7,
        );
        assert_eq!(next.get("some.other.key").unwrap(), "keep");
        assert_eq!(next.get(PALETTE).unwrap(), "FF0000");
        assert_eq!(next.get(SOURCE).unwrap(), "preset");
        assert_eq!(next.get(STYLE).unwrap(), "VIBRANT");
        assert_eq!(next.get(TIMESTAMP).unwrap(), 7);
    }

    #[test]
    fn the_wallpaper_selection_restores_the_following_source() {
        let next = next_setting(&Map::new(), Selection::Wallpaper, 34, 1);
        assert_eq!(next.get(SOURCE).unwrap(), "home_wallpaper");
        assert!(next.get(PALETTE).is_none());
    }

    #[test]
    fn style_bounds_follow_the_android_version() {
        assert!(validate(Selection::Custom { seed: 1, style: 4 }, 32).is_err());
        assert!(validate(Selection::Custom { seed: 1, style: 6 }, 33).is_err());
        assert!(validate(Selection::Custom { seed: 1, style: 6 }, 34).is_ok());
        assert!(
            validate(
                Selection::Custom {
                    seed: 0x100_0000,
                    style: 0
                },
                34
            )
            .is_err()
        );
    }

    #[test]
    fn an_invalid_setting_is_an_error_not_an_empty_palette() {
        assert!(decode(Some("not json")).is_err());
        assert!(decode(Some("[1,2]")).is_err());
        assert!(decode(None).unwrap().is_empty());
    }
}
