//! Canvas resolution and density.
//!
//! The override is Android's own `wm size` / `wm density`, run through
//! `/system/bin/cmd window`, so the window manager remains the only writer of
//! its own state. The native mode is the panel's: 1280x2772 at 520 dpi.
//!
//! `wm` remembers an override across reboots, so "reset" is an explicit
//! command and not an ownership release: a release cannot know whether the
//! live override is the daemon's or the user's.

use crate::dash;
use serde_json::{Value, json};
use std::process::{Command, Stdio};

/// One override: canvas size and density.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Canvas {
    pub width: i64,
    pub height: i64,
    pub density: i64,
}

/// The panel's own mode.
pub const NATIVE: Canvas = Canvas {
    width: dash::NATIVE_WIDTH,
    height: dash::NATIVE_HEIGHT,
    density: dash::NATIVE_DENSITY,
};

/// Whether a canvas is one the panel can show.
pub fn valid(width: i64, height: i64, density: i64) -> Result<(), String> {
    if !(320..=dash::NATIVE_WIDTH).contains(&width)
        || !(320..=dash::NATIVE_HEIGHT).contains(&height)
    {
        return Err(format!(
            "canvas {width}x{height} is outside 320..={}x{}",
            dash::NATIVE_WIDTH,
            dash::NATIVE_HEIGHT
        ));
    }
    if !(0..=dash::NATIVE_DENSITY).contains(&density) {
        return Err(format!(
            "density {density} is outside 0..={}",
            dash::NATIVE_DENSITY
        ));
    }
    Ok(())
}

/// The density to use: 0 asks the panel to scale from the native one.
pub fn target_density(width: i64, density: i64) -> i64 {
    if density > 0 {
        return density;
    }
    ((dash::NATIVE_DENSITY * width + dash::NATIVE_WIDTH / 2) / dash::NATIVE_WIDTH)
        .clamp(120, dash::NATIVE_DENSITY)
}

fn run_wm(args: &[&str]) -> Result<(), String> {
    let output = Command::new(dash::WM_COMMAND)
        .arg("window")
        .args(args)
        .stdin(Stdio::null())
        .output()
        .map_err(|error| format!("wm {}: {error}", args.join(" ")))?;
    if output.status.success() {
        Ok(())
    } else {
        Err(format!(
            "wm {} failed: {}",
            args.join(" "),
            String::from_utf8_lossy(&output.stderr).trim()
        ))
    }
}

fn wm_text(args: &[&str]) -> Result<String, String> {
    let output = Command::new(dash::WM_COMMAND)
        .arg("window")
        .args(args)
        .stdin(Stdio::null())
        .output()
        .map_err(|error| format!("wm {}: {error}", args.join(" ")))?;
    Ok(String::from_utf8_lossy(&output.stdout).trim().to_string())
}

/// The live override, as the window manager reports it.
///
/// `wm size` prints `Physical size: 1280x2772` and, when overridden,
/// `Override size: WxH`; `wm density` follows the same shape. The override
/// wins when it is there, because it is what the canvas is.
pub fn live() -> Result<Canvas, String> {
    let size = wm_text(&["size"])?;
    let density = wm_text(&["density"])?;
    let override_size = size
        .lines()
        .find_map(|line| line.strip_prefix("Override size:"));
    let physical = size
        .lines()
        .find_map(|line| line.strip_prefix("Physical size:"))
        .ok_or_else(|| format!("wm size printed no size: {size:?}"))?;
    let (width, height) = parse_size(override_size.unwrap_or(physical))?;
    let live_density = density
        .lines()
        .find_map(|line| line.strip_prefix("Override density:"))
        .or_else(|| {
            density
                .lines()
                .find_map(|line| line.strip_prefix("Physical density:"))
        })
        .ok_or_else(|| format!("wm density printed no density: {density:?}"))?;
    Ok(Canvas {
        width,
        height,
        density: live_density.trim().parse().unwrap_or(0),
    })
}

fn parse_size(text: &str) -> Result<(i64, i64), String> {
    let (width, height) = text
        .trim()
        .split_once('x')
        .ok_or_else(|| format!("bad size {text:?}"))?;
    let width = width
        .trim()
        .parse()
        .map_err(|_| format!("bad width {width:?}"))?;
    let height = height
        .trim()
        .parse()
        .map_err(|_| format!("bad height {height:?}"))?;
    Ok((width, height))
}

/// Apply an override and verify the window manager kept it.
pub fn apply(width: i64, height: i64, density: i64) -> Result<Canvas, String> {
    valid(width, height, density)?;
    let density = target_density(width, density);
    let size = format!("{width}x{height}");
    run_wm(&["size", &size])?;
    run_wm(&["density", &density.to_string()])?;
    let live = live()?;
    let wanted = Canvas {
        width,
        height,
        density,
    };
    if live != wanted {
        return Err(format!("canvas: asked {wanted:?}, live {live:?}"));
    }
    Ok(live)
}

/// Drop the override and go back to the panel's mode.
pub fn reset() -> Result<Canvas, String> {
    run_wm(&["size", "reset"])?;
    run_wm(&["density", "reset"])?;
    let live = live()?;
    if live.width != NATIVE.width || live.height != NATIVE.height {
        return Err(format!("canvas reset: live {live:?} is not native"));
    }
    Ok(live)
}

/// The refresh rates Dash's panel advertises, as the display service lists
/// them. Anything the ROM does not publish is refused.
pub fn refresh_rates() -> Vec<i32> {
    // The panel's modes are 30, 60, 90 and 120 Hz. The display service is
    // asked for its own list first so a ROM that publishes fewer modes is
    // respected.
    let mut rates: Vec<i32> = dumpsys_modes();
    if rates.is_empty() {
        rates = vec![30, 60, 90, 120];
    }
    rates.sort_unstable();
    rates.dedup();
    rates
}

fn dumpsys_modes() -> Vec<i32> {
    let output = Command::new("/system/bin/dumpsys")
        .arg("display")
        .stdin(Stdio::null())
        .output();
    let Ok(output) = output else {
        return Vec::new();
    };
    parse_modes(&String::from_utf8_lossy(&output.stdout))
}

/// The distinct rates in a `dumpsys display` dump, sorted.
///
/// Each mode prints its own `peakRefreshRate=`, so the dump is split on that
/// key and the number after each one is the mode's rate.
fn parse_modes(text: &str) -> Vec<i32> {
    let mut rates = Vec::new();
    for chunk in text.split("peakRefreshRate=").skip(1) {
        let number: String = chunk
            .chars()
            .take_while(|c| c.is_ascii_digit() || *c == '.')
            .collect();
        if let Ok(hz) = number.parse::<f64>() {
            let rounded = hz.round() as i32;
            if rounded > 0 && !rates.contains(&rounded) {
                rates.push(rounded);
            }
        }
    }
    rates.sort_unstable();
    rates
}

/// The user's preferred display mode, or `None` when they set none.
pub fn preferred_refresh() -> Option<i32> {
    let text = display_command(&["get-user-preferred-display-mode", "0"]).ok()?;
    let after = text.rsplit_once(':')?.1.trim();
    let rate = after.split_whitespace().last()?;
    rate.parse::<f64>().ok().map(|hz| hz.round() as i32)
}

/// Ask the display service for one refresh rate at the native canvas.
///
/// The mode is chosen by `(width, height, rate)`, so the panel must be at its
/// native size: a mode with the wrong dimensions would change the canvas too.
/// The service is the writer, and the answer is read back from it.
pub fn apply_refresh(hz: i32) -> Result<i32, String> {
    if !refresh_rates().contains(&hz) {
        return Err(format!("refresh {hz} is not one of {:?}", refresh_rates()));
    }
    let canvas = live()?;
    if canvas.width != NATIVE.width || canvas.height != NATIVE.height {
        return Err(format!(
            "refresh needs the native canvas {}x{}, live {}x{}",
            NATIVE.width, NATIVE.height, canvas.width, canvas.height
        ));
    }
    let rate = hz.to_string() + ".0";
    let size = NATIVE.width.to_string();
    let height = NATIVE.height.to_string();
    display_command(&["set-user-preferred-display-mode", &size, &height, &rate])?;
    let live = preferred_refresh();
    if live != Some(hz) {
        return Err(format!("refresh: asked {hz}, live {live:?}"));
    }
    Ok(hz)
}

/// Give the refresh choice back to the ROM.
pub fn reset_refresh() -> Result<(), String> {
    display_command(&["clear-user-preferred-display-mode", "0"])?;
    Ok(())
}

fn display_command(args: &[&str]) -> Result<String, String> {
    let output = Command::new("/system/bin/cmd")
        .arg("display")
        .args(args)
        .stdin(Stdio::null())
        .output()
        .map_err(|error| format!("cmd display {}: {error}", args.join(" ")))?;
    if output.status.success() {
        Ok(String::from_utf8_lossy(&output.stdout).trim().to_string())
    } else {
        Err(format!(
            "cmd display {} failed: {}",
            args.join(" "),
            String::from_utf8_lossy(&output.stderr).trim()
        ))
    }
}

/// The selected panel refresh rate, when the ROM publishes one.
pub fn refresh_hz_x10() -> Option<i64> {
    let rated = std::fs::read_to_string("/sys/class/display/DPEdrv/peak_refresh_rate")
        .ok()
        .and_then(|text| text.trim().parse::<i64>().ok());
    let from_shader = std::fs::read_to_string("/sys/class/display/DPEdrv/refresh_rate")
        .ok()
        .and_then(|text| text.trim().parse::<i64>().ok());
    rated.or(from_shader).filter(|hz| *hz > 0)
}

/// What the canvas reports right now.
pub fn status() -> Value {
    match live() {
        Ok(canvas) => json!({
            "nativeWidth": NATIVE.width,
            "nativeHeight": NATIVE.height,
            "nativeDensity": NATIVE.density,
            "width": canvas.width,
            "height": canvas.height,
            "density": canvas.density,
            "overridden": canvas.width != NATIVE.width
                || canvas.height != NATIVE.height
                || canvas.density != NATIVE.density,
            "peakHzX10": refresh_hz_x10(),
        }),
        Err(error) => json!({
            "nativeWidth": NATIVE.width,
            "nativeHeight": NATIVE.height,
            "nativeDensity": NATIVE.density,
            "error": error,
            "peakHzX10": refresh_hz_x10(),
        }),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_canvas_outside_the_panel_is_refused() {
        assert!(valid(1280, 2772, 520).is_ok());
        assert!(valid(1080, 2338, 440).is_ok());
        assert!(valid(2000, 2772, 440).is_err());
        assert!(valid(1280, 9999, 440).is_err());
        assert!(valid(1280, 2772, 600).is_err());
        assert!(valid(1280, 2772, -1).is_err());
    }

    #[test]
    fn density_zero_scales_from_the_native_density() {
        assert_eq!(target_density(1280, 0), 520);
        assert_eq!(target_density(1080, 0), 439);
        assert_eq!(target_density(960, 0), 390);
        assert_eq!(target_density(1080, 440), 440);
    }

    #[test]
    fn the_panel_rates_are_read_from_the_display_dump() {
        let dump = "DisplayDeviceInfo...}\n  mode: id=1, 1280x2772, peakRefreshRate=120.0\n\
             mode: id=2, 1280x2772, peakRefreshRate=90.00001\n\
             mode: id=3, 1280x2772, peakRefreshRate=60.0\n\
             mode: id=4, 1280x2772, peakRefreshRate=30.0\n\
             mode: id=5, 1280x2772, peakRefreshRate=120.0";
        assert_eq!(super::parse_modes(dump), vec![30, 60, 90, 120]);
        assert!(super::parse_modes("no modes here").is_empty());
    }

    #[test]
    fn a_size_line_is_parsed() {
        assert_eq!(parse_size("1280x2772"), Ok((1280, 2772)));
        assert_eq!(parse_size(" 1080x2338 "), Ok((1080, 2338)));
        assert!(parse_size("1280").is_err());
        assert!(parse_size("axb").is_err());
    }
}
