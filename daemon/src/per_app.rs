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
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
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
    Touch,
    DisplayColor,
    DisplayTemp,
    DisplaySunlight,
    DisplaySilky,
    DisplayVideo,
    DisplayDolby,
    DisplayExpert,
    Resolution,
    Zram,
    MemoryDvfs,
    Refresh,
    Fpsgo,
    ChargeLimit,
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
            Self::Touch => "touch".into(),
            Self::DisplayColor => "displayColor".into(),
            Self::DisplayTemp => "displayTemp".into(),
            Self::DisplaySunlight => "sunlight".into(),
            Self::DisplaySilky => "silky".into(),
            Self::DisplayVideo => "video".into(),
            Self::DisplayDolby => "dolby".into(),
            Self::DisplayExpert => "displayExpert".into(),
            Self::Resolution => "resolution".into(),
            Self::Zram => "zram".into(),
            Self::MemoryDvfs => "memoryDvfs".into(),
            Self::Refresh => "refresh".into(),
            Self::Fpsgo => "fpsgo".into(),
            Self::ChargeLimit => "chargeLimit".into(),
        }
    }

    /// The control with this wire name, if any.
    pub fn from_name(name: &str) -> Option<Self> {
        match name {
            "gpu" => Some(Self::Gpu),
            "gpuRange" => Some(Self::GpuRange),
            "gpuGovernor" => Some(Self::GpuGovernor),
            "cpuOnline" => Some(Self::CpuOnline),
            "ufsScheduler" => Some(Self::UfsScheduler),
            "brightness" => Some(Self::Brightness),
            "swappiness" => Some(Self::Swappiness),
            "charging" => Some(Self::Charging),
            "bypass" => Some(Self::Bypass),
            "touch" => Some(Self::Touch),
            "displayColor" => Some(Self::DisplayColor),
            "displayTemp" => Some(Self::DisplayTemp),
            "sunlight" => Some(Self::DisplaySunlight),
            "silky" => Some(Self::DisplaySilky),
            "video" => Some(Self::DisplayVideo),
            "dolby" => Some(Self::DisplayDolby),
            "displayExpert" => Some(Self::DisplayExpert),
            "resolution" => Some(Self::Resolution),
            "zram" => Some(Self::Zram),
            "memoryDvfs" => Some(Self::MemoryDvfs),
            "refresh" => Some(Self::Refresh),
            "fpsgo" => Some(Self::Fpsgo),
            "chargeLimit" => Some(Self::ChargeLimit),
            other => {
                if let Some(policy) = other.strip_prefix("cpuRange") {
                    return policy
                        .parse::<i32>()
                        .ok()
                        .filter(|policy| is_cpu_policy(*policy))
                        .map(Self::CpuRange);
                }
                let policy = other.strip_prefix("cpuGovernor")?.parse::<i32>().ok()?;
                is_cpu_policy(policy).then_some(Self::CpuGovernor(policy))
            }
        }
    }
}

/// Control targets in the units the app speaks.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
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
    Touch(i32),
    DisplayColor(i32),
    DisplayTemp(i32),
    DisplayToggle {
        feature: String,
        enabled: bool,
    },
    DisplayExpert {
        gamut: i32,
        channels: Vec<i32>,
    },
    Resolution {
        width: i64,
        height: i64,
        density: i64,
    },
    Zram {
        mb: i32,
        algorithm: String,
    },
    MemoryDvfs {
        min_hz: u64,
        max_hz: u64,
    },
    Refresh(i32),
    Fpsgo(bool),
    ChargeLimit(i32),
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
            Self::Touch(profile) => json!({"profile": profile}),
            Self::DisplayColor(mode) => json!({"mode": mode}),
            Self::DisplayTemp(mode) => json!({"mode": mode}),
            Self::DisplayToggle { feature, enabled } => {
                json!({"feature": feature, "enabled": enabled})
            }
            Self::DisplayExpert { gamut, channels } => {
                json!({"gamut": gamut, "channels": channels})
            }
            Self::Resolution {
                width,
                height,
                density,
            } => json!({"width": width, "height": height, "density": density}),
            Self::Zram { mb, algorithm } => json!({"sizeMB": mb, "algorithm": algorithm}),
            Self::MemoryDvfs { min_hz, max_hz } => json!({"minHz": min_hz, "maxHz": max_hz}),
            Self::Refresh(hz) => json!({"hz": hz}),
            Self::Fpsgo(enabled) => json!({"enabled": enabled}),
            Self::ChargeLimit(percent) => json!({"limit": percent}),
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
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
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
    /// Touch report rate in hertz: 120, 240, or 1000 (1 ms interpolated
    /// output while the panel stays at 240 Hz).
    #[serde(default)]
    pub touch: Option<i32>,
    /// Colour mode: -1 ROM, 0 Original PRO, 1 vivid, 2 saturated.
    #[serde(default)]
    pub display_color: Option<i32>,
    /// White balance: -1 ROM, 1 cool, 2 neutral, 3 warm.
    #[serde(default)]
    pub display_temp: Option<i32>,
    #[serde(default)]
    pub sunlight: Option<bool>,
    #[serde(default)]
    pub silky: Option<bool>,
    #[serde(default)]
    pub video: Option<bool>,
    #[serde(default)]
    pub dolby: Option<bool>,
    /// Expert calibration, only valid with Original PRO.
    #[serde(default)]
    pub display_expert: Option<ExpertSetting>,
    #[serde(default)]
    pub resolution: Option<ResolutionSetting>,
    #[serde(default)]
    pub zram: Option<ZramSetting>,
    /// Memory DVFS window in hertz.
    #[serde(default)]
    pub memory_dvfs: Option<[u64; 2]>,
    /// Panel refresh rate in hertz.
    #[serde(default)]
    pub refresh: Option<i32>,
    /// MediaTek FPSGO frame scheduler switch.
    #[serde(default)]
    pub fpsgo: Option<bool>,
    /// Stop charging at this battery level; 0 clears the limit.
    #[serde(default)]
    pub charge_limit: Option<i32>,
}

/// Expert calibration inside a profile.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ExpertSetting {
    pub gamut: i32,
    pub channels: Vec<i32>,
}

/// Canvas override inside a profile.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ResolutionSetting {
    pub width: i64,
    pub height: i64,
    pub density: i64,
}

/// ZRAM configuration inside a profile.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ZramSetting {
    pub size_mb: i32,
    pub algorithm: String,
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
        if let Some(hz) = self.touch {
            controls.push((Control::Touch, Target::Touch(hz)));
        }
        if let Some(mode) = self.display_color {
            controls.push((Control::DisplayColor, Target::DisplayColor(mode)));
        }
        if let Some(mode) = self.display_temp {
            controls.push((Control::DisplayTemp, Target::DisplayTemp(mode)));
        }
        for (name, enabled, control) in [
            ("sunlight", self.sunlight, Control::DisplaySunlight),
            ("silky", self.silky, Control::DisplaySilky),
            ("video", self.video, Control::DisplayVideo),
            ("dolby", self.dolby, Control::DisplayDolby),
        ] {
            if let Some(enabled) = enabled {
                controls.push((
                    control,
                    Target::DisplayToggle {
                        feature: name.to_string(),
                        enabled,
                    },
                ));
            }
        }
        if let Some(expert) = &self.display_expert {
            controls.push((
                Control::DisplayExpert,
                Target::DisplayExpert {
                    gamut: expert.gamut,
                    channels: expert.channels.clone(),
                },
            ));
        }
        if let Some(canvas) = &self.resolution {
            controls.push((
                Control::Resolution,
                Target::Resolution {
                    width: canvas.width,
                    height: canvas.height,
                    density: canvas.density,
                },
            ));
        }
        if let Some(zram) = &self.zram {
            controls.push((
                Control::Zram,
                Target::Zram {
                    mb: zram.size_mb,
                    algorithm: zram.algorithm.clone(),
                },
            ));
        }
        if let Some([min, max]) = self.memory_dvfs {
            controls.push((
                Control::MemoryDvfs,
                Target::MemoryDvfs {
                    min_hz: min,
                    max_hz: max,
                },
            ));
        }
        if let Some(hz) = self.refresh {
            controls.push((Control::Refresh, Target::Refresh(hz)));
        }
        if let Some(enabled) = self.fpsgo {
            controls.push((Control::Fpsgo, Target::Fpsgo(enabled)));
        }
        if let Some(percent) = self.charge_limit {
            controls.push((Control::ChargeLimit, Target::ChargeLimit(percent)));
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
                (Control::Touch, Target::Touch(hz)) if crate::touch::RATES.contains(&hz) => {}
                (Control::Touch, Target::Touch(hz)) => {
                    return Err(format!(
                        "touch rate {hz} is not one of {:?}",
                        crate::touch::RATES
                    ));
                }
                (Control::DisplayColor, Target::DisplayColor(mode))
                    if crate::display_studio::COLOR_MODES.contains(&mode) => {}
                (Control::DisplayColor, Target::DisplayColor(mode)) => {
                    return Err(format!("display colour {mode} is not a Dash mode"));
                }
                (Control::DisplayTemp, Target::DisplayTemp(mode))
                    if crate::display_studio::TEMPERATURES.contains(&mode) => {}
                (Control::DisplayTemp, Target::DisplayTemp(mode)) => {
                    return Err(format!("display temperature {mode} is not a Dash mode"));
                }
                (Control::DisplaySunlight, Target::DisplayToggle { feature, .. })
                | (Control::DisplaySilky, Target::DisplayToggle { feature, .. })
                | (Control::DisplayVideo, Target::DisplayToggle { feature, .. })
                | (Control::DisplayDolby, Target::DisplayToggle { feature, .. })
                    if crate::display_studio::toggle_case(feature.as_str()).is_some() => {}
                (Control::DisplaySunlight, _)
                | (Control::DisplaySilky, _)
                | (Control::DisplayVideo, _)
                | (Control::DisplayDolby, _) => {
                    return Err("a display toggle needs a known feature".into());
                }
                (Control::DisplayExpert, Target::DisplayExpert { gamut, channels })
                    if (1..=3).contains(&gamut)
                        && channels.len() == crate::display_studio::EXPERT_DEFAULTS.len() =>
                {
                    for (index, value) in channels.iter().enumerate() {
                        let channel = index as i32 + 1;
                        if crate::display_studio::channel_bounds(channel)
                            .is_some_and(|(min, max)| !(min..=max).contains(value))
                        {
                            return Err(format!("expert channel {channel} is out of range"));
                        }
                    }
                }
                (Control::DisplayExpert, Target::DisplayExpert { .. }) => {
                    return Err("expert calibration needs gamut 1..=3 and 8 channels".into());
                }
                (
                    Control::Resolution,
                    Target::Resolution {
                        width,
                        height,
                        density,
                    },
                ) => {
                    crate::resolution::valid(width, height, density)?;
                }
                (Control::Resolution, _) => return Err("resolution control needs a canvas".into()),
                (Control::Zram, Target::Zram { mb, algorithm })
                    if (0..=crate::zram::MAX_MB).contains(&mb)
                        && mb % 128 == 0
                        && crate::zram::KNOWN_ALGORITHMS.contains(&algorithm.as_str()) => {}
                (Control::Zram, Target::Zram { mb, algorithm }) => {
                    return Err(format!(
                        "ZRAM {mb} MiB with {algorithm} is not a 128 MiB step of a known algorithm"
                    ));
                }
                (Control::MemoryDvfs, Target::MemoryDvfs { min_hz, max_hz })
                    if min_hz <= max_hz && max_hz > 0 => {}
                (Control::MemoryDvfs, _) => {
                    return Err("memory DVFS minimum is above maximum".into());
                }
                (Control::Refresh, Target::Refresh(hz)) if (10..=240).contains(&hz) => {}
                (Control::Refresh, _) => return Err("refresh rate is outside 10..=240".into()),
                (Control::Fpsgo, Target::Fpsgo(_)) => {}
                (Control::ChargeLimit, Target::ChargeLimit(percent)) => {
                    crate::charging::validate_charge_limit(percent)?;
                }
                _ => return Err("unsupported control".into()),
            }
        }
        Ok(())
    }
}

/// A stored profile per package, plus reusable presets.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Config {
    #[serde(default)]
    pub profiles: BTreeMap<String, Profile>,
    /// Named global presets, applied with `ACTION preset.apply <name>`.
    #[serde(default)]
    pub presets: BTreeMap<String, Profile>,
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
        for (name, profile) in &config.presets {
            profile
                .validate()
                .map_err(|error| format!("preset {name}: {error}"))?;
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
    fn a_profile_with_the_hub_controls_is_validated() {
        let raw = r#"{"profiles":{"a":{"enabled":true,"touch":240,"display_color":0,"display_temp":2,"sunlight":true,"silky":false,"video":true,"dolby":false,"display_expert":{"gamut":1,"channels":[255,255,255,0,0,0,50,262]},"resolution":{"width":1080,"height":2338,"density":440},"zram":{"size_mb":8192,"algorithm":"lz4"}}}}"#;
        let config = Config::parse(raw).unwrap();
        let profile = &config.profiles["a"];
        assert_eq!(profile.touch, Some(240));
        assert_eq!(profile.display_color, Some(0));
        assert_eq!(profile.sunlight, Some(true));
        assert_eq!(profile.resolution.as_ref().unwrap().height, 2338);
        assert_eq!(profile.zram.as_ref().unwrap().size_mb, 8192);
        // touch, colour, temp, 4 toggles, expert, resolution and zram.
        assert_eq!(profile.controls().len(), 10);

        let bad_rate = r#"{"profiles":{"a":{"enabled":true,"touch":480}}}"#;
        assert!(Config::parse(bad_rate).unwrap_err().contains("touch rate"));
        // 1000 Hz is the resampled output mode and is a valid profile rate.
        let resampled =
            Config::parse(r#"{"profiles":{"a":{"enabled":true,"touch":1000}}}"#).unwrap();
        assert_eq!(resampled.profiles["a"].touch, Some(1000));

        let bad_expert = r#"{"profiles":{"a":{"enabled":true,"display_expert":{"gamut":1,"channels":[255,255,255,0,60,0,50,262]}}}}"#;
        assert!(Config::parse(bad_expert).is_err());

        let bad_canvas = r#"{"profiles":{"a":{"enabled":true,"resolution":{"width":4000,"height":2338,"density":440}}}}"#;
        assert!(Config::parse(bad_canvas).is_err());

        let bad_zram =
            r#"{"profiles":{"a":{"enabled":true,"zram":{"size_mb":100,"algorithm":"lz4"}}}}"#;
        assert!(Config::parse(bad_zram).is_err());

        let unknown_algorithm =
            r#"{"profiles":{"a":{"enabled":true,"zram":{"size_mb":8192,"algorithm":"brotli"}}}}"#;
        assert!(Config::parse(unknown_algorithm).is_err());
    }

    #[test]
    fn config_round_trips_through_json() {
        let config =
            Config::parse(r#"{"profiles":{"com.game":{"enabled":true,"gpu":2}}}"#).unwrap();
        assert_eq!(Config::parse(&config.json()).unwrap(), config);
    }

    #[test]
    fn fpsgo_is_a_profile_control_and_names_map_both_ways() {
        let config =
            Config::parse(r#"{"profiles":{"a":{"enabled":true,"fpsgo":false,"charge_limit":80}}}"#)
                .unwrap();
        let profile = &config.profiles["a"];
        assert_eq!(profile.fpsgo, Some(false));
        assert_eq!(profile.charge_limit, Some(80));
        assert_eq!(
            profile.controls(),
            vec![
                (Control::Fpsgo, Target::Fpsgo(false)),
                (Control::ChargeLimit, Target::ChargeLimit(80))
            ]
        );
        for bad in [-1, 49, 101] {
            let raw = format!(r#"{{"profiles":{{"a":{{"enabled":true,"charge_limit":{bad}}}}}}}"#);
            assert!(Config::parse(&raw).is_err(), "{bad}");
        }
        for name in [
            "gpu",
            "gpuRange",
            "gpuGovernor",
            "cpuRange0",
            "cpuRange4",
            "cpuRange7",
            "cpuGovernor0",
            "cpuGovernor4",
            "cpuGovernor7",
            "cpuOnline",
            "ufsScheduler",
            "brightness",
            "swappiness",
            "charging",
            "bypass",
            "touch",
            "displayColor",
            "displayTemp",
            "sunlight",
            "silky",
            "video",
            "dolby",
            "displayExpert",
            "resolution",
            "zram",
            "memoryDvfs",
            "refresh",
            "fpsgo",
            "chargeLimit",
        ] {
            let control = Control::from_name(name).unwrap_or_else(|| panic!("{name}"));
            assert_eq!(control.name(), name);
        }
        assert_eq!(Control::from_name("cpuRange3"), None);
        assert_eq!(Control::from_name("nope"), None);
    }
}
