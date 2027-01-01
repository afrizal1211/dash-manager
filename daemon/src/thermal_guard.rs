//! Thermal guard: keep the CPU cool by capping its frequency above a
//! temperature ceiling.
//!
//! The cap is written to the vendor thermal message node
//! (`THERMAL_CPU_LIMITS`) as one `cpuN <kHz>` write per cpufreq policy, with
//! the cluster's minimum frequency as the cap. The kernel takes one line per
//! write and rejects `-1`, so removing the cap writes the cluster's full speed
//! back per policy (or the maximum of a CPU range the daemon still owns). The
//! guard never touches any other control: it reads and writes only this node,
//! so a temperature spike cannot release a user's profile.
//!
//! The chosen ceiling is remembered in `thermal-guard.txt` inside the state
//! dir, so it survives a daemon restart.

use crate::cpu::Cluster;
use crate::dash;
use crate::node;
use std::path::Path;

const GUARD_FILE: &str = "thermal-guard.txt";

fn guard_path() -> std::path::PathBuf {
    crate::store::state_dir().join(GUARD_FILE)
}

/// Store the guard ceiling at `path` (0 removes the file).
fn remember_at(path: &Path, guard_c: i32) -> Result<(), String> {
    if guard_c <= 0 {
        return match std::fs::remove_file(path) {
            Ok(()) => Ok(()),
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(()),
            Err(error) => Err(format!("{}: {error}", path.display())),
        };
    }
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)
            .map_err(|error| format!("{}: {error}", parent.display()))?;
    }
    std::fs::write(path, format!("{guard_c}\n"))
        .map_err(|error| format!("{}: {error}", path.display()))
}

/// Read the guard ceiling at `path`, 0 when none.
fn remembered_at(path: &Path) -> i32 {
    std::fs::read_to_string(path)
        .ok()
        .and_then(|text| text.trim().parse::<i32>().ok())
        .unwrap_or(0)
}

/// Remember the guard ceiling (0 removes the file).
pub fn remember(guard_c: i32) -> Result<(), String> {
    remember_at(&guard_path(), guard_c)
}

/// The remembered guard ceiling, 0 when none.
pub fn remembered() -> i32 {
    remembered_at(&guard_path())
}

/// The per-cluster minimum in kHz for every Dash policy.
fn floors() -> Result<Vec<(i32, i64)>, String> {
    let mut floors = Vec::new();
    for policy in dash::CPU_POLICIES {
        let cluster = Cluster::read(policy)?;
        let (floor, _) = cluster.bounds();
        if floor <= 0 {
            return Err(format!("policy{policy} has no published minimum"));
        }
        floors.push((policy, floor));
    }
    Ok(floors)
}

/// The limit lines, one per policy: `cpuN <floor kHz>`.
pub fn limit_lines() -> Result<Vec<String>, String> {
    Ok(floors()?
        .into_iter()
        .map(|(policy, floor)| format!("cpu{policy} {floor}"))
        .collect())
}

/// Write the lines to the thermal CPU limits node.
fn write_lines(lines: &[String]) -> Result<(), String> {
    node::write(
        Path::new(dash::THERMAL_CPU_LIMITS),
        &format!("{}\n", lines.join("\n")),
    )
    .map(|_| ())
}

/// Cap every cluster at its minimum frequency.
pub fn limit() -> Result<(), String> {
    let lines = limit_lines()?;
    for line in &lines {
        write_lines(std::slice::from_ref(line))?;
    }
    Ok(())
}

/// Remove the cap: give each cluster its ceiling back.
///
/// `overrides` carries a ceiling the daemon still owns (an active CPU range)
/// so releasing the guard does not raise a cluster above the user's choice.
pub fn clear(overrides: &[(i32, i64)]) -> Result<(), String> {
    for policy in dash::CPU_POLICIES {
        let ceiling = match overrides.iter().find(|(p, _)| *p == policy) {
            Some((_, ceiling)) => *ceiling,
            None => Cluster::read(policy)?.bounds().1,
        };
        if ceiling <= 0 {
            return Err(format!("policy{policy} has no published maximum"));
        }
        write_lines(&[format!("cpu{policy} {ceiling}")])?;
    }
    Ok(())
}

/// A cluster's current maximum in kHz, for readback.
pub fn live_max(policy: i32) -> Option<i64> {
    crate::node::read_number(&dash::policy_dir(policy).join("scaling_max_freq")).ok()
}

/// Whether the thermal limits node is published.
pub fn supported() -> bool {
    Path::new(dash::THERMAL_CPU_LIMITS).exists()
}

/// The current lines of the thermal CPU limits node.
pub fn live() -> Option<String> {
    node::read(Path::new(dash::THERMAL_CPU_LIMITS)).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_guard_file_round_trips_and_zero_removes_it() {
        let _guard = crate::store::test_lock();
        let dir = std::env::temp_dir().join(format!("dash-guard-{}", std::process::id()));
        let path = dir.join(GUARD_FILE);
        assert_eq!(remembered_at(&path), 0);
        remember_at(&path, 50).unwrap();
        assert_eq!(remembered_at(&path), 50);
        remember_at(&path, 0).unwrap();
        assert_eq!(remembered_at(&path), 0);
        assert!(!path.exists());
        // Removing a missing file is not an error.
        remember_at(&path, 0).unwrap();
        std::fs::remove_dir_all(&dir).ok();
    }
}
