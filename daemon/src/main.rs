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
    if let Some(line) = request_line() {
        if let Err(error) = request(&line) {
            eprintln!("dashd: {error}");
            std::process::exit(1);
        }
        return;
    }
    if let Err(error) = serve() {
        eprintln!("dashd: {error}");
        std::process::exit(1);
    }
}

/// The request after `request` on the command line, if this is a client run.
fn request_line() -> Option<String> {
    let mut arguments = std::env::args().skip(1);
    if arguments.next().as_deref() != Some("request") {
        return None;
    }
    let line = arguments.collect::<Vec<_>>().join(" ");
    Some(line)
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
    let address = SocketAddr::from_abstract_name(protocol::SOCKET_NAME.as_bytes())
        .map_err(|error| format!("socket address: {error}"))?;
    let listener = UnixListener::bind_addr(&address)
        .map_err(|error| format!("bind @{}: {error}", protocol::SOCKET_NAME))?;
    std::thread::spawn(|| {
        loop {
            std::thread::sleep(std::time::Duration::from_secs(2));
            service::maintain_bypass();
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
    std::fs::read_to_string(dash_manager_daemon::store::state_dir().join(APP_UID_FILE))
        .map_err(|error| format!("read {APP_UID_FILE}: {error}"))?
        .trim()
        .parse()
        .map_err(|_| format!("{APP_UID_FILE} is not a numeric uid"))
}
