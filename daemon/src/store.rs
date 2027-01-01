//! Persisted per-app profiles.
//!
//! `app-profiles.json` is the whole state of the per-app feature. A save goes
//! to a temporary file in the same directory and is only then renamed over
//! the old file, so a crash or a full disk never leaves a half-written config
//! that would refuse to load on the next boot.

use crate::per_app::Config;
use std::fs;
use std::io::Write;
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};

/// The state directory installed by the root module.
pub const STATE_DIR: &str = "/data/adb/dash-manager";
const PROFILES_FILE: &str = "app-profiles.json";

/// The state directory. An override exists for tests and for running the
/// daemon against an alternate state root.
pub fn state_dir() -> PathBuf {
    std::env::var_os("DASH_MANAGER_STATE_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(STATE_DIR))
}

/// Path of the profiles file.
pub fn path() -> PathBuf {
    state_dir().join(PROFILES_FILE)
}

/// The UID of the Dash Manager app, written by the root module into
/// `app.uid`. The daemon refuses every peer but this UID (and root).
pub fn app_uid() -> Option<u32> {
    fs::read_to_string(state_dir().join("app.uid"))
        .ok()
        .and_then(|text| text.trim().parse().ok())
}

/// One lock for every test that reads or writes `DASH_MANAGER_STATE_DIR` or
/// the process-wide diagnostics log, so test binaries stay race-free.
#[cfg(test)]
pub fn test_lock() -> std::sync::MutexGuard<'static, ()> {
    static LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());
    LOCK.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// Load the config from `path`, returning an empty config when it does not
/// exist yet. A corrupt file is an error: the app is told rather than having
/// its silently discarded.
pub fn load_from(path: &Path) -> Result<Config, String> {
    let raw = match fs::read_to_string(path) {
        Ok(raw) => raw,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
            return Ok(Config::default());
        }
        Err(error) => return Err(format!("{}: {error}", path.display())),
    };
    Config::parse(&raw)
}

/// Atomically save `config` to `path`.
pub fn save_to(path: &Path, config: &Config) -> Result<(), String> {
    let parent = path
        .parent()
        .ok_or_else(|| format!("{}: no parent directory", path.display()))?;
    fs::create_dir_all(parent).map_err(|error| format!("{}: {error}", parent.display()))?;
    let temporary = path.with_extension("json.tmp");
    {
        let mut file = fs::OpenOptions::new()
            .create(true)
            .write(true)
            .truncate(true)
            .mode(0o600)
            .open(&temporary)
            .map_err(|error| format!("{}: {error}", temporary.display()))?;
        file.write_all(config.json().as_bytes())
            .map_err(|error| format!("{}: {error}", temporary.display()))?;
        file.sync_all()
            .map_err(|error| format!("{}: {error}", temporary.display()))?;
    }
    fs::rename(&temporary, path).map_err(|error| {
        let _ = fs::remove_file(&temporary);
        format!("{}: {error}", path.display())
    })
}

/// Load the live config.
pub fn load() -> Result<Config, String> {
    load_from(&path())
}

/// Save the live config.
pub fn save(config: &Config) -> Result<(), String> {
    save_to(&path(), config)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_missing_file_loads_as_an_empty_config() {
        let _guard = crate::store::test_lock();
        let dir = std::env::temp_dir().join(format!("dash-store-{}-empty", std::process::id()));
        let path = dir.join("nested/app-profiles.json");
        assert_eq!(load_from(&path).unwrap(), Config::default());
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn a_saved_config_round_trips_atomically() {
        let _guard = crate::store::test_lock();
        let dir = std::env::temp_dir().join(format!("dash-store-{}-save", std::process::id()));
        let path = dir.join("app-profiles.json");
        let config =
            Config::parse(r#"{"profiles":{"com.game":{"enabled":true,"gpu":2,"swappiness":60}}}"#)
                .unwrap();
        save_to(&path, &config).unwrap();
        assert!(!path.with_extension("json.tmp").exists());
        assert_eq!(load_from(&path).unwrap(), config);
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn a_corrupt_file_is_an_error_not_an_empty_config() {
        let _guard = crate::store::test_lock();
        let dir = std::env::temp_dir().join(format!("dash-store-{}-bad", std::process::id()));
        let path = dir.join("app-profiles.json");
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(&path, "{not json").unwrap();
        assert!(load_from(&path).is_err());
        std::fs::remove_dir_all(&dir).ok();
    }
}
