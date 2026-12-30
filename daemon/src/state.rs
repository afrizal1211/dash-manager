//! What the daemon owns, kept across restarts.
//!
//! The service holds its ownership in memory, but a reboot, a vendor reset or
//! the app killing the daemon would otherwise forget every override and leave
//! the hardware at half a configuration. Every ownership change is written to
//! `owned.json` next to the app profiles: the control, who owns it, the
//! original value and the target last applied. On startup the daemon reads it
//! and re-applies the targets, so a reboot restores the same state.
//!
//! The file is written like the profiles file, through a temporary file and a
//! rename, so a crash never leaves a half-written state.

use crate::per_app::{Control, Target};
use crate::service::{Original, Owner};
use serde::{Deserialize, Serialize};
use std::fs;
use std::io::Write;
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};

const STATE_FILE: &str = "owned.json";

/// One owned control as it is stored.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Entry {
    pub control: Control,
    pub owner: Owner,
    pub original: Original,
    pub applied: Target,
}

/// The persisted ownership table.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct State {
    #[serde(default)]
    pub entries: Vec<Entry>,
    /// The package whose profile was applied, if any.
    #[serde(default)]
    pub active_app: Option<String>,
}

impl State {
    /// Parse a state document. A corrupt file is an error, never silently
    /// treated as empty: that would drop every override without a word.
    pub fn parse(raw: &str) -> Result<Self, String> {
        serde_json::from_str(raw).map_err(|error| format!("owned.json: {error}"))
    }

    pub fn json(&self) -> String {
        serde_json::to_string(self).unwrap_or_else(|_| "{\"entries\":[]}".into())
    }
}

/// Path of the state file in the state directory.
pub fn path() -> PathBuf {
    crate::store::state_dir().join(STATE_FILE)
}

/// Load the state, or an empty one when the file does not exist yet.
pub fn load_from(path: &Path) -> Result<State, String> {
    match fs::read_to_string(path) {
        Ok(raw) => State::parse(&raw),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(State::default()),
        Err(error) => Err(format!("{}: {error}", path.display())),
    }
}

/// Load the state from the default path.
pub fn load() -> Result<State, String> {
    load_from(&path())
}

/// Save the state through a temporary file and a rename.
pub fn save_to(path: &Path, state: &State) -> Result<(), String> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|error| format!("{}: {error}", parent.display()))?;
    }
    let temporary = path.with_extension("json.tmp");
    let mut file = fs::OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o600)
        .open(&temporary)
        .map_err(|error| format!("{}: {error}", temporary.display()))?;
    file.write_all(state.json().as_bytes())
        .map_err(|error| format!("{}: {error}", temporary.display()))?;
    file.sync_all()
        .map_err(|error| format!("{}: {error}", temporary.display()))?;
    drop(file);
    fs::rename(&temporary, path).map_err(|error| format!("{}: {error}", path.display()))
}

/// Save the state at the default path.
pub fn save(state: &State) -> Result<(), String> {
    save_to(&path(), state)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::per_app::Target;

    #[test]
    fn a_state_round_trips_through_the_file() {
        let dir = std::env::temp_dir().join(format!("dash-state-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("owned.json");
        let state = State {
            entries: vec![Entry {
                control: Control::GpuRange,
                owner: Owner::Global,
                original: Original::Text("100 200".into()),
                applied: Target::GpuRange {
                    min_hz: 300,
                    max_hz: 400,
                },
            }],
            active_app: Some("com.game".into()),
        };
        save_to(&path, &state).unwrap();
        let loaded = load_from(&path).unwrap();
        assert_eq!(loaded, state);
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn a_missing_file_is_an_empty_state_and_a_corrupt_one_is_an_error() {
        let dir = std::env::temp_dir().join(format!("dash-state-bad-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("owned.json");
        assert_eq!(load_from(&path).unwrap(), State::default());
        std::fs::write(&path, "not json").unwrap();
        assert!(load_from(&path).is_err());
        std::fs::remove_dir_all(&dir).ok();
    }
}
