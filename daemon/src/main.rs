//! Dash Manager daemon entry point.
//!
//! It serves one authenticated local socket. Each client connection is
//! checked against the installed app's UID before a single request is read,
//! and then answered line by line.

use dash_manager_daemon::protocol;
use dash_manager_daemon::service;
use std::io::{BufRead, BufReader, Write};
#[cfg(target_os = "android")]
use std::os::android::net::SocketAddrExt;
#[cfg(not(target_os = "android"))]
use std::os::linux::net::SocketAddrExt;
use std::os::unix::net::{SocketAddr, UnixListener, UnixStream};

/// The UID of the Dash Manager app from `app.uid`, if readable.
fn app_uid() -> Option<u32> {
    dash_manager_daemon::store::app_uid()
}

fn main() {
    match mode(std::env::args().skip(1)) {
        Mode::Request(line) => {
            if let Err(error) = request(&line) {
                eprintln!("dashd: {error}");
                std::process::exit(1);
            }
        }
        Mode::Selftest => {
            let answer = service::handle("ACTION selftest");
            if answer.starts_with("OK ") {
                println!("{answer}");
            } else {
                eprintln!("{answer}");
                std::process::exit(1);
            }
        }
        Mode::Serve => {
            if let Err(error) = serve() {
                eprintln!("dashd: {error}");
                std::process::exit(1);
            }
        }
    }
}

/// What this process was started to do.
#[derive(Debug, PartialEq)]
enum Mode {
    /// Send one request to the running daemon.
    Request(String),
    /// Run the read-only self-test in this process.
    Selftest,
    /// Serve the socket.
    Serve,
}

/// The mode for the given arguments.
///
/// `request` wins over `selftest`: `dashd request ACTION selftest` must ask
/// the running daemon, not answer from this short-lived client process.
fn mode(arguments: impl IntoIterator<Item = String>) -> Mode {
    let arguments: Vec<String> = arguments.into_iter().collect();
    if arguments.first().map(String::as_str) == Some("request") {
        return Mode::Request(arguments[1..].join(" "));
    }
    if arguments.iter().any(|argument| argument == "selftest") {
        return Mode::Selftest;
    }
    Mode::Serve
}

/// Send one request to a running daemon and print its answer.
fn request(line: &str) -> Result<(), String> {
    let address = SocketAddr::from_abstract_name(protocol::SOCKET_NAME.as_bytes())
        .map_err(|error| format!("socket address: {error}"))?;
    let mut stream = UnixStream::connect_addr(&address)
        .map_err(|error| format!("connect @{}: {error}", protocol::SOCKET_NAME))?;
    stream
        .write_all(format!("{line}\n").as_bytes())
        .map_err(|error| format!("write: {error}"))?;
    let mut answer = String::new();
    BufReader::new(stream)
        .read_line(&mut answer)
        .map_err(|error| format!("read: {error}"))?;
    print!("{answer}");
    Ok(())
}

fn serve() -> Result<(), String> {
    let state = dash_manager_daemon::store::state_dir();
    std::fs::create_dir_all(&state).map_err(|error| format!("{}: {error}", state.display()))?;
    // Held for the life of the daemon: a second instance exits instead of
    // unlinking the live socket and writing the same nodes.
    let _lock = dash_manager_daemon::lock::acquire(&state.join("dashd.lock"))?;
    // The diagnostics log is kept on disk so failures survive a restart.
    dash_manager_daemon::diagnostics::load();
    let address = SocketAddr::from_abstract_name(protocol::SOCKET_NAME.as_bytes())
        .map_err(|error| format!("socket address: {error}"))?;
    let listener = UnixListener::bind_addr(&address)
        .map_err(|error| format!("bind @{}: {error}", protocol::SOCKET_NAME))?;
    // Re-apply what the previous daemon owned before serving anyone. A
    // reboot or a vendor reset drops the overrides while the daemon is down,
    // and the stored table is the only record of what should be back.
    dash_manager_daemon::touch_resampler::start_background();
    for error in service::resume() {
        eprintln!("dashd: resume: {error}");
    }
    resampler_watchdog();
    dash_manager_daemon::gaming::start_background();
    std::thread::spawn(|| {
        let mut screen_was_on = true;
        loop {
            std::thread::sleep(std::time::Duration::from_secs(2));
            service::maintain_bypass();
            service::maintain_thermal_guard();
            // A display off/on cycle can reset GPU, CPU and memory limits.
            // Re-drive them once when the screen comes back, not every tick.
            let screen_on = screen_is_on();
            if screen_on && !screen_was_on {
                service::reassert();
            }
            screen_was_on = screen_on;
        }
    });
    for stream in listener.incoming() {
        match stream {
            Ok(stream) => {
                std::thread::spawn(move || {
                    if let Err(error) = serve_client(stream) {
                        eprintln!("dashd: client: {error}");
                    }
                });
            }
            Err(error) => eprintln!("dashd: accept: {error}"),
        }
    }
    Ok(())
}

/// Keep the 1000 Hz output attached while it is the daemon's target.
///
/// The resampler worker re-attaches by itself when the input device goes
/// away (for example the touch feature service restart). This watchdog only
/// retries the target when the worker is not ready, and never writes the
/// panel node.
fn resampler_watchdog() {
    std::thread::spawn(|| {
        loop {
            std::thread::sleep(std::time::Duration::from_secs(1));
            let target = dash_manager_daemon::touch_resampler::target_hz();
            if target != 0 && dash_manager_daemon::touch_resampler::ready_hz() != target {
                let _ = dash_manager_daemon::touch_resampler::set_target_hz(target);
            }
        }
    });
}

/// Whether the panel is lit.
///
/// On Dash the panel backlight is exposed as `mi_display/disp-DSI-0/backlight`
/// and drops to 0 while the screen is off; `/sys/class/backlight` is empty and
/// `DPEdrv/power` does not exist, so those two are kept only as fallbacks for
/// other layouts. Every source is a plain sysfs read, cheap enough to poll
/// every two seconds. When no node answers, the answer is "on", which never
/// triggers a needless reassert.
fn screen_is_on() -> bool {
    let backlight_level = [
        "/sys/class/mi_display/disp-DSI-0/backlight",
        "/sys/class/mi_display/disp-DSI-0/brightness_clone",
    ]
    .iter()
    .find_map(|path| std::fs::read_to_string(path).ok())
    .and_then(|raw| raw.trim().parse::<i64>().ok());
    let bl_power = std::fs::read_dir("/sys/class/backlight")
        .ok()
        .and_then(|entries| {
            entries
                .filter_map(Result::ok)
                .find_map(|entry| std::fs::read_to_string(entry.path().join("bl_power")).ok())
        })
        .and_then(|raw| raw.trim().parse::<i32>().ok());
    let dp_power = std::fs::read_to_string("/sys/class/display/DPEdrv/power").ok();
    screen_state(backlight_level, bl_power, dp_power.as_deref())
}

/// What the screen state is from the nodes that answered.
///
/// A non-zero panel backlight is the direct answer; `bl_power` is `0` while
/// the panel is on; the display driver's `power` text is the last resort.
fn screen_state(
    backlight_level: Option<i64>,
    bl_power: Option<i32>,
    dp_power: Option<&str>,
) -> bool {
    if let Some(level) = backlight_level {
        return level > 0;
    }
    if let Some(power) = bl_power {
        return power == 0;
    }
    match dp_power {
        Some(text) => !matches!(text.trim(), "0" | "off" | "OFF"),
        None => true,
    }
}

fn serve_client(stream: UnixStream) -> Result<(), String> {
    let allowed = allowed_uid()?;
    let peer = peer_uid(&stream)?;
    if peer != allowed && peer != 0 {
        let mut stream = stream;
        let _ = stream.write_all(protocol::err("permission denied").as_bytes());
        return Err(format!("refused uid {peer}"));
    }
    let mut writer = stream
        .try_clone()
        .map_err(|error| format!("clone stream: {error}"))?;
    for line in BufReader::new(stream).lines() {
        let line = line.map_err(|error| format!("read: {error}"))?;
        if line.trim().is_empty() {
            continue;
        }
        let answer = service::handle(&line);
        writer
            .write_all(format!("{answer}\n").as_bytes())
            .map_err(|error| format!("write: {error}"))?;
        if service::restart_requested() {
            // The answer is out; replace this process with a fresh daemon.
            // exec keeps the flock and the socket open, so there is no
            // window where a second daemon could race this one.
            let error = restart();
            eprintln!("dashd: restart: {error}");
            return Err(error);
        }
    }
    Ok(())
}

/// Replace the current process with a fresh daemon.
fn restart() -> String {
    use std::ffi::CString;
    use std::os::unix::ffi::OsStrExt;
    let executable = match std::env::current_exe() {
        Ok(path) => path,
        Err(error) => return format!("current executable: {error}"),
    };
    let Ok(raw) = CString::new(executable.as_os_str().as_bytes()) else {
        return "current executable contains a null byte".into();
    };
    // SAFETY: execv replaces the process image; `raw` is a valid C string
    // pointing to an existing executable and argv has one null terminator.
    let argv = [raw.as_ptr(), std::ptr::null()];
    unsafe {
        libc::execv(raw.as_ptr(), argv.as_ptr());
    }
    format!("execv: {}", std::io::Error::last_os_error())
}

/// The UID of the process on the other end of a Unix socket.
fn peer_uid(stream: &UnixStream) -> Result<u32, String> {
    use std::os::fd::AsRawFd;
    let mut credentials: libc::ucred = libc::ucred {
        pid: 0,
        uid: 0,
        gid: 0,
    };
    let mut length = std::mem::size_of::<libc::ucred>() as libc::socklen_t;
    // SAFETY: the socket is open and the kernel writes one ucred into the
    // buffer we own.
    let result = unsafe {
        libc::getsockopt(
            stream.as_raw_fd(),
            libc::SOL_SOCKET,
            libc::SO_PEERCRED,
            &mut credentials as *mut libc::ucred as *mut libc::c_void,
            &mut length,
        )
    };
    if result != 0 {
        return Err(format!(
            "peer credentials: {}",
            std::io::Error::last_os_error()
        ));
    }
    Ok(credentials.uid)
}

fn allowed_uid() -> Result<u32, String> {
    app_uid().ok_or_else(|| "read app.uid: missing or not a numeric uid".to_string())
}

#[cfg(test)]
mod tests {
    #[test]
    fn a_request_wins_over_the_selftest_shortcut() {
        fn args(list: &[&str]) -> Vec<String> {
            list.iter().map(|s| s.to_string()).collect()
        }
        assert_eq!(
            super::mode(args(&["request", "ACTION", "selftest"])),
            super::Mode::Request("ACTION selftest".into())
        );
        assert_eq!(
            super::mode(args(&["request", "GET", "daemon"])),
            super::Mode::Request("GET daemon".into())
        );
        assert_eq!(super::mode(args(&["selftest"])), super::Mode::Selftest);
        assert_eq!(super::mode(args(&[])), super::Mode::Serve);
    }

    #[test]
    fn the_panel_backlight_is_the_authority_for_screen_state() {
        // Dash: the draw node reads 0 while the screen is off, non-zero awake.
        assert!(super::screen_state(Some(631), None, None));
        assert!(!super::screen_state(Some(0), None, None));
        // A stopped backlight class node is the next fallback.
        assert!(super::screen_state(None, Some(0), None));
        assert!(!super::screen_state(None, Some(4), None));
        // Driver text is the last resort.
        assert!(super::screen_state(None, None, Some("1")));
        assert!(!super::screen_state(None, None, Some("off")));
        // Nothing answers: assume lit, never a needless reassert.
        assert!(super::screen_state(None, None, None));
    }
}
