//! Single-instance lock.
//!
//! Two daemons would fight over the same socket and the same hardware: the
//! second one unlinks the first one's socket and both then write nodes. The
//! lock is an advisory `flock` on a file, held for the life of the process
//! and dropped by the kernel when it exits, even on a crash.

use std::fs::{File, OpenOptions};
use std::os::fd::AsRawFd;
use std::os::unix::fs::OpenOptionsExt;
use std::path::Path;

/// The held lock. Releasing it is closing the file.
#[derive(Debug)]
pub struct Lock {
    _file: File,
}

/// Take the lock at `path`, creating the file and its directory if needed.
///
/// It never blocks: when another daemon holds the lock this is an error the
/// caller reports, because a second daemon must not start silently.
pub fn acquire(path: &Path) -> Result<Lock, String> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)
            .map_err(|error| format!("{}: {error}", parent.display()))?;
    }
    let file = OpenOptions::new()
        .create(true)
        .read(true)
        .write(true)
        .truncate(false)
        .mode(0o600)
        .open(path)
        .map_err(|error| format!("{}: {error}", path.display()))?;
    // SAFETY: the descriptor is open for the lifetime of `file`, and flock
    // only reads it.
    let result = unsafe { libc::flock(file.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) };
    if result != 0 {
        return Err(format!("another dashd already holds {}", path.display()));
    }
    Ok(Lock { _file: file })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_second_acquire_is_refused_until_the_first_is_dropped() {
        let dir = std::env::temp_dir().join(format!("dash-lock-{}", std::process::id()));
        let path = dir.join("dashd.lock");

        let first = acquire(&path).unwrap();
        let error = acquire(&path).unwrap_err();
        assert!(error.contains("already holds"), "{error}");

        drop(first);
        acquire(&path).unwrap();

        std::fs::remove_dir_all(&dir).ok();
    }
}
