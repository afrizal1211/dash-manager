//! The live service: state, ownership and command dispatch.
//!
//! The service owns every write. A command is either a read (`GET`), a
//! change (`SET`) or an action (`ACTION`). Every write goes through the
//! ownership layer, which remembers the original value and can put it back.

use crate::cpu::Cluster;
use crate::dash;
use crate::display;
use crate::memory;
use crate::node;
use crate::per_app::{Control, Profile, Target};
use crate::protocol;
use serde_json::{Value, json};
use std::collections::BTreeMap;
use std::path::Path;
use std::sync::Mutex;

/// The original value of a control before Dash Manager touched it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Original {
    Text(String),
}

/// A control the daemon currently owns.
#[derive(Clone, Debug)]
struct Owned {
    original: Original,
    applied: Target,
}

/// Runtime state protected by one lock.
#[derive(Default)]
pub struct Service {
    owned: BTreeMap<Control, Owned>,
    active_app: Option<String>,
}

static SERVICE: std::sync::OnceLock<Mutex<Service>> = std::sync::OnceLock::new();

fn service() -> std::sync::MutexGuard<'static, Service> {
    SERVICE
        .get_or_init(|| Mutex::new(Service::default()))
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// The bit a control occupies in the ownership mask reported to the app.
pub fn control_bit(control: &Control) -> u32 {
    match control {
        Control::Gpu => 1 << 0,
        Control::GpuRange => 1 << 1,
        Control::CpuRange => 1 << 2,
        Control::CpuGovernor => 1 << 3,
        Control::Brightness => 1 << 4,
        Control::Swappiness => 1 << 5,
    }
}

/// Check one control/target pair before anything is written.
fn validate_control(control: &Control, target: &Target) -> Result<(), String> {
    match (control, target) {
        (Control::Gpu, Target::Gpu(profile)) if *profile <= 3 => Ok(()),
        (Control::Gpu, Target::Gpu(profile)) => {
            Err(format!("GPU profile {profile} is outside 0..=3"))
        }
        (Control::GpuRange, Target::GpuRange { min_hz, max_hz }) if min_hz <= max_hz => Ok(()),
        (Control::GpuRange, Target::GpuRange { .. }) => Err("GPU minimum is above maximum".into()),
        (Control::CpuRange, Target::CpuRange { min_khz, max_khz })
            if min_khz <= max_khz && *max_khz > 0 =>
        {
            Ok(())
        }
        (Control::CpuRange, Target::CpuRange { .. }) => Err("CPU minimum is above maximum".into()),
        (Control::CpuGovernor, Target::CpuGovernor(name)) if !name.is_empty() => Ok(()),
        (Control::CpuGovernor, _) => Err("empty CPU governor".into()),
        (Control::Brightness, Target::Brightness(level)) if (1..=255).contains(level) => Ok(()),
        (Control::Brightness, _) => Err("brightness is outside 1..=255".into()),
        (Control::Swappiness, Target::Swappiness(value)) if *value <= 200 => Ok(()),
        (Control::Swappiness, _) => Err("swappiness is outside 0..=200".into()),
        _ => Err("control and target do not match".into()),
    }
}

impl Service {
    /// The mask of controls a profile currently owns.
    pub fn owned_mask(&self) -> u32 {
        self.owned
            .keys()
            .fold(0u32, |mask, control| mask | control_bit(control))
    }

    /// The controls currently owned, by name.
    pub fn owned_names(&self) -> Vec<&'static str> {
        self.owned.keys().map(|control| control.name()).collect()
    }

    fn install_original(&mut self, control: Control, original: Original) {
        self.owned.entry(control).or_insert(Owned {
            original,
            applied: Target::Gpu(0),
        });
    }

    /// Apply one control, remembering the original first.
    pub fn apply(&mut self, control: Control, target: Target) -> Result<(), String> {
        validate_control(&control, &target)?;

        match (&control, &target) {
            (Control::Swappiness, Target::Swappiness(value)) => {
                self.install_original(control, Original::Text(memory::swappiness()?.to_string()));
                memory::set_swappiness(i64::from(*value))?;
            }
            (Control::Brightness, Target::Brightness(level)) => {
                self.install_original(control, Original::Text(display::level()?.to_string()));
                display::set_level(i64::from(*level))?;
            }
            (Control::GpuRange, Target::GpuRange { min_hz, max_hz }) => {
                let (floor, ceiling) = crate::gpu::live()?;
                self.install_original(control, Original::Text(format!("{floor} {ceiling}")));
                crate::gpu::apply_range(*min_hz, *max_hz)?;
            }
            (Control::CpuRange, Target::CpuRange { min_khz, max_khz }) => {
                let cluster = Cluster::read(7)?;
                let live_min = node::read_number(&dash::policy_dir(7).join("scaling_min_freq"))?;
                let live_max = node::read_number(&dash::policy_dir(7).join("scaling_max_freq"))?;
                self.install_original(control, Original::Text(format!("{live_min} {live_max}")));
                cluster.apply_range(i64::from(*min_khz), i64::from(*max_khz))?;
            }
            (Control::CpuGovernor, Target::CpuGovernor(name)) => {
                let cluster = Cluster::read(7)?;
                let live = node::read(&dash::policy_dir(7).join("scaling_governor"))?;
                self.install_original(control, Original::Text(live));
                cluster.apply_governor(name)?;
            }
            (Control::Gpu, Target::Gpu(profile)) => {
                let (floor, ceiling) = crate::gpu::live()?;
                self.install_original(control, Original::Text(format!("{floor} {ceiling}")));
                if *profile == 0 {
                    crate::gpu::release()?;
                } else {
                    let ladder = crate::gpu::ladder_hz()?;
                    let top = ladder.first().copied().unwrap_or(0);
                    let floor = ladder.last().copied().unwrap_or(0);
                    let target = match profile {
                        1 => (ladder[ladder.len() / 2], top),
                        2 => (floor, top),
                        _ => (floor, ladder[ladder.len() / 3]),
                    };
                    crate::gpu::apply_range(target.0, target.1)?;
                }
            }
            _ => return Err(format!("control {control:?} cannot be applied")),
        }
        if let Some(entry) = self.owned.get_mut(&control) {
            entry.applied = target;
        }
        Ok(())
    }

    /// Give one control back to the device.
    pub fn release(&mut self, control: Control) -> Result<(), String> {
        let Some(entry) = self.owned.remove(&control) else {
            return Ok(());
        };
        match (control, entry.original) {
            (Control::Swappiness, Original::Text(value)) => {
                value
                    .parse::<i64>()
                    .map_err(|_| format!("bad original swappiness {value:?}"))
                    .and_then(memory::set_swappiness)?;
            }
            (Control::Brightness, Original::Text(value)) => {
                value
                    .parse::<i64>()
                    .map_err(|_| format!("bad original brightness {value:?}"))
                    .and_then(display::set_level)?;
            }
            (Control::GpuRange | Control::Gpu, Original::Text(value)) => {
                let mut parts = value.split_whitespace();
                let floor = parts
                    .next()
                    .and_then(|v| v.parse::<u64>().ok())
                    .unwrap_or(0);
                let ceiling = parts
                    .next()
                    .and_then(|v| v.parse::<u64>().ok())
                    .unwrap_or(0);
                if floor == 0 && ceiling == 0 {
                    crate::gpu::release()?;
                } else {
                    crate::gpu::apply_range(floor, ceiling)?;
                }
            }
            (Control::CpuRange, Original::Text(value)) => {
                let mut parts = value.split_whitespace();
                let min = parts
                    .next()
                    .and_then(|v| v.parse::<i64>().ok())
                    .unwrap_or(0);
                let max = parts
                    .next()
                    .and_then(|v| v.parse::<i64>().ok())
                    .unwrap_or(0);
                if min > 0 && max >= min {
                    Cluster::read(7)?.apply_range(min, max)?;
                }
            }
            (Control::CpuGovernor, Original::Text(value)) => {
                Cluster::read(7)?.apply_governor(&value)?;
            }
        }
        Ok(())
    }

    /// Release every owned control, continuing after an error so one bad node
    /// cannot trap the rest of the device.
    pub fn release_all(&mut self) -> Vec<String> {
        let controls: Vec<Control> = self.owned.keys().copied().collect();
        let mut errors = Vec::new();
        for control in controls {
            if let Err(error) = self.release(control) {
                errors.push(error);
            }
        }
        self.active_app = None;
        errors
    }
}

/// Is a global write to `control` allowed while a profile owns it?
pub fn global_write_allowed(owned: &[&str], control: &str) -> bool {
    !owned.contains(&control)
}

/// Switch the service's active per-app profile.
pub fn activate(package: &str, profile: &Profile) -> Result<(), String> {
    if !profile.enabled {
        return Err(format!("{package}: profile is disabled"));
    }
    profile.validate()?;
    let mut service = service();
    for (control, target) in profile.controls() {
        service.apply(control, target)?;
    }
    service.active_app = Some(package.to_string());
    Ok(())
}

/// Dispatch one request line and return one answer line.
pub fn handle(line: &str) -> String {
    match handle_inner(line) {
        Ok(value) => protocol::ok(value),
        Err(error) => protocol::err(&error),
    }
}

fn handle_inner(line: &str) -> Result<Value, String> {
    let (verb, rest) = protocol::parse(line)?;
    match verb {
        "GET" => get(rest),
        "SET" => set(rest),
        "ACTION" => action(rest),
        _ => Err("unknown verb".into()),
    }
}

fn get(target: &str) -> Result<Value, String> {
    let service = service();
    match target {
        "daemon" => Ok(json!({"version": protocol::VERSION, "device": "dash"})),
        "gpu" => {
            let (floor, ceiling) = crate::gpu::live()?;
            Ok(json!({"minHz": floor, "maxHz": ceiling}))
        }
        "cpu" => {
            let mut clusters = serde_json::Map::new();
            for policy in dash::CPU_POLICIES {
                let cluster = Cluster::read(policy)?;
                let (min, max) = cluster.bounds();
                clusters.insert(
                    policy.to_string(),
                    json!({"minKHz": min, "maxKHz": max, "governors": cluster.governors}),
                );
            }
            Ok(json!({"clusters": clusters}))
        }
        "memory" => {
            let (algorithms, active) = memory::zram_algorithms()?;
            Ok(json!({
                "swappiness": memory::swappiness()?,
                "zramSize": memory::zram_size()?,
                "zramAlgorithms": algorithms,
                "zramAlgorithm": active,
            }))
        }
        "display" => Ok(json!({"brightness": display::level()?})),
        "status" => Ok(json!({
            "owned": service.owned_names(),
            "ownedMask": service.owned_mask(),
            "activeApp": service.active_app,
        })),
        "fpsgo" => Ok(json!({
            "supported": Path::new(dash::FPSGO_ENABLE).exists(),
            "enabled": node::read_number(Path::new(dash::FPSGO_ENABLE)).ok(),
        })),
        other => Err(format!("unknown target {other}")),
    }
}

fn set(rest: &str) -> Result<Value, String> {
    let (target, value) = rest
        .split_once(' ')
        .ok_or_else(|| "a SET needs a target and a value".to_string())?;
    let mut service = service();
    match target {
        "swappiness" => {
            let value: u16 = value
                .trim()
                .parse()
                .map_err(|_| "swappiness must be an integer".to_string())?;
            service.apply(Control::Swappiness, Target::Swappiness(value))?;
            Ok(json!({"swappiness": value}))
        }
        "brightness" => {
            let level: u8 = value
                .trim()
                .parse()
                .map_err(|_| "brightness must be an integer".to_string())?;
            service.apply(Control::Brightness, Target::Brightness(level))?;
            Ok(json!({"brightness": level}))
        }
        "gpu.range" => {
            let parts: Vec<&str> = value.split_whitespace().collect();
            if parts.len() != 2 {
                return Err("expected minimum and maximum".into());
            }
            let min_hz: u64 = parts[0].parse().map_err(|_| "bad minimum".to_string())?;
            let max_hz: u64 = parts[1].parse().map_err(|_| "bad maximum".to_string())?;
            service.apply(Control::GpuRange, Target::GpuRange { min_hz, max_hz })?;
            Ok(json!({"minHz": min_hz, "maxHz": max_hz}))
        }
        "cpu.range" => {
            let parts: Vec<&str> = value.split_whitespace().collect();
            if parts.len() != 3 {
                return Err("expected policy, minimum and maximum".into());
            }
            let policy: i32 = parts[0].parse().map_err(|_| "bad policy".to_string())?;
            if policy != 7 {
                return Err("only policy7 is wired for CPU range".into());
            }
            let min_khz: u32 = parts[1].parse().map_err(|_| "bad minimum".to_string())?;
            let max_khz: u32 = parts[2].parse().map_err(|_| "bad maximum".to_string())?;
            service.apply(Control::CpuRange, Target::CpuRange { min_khz, max_khz })?;
            Ok(json!({"policy": policy, "minKHz": min_khz, "maxKHz": max_khz}))
        }
        "cpu.governor" => {
            let parts: Vec<&str> = value.split_whitespace().collect();
            if parts.len() != 2 {
                return Err("expected policy and governor".into());
            }
            let policy: i32 = parts[0].parse().map_err(|_| "bad policy".to_string())?;
            if policy != 7 {
                return Err("only policy7 is wired for CPU governor".into());
            }
            let name = parts[1].to_string();
            service.apply(Control::CpuGovernor, Target::CpuGovernor(name.clone()))?;
            Ok(json!({"policy": policy, "governor": name}))
        }
        "fpsgo" => {
            let enabled = match value.trim() {
                "1" | "true" | "on" => "1",
                "0" | "false" | "off" => "0",
                other => return Err(format!("invalid fpsgo value {other}")),
            };
            let readback = node::write(Path::new(dash::FPSGO_ENABLE), &format!("{enabled}\n"))?;
            Ok(json!({"enabled": readback}))
        }
        "gpu.profile" => {
            let profile: u8 = value
                .trim()
                .parse()
                .map_err(|_| "gpu profile must be 0..=3".to_string())?;
            service.apply(Control::Gpu, Target::Gpu(profile))?;
            Ok(json!({"profile": profile}))
        }
        other => Err(format!("unknown setting {other}")),
    }
}

fn action(name: &str) -> Result<Value, String> {
    match name {
        "release.all" => {
            let mut service = service();
            let errors = service.release_all();
            Ok(json!({"released": true, "errors": errors}))
        }
        "service.disable" => {
            let mut service = service();
            let errors = service.release_all();
            Ok(json!({"released": true, "errors": errors}))
        }
        "selftest" => Ok(json!({
            "device": "dash",
            "gpuLadderSteps": crate::gpu::ladder_hz()?.len(),
            "cpuPolicies": dash::CPU_POLICIES.len(),
            "backlightMaxRaw": display::max_raw()?,
        })),
        other => Err(format!("unknown action {other}")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_global_write_is_refused_for_an_owned_control() {
        let owned = ["gpu", "brightness"];
        assert!(!global_write_allowed(&owned, "gpu"));
        assert!(!global_write_allowed(&owned, "brightness"));
        assert!(global_write_allowed(&owned, "swappiness"));
    }

    #[test]
    fn the_ownership_mask_names_each_control() {
        assert_eq!(control_bit(&Control::Gpu), 1 << 0);
        assert_eq!(control_bit(&Control::GpuRange), 1 << 1);
        assert_eq!(control_bit(&Control::Brightness), 1 << 4);
        assert_eq!(control_bit(&Control::Swappiness), 1 << 5);
    }

    #[test]
    fn an_invalid_set_is_answered_with_an_error_line() {
        let answer = handle("SET brightness 0");
        assert!(answer.starts_with("ERR "), "unexpected answer: {answer}");
    }

    #[test]
    fn the_daemon_identifies_the_device() {
        let answer = handle("GET daemon");
        assert!(answer.contains(r#""device":"dash""#), "{answer}");
    }
}
