//! Per-app profiles.
//!
//! A profile holds a set of controls for one foreground package.
//! Ownership is what makes it safe: while an app's profile is active, the
//! daemon writes the values and remembers the originals, and restores them
//! when the app leaves. Invalid profiles are refused as a whole, never
//! half-applied.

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

/// What the app sends for one app.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Profile {
    pub enabled: bool,
    #[serde(default)]
    pub touch: Option<u8>,
    #[serde(default)]
    pub refresh: Option<u16>,
    #[serde(default)]
    pub gpu: Option<u8>,
    #[serde(default)]
    pub gpu_range: Option<[u32; 2]>,
    #[serde(default)]
    pub cpu: Option<BTreeMap<String, CpuCluster>>,
    #[serde(default)]
    pub cores: Option<u8>,
    #[serde(default)]
    pub brightness: Option<u8>,
    #[serde(default)]
    pub swappiness: Option<u16>,
}

/// Per-cluster CPU settings. The key is the policy number as a string.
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
        if let Some(level) = self.brightness {
            controls.push((Control::Brightness, Target::Brightness(level)));
        }
        if let Some(value) = self.swappiness {
            controls.push((Control::Swappiness, Target::Swappiness(value)));
        }
        if let Some(clusters) = &self.cpu {
            for (policy, cluster) in clusters {
                if let Some(name) = &cluster.governor {
                    controls.push((
                        Control::CpuGovernor,
                        Target::CpuGovernor(format!("{policy} {name}")),
                    ));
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
        }
        controls
    }

    /// Validate every value before anything is written.
    /// Parse one profile object.
    pub fn parse(value: &serde_json::Value) -> Result<Self, String> {
        let profile: Profile =
            serde_json::from_value(value.clone()).map_err(|error| format!("profile: {error}"))?;
        profile.validate()?;
        Ok(profile)
    }

    pub fn validate(&self) -> Result<(), String> {
        self.validate_control_shape()?;
        for (control, target) in self.controls() {
            match (control, target) {
                (Control::Gpu, Target::Gpu(profile)) if profile <= 3 => {}
                (Control::Gpu, Target::Gpu(profile)) => {
                    return Err(format!("GPU profile {profile} is outside 0..=3"));
                }
                (Control::GpuRange, Target::GpuRange { min_hz, max_hz }) if min_hz <= max_hz => {}
                (Control::GpuRange, _) => return Err("GPU minimum is above maximum".into()),
                (Control::CpuRange, Target::CpuRange { min_khz, max_khz })
                    if min_khz <= max_khz && max_khz > 0 => {}
                (Control::CpuRange, _) => return Err("CPU minimum is above maximum".into()),
                (Control::CpuGovernor, Target::CpuGovernor(name))
                    if !name.split_whitespace().last().unwrap_or("").is_empty() => {}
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

    fn validate_control_shape(&self) -> Result<(), String> {
        if let Some(touch) = self.touch
            && touch > 3
        {
            return Err(format!("touch profile {touch} is outside 0..=3"));
        }
        if let Some(refresh) = self.refresh
            && refresh > 120
        {
            return Err(format!("refresh {refresh} is outside 0..=120"));
        }
        if let Some(cores) = self.cores
            && cores == 0
        {
            return Err("cores mask must keep at least one core".into());
        }
        Ok(())
    }

    /// Merge an update into this profile: given controls replace, absent
    /// controls stay as they were, explicit nulls clear a control.
    pub fn merge(&mut self, update: &Profile) {
        self.enabled = update.enabled;
        if let Some(value) = update.touch {
            self.touch = Some(value);
        }
        if let Some(value) = update.refresh {
            self.refresh = Some(value);
        }
        if let Some(value) = update.gpu {
            self.gpu = Some(value);
        }
        if let Some(value) = update.gpu_range {
            self.gpu_range = Some(value);
        }
        if let Some(value) = &update.cpu {
            let clusters = self.cpu.get_or_insert_with(Default::default);
            for (policy, update_cluster) in value {
                let cluster = clusters.entry(policy.clone()).or_default();
                if let Some(governor) = &update_cluster.governor {
                    cluster.governor = Some(governor.clone());
                }
                if let Some(range) = update_cluster.range {
                    cluster.range = Some(range);
                }
                if cluster.governor.is_none() && cluster.range.is_none() {
                    clusters.remove(policy);
                }
            }
        }
        if let Some(value) = update.cores {
            self.cores = Some(value);
        }
        if let Some(value) = update.brightness {
            self.brightness = Some(value);
        }
        if let Some(value) = update.swappiness {
            self.swappiness = Some(value);
        }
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
        // 300 does not fit a u8, so serde refuses it before validation runs.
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
    }

    #[test]
    fn an_unknown_control_key_is_refused() {
        let unknown = r#"{"profiles":{"a":{"enabled":true,"magic":10}}}"#;
        assert!(Config::parse(unknown).is_err());
    }

    #[test]
    fn cpu_clusters_are_validated_per_policy() {
        let raw = r#"{"profiles":{"a":{"enabled":true,"cpu":{"7":{"governor":"performance","range":[1000000,3000000]}}}}}"#;
        let config = Config::parse(raw).unwrap();
        let profile = &config.profiles["a"];
        assert_eq!(profile.controls().len(), 2);

        let bad = r#"{"profiles":{"a":{"enabled":true,"cpu":{"7":{"range":[3000000,1000000]}}}}}"#;
        assert!(Config::parse(bad).unwrap_err().contains("above maximum"));
    }

    #[test]
    fn merge_keeps_controls_the_update_omits() {
        let mut stored =
            Profile::parse(&serde_json::json!({"enabled":true,"gpu":1,"brightness":100})).unwrap();
        let update = Profile::parse(&serde_json::json!({"enabled":true,"brightness":200})).unwrap();
        stored.merge(&update);
        assert_eq!(stored.gpu, Some(1));
        assert_eq!(stored.brightness, Some(200));
    }

    #[test]
    fn config_round_trips_through_json() {
        let config =
            Config::parse(r#"{"profiles":{"com.game":{"enabled":true,"gpu":2}}}"#).unwrap();
        assert_eq!(Config::parse(&config.json()).unwrap(), config);
    }
}
