//! Per-app profiles.
//!
//! A profile holds a set of controls for one foreground package. Ownership is
//! what makes it safe: while an app's profile is active, the daemon writes the
//! values, remembers the originals, and restores them when the app leaves.
//! Invalid profiles are refused as a whole, never half-applied.

use crate::dash;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::BTreeMap;

/// One controllable knob.
///
/// The CPU knobs carry the policy they act on, so each of the three clusters
/// is owned and restored separately.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Control {
    Gpu,
    GpuRange,
    GpuGovernor,
    CpuRange(i32),
    CpuGovernor(i32),
    CpuOnline,
    UfsScheduler,
    Brightness,
    Swappiness,
    Charging,
    Bypass,
}

impl Control {
    /// The wire name used in the status report.
    pub fn name(&self) -> String {
        match self {
            Self::Gpu => "gpu".into(),
            Self::GpuRange => "gpuRange".into(),
            Self::GpuGovernor => "gpuGovernor".into(),
            Self::CpuRange(policy) => format!("cpuRange{policy}"),
            Self::CpuGovernor(policy) => format!("cpuGovernor{policy}"),
            Self::CpuOnline => "cpuOnline".into(),
            Self::UfsScheduler => "ufsScheduler".into(),
            Self::Brightness => "brightness".into(),
            Self::Swappiness => "swappiness".into(),
            Self::Charging => "charging".into(),
            Self::Bypass => "bypass".into(),
        }
    }
}

/// Control targets in the units the app speaks.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Target {
    Gpu(u8),
    GpuRange {
        min_hz: u64,
        max_hz: u64,
    },
    GpuGovernor(String),
    CpuRange {
        policy: i32,
        min_khz: u32,
        max_khz: u32,
    },
    CpuGovernor {
        policy: i32,
        name: String,
    },
    CpuOnline(Vec<i32>),
    UfsScheduler(String),
    Brightness(u8),
    Swappiness(u16),
    Charging(i32),
    Bypass {
        enabled: bool,
        threshold: i32,
    },
}

impl Target {
    /// The JSON shape the status report uses to say what is applied.
    pub fn json(&self) -> Value {
        match self {
            Self::Gpu(profile) => json!({"profile": profile}),
            Self::GpuRange { min_hz, max_hz } => json!({"minHz": min_hz, "maxHz": max_hz}),
            Self::GpuGovernor(name) => json!({"governor": name}),
            Self::CpuRange {
                policy,
                min_khz,
                max_khz,
            } => json!({"policy": policy, "minKHz": min_khz, "maxKHz": max_khz}),
            Self::CpuGovernor { policy, name } => json!({"policy": policy, "governor": name}),
            Self::CpuOnline(cores) => json!({"online": cores}),
            Self::UfsScheduler(name) => json!({"scheduler": name}),
            Self::Brightness(level) => json!({"brightness": level}),
            Self::Swappiness(value) => json!({"swappiness": value}),
            Self::Charging(profile) => json!({"profile": profile}),
            Self::Bypass { enabled, threshold } => {
                json!({"enabled": enabled, "threshold": threshold})
            }
        }
    }
}

/// Is `policy` a cluster this board publishes?
pub fn is_cpu_policy(policy: i32) -> bool {
    dash::CPU_POLICIES.contains(&policy)
}

fn default_enabled() -> bool {
    true
}

/// What the app stores for one package.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Profile {
    #[serde(default = "default_enabled")]
    pub enabled: bool,
    #[serde(default)]
    pub gpu: Option<u8>,
    #[serde(default)]
    pub gpu_range: Option<[u32; 2]>,
    /// The Mali devfreq governor name.
    #[serde(default)]
    pub gpu_governor: Option<String>,
    /// Per-cluster CPU settings keyed by policy ("0", "4", "7").
    #[serde(default)]
    pub cpu: BTreeMap<String, CpuCluster>,
    /// Hotpluggable cores that stay online; others are turned off.
    #[serde(default)]
    pub cpu_online: Option<Vec<i32>>,
    /// The UFS I/O scheduler name.
    #[serde(default)]
    pub ufs_scheduler: Option<String>,
    #[serde(default)]
    pub brightness: Option<u8>,
    #[serde(default)]
    pub swappiness: Option<u16>,
    /// Fast-charge current tier; 0 releases the cap.
    #[serde(default)]
    pub charging: Option<i32>,
    /// Pause charging above a battery level.
    #[serde(default)]
    pub bypass: Option<BypassSetting>,
}

/// Bypass charging inside a profile.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct BypassSetting {
    pub enabled: bool,
    pub threshold: i32,
}

/// Settings for one CPU cluster.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CpuCluster {
    #[serde(default)]
    pub governor: Option<String>,
    #[serde(default)]
    pub range: Option<[u32; 2]>,
}

impl Profile {
    /// Every control this profile asks for, with its target.
    pub fn controls(&self) -> Vec<(Control, Target)> {
        let mut controls = Vec::new();
        if let Some(profile) = self.gpu {
            controls.push((Control::Gpu, Target::Gpu(profile)));
        }
        if let Some([min, max]) = self.gpu_range {
            controls.push((
                Control::GpuRange,
                Target::GpuRange {
                    min_hz: u64::from(min),
                    max_hz: u64::from(max),
                },
            ));
        }
        if let Some(name) = &self.gpu_governor {
            controls.push((Control::GpuGovernor, Target::GpuGovernor(name.clone())));
        }
        for (key, cluster) in &self.cpu {
            let Ok(policy) = key.parse::<i32>() else {
                continue;
            };
            if let Some(name) = &cluster.governor {
                controls.push((
                    Control::CpuGovernor(policy),
                    Target::CpuGovernor {
                        policy,
                        name: name.clone(),
                    },
                ));
            }
            if let Some([min, max]) = cluster.range {
                controls.push((
                    Control::CpuRange(policy),
                    Target::CpuRange {
                        policy,
                        min_khz: min,
                        max_khz: max,
                    },
                ));
            }
        }
        if let Some(cores) = &self.cpu_online {
            controls.push((Control::CpuOnline, Target::CpuOnline(cores.clone())));
        }
        if let Some(name) = &self.ufs_scheduler {
            controls.push((Control::UfsScheduler, Target::UfsScheduler(name.clone())));
        }
        if let Some(level) = self.brightness {
            controls.push((Control::Brightness, Target::Brightness(level)));
        }
        if let Some(value) = self.swappiness {
            controls.push((Control::Swappiness, Target::Swappiness(value)));
        }
        if let Some(profile) = self.charging {
            controls.push((Control::Charging, Target::Charging(profile)));
        }
        if let Some(bypass) = &self.bypass {
            controls.push((
                Control::Bypass,
                Target::Bypass {
                    enabled: bypass.enabled,
                    threshold: bypass.threshold,
                },
            ));
        }
        controls
    }

    /// Parse and validate one profile object.
    pub fn parse(value: &serde_json::Value) -> Result<Self, String> {
        let profile: Profile =
            serde_json::from_value(value.clone()).map_err(|error| format!("profile: {error}"))?;
        profile.validate()?;
        Ok(profile)
    }

    /// Validate every value before anything is written.
    pub fn validate(&self) -> Result<(), String> {
        // Both write the same GED nodes, so carrying both would race on one
        // hardware resource and make restore order ambiguous.
        if self.gpu.is_some() && self.gpu_range.is_some() {
            return Err("gpu and gpu_range cannot both be set".into());
        }
        for key in self.cpu.keys() {
            let policy = key
                .parse::<i32>()
                .map_err(|_| format!("cpu key {key:?} is not a policy number"))?;
            if !is_cpu_policy(policy) {
                return Err(format!("policy{policy} is not a Dash cluster"));
            }
        }
        for (control, target) in self.controls() {
            match (control, target) {
                (Control::Gpu, Target::Gpu(profile)) if profile <= 3 => {}
                (Control::Gpu, Target::Gpu(profile)) => {
                    return Err(format!("GPU profile {profile} is outside 0..=3"));
                }
                (Control::GpuRange, Target::GpuRange { min_hz, max_hz })
                    if min_hz <= max_hz && max_hz > 0 => {}
                (Control::GpuRange, _) => return Err("GPU minimum is above maximum".into()),
                (Control::GpuGovernor, Target::GpuGovernor(name)) if !name.is_empty() => {}
                (Control::GpuGovernor, _) => return Err("empty GPU governor".into()),
                (
                    Control::CpuRange { .. },
                    Target::CpuRange {
                        min_khz, max_khz, ..
                    },
                ) if min_khz <= max_khz && max_khz > 0 => {}
                (Control::CpuRange { .. }, _) => {
                    return Err("CPU minimum is above maximum".into());
                }
                (Control::CpuGovernor { .. }, Target::CpuGovernor { name, .. })
                    if !name.is_empty() => {}
                (Control::CpuGovernor { .. }, _) => return Err("empty CPU governor".into()),
                (Control::CpuOnline, Target::CpuOnline(cores))
                    if !cores.is_empty()
                        && cores.iter().all(|core| dash::CPU_CORES.contains(core)) =>
                {
                    let mut unique = cores.clone();
                    unique.sort_unstable();
                    unique.dedup();
                    if unique.len() != cores.len() {
                        return Err("cpu_online lists a core twice".into());
                    }
                    if !dash::keeps_every_policy_online(&unique) {
                        return Err(
                            "cpu_online must keep one core of every policy online (cpu7, and cpu4..cpu6)"
                                .into(),
                        );
                    }
                }
                (Control::CpuOnline, _) => {
                    return Err(
                        "cpu_online must be a non-empty list of hotpluggable cores 1..=7".into(),
                    );
                }
                (Control::UfsScheduler, Target::UfsScheduler(name)) if !name.is_empty() => {}
                (Control::UfsScheduler, _) => return Err("empty UFS scheduler".into()),
                (Control::Brightness, Target::Brightness(level)) if (1..=255).contains(&level) => {}
                (Control::Brightness, _) => return Err("brightness is outside 1..=255".into()),
                (Control::Swappiness, Target::Swappiness(value)) if value <= 200 => {}
                (Control::Swappiness, _) => return Err("swappiness is outside 0..=200".into()),
                (Control::Charging, Target::Charging(profile))
                    if crate::charging::CHARGE_PROFILES.contains(&profile) => {}
                (Control::Charging, Target::Charging(profile)) => {
                    return Err(format!("charging profile {profile} is not a Dash tier"));
                }
                (Control::Bypass, Target::Bypass { threshold, .. })
                    if crate::charging::BYPASS_THRESHOLDS.contains(&threshold) => {}
                (Control::Bypass, Target::Bypass { threshold, .. }) => {
                    return Err(format!("bypass threshold {threshold} is not a Dash level"));
                }
                _ => return Err("unsupported control".into()),
            }
        }
        Ok(())
    }
}

/// A stored profile per package.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Config {
    #[serde(default)]
    pub profiles: BTreeMap<String, Profile>,
}

impl Config {
    /// Parse a config document, refusing invalid profiles as a whole rather
    /// than applying a partial one.
    pub fn parse(raw: &str) -> Result<Self, String> {
        let config: Config =
            serde_json::from_str(raw).map_err(|error| format!("app-profiles.json: {error}"))?;
        for (package, profile) in &config.profiles {
            profile
                .validate()
                .map_err(|error| format!("{package}: {error}"))?;
        }
        Ok(config)
    }

    /// Serialize the config in the shape the app reads.
    pub fn json(&self) -> String {
        serde_json::to_string(self).unwrap_or_else(|_| "{\"profiles\":{}}".into())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_valid_profile_parses_and_validates() {
        let raw = r#"{"profiles":{"com.game":{"enabled":true,"gpu":2,"brightness":120,"swappiness":60}}}"#;
        let config = Config::parse(raw).unwrap();
        let profile = &config.profiles["com.game"];
        assert!(profile.enabled);
        assert_eq!(profile.gpu, Some(2));
        assert_eq!(profile.brightness, Some(120));
        assert_eq!(profile.swappiness, Some(60));
        assert_eq!(profile.controls().len(), 3);
    }

    #[test]
    fn invalid_values_are_refused() {
        let bad_level = r#"{"profiles":{"a":{"enabled":true,"brightness":300}}}"#;
        assert!(Config::parse(bad_level).is_err());

        let out_of_slider = r#"{"profiles":{"a":{"enabled":true,"brightness":0}}}"#;
        assert!(
            Config::parse(out_of_slider)
                .unwrap_err()
                .contains("1..=255")
        );

        let inverted = r#"{"profiles":{"a":{"enabled":true,"gpu_range":[1612000,900000]}}}"#;
        assert!(
            Config::parse(inverted)
                .unwrap_err()
                .contains("above maximum")
        );

        let bad_gpu = r#"{"profiles":{"a":{"enabled":true,"gpu":9}}}"#;
        assert!(Config::parse(bad_gpu).unwrap_err().contains("0..=3"));

        let bad_swappiness = r#"{"profiles":{"a":{"enabled":true,"swappiness":201}}}"#;
        assert!(
            Config::parse(bad_swappiness)
                .unwrap_err()
                .contains("0..=200")
        );

        let both_gpu =
            r#"{"profiles":{"a":{"enabled":true,"gpu":2,"gpu_range":[900000,1612000000]}}}"#;
        assert!(
            Config::parse(both_gpu)
                .unwrap_err()
                .contains("cannot both be set")
        );
    }

    #[test]
    fn an_unknown_control_key_is_refused() {
        let unknown = r#"{"profiles":{"a":{"enabled":true,"magic":10}}}"#;
        assert!(Config::parse(unknown).is_err());
    }

    #[test]
    fn every_cpu_cluster_is_validated() {
        let raw = r#"{"profiles":{"a":{"enabled":true,"cpu":{"0":{"governor":"performance"},"7":{"governor":"powersave","range":[1000000,3000000]}}}}}"#;
        let config = Config::parse(raw).unwrap();
        let controls = config.profiles["a"].controls();
        assert_eq!(controls.len(), 3);
        assert!(controls.contains(&(
            Control::CpuGovernor(0),
            Target::CpuGovernor {
                policy: 0,
                name: "performance".into()
            }
        )));
        assert!(controls.contains(&(
            Control::CpuRange(7),
            Target::CpuRange {
                policy: 7,
                min_khz: 1000000,
                max_khz: 3000000
            }
        )));

        let bad = r#"{"profiles":{"a":{"enabled":true,"cpu":{"7":{"range":[3000000,1000000]}}}}}"#;
        assert!(Config::parse(bad).unwrap_err().contains("above maximum"));

        let unknown = r#"{"profiles":{"a":{"enabled":true,"cpu":{"3":{"governor":"x"}}}}}"#;
        assert!(
            Config::parse(unknown)
                .unwrap_err()
                .contains("not a Dash cluster")
        );

        let not_a_number = r#"{"profiles":{"a":{"enabled":true,"cpu":{"big":{"governor":"x"}}}}}"#;
        assert!(
            Config::parse(not_a_number)
                .unwrap_err()
                .contains("policy number")
        );
    }

    #[test]
    fn a_profile_with_gpu_governor_ufs_and_cores_is_validated() {
        let raw = r#"{"profiles":{"a":{"enabled":true,"gpu_governor":"performance","ufs_scheduler":"kyber","cpu_online":[1,2,3,4,7]}}}"#;
        let config = Config::parse(raw).unwrap();
        let profile = &config.profiles["a"];
        assert_eq!(profile.gpu_governor.as_deref(), Some("performance"));
        assert_eq!(profile.ufs_scheduler.as_deref(), Some("kyber"));
        assert_eq!(profile.cpu_online, Some(vec![1, 2, 3, 4, 7]));
        assert_eq!(profile.controls().len(), 3);

        let core_zero = r#"{"profiles":{"a":{"enabled":true,"cpu_online":[0, 4, 7]}}}"#;
        assert!(Config::parse(core_zero).is_err());

        let duplicate = r#"{"profiles":{"a":{"enabled":true,"cpu_online":[1,1]}}}"#;
        assert!(Config::parse(duplicate).unwrap_err().contains("twice"));

        let empty_cores = r#"{"profiles":{"a":{"enabled":true,"cpu_online":[]}}}"#;
        assert!(Config::parse(empty_cores).is_err());

        let no_policy7 = r#"{"profiles":{"a":{"enabled":true,"cpu_online":[1,4]}}}"#;
        assert!(
            Config::parse(no_policy7)
                .unwrap_err()
                .contains("every policy")
        );
    }

    #[test]
    fn config_round_trips_through_json() {
        let config =
            Config::parse(r#"{"profiles":{"com.game":{"enabled":true,"gpu":2}}}"#).unwrap();
        assert_eq!(Config::parse(&config.json()).unwrap(), config);
    }
}
