//! CPU cluster control.
//!
//! Every value is validated against the live kernel OPP table, never against
//! a copy baked into the app: a frequency the table does not carry is an
//! error, because a wrong value silently moves the cluster somewhere the
//! user did not ask for.

use crate::dash;
use crate::node;

/// Cached view of one cluster's published OPP table.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Cluster {
    pub policy: i32,
    /// Frequencies in kHz, fastest first, as the kernel publishes them.
    pub frequencies: Vec<i64>,
    pub governors: Vec<String>,
}

impl Cluster {
    /// Read one cluster from sysfs.
    pub fn read(policy: i32) -> Result<Self, String> {
        if !dash::CPU_POLICIES.contains(&policy) {
            return Err(format!("policy{policy} is not a Dash cluster"));
        }
        let base = dash::policy_dir(policy);
        let frequencies = read_frequencies(&base)?;
        let governors = node::read(&base.join("scaling_available_governors"))?
            .split_whitespace()
            .map(str::to_owned)
            .collect();
        Ok(Self {
            policy,
            frequencies,
            governors,
        })
    }

    /// The slowest and fastest supported frequency, in kHz.
    pub fn bounds(&self) -> (i64, i64) {
        // The kernel lists the fastest first, so the last entry is the floor.
        let floor = self.frequencies.last().copied().unwrap_or(0);
        let ceiling = self.frequencies.first().copied().unwrap_or(0);
        (floor, ceiling)
    }

    /// Whether the OPP table carries this frequency.
    pub fn supports(&self, khz: i64) -> bool {
        self.frequencies.contains(&khz)
    }

    /// Apply a validated min/max pair.
    pub fn apply_range(&self, min_khz: i64, max_khz: i64) -> Result<(), String> {
        if min_khz > max_khz {
            return Err(format!("minimum {min_khz} is above maximum {max_khz}"));
        }
        for value in [min_khz, max_khz] {
            if !self.supports(value) {
                return Err(format!(
                    "policy{} has no {value} kHz operating point",
                    self.policy
                ));
            }
        }
        let base = dash::policy_dir(self.policy);
        // The ceiling first: a cluster whose live maximum is below the
        // requested minimum would refuse the minimum.
        node::write(&base.join("scaling_max_freq"), &format!("{max_khz}\n"))?;
        node::write(&base.join("scaling_min_freq"), &format!("{min_khz}\n"))?;
        Ok(())
    }

    /// Set the cluster governor, if the cluster publishes it.
    pub fn apply_governor(&self, governor: &str) -> Result<(), String> {
        if !self.governors.iter().any(|known| known == governor) {
            return Err(format!(
                "policy{} does not offer the {governor} governor",
                self.policy
            ));
        }
        node::write(
            &dash::policy_dir(self.policy).join("scaling_governor"),
            &format!("{governor}\n"),
        )?;
        Ok(())
    }
}

fn read_frequencies(base: &std::path::Path) -> Result<Vec<i64>, String> {
    let raw = node::read(&base.join("scaling_available_frequencies"))?;
    let mut values: Vec<i64> = raw
        .split_whitespace()
        .filter_map(|value| value.parse().ok())
        .collect();
    values.sort_unstable_by(|a, b| b.cmp(a));
    if values.is_empty() {
        return Err(format!("{}: empty OPP table", base.display()));
    }
    Ok(values)
}

/// Turn one CPU core on or off through its hotplug switch.
///
/// Core 0 has no `online` node and the kernel refuses to hotplug it, so it is
/// a refused request rather than a write that fails halfway.
pub fn set_online(core: i32, online: bool) -> Result<bool, String> {
    if !dash::CPU_CORES.contains(&core) {
        return Err(format!("cpu{core} cannot be hotplugged"));
    }
    let value = if online { "1" } else { "0" };
    let readback = node::write(&dash::cpu_online_path(core), &format!("{value}\n"))?;
    Ok(readback.trim() == "1")
}

/// The online state of every hotpluggable core.
pub fn online() -> Result<Vec<(i32, bool)>, String> {
    dash::CPU_CORES
        .iter()
        .map(|core| {
            let raw = node::read(&dash::cpu_online_path(*core))?;
            Ok((*core, raw.trim() == "1"))
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn cluster() -> Cluster {
        Cluster {
            policy: 7,
            frequencies: vec![3_730_000, 3_600_000, 2_000_000, 798_000],
            governors: vec!["sugov_ext".into(), "performance".into()],
        }
    }

    #[test]
    fn bounds_come_from_the_published_table() {
        assert_eq!(cluster().bounds(), (798_000, 3_730_000));
    }

    #[test]
    fn a_frequency_outside_the_table_is_refused() {
        let cluster = cluster();
        assert!(cluster.supports(2_000_000));
        assert!(!cluster.supports(2_100_000));
        let error = cluster.apply_range(2_000_000, 2_100_000).unwrap_err();
        assert!(error.contains("2100000"), "{error}");
    }

    #[test]
    fn an_inverted_range_is_refused_before_any_write() {
        let error = cluster().apply_range(3_000_000, 2_000_000).unwrap_err();
        assert!(error.contains("above maximum"), "{error}");
    }

    #[test]
    fn an_unpublished_governor_is_refused() {
        let error = cluster().apply_governor("interactive").unwrap_err();
        assert!(error.contains("does not offer"), "{error}");
    }
}
