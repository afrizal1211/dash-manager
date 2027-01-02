//! Optional SurfaceFlinger presentation diagnostics. FPSGO remains independent.
use serde_json::{Value, json};
use std::io::Read;
use std::process::{Command, Stdio};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

const MAX_OUTPUT: u64 = 256 * 1024;
const MAX_AGE_NS: i64 = 2_000_000_000;
const MAX_LAYERS: usize = 3;

#[derive(Debug, PartialEq)]
struct Frames {
    layer: String,
    last_ns: i64,
    count: usize,
    span_ns: i64,
}

/// Android versions can list plain names or RequestedLayerState debug strings.
fn layers(list: &str, package: &str) -> Result<Vec<String>, &'static str> {
    let mut found = Vec::new();
    for line in list.lines() {
        let line = line.trim();
        let name = if let Some(debug) = line.strip_prefix("RequestedLayerState{") {
            let debug = debug.strip_suffix('}').ok_or("invalid_layer_list")?;
            debug.split(" parentId=").next().unwrap_or(debug)
        } else {
            line
        };
        let Some((prefix, component)) = name.split_once("SurfaceView[") else {
            continue;
        };
        // Exclude backgrounds, containers and similarly named packages.
        if !prefix.trim().bytes().all(|byte| byte.is_ascii_hexdigit())
            || component.split_once('/').map(|part| part.0) != Some(package)
            || !component.contains(']')
        {
            continue;
        }
        if name.len() > 1024 || name.chars().any(char::is_control) {
            return Err("invalid_layer_list");
        }
        if !found.iter().any(|entry| entry == name) {
            found.push(name.to_owned());
        }
        if found.len() > MAX_LAYERS {
            return Err("too_many_layers");
        }
    }
    Ok(found)
}

/// Column two is actual presentation time; the header is only display period.
fn frames(text: &str, layer: String, now_ns: i64) -> Result<Frames, &'static str> {
    let mut lines = text.lines();
    let period = lines
        .next()
        .and_then(|line| line.trim().parse::<i64>().ok())
        .filter(|period| *period > 0 && *period < 1_000_000_000);
    if period.is_none() {
        return Err("invalid_latency");
    }
    let mut times = Vec::new();
    for line in lines.filter(|line| !line.trim().is_empty()) {
        let columns: Vec<_> = line.split_whitespace().collect();
        if columns.len() != 3 {
            return Err("invalid_latency");
        }
        let values = columns
            .iter()
            .map(|column| column.parse::<i64>().map_err(|_| "invalid_latency"))
            .collect::<Result<Vec<_>, _>>()?;
        let present = values[1];
        if present == 0 || present == i64::MAX {
            continue;
        }
        if present < 0 || present > now_ns {
            return Err("invalid_timestamps");
        }
        if let Some(previous) = times.last() {
            if present < *previous {
                return Err("invalid_timestamps");
            }
            if present == *previous {
                continue;
            }
        }
        times.push(present);
    }
    let last = *times.last().ok_or("no_frame_timestamps")?;
    if now_ns - last > MAX_AGE_NS {
        return Err("stale_frames");
    }
    // A retained ring may contain minutes of old UI frames. Use recent frames.
    times.retain(|time| now_ns - *time <= MAX_AGE_NS);
    if times.len() < 2 {
        return Err("insufficient_frames");
    }
    Ok(Frames {
        layer,
        last_ns: last,
        count: times.len(),
        span_ns: last - times[0],
    })
}

fn measure(
    package: &str,
    mut dump: impl FnMut(Option<&str>) -> Result<String, &'static str>,
    now: impl Fn() -> Option<i64>,
) -> Result<Frames, &'static str> {
    let candidates = layers(&dump(None)?, package)?;
    if candidates.is_empty() {
        return Err("no_matching_layer");
    }
    let mut result = None;
    let mut unavailable = "no_frame_timestamps";
    for layer in candidates {
        let raw = dump(Some(&layer))?;
        match frames(&raw, layer, now().ok_or("clock_unavailable")?) {
            Ok(reading) => {
                if result.is_some() {
                    return Err("ambiguous_layers");
                }
                result = Some(reading);
            }
            // Containers have no timing records; old surfaces may remain listed.
            Err(reason @ ("no_frame_timestamps" | "stale_frames" | "insufficient_frames")) => {
                if reason != "no_frame_timestamps" {
                    unavailable = reason;
                }
            }
            Err(reason) => return Err(reason),
        }
    }
    result.ok_or(unavailable)
}

fn dump(layer: Option<&str>) -> Result<String, &'static str> {
    // Fixed executable/arguments, no shell. Bound runtime and retained output.
    let mut command = Command::new("/system/bin/timeout");
    command.args([
        "-s",
        "KILL",
        "1",
        "/system/bin/dumpsys",
        "-T",
        "250",
        "SurfaceFlinger",
    ]);
    if let Some(layer) = layer {
        command.args(["--latency", layer]);
    } else {
        command.arg("--list");
    }
    let mut child = command
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|_| "command_unavailable")?;
    let mut bytes = Vec::new();
    let read = child
        .stdout
        .take()
        .unwrap()
        .take(MAX_OUTPUT + 1)
        .read_to_end(&mut bytes);
    if read.is_err() || bytes.len() as u64 > MAX_OUTPUT {
        let _ = child.kill();
        let _ = child.wait();
        return Err("invalid_output");
    }
    let status = child.wait().map_err(|_| "command_failed")?;
    if !status.success() {
        return Err("command_failed");
    }
    let text = String::from_utf8(bytes).map_err(|_| "invalid_output")?;
    if text.contains("Permission Denial") || text.contains("Permission denied") {
        return Err("access_denied");
    }
    if text.contains("DUMP TIMEOUT") {
        return Err("command_timeout");
    }
    Ok(text)
}

fn monotonic_ns() -> Option<i64> {
    let mut time = libc::timespec {
        tv_sec: 0,
        tv_nsec: 0,
    };
    // SAFETY: time points to initialized, writable timespec storage.
    if unsafe { libc::clock_gettime(libc::CLOCK_MONOTONIC, &mut time) } != 0 {
        return None;
    }
    time.tv_sec
        .checked_mul(1_000_000_000)?
        .checked_add(time.tv_nsec)
}

struct Cached {
    at: Instant,
    package: String,
    result: Result<Frames, &'static str>,
}

fn response(
    package: Option<&str>,
    reading: Result<&Frames, &'static str>,
    now: Option<i64>,
) -> Value {
    let reading = reading.and_then(|reading| {
        let age = now
            .and_then(|now| now.checked_sub(reading.last_ns))
            .filter(|age| (0..=MAX_AGE_NS).contains(age));
        age.map(|age| (reading, age)).ok_or("stale_frames")
    });
    let (fps, interval, age, layer, count, span) = match reading {
        Ok((frames, age)) => {
            let intervals = (frames.count - 1) as f64;
            (
                Some(intervals * 1e9 / frames.span_ns as f64),
                Some(frames.span_ns as f64 / intervals / 1e6),
                Some(age as f64 / 1e6),
                Some(frames.layer.as_str()),
                Some(frames.count),
                Some(frames.span_ns as f64 / 1e6),
            )
        }
        Err(_) => (None, None, None, None, None, None),
    };
    json!({
        "source": "surfaceflinger_presentation", "access": "root_daemon",
        "status": reading.err().unwrap_or("available"), "package": package,
        "fps": fps, "meanPresentIntervalMs": interval, "frameAgeMs": age,
        "layer": layer, "frameCount": count, "windowMs": span,
    })
}

/// Separate opt-in endpoint. Slow compositor commands never hold tuning locks.
pub fn snapshot() -> Value {
    let package = crate::gaming::foreground_package();
    let Some(package) = package else {
        return response(None, Err("foreground_unavailable"), None);
    };
    static CACHE: OnceLock<Mutex<Option<Cached>>> = OnceLock::new();
    let Ok(mut cache) = CACHE.get_or_init(|| Mutex::new(None)).try_lock() else {
        return response(Some(&package), Err("busy"), None);
    };
    if !cache.as_ref().is_some_and(|entry| {
        entry.package == package && entry.at.elapsed() < Duration::from_secs(1)
    }) {
        let result = measure(&package, dump, monotonic_ns);
        *cache = Some(Cached {
            at: Instant::now(),
            package: package.clone(),
            result,
        });
    }
    if crate::gaming::foreground_package().as_deref() != Some(&package) {
        return response(None, Err("foreground_changed"), None);
    }
    response(
        Some(&package),
        cache
            .as_ref()
            .unwrap()
            .result
            .as_ref()
            .map_err(|error| *error),
        monotonic_ns(),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn latency(times: &[i64]) -> String {
        let mut text = String::from("8333333\n");
        for time in times {
            text.push_str(&format!("1\t{time}\t2\n"));
        }
        text
    }

    #[test]
    fn exact_package_layer_identity_supports_plain_and_debug_formats() {
        let list = concat!(
            "RequestedLayerState{abc SurfaceView[com.game/.Main](BLAST)#42 parentId=41 z=-2}\n",
            "RequestedLayerState{abc SurfaceView[com.game/.Main](BLAST)#42 parentId=41}\n",
            "SurfaceView[com.game/.Other]#43\n",
            "SurfaceView[com.game.other/.Main]#44\n",
            "SurfaceView[badcom.game/.Main]#45\n",
            "Background for abc SurfaceView[com.game/.Main]#46\n",
            "Bounds for - SurfaceView[com.game/.Main]#47\n",
            "com.game/.Main#48\n",
            "ActivityRecord{SurfaceView[com.game/.Main]}\n",
        );
        assert_eq!(
            layers(list, "com.game").unwrap(),
            vec![
                "abc SurfaceView[com.game/.Main](BLAST)#42",
                "SurfaceView[com.game/.Other]#43",
            ]
        );
        assert_eq!(layers(list, "com.gam").unwrap(), Vec::<String>::new());
        assert_eq!(
            layers("RequestedLayerState{broken", "com.game"),
            Err("invalid_layer_list")
        );
        let many = (0..4)
            .map(|i| format!("SurfaceView[com.game/.M]#{i}\n"))
            .collect::<String>();
        assert_eq!(layers(&many, "com.game"), Err("too_many_layers"));
    }

    #[test]
    fn display_period_alone_does_not_become_fps() {
        assert_eq!(
            frames("8333333\n", "x".into(), 4_000_000_000),
            Err("no_frame_timestamps")
        );
        assert_eq!(
            frames(&latency(&[0, i64::MAX]), "x".into(), 4_000_000_000),
            Err("no_frame_timestamps")
        );
        assert_eq!(
            frames(&latency(&[4_000_000_000]), "x".into(), 4_000_000_000),
            Err("insufficient_frames")
        );
    }

    #[test]
    fn actual_present_intervals_ignore_header_desired_and_ready_columns() {
        let text = latency(&[0, 3_000_000_000, 3_500_000_000, 4_000_000_000, i64::MAX]);
        let reading = frames(&text, "game".into(), 4_000_000_000).unwrap();
        let value = response(Some("com.game"), Ok(&reading), Some(4_100_000_000));
        assert_eq!(value["status"], "available");
        assert_eq!(value["fps"], 2.0);
        assert_eq!(value["meanPresentIntervalMs"], 500.0);
        assert_eq!(value["frameCount"], 3);
        assert_eq!(value["frameAgeMs"], 100.0);
        assert_eq!(value["source"], "surfaceflinger_presentation");
        assert_eq!(value["access"], "root_daemon");
    }

    #[test]
    fn duplicate_pending_and_old_frames_never_inflate_a_recent_window() {
        let reading = frames(
            &latency(&[1, 3_000_000_000, 3_000_000_000, 4_000_000_000]),
            "x".into(),
            4_000_000_000,
        )
        .unwrap();
        assert_eq!(reading.count, 2);
        assert_eq!(reading.span_ns, 1_000_000_000);
        let stale = response(Some("com.game"), Ok(&reading), Some(6_000_000_001));
        assert_eq!(stale["status"], "stale_frames");
        assert!(stale["fps"].is_null());
        assert!(stale["meanPresentIntervalMs"].is_null());
        assert_eq!(
            frames(&latency(&[1, 2]), "x".into(), 4_000_000_000),
            Err("stale_frames")
        );
        assert!(response(None, Err("foreground_unavailable"), None)["fps"].is_null());
    }

    #[test]
    fn malformed_future_negative_and_reversed_timestamps_are_rejected() {
        for text in ["bad\n", "8333333\n1 2\n", "8333333\n1 x 2\n"] {
            assert_eq!(frames(text, "x".into(), 10), Err("invalid_latency"));
        }
        for times in [&[-1, 2][..], &[2, 1], &[1, 11]] {
            assert_eq!(
                frames(&latency(times), "x".into(), 10),
                Err("invalid_timestamps")
            );
        }
    }

    #[test]
    fn multiple_live_layers_remain_ambiguous_even_when_rates_match() {
        let list = "SurfaceView[com.game/.Main]#1\nSurfaceView[com.game/.Main]#2\n";
        let read = |layer: Option<&str>| {
            Ok(if layer.is_some() {
                latency(&[1, 2])
            } else {
                list.into()
            })
        };
        assert_eq!(
            measure("com.game", read, || Some(3)),
            Err("ambiguous_layers")
        );
    }

    #[test]
    fn empty_containers_are_skipped_but_errors_never_select_another_source() {
        let list = "SurfaceView[com.game/.Main]#1\nSurfaceView[com.game/.Main]#2\n";
        let read = |layer: Option<&str>| {
            Ok(match layer {
                None => list.into(),
                Some(name) if name.ends_with('1') => "8333333\n".into(),
                Some(_) => latency(&[1, 2]),
            })
        };
        assert!(
            measure("com.game", read, || Some(3))
                .unwrap()
                .layer
                .ends_with('2')
        );
        assert_eq!(
            measure("com.game", |_| Err("access_denied"), || Some(3)),
            Err("access_denied")
        );
        assert_eq!(
            measure("com.game", |_| Ok(String::new()), || Some(3)),
            Err("no_matching_layer")
        );
    }
}
