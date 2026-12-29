//! Dash Manager daemon entry point.
//!
//! It serves one authenticated local socket. Each client connection is
//! checked against the installed app's UID before a single request is read,
//! and then answered line by line.

use dash_manager_daemon::protocol;
use dash_manager_daemon::service;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::{UnixListener, UnixStream};

/// The state directory the root module installs.
const STATE_DIR: &str = "/data/adb/dash-manager";

/// The UID of the Dash Manager app. The module writes it next to the state.
const APP_UID_FILE: &str = "app.uid";

fn main() {
    if std::env::args().any(|argument| argument == "selftest") {
        match service::handle("ACTION selftest") {
            answer if answer.starts_with("OK ") => {
                println!("{answer}");
                return;
            }
            answer => {
                eprintln!("{answer}");
                std::process::exit(1);
            }
        }
    }
    if let Err(error) = serve() {
        eprintln!("dashd: {error}");
        std::process::exit(1);
    }
}

fn serve() -> Result<(), String> {
    let socket = std::path::Path::new(STATE_DIR).join(protocol::SOCKET_NAME);
    let _ = std::fs::remove_file(&socket);
    let listener = UnixListener::bind(&socket)
        .map_err(|error| format!("bind {}: {error}", socket.display()))?;
    // The socket is root-only on disk too: the UID check below is the real
    // gate, but a socket no one else can open is a second lock on the door.
    std::fs::set_permissions(&socket, std::os::unix::fs::PermissionsExt::from_mode(0o600))
        .map_err(|error| format!("chmod {}: {error}", socket.display()))?;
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
    }
    Ok(())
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
    std::fs::read_to_string(std::path::Path::new(STATE_DIR).join(APP_UID_FILE))
        .map_err(|error| format!("read {APP_UID_FILE}: {error}"))?
        .trim()
        .parse()
        .map_err(|_| format!("{APP_UID_FILE} is not a numeric uid"))
}
