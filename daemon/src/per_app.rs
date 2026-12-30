//! Per-app profiles.
//!
//! A profile holds a set of controls for one foreground package. Ownership is
//! what makes it safe: while an app's profile is active, the daemon writes the
//! values, remembers the originals, and restores them when the app leaves.
//! Invalid profiles are refused as a whole, never half-applied.

use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

/// One controllable knob.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Control {
    Gpu,
    GpuRange,
    CpuRange,
    CpuGovernor,
    Brightness,
    Swappiness,
}

impl Control {
    /// The wire name used in the status report.
    pub fn name(self) -> &'static str {
        match self {
            Self::Gpu => "gpu",
            Self::GpuRange => "gpuRange",
            Self::CpuRange => "cpuRange",
            Self::CpuGovernor => "cpuGovernor",
            Self::Brightness => "brightness",
            Self::Swappiness => "swappiness",
        }
    }
}

/// Control targets in the units the app speaks.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Target {
    Gpu(u8),
    GpuRange { min_hz: u64, max_hz: u64 },
    CpuRange { min_khz: u32, max_khz: u32 },
    CpuGovernor(String),
    Brightness(u8),
    Swappiness(u16),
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
    /// The big cluster (policy7) on Dash.
    #[serde(default)]
    pub cpu_7: Option<CpuCluster>,
    #[serde(default)]
    pub brightness: Option<u8>,
    #[serde(default)]
    pub swappiness: Option<u16>,
}

/// Settings for the policy7 cluster.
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
        if let Some(cluster) = &self.cpu_7 {
            if let Some(name) = &cluster.governor {
                controls.push((Control::CpuGovernor, Target::CpuGovernor(name.clone())));
            }
            if let Some([min, max]) = cluster.range {
                controls.push((
                    Control::CpuRange,
                    Target::CpuRange {
                        min_khz: min,
                        max_khz: max,
                    },
                ));
            }
        }
        if let Some(level) = self.brightness {
            controls.push((Control::Brightness, Target::Brightness(level)));
        }
        if let Some(value) = self.swappiness {
            controls.push((Control::Swappiness, Target::Swappiness(value)));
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
        for (control, target) in self.controls() {
            match (control, target) {
                (Control::Gpu, Target::Gpu(profile)) if profile <= 3 => {}
                (Control::Gpu, Target::Gpu(profile)) => {
                    return Err(format!("GPU profile {profile} is outside 0..=3"));
                }
                (Control::GpuRange, Target::GpuRange { min_hz, max_hz })
                    if min_hz <= max_hz && max_hz > 0 => {}
                (Control::GpuRange, _) => return Err("GPU minimum is above maximum".into()),
                (Control::CpuRange, Target::CpuRange { min_khz, max_khz })
                    if min_khz <= max_khz && max_khz > 0 => {}
                (Control::CpuRange, _) => return Err("CPU minimum is above maximum".into()),
                (Control::CpuGovernor, Target::CpuGovernor(name)) if !name.is_empty() => {}
                (Control::CpuGovernor, _) => return Err("empty CPU governor".into()),
                (Control::Brightness, Target::Brightness(level)) if (1..=255).contains(&level) => {}
                (Control::Brightness, _) => return Err("brightness is outside 1..=255".into()),
                (Control::Swappiness, Target::Swappiness(value)) if value <= 200 => {}
                (Control::Swappiness, _) => return Err("swappiness is outside 0..=200".into()),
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
    fn cpu_7_cluster_is_validated() {
        let raw = r#"{"profiles":{"a":{"enabled":true,"cpu_7":{"governor":"performance","range":[1000000,3000000]}}}}"#;
        let config = Config::parse(raw).unwrap();
        assert_eq!(config.profiles["a"].controls().len(), 2);

        let bad = r#"{"profiles":{"a":{"enabled":true,"cpu_7":{"range":[3000000,1000000]}}}}"#;
        assert!(Config::parse(bad).unwrap_err().contains("above maximum"));
    }

    #[test]
    fn config_round_trips_through_json() {
        let config =
            Config::parse(r#"{"profiles":{"com.game":{"enabled":true,"gpu":2}}}"#).unwrap();
        assert_eq!(Config::parse(&config.json()).unwrap(), config);
    }
}
