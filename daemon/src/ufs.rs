//! UFS I/O scheduler.
//!
//! Every UFS logical unit shares one scheduler node per block device. The
//! kernel lists the choices as `[active] other other`, so the active name is
//! read from the brackets and a request is checked against the published list
//! before anything is written.

use crate::dash;
use crate::node;

/// The schedulers each UFS logical unit publishes, with the active one.
pub fn schedulers() -> Result<(Vec<String>, String), String> {
    let raw = node::read(&dash::ufs_scheduler_path(dash::UFS_BLOCK_DEVICES[0]))?;
    let active = raw
        .split_whitespace()
        .find(|entry| entry.starts_with('[') && entry.ends_with(']'))
        .map(|entry| entry.trim_matches(|c| c == '[' || c == ']').to_string())
        .unwrap_or_default();
    let all = raw
        .split_whitespace()
        .map(|entry| entry.trim_matches(|c| c == '[' || c == ']').to_string())
        .collect();
    Ok((all, active))
}

/// Whether the kernel lists `name` as one of `choices`.
pub fn is_choice(choices: &[String], name: &str) -> bool {
    choices.iter().any(|choice| choice == name)
}

/// Apply one scheduler to every UFS logical unit, verified per unit.
pub fn apply(name: &str) -> Result<Vec<String>, String> {
    let (choices, _) = schedulers()?;
    if !is_choice(&choices, name) {
        return Err(format!("the UFS does not offer the {name} scheduler"));
    }
    let mut active = Vec::new();
    for device in dash::UFS_BLOCK_DEVICES {
        let path = dash::ufs_scheduler_path(device);
        let raw = node::write(&path, &format!("{name}\n"))?;
        let current = raw
            .split_whitespace()
            .find(|entry| entry.starts_with('[') && entry.ends_with(']'))
            .map(|entry| entry.trim_matches(|c| c == '[' || c == ']').to_string())
            .unwrap_or_default();
        if current != name {
            return Err(format!("{device}: asked {name}, live {current}"));
        }
        active.push(device.to_string());
    }
    Ok(active)
}

/// The active scheduler of each UFS logical unit.
pub fn active() -> Result<Vec<(String, String)>, String> {
    dash::UFS_BLOCK_DEVICES
        .iter()
        .map(|device| {
            let raw = node::read(&dash::ufs_scheduler_path(device))?;
            let current = raw
                .split_whitespace()
                .find(|entry| entry.starts_with('[') && entry.ends_with(']'))
                .map(|entry| entry.trim_matches(|c| c == '[' || c == ']').to_string())
                .unwrap_or_default();
            Ok((device.to_string(), current))
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_published_scheduler_is_accepted() {
        let choices = vec![
            "none".to_string(),
            "mq-deadline".to_string(),
            "kyber".to_string(),
        ];
        assert!(is_choice(&choices, "kyber"));
        assert!(!is_choice(&choices, "bfq"));
    }
}
