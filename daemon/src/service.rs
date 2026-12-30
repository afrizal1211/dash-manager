//! The live service: state, ownership and command dispatch.
//!
//! The service owns every write. A command is either a read (`GET`), a
//! change (`SET`) or an action (`ACTION`). Every write goes through the
//! ownership layer, which remembers the original value and can put it back.

use crate::charging;
use crate::cpu::Cluster;
use crate::dash;
use crate::diagnostics;
use crate::display;
use crate::display_studio;
use crate::memory;
use crate::node;
use crate::per_app::{Control, Profile, Target, is_cpu_policy};
use crate::protocol;
use crate::store;
use crate::touch;
use crate::vendor_binder;
use crate::zram;
use serde_json::{Value, json};
use std::collections::BTreeMap;
use std::path::Path;
use std::sync::Mutex;

/// The original value of a control before Dash Manager touched it.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum Original {
    Text(String),
}

/// Who asked for the current value.
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum Owner {
    Global,
    App,
}

/// A control the daemon currently owns.
#[derive(Clone, Debug)]
struct Owned {
    owner: Owner,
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
///
/// A CPU control is one bit per policy: the index of the policy in
/// [`dash::CPU_POLICIES`] decides which, so three clusters never collide.
pub fn control_bit(control: &Control) -> u32 {
    let policy_slot = |policy: i32| {
        dash::CPU_POLICIES
            .iter()
            .position(|known| *known == policy)
            .map(|index| index as u32)
    };
    match control {
        Control::Gpu => 1 << 0,
        Control::GpuRange => 1 << 1,
        Control::GpuGovernor => 1 << 2,
        Control::CpuRange(policy) => 1 << (3 + policy_slot(*policy).unwrap_or(0) * 2),
        Control::CpuGovernor(policy) => 1 << (4 + policy_slot(*policy).unwrap_or(0) * 2),
        Control::CpuOnline => 1 << 9,
        Control::UfsScheduler => 1 << 10,
        Control::Brightness => 1 << 11,
        Control::Swappiness => 1 << 12,
        Control::Charging => 1 << 13,
        Control::Bypass => 1 << 14,
        Control::Touch => 1 << 15,
        Control::DisplayColor => 1 << 16,
        Control::DisplayTemp => 1 << 17,
        Control::DisplaySunlight => 1 << 18,
        Control::DisplaySilky => 1 << 19,
        Control::DisplayVideo => 1 << 20,
        Control::DisplayDolby => 1 << 21,
        Control::DisplayExpert => 1 << 22,
        Control::Resolution => 1 << 23,
        Control::Zram => 1 << 24,
        Control::MemoryDvfs => 1 << 25,
        Control::Refresh => 1 << 26,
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
        (
            Control::CpuRange(a),
            Target::CpuRange {
                policy: b,
                min_khz,
                max_khz,
            },
        ) if a == b && min_khz <= max_khz && *max_khz > 0 => Ok(()),
        (Control::CpuRange(_), Target::CpuRange { .. }) => {
            Err("CPU minimum is above maximum, or the policy does not match".into())
        }
        (Control::GpuGovernor, Target::GpuGovernor(name)) if !name.is_empty() => Ok(()),
        (Control::GpuGovernor, _) => Err("empty GPU governor".into()),
        (Control::CpuGovernor(a), Target::CpuGovernor { policy: b, name })
            if a == b && !name.is_empty() =>
        {
            Ok(())
        }
        (Control::CpuGovernor(_), _) => {
            Err("empty CPU governor, or the policy does not match".into())
        }
        (Control::CpuOnline, Target::CpuOnline(cores)) if cores.is_empty() => {
            Err("cpu_online must keep at least one core online".into())
        }
        (Control::CpuOnline, Target::CpuOnline(cores)) => {
            for core in cores {
                if !dash::CPU_CORES.contains(core) {
                    return Err(format!("cpu{core} cannot be hotplugged"));
                }
            }
            if !dash::keeps_every_policy_online(cores) {
                return Err(
                    "cpu_online must keep one core of every policy online (cpu7, and cpu4..cpu6)"
                        .into(),
                );
            }
            Ok(())
        }
        (Control::CpuOnline, _) => Err("control and target do not match".into()),
        (Control::UfsScheduler, Target::UfsScheduler(name)) if !name.is_empty() => Ok(()),
        (Control::UfsScheduler, _) => Err("empty UFS scheduler".into()),
        (Control::Brightness, Target::Brightness(level)) if (1..=255).contains(level) => Ok(()),
        (Control::Brightness, _) => Err("brightness is outside 1..=255".into()),
        (Control::Swappiness, Target::Swappiness(value)) if *value <= 200 => Ok(()),
        (Control::Swappiness, _) => Err("swappiness is outside 0..=200".into()),
        (Control::Charging, Target::Charging(profile))
            if charging::CHARGE_PROFILES.contains(profile) =>
        {
            Ok(())
        }
        (Control::Charging, _) => Err("charging profile is not a Dash tier".into()),
        (Control::Bypass, Target::Bypass { threshold, .. })
            if charging::BYPASS_THRESHOLDS.contains(threshold) =>
        {
            Ok(())
        }
        (Control::Bypass, _) => Err("bypass threshold is not a Dash level".into()),
        (Control::Touch, Target::Touch(hz)) if touch::RATES.contains(hz) => Ok(()),
        (Control::Touch, Target::Touch(480)) => Err(touch::unsupported_480()),
        (Control::Touch, Target::Touch(hz)) => {
            Err(format!("touch rate {hz} is not one of {:?}", touch::RATES))
        }
        (Control::DisplayColor, Target::DisplayColor(mode))
            if display_studio::COLOR_MODES.contains(mode) =>
        {
            Ok(())
        }
        (Control::DisplayColor, Target::DisplayColor(mode)) => {
            Err(format!("display colour {mode} is not a Dash mode"))
        }
        (Control::DisplayTemp, Target::DisplayTemp(mode))
            if display_studio::TEMPERATURES.contains(mode) =>
        {
            Ok(())
        }
        (Control::DisplayTemp, Target::DisplayTemp(mode)) => {
            Err(format!("display temperature {mode} is not a Dash mode"))
        }
        (Control::DisplaySunlight, Target::DisplayToggle { feature, .. })
        | (Control::DisplaySilky, Target::DisplayToggle { feature, .. })
        | (Control::DisplayVideo, Target::DisplayToggle { feature, .. })
        | (Control::DisplayDolby, Target::DisplayToggle { feature, .. })
            if display_studio::toggle_case(feature).is_some() =>
        {
            Ok(())
        }
        (Control::DisplayExpert, Target::DisplayExpert { gamut, channels })
            if (1..=3).contains(gamut)
                && channels.len() == display_studio::EXPERT_DEFAULTS.len() =>
        {
            for (index, value) in channels.iter().enumerate() {
                let channel = index as i32 + 1;
                if display_studio::channel_bounds(channel)
                    .is_some_and(|(min, max)| !(min..=max).contains(value))
                {
                    return Err(format!("expert channel {channel} is out of range"));
                }
            }
            Ok(())
        }
        (Control::DisplayExpert, Target::DisplayExpert { .. }) => {
            Err("expert calibration needs gamut 1..=3 and 8 channels".into())
        }
        (
            Control::Resolution,
            Target::Resolution {
                width,
                height,
                density,
            },
        ) => crate::resolution::valid(*width, *height, *density),
        (Control::Resolution, _) => Err("resolution control needs a canvas".into()),
        (Control::Zram, Target::Zram { mb, algorithm })
            if (0..=zram::MAX_MB).contains(mb)
                && mb % 128 == 0
                && zram::KNOWN_ALGORITHMS.contains(&algorithm.as_str()) =>
        {
            Ok(())
        }
        (Control::Zram, Target::Zram { mb, algorithm }) => Err(format!(
            "ZRAM {mb} MiB with {algorithm} is not a 128 MiB step of a known algorithm"
        )),
        (Control::MemoryDvfs, Target::MemoryDvfs { min_hz, max_hz }) if min_hz <= max_hz => Ok(()),
        (Control::MemoryDvfs, _) => Err("memory DVFS minimum is above maximum".into()),
        (Control::Refresh, Target::Refresh(hz)) if (10..=240).contains(hz) => Ok(()),
        (Control::Refresh, _) => Err("refresh rate is outside 10..=240".into()),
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
    pub fn owned_names(&self) -> Vec<String> {
        self.owned.keys().map(Control::name).collect()
    }

    fn install_original(&mut self, control: Control, original: Original, owner: Owner) {
        self.owned.entry(control).or_insert(Owned {
            owner,
            original,
            applied: Target::Gpu(0),
        });
    }

    /// Apply one control, remembering the original first.
    pub fn apply(&mut self, control: Control, target: Target, owner: Owner) -> Result<(), String> {
        validate_control(&control, &target)?;
        // When a profile takes over a control a global write held, release the
        // global value first so the profile's original is the real device
        // value, not the global override.
        if owner == Owner::App
            && self
                .owned
                .get(&control)
                .is_some_and(|entry| entry.owner == Owner::Global)
        {
            self.release(control.clone())?;
        }

        match (&control, &target) {
            (Control::Swappiness, Target::Swappiness(value)) => {
                self.install_original(
                    control.clone(),
                    Original::Text(memory::swappiness()?.to_string()),
                    owner,
                );
                memory::set_swappiness(i64::from(*value))?;
            }
            (Control::Charging, Target::Charging(profile)) => {
                let live = charging::fcc_ua()?;
                self.install_original(control.clone(), Original::Text(live.to_string()), owner);
                charging::set_profile(*profile)?;
            }
            (Control::Bypass, Target::Bypass { enabled, threshold }) => {
                let original = charging::bypass_active()
                    .map(|on| if on { "1" } else { "0" }.to_string())
                    .unwrap_or_default();
                self.install_original(control.clone(), Original::Text(original), owner);
                // Bypass is a level policy: enable or pause according to the
                // battery level now, and hold the two-point band on release.
                let want = charging::bypass_target(
                    *enabled,
                    *threshold,
                    charging::capacity().ok(),
                    false,
                )?;
                charging::set_bypass(want)?;
            }
            (Control::Brightness, Target::Brightness(level)) => {
                self.install_original(
                    control.clone(),
                    Original::Text(display::level()?.to_string()),
                    owner,
                );
                display::set_level(i64::from(*level))?;
            }
            (Control::GpuRange, Target::GpuRange { min_hz, max_hz }) => {
                let (floor, ceiling) = crate::gpu::live()?;
                self.install_original(
                    control.clone(),
                    Original::Text(format!("{floor} {ceiling}")),
                    owner,
                );
                crate::gpu::apply_range(*min_hz, *max_hz)?;
            }
            (
                Control::CpuRange(_),
                Target::CpuRange {
                    policy,
                    min_khz,
                    max_khz,
                },
            ) => {
                let cluster = Cluster::read(*policy)?;
                let live_min =
                    node::read_number(&dash::policy_dir(*policy).join("scaling_min_freq"))?;
                let live_max =
                    node::read_number(&dash::policy_dir(*policy).join("scaling_max_freq"))?;
                self.install_original(
                    control.clone(),
                    Original::Text(format!("{live_min} {live_max}")),
                    owner,
                );
                cluster.apply_range(i64::from(*min_khz), i64::from(*max_khz))?;
            }
            (Control::CpuGovernor(_), Target::CpuGovernor { policy, name }) => {
                let cluster = Cluster::read(*policy)?;
                let live = node::read(&dash::policy_dir(*policy).join("scaling_governor"))?;
                self.install_original(control.clone(), Original::Text(live), owner);
                cluster.apply_governor(name)?;
            }
            (Control::Gpu, Target::Gpu(profile)) => {
                let (floor, ceiling) = crate::gpu::live()?;
                self.install_original(
                    control.clone(),
                    Original::Text(format!("{floor} {ceiling}")),
                    owner,
                );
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
            (Control::Touch, Target::Touch(hz)) => {
                self.install_original(
                    control.clone(),
                    Original::Text(touch::rate().unwrap_or(120).to_string()),
                    owner,
                );
                touch::apply(*hz)?;
            }
            (Control::DisplayColor, Target::DisplayColor(mode)) => {
                self.install_original(control.clone(), Original::Text("-1".into()), owner);
                display_studio::set_color(*mode)?;
            }
            (Control::DisplayTemp, Target::DisplayTemp(mode)) => {
                self.install_original(control.clone(), Original::Text("-1".into()), owner);
                display_studio::set_temp(*mode)?;
            }
            (
                Control::DisplaySunlight
                | Control::DisplaySilky
                | Control::DisplayVideo
                | Control::DisplayDolby,
                Target::DisplayToggle { feature, enabled },
            ) => {
                self.install_original(control.clone(), Original::Text("false".into()), owner);
                display_studio::set_toggle(feature, *enabled)?;
            }
            (Control::DisplayExpert, Target::DisplayExpert { gamut, channels }) => {
                self.install_original(control.clone(), Original::Text("-1".into()), owner);
                let original_pro = matches!(
                    self.owned
                        .get(&Control::DisplayColor)
                        .map(|entry| entry.applied.clone()),
                    Some(Target::DisplayColor(0))
                );
                display_studio::set_expert(*gamut, channels, original_pro)?;
            }
            (
                Control::Resolution,
                Target::Resolution {
                    width,
                    height,
                    density,
                },
            ) => {
                let live = crate::resolution::live()?;
                self.install_original(
                    control.clone(),
                    Original::Text(format!("{}x{}x{}", live.width, live.height, live.density)),
                    owner,
                );
                crate::resolution::apply(*width, *height, *density)?;
            }
            (Control::Zram, Target::Zram { mb, algorithm }) => {
                self.install_original(control.clone(), Original::Text("-1".into()), owner);
                zram::apply(*mb, algorithm)?;
            }
            (Control::MemoryDvfs, Target::MemoryDvfs { min_hz, max_hz }) => {
                let (live_min, live_max) = memory::dvfs_range()?;
                self.install_original(
                    control.clone(),
                    Original::Text(format!("{} {}", live_min, live_max)),
                    owner,
                );
                memory::set_dvfs_range(*min_hz, *max_hz)?;
            }
            (Control::Refresh, Target::Refresh(hz)) => {
                let live = crate::resolution::preferred_refresh().unwrap_or(0);
                self.install_original(control.clone(), Original::Text(live.to_string()), owner);
                crate::resolution::apply_refresh(*hz)?;
            }
            _ => return Err(format!("control {control:?} cannot be applied")),
        }
        if let Some(entry) = self.owned.get_mut(&control) {
            entry.applied = target;
        }
        self.persist();
        Ok(())
    }

    /// Give one control back to the device.
    pub fn release(&mut self, control: Control) -> Result<(), String> {
        let Some(entry) = self.owned.remove(&control) else {
            return Ok(());
        };
        // The memory floor is held up by the window itself: the stored
        // original may be a floor the device never had, so the whole range is
        // written back before the control is forgotten. A failed write keeps
        // the entry, so the daemon never claims to have released what it did
        // not.
        if let (Control::MemoryDvfs, Original::Text(value)) = (&control, &entry.original) {
            let mut parts = value.split_whitespace();
            let min = parts.next().and_then(|v| v.parse::<u64>().ok());
            let max = parts.next().and_then(|v| v.parse::<u64>().ok());
            if let (Some(min), Some(max)) = (min, max) {
                if let Err(error) = memory::set_dvfs_range(min, max) {
                    self.owned.insert(control, entry);
                    self.persist();
                    return Err(error);
                }
                self.persist();
                return Ok(());
            }
        }
        let result = self.restore(control, entry.original);
        self.persist();
        result
    }

    /// Put one original value back on the device.
    fn restore(&mut self, control: Control, original: Original) -> Result<(), String> {
        match (control, original) {
            (Control::Swappiness, Original::Text(value)) => {
                value
                    .parse::<i64>()
                    .map_err(|_| format!("bad original swappiness {value:?}"))
                    .and_then(memory::set_swappiness)?;
            }
            (Control::Charging, Original::Text(value)) => {
                let original: i64 = value
                    .parse()
                    .map_err(|_| format!("bad original charging current {value:?}"))?;
                let path = charging::fcc_path()
                    .ok_or_else(|| "no charging current node is published".to_string())?;
                node::write(
                    &path,
                    &format!(
                        "{original}
"
                    ),
                )?;
            }
            (Control::Bypass, Original::Text(value)) => {
                if let Some(was_on) = match value.as_str() {
                    "1" => Some(true),
                    "0" => Some(false),
                    _ => None,
                } {
                    charging::set_bypass(was_on)?;
                }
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
            (Control::CpuRange(policy), Original::Text(value)) => {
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
                    Cluster::read(policy)?.apply_range(min, max)?;
                }
            }
            (Control::CpuGovernor(policy), Original::Text(value)) => {
                Cluster::read(policy)?.apply_governor(&value)?;
            }
            (Control::GpuGovernor, Original::Text(value)) => {
                crate::gpu::set_governor(&value)?;
            }
            (Control::CpuOnline, Original::Text(value)) => {
                let cores: Vec<i32> = value
                    .split_whitespace()
                    .filter_map(|token| token.parse().ok())
                    .collect();
                for core in dash::CPU_CORES {
                    if !cores.contains(&core) {
                        crate::cpu::set_online(core, false)?;
                    }
                }
                for core in cores {
                    if dash::CPU_CORES.contains(&core) {
                        crate::cpu::set_online(core, true)?;
                    }
                }
            }
            (Control::UfsScheduler, Original::Text(value)) => {
                crate::ufs::apply(&value)?;
            }
            (Control::Touch, Original::Text(value)) => {
                // The panel keeps its rate: the ROM reads the same node.
                if let Ok(hz) = value.parse::<i32>()
                    && touch::RATES.contains(&hz)
                {
                    touch::apply(hz)?;
                }
            }
            // The display HAL has no portable read-original transaction, so
            // a release gives ownership up instead of guessing a mode: the
            // daemon stops writing and the ROM owns future changes.
            (
                Control::DisplayColor
                | Control::DisplayTemp
                | Control::DisplaySunlight
                | Control::DisplaySilky
                | Control::DisplayVideo
                | Control::DisplayDolby
                | Control::DisplayExpert,
                Original::Text(_),
            ) => {}
            (Control::Resolution, Original::Text(_)) => {
                // `wm` remembers its own override across reboots, so the
                // canvas goes back to native instead of being parsed from the
                // remembered value.
                crate::resolution::reset()?;
            }
            (Control::Zram, Original::Text(_)) => {
                // A ZRAM rebuild loses swapped pages; it is never redone on
                // release. The last configuration stays until asked again.
            }
            (Control::MemoryDvfs, Original::Text(_)) => {
                // The whole range was already written back in `release`.
            }
            (Control::Refresh, Original::Text(value)) => {
                // 0 records "the ROM had no preference of its own".
                match value.parse::<i32>().ok() {
                    Some(hz) if hz > 0 => {
                        crate::resolution::apply_refresh(hz)?;
                    }
                    _ => crate::resolution::reset_refresh()?,
                }
            }
        }
        Ok(())
    }

    /// Write the ownership table to disk.
    ///
    /// A failed save must not undo a hardware change that already happened,
    /// so it is reported through diagnostics and the in-memory state stays.
    fn persist(&self) {
        let state = crate::state::State {
            entries: self
                .owned
                .iter()
                .map(|(control, entry)| crate::state::Entry {
                    control: control.clone(),
                    owner: entry.owner,
                    original: entry.original.clone(),
                    applied: entry.applied.clone(),
                })
                .collect(),
            active_app: self.active_app.clone(),
        };
        if let Err(error) = crate::state::save(&state) {
            crate::diagnostics::record(
                crate::diagnostics::AREA_CONTROL,
                "error",
                "persist",
                &error,
            );
        }
    }

    /// Re-apply what a previous daemon owned, after a reboot or a restart.
    ///
    /// Each entry is applied again with its stored target; an entry that the
    /// hardware refuses is dropped rather than kept as a lie, and the rest
    /// still go on. The per-app package is re-applied last so its profile
    /// owns the same controls it did before.
    pub fn resume(&mut self) -> Vec<String> {
        let state = match crate::state::load() {
            Ok(state) => state,
            Err(error) => return vec![error],
        };
        let mut errors = Vec::new();
        let active_app = state.active_app.clone();
        for entry in state.entries {
            if active_app.is_some() && entry.owner == Owner::App {
                continue;
            }
            self.owned.insert(
                entry.control.clone(),
                Owned {
                    owner: entry.owner,
                    original: entry.original,
                    applied: entry.applied.clone(),
                },
            );
            if let Err(error) = self.reapply(&entry.control) {
                self.owned.remove(&entry.control);
                errors.push(format!("{}: {error}", entry.control.name()));
            }
        }
        self.active_app = None;
        if let Some(package) = active_app {
            // A saved package may have been uninstalled while the daemon was
            // down: a profile that no longer exists is not an error.
            let known = crate::store::load()
                .map(|config| config.profiles.contains_key(&package))
                .unwrap_or(false);
            if known && let Err(error) = self.foreground(&package) {
                errors.push(error);
            }
        }
        self.persist();
        errors
    }

    /// Write one owned control's target again without recording a new
    /// original.
    ///
    /// Re-applying goes through the ordinary apply path, which keeps the
    /// original already recorded for the control. A ZRAM rebuild is the one
    /// exception: it would drop the swapped pages a second time, so it is
    /// left as the last configuration instead.
    fn reapply(&mut self, control: &Control) -> Result<(), String> {
        // A ZRAM rebuild would drop the swapped pages a second time.
        if matches!(control, Control::Zram) {
            return Ok(());
        }
        let Some(entry) = self.owned.remove(control) else {
            return Ok(());
        };
        match self.apply(control.clone(), entry.applied.clone(), entry.owner) {
            Ok(()) => {
                // The apply path recorded the live value as the original;
                // the stored one is the device value before Dash Manager, so
                // it wins.
                if let Some(fresh) = self.owned.get_mut(control) {
                    fresh.original = entry.original;
                }
                self.persist();
                Ok(())
            }
            Err(error) => {
                self.owned.insert(control.clone(), entry);
                Err(error)
            }
        }
    }

    /// Release owned controls, continuing after an error so one bad node
    /// cannot trap the rest of the device. `None` releases all owners.
    pub fn release_all(&mut self, owner: Option<Owner>) -> Vec<String> {
        let controls: Vec<Control> = self
            .owned
            .iter()
            .filter(|(_, entry)| owner.is_none_or(|wanted| entry.owner == wanted))
            .map(|(control, _)| control.clone())
            .collect();
        let mut errors = Vec::new();
        for control in controls {
            if let Err(error) = self.release(control) {
                errors.push(error);
            }
        }
        if owner.is_none_or(|wanted| wanted == Owner::App) {
            self.active_app = None;
        }
        errors
    }
}

/// Load what the previous daemon owned into the running service.
pub fn resume() -> Vec<String> {
    service().resume()
}

/// Keep an active bypass threshold honest as the battery level changes.
///
/// Does nothing while nobody owns bypass. A repeated write is skipped by
/// `charging::set_bypass`, so the OEM driver's settling interval is untouched.
pub fn maintain_bypass() {
    let service = service();
    let Some(entry) = service.owned.get(&Control::Bypass) else {
        return;
    };
    let Target::Bypass { enabled, threshold } = entry.applied else {
        return;
    };
    let live = charging::bypass_active();
    let Ok(want) = charging::bypass_target(
        enabled,
        threshold,
        charging::capacity().ok(),
        live == Some(true),
    ) else {
        return;
    };
    if live != Some(want) {
        let _ = charging::set_bypass(want);
    }
}

/// Re-drive every owned control, one at a time, after the device woke up.
///
/// A display off/on cycle or a vendor reset can drop GPU, CPU and memory
/// limits while the daemon still believes it owns them. Writing each target
/// again is cheap and idempotent: a control that still holds its value reads
/// it back unchanged, and one that was reset is put back. Bypass is left to
/// [`maintain_bypass`], which already runs every two seconds.
pub fn reassert() {
    let mut service = service();
    let controls: Vec<Control> = service
        .owned
        .keys()
        .filter(|control| !matches!(control, Control::Bypass | Control::Zram))
        .cloned()
        .collect();
    for control in controls {
        let _ = service.reapply(&control);
    }
}

/// Is a global write to `control` allowed while a profile owns it?
///
/// Ownership is per control, so the CPU range and governor of one policy are
/// blocked only by that same policy, never by a sibling cluster.
pub fn global_write_allowed(owned: &[String], control: &str) -> bool {
    !owned.iter().any(|name| name == control)
}

impl Service {
    /// Apply one control only if no active per-app profile owns it.
    fn apply_global(&mut self, control: Control, target: Target) -> Result<(), String> {
        if self.active_app.is_some() && self.owned.contains_key(&control) {
            return Err(format!(
                "{} is owned by the active per-app profile",
                control.name()
            ));
        }
        self.apply(control, target, Owner::Global)
    }

    /// Leave the current app (restoring app-owned controls), then apply the
    /// given package's profile if it is enabled. A failed apply rolls back
    /// every control already written so no profile is half-applied.
    fn foreground(&mut self, package: &str) -> Result<(), String> {
        let errors = self.release_all(Some(Owner::App));
        let config = store::load()?;
        let Some(profile) = config.profiles.get(package) else {
            return Ok(());
        };
        if !profile.enabled {
            return Ok(());
        }
        profile.validate()?;
        for (control, target) in profile.controls() {
            if let Err(error) = self.apply(control, target, Owner::App) {
                let rollback = self.release_all(Some(Owner::App));
                return Err(format!(
                    "{package}: {error} (rollback errors: {:?})",
                    rollback
                ));
            }
        }
        self.active_app = Some(package.to_string());
        if errors.is_empty() {
            Ok(())
        } else {
            Err(format!("restore errors: {errors:?}"))
        }
    }

    /// Save or replace one package's profile. If it is already in the
    /// foreground, apply the new profile immediately. A rejected config or a
    /// failed apply leaves the previously stored profile and hardware intact.
    fn set_profile(&mut self, package: &str, profile: Profile) -> Result<(), String> {
        profile.validate()?;
        let mut config = store::load()?;
        let previous = config.profiles.insert(package.to_string(), profile.clone());
        if let Err(error) = store::save(&config) {
            match previous {
                Some(old) => {
                    config.profiles.insert(package.to_string(), old);
                }
                None => {
                    config.profiles.remove(package);
                }
            }
            return Err(error);
        }
        let is_active = self.active_app.as_deref() == Some(package);
        let apply_error = if is_active {
            self.foreground(package).err()
        } else {
            None
        };
        if let Some(error) = apply_error {
            // The config was saved, but the hardware did not accept it.
            // Restore the previous config so stored intent matches the
            // device, then report the failure.
            let mut config = store::load()?;
            match previous {
                Some(old) => {
                    config.profiles.insert(package.to_string(), old);
                }
                None => {
                    config.profiles.remove(package);
                }
            }
            store::save(&config)?;
            return Err(error);
        }
        Ok(())
    }

    /// Remove a package's profile and restore it if it is foreground.
    fn clear_profile(&mut self, package: &str) -> Result<bool, String> {
        let mut config = store::load()?;
        let Some(previous) = config.profiles.remove(package) else {
            return Ok(false);
        };
        if let Err(error) = store::save(&config) {
            config.profiles.insert(package.to_string(), previous);
            return Err(error);
        }
        if self.active_app.as_deref() == Some(package) {
            self.release_all(Some(Owner::App));
        }
        Ok(true)
    }
}

/// Dispatch one request line and return one answer line.
pub fn handle(line: &str) -> String {
    match handle_inner(line) {
        Ok(value) => protocol::ok(value),
        Err(error) => {
            // The app shows the error once; the log keeps it so it can be
            // read afterwards.
            diagnostics::record(
                diagnostics::AREA_CONTROL,
                "error",
                "request",
                &format!(
                    "{error} (request: {})",
                    line.chars().take(120).collect::<String>()
                ),
            );
            protocol::err(&error)
        }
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
            let (governors, governor) = crate::gpu::governor()?;
            Ok(json!({
                "minHz": floor,
                "maxHz": ceiling,
                "governor": governor,
                "governors": governors,
            }))
        }
        "cpu" => {
            let mut clusters = serde_json::Map::new();
            for policy in dash::CPU_POLICIES {
                let cluster = Cluster::read(policy)?;
                let (min, max) = cluster.bounds();
                let base = dash::policy_dir(policy);
                let governor = node::read(&base.join("scaling_governor"))?;
                // The active frequency moves constantly, so a missing node is
                // reported as 0 rather than failing the whole read.
                let current = node::read_number(&base.join("scaling_cur_freq")).unwrap_or(0);
                clusters.insert(
                    policy.to_string(),
                    json!({
                        "minKHz": min,
                        "maxKHz": max,
                        "curKHz": current,
                        "governor": governor,
                        "governors": cluster.governors,
                    }),
                );
            }
            let cores: Vec<bool> = crate::cpu::online()?
                .into_iter()
                .map(|(_, on)| on)
                .collect();
            Ok(json!({"clusters": clusters, "coresOnline": cores}))
        }
        "ufs" => {
            let (schedulers, active) = crate::ufs::schedulers()?;
            let devices: serde_json::Map<String, Value> = crate::ufs::active()?
                .into_iter()
                .map(|(device, scheduler)| (device, json!(scheduler)))
                .collect();
            Ok(json!({
                "schedulers": schedulers,
                "active": active,
                "devices": devices,
            }))
        }
        "charging" => Ok(json!({
            "supported": charging::fcc_path().is_some(),
            "fccUA": charging::fcc_ua().ok(),
            "profile": charging::fcc_ua().ok().and_then(|live| {
                charging::CHARGE_PROFILES.into_iter().find(|profile| {
                    charging::profile_fcc_ua(*profile) == Some(live)
                })
            }),
            "capacity": charging::capacity().ok(),
            "bypassSupported": charging::bypass_path().is_some(),
            "bypassActive": charging::bypass_active(),
            "currentUA": charging::current_ua(),
            "voltageUV": charging::voltage_uv(),
            "status": charging::status(),
            "temperatureC": charging::temperature_tenths().map(|tenths| tenths as f64 / 10.0),
        })),
        "memory" => {
            let (algorithms, active) = memory::zram_algorithms()?;
            Ok(json!({
                "swappiness": memory::swappiness()?,
                "zramSize": memory::zram_size()?,
                "zramAlgorithms": algorithms,
                "zramAlgorithm": active,
                "dvfsSteps": memory::dvfs_steps().unwrap_or_default(),
                "dvfs": memory::dvfs_range().ok(),
            }))
        }
        "display" => Ok(json!({"brightness": display::level()?})),
        "display.studio" => Ok(display_studio::status()),
        "system.colors" => crate::system_colors::status(),
        "touch" => Ok(json!({
            "supported": touch::supported(),
            "halAvailable": vendor_binder::touch_available(),
            "rate": touch::rate(),
            "boost": touch::boost(),
            "rates": touch::RATES,
        })),
        "resolution" => Ok({
            let mut status = crate::resolution::status();
            if let Some(fields) = status.as_object_mut() {
                fields.insert("rates".into(), json!(crate::resolution::refresh_rates()));
                fields.insert(
                    "refresh".into(),
                    json!(crate::resolution::preferred_refresh()),
                );
            }
            status
        }),
        "zram" => Ok(zram::status()),
        "diagnostics" => Ok(diagnostics::status()),
        "status" => Ok(json!({
            "owned": service.owned_names(),
            "ownedMask": service.owned_mask(),
            "activeApp": service.active_app,
            "applied": service
                .owned
                .iter()
                .map(|(control, entry)| (control.name().to_string(), entry.applied.json()))
                .collect::<serde_json::Map<String, Value>>(),
        })),
        "fpsgo" => Ok(json!({
            "supported": Path::new(dash::FPSGO_ENABLE).exists(),
            "enabled": node::read_number(Path::new(dash::FPSGO_ENABLE)).ok(),
        })),
        "app.profiles" => Ok(json!({"profiles": store::load()?.profiles})),
        "settings" => {
            let (min_hz, max_hz) = crate::gpu::live()?;
            let (_, gpu_governor) = crate::gpu::governor()?;
            let (_, ufs_scheduler) = crate::ufs::schedulers()?;
            Ok(json!({
                "swappiness": memory::swappiness()?,
                "brightness": display::level()?,
                "gpu": {"minHz": min_hz, "maxHz": max_hz},
                "gpuGovernor": gpu_governor,
                "ufsScheduler": ufs_scheduler,
                "chargingProfile": charging::fcc_ua().ok().and_then(|live| {
                    charging::CHARGE_PROFILES.into_iter().find(|profile| {
                        charging::profile_fcc_ua(*profile) == Some(live)
                    })
                }),
                "bypassActive": charging::bypass_active(),
                "fpsgo": node::read_number(Path::new(dash::FPSGO_ENABLE)).ok(),
                "owned": service.owned_names(),
                "activeApp": service.active_app,
                "applied": service
                    .owned
                    .iter()
                    .map(|(control, entry)| (control.name().to_string(), entry.applied.json()))
                    .collect::<serde_json::Map<String, Value>>(),
            }))
        }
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
            service.apply_global(Control::Swappiness, Target::Swappiness(value))?;
            Ok(json!({"swappiness": value}))
        }
        "brightness" => {
            let level: u8 = value
                .trim()
                .parse()
                .map_err(|_| "brightness must be an integer".to_string())?;
            service.apply_global(Control::Brightness, Target::Brightness(level))?;
            Ok(json!({"brightness": level}))
        }
        "gpu.range" => {
            let parts: Vec<&str> = value.split_whitespace().collect();
            if parts.len() != 2 {
                return Err("expected minimum and maximum".into());
            }
            let min_hz: u64 = parts[0].parse().map_err(|_| "bad minimum".to_string())?;
            let max_hz: u64 = parts[1].parse().map_err(|_| "bad maximum".to_string())?;
            service.apply_global(Control::GpuRange, Target::GpuRange { min_hz, max_hz })?;
            Ok(json!({"minHz": min_hz, "maxHz": max_hz}))
        }
        "cpu.range" => {
            let parts: Vec<&str> = value.split_whitespace().collect();
            if parts.len() != 3 {
                return Err("expected policy, minimum and maximum".into());
            }
            let policy: i32 = parts[0].parse().map_err(|_| "bad policy".to_string())?;
            if !is_cpu_policy(policy) {
                return Err(format!("policy{policy} is not a Dash cluster"));
            }
            let min_khz: u32 = parts[1].parse().map_err(|_| "bad minimum".to_string())?;
            let max_khz: u32 = parts[2].parse().map_err(|_| "bad maximum".to_string())?;
            service.apply_global(
                Control::CpuRange(policy),
                Target::CpuRange {
                    policy,
                    min_khz,
                    max_khz,
                },
            )?;
            Ok(json!({"policy": policy, "minKHz": min_khz, "maxKHz": max_khz}))
        }
        "cpu.governor" => {
            let parts: Vec<&str> = value.split_whitespace().collect();
            if parts.len() != 2 {
                return Err("expected policy and governor".into());
            }
            let policy: i32 = parts[0].parse().map_err(|_| "bad policy".to_string())?;
            if !is_cpu_policy(policy) {
                return Err(format!("policy{policy} is not a Dash cluster"));
            }
            let name = parts[1].to_string();
            service.apply_global(
                Control::CpuGovernor(policy),
                Target::CpuGovernor {
                    policy,
                    name: name.clone(),
                },
            )?;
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
            service.apply_global(Control::Gpu, Target::Gpu(profile))?;
            Ok(json!({"profile": profile}))
        }
        "gpu.governor" => {
            let name = value.trim().to_string();
            service.apply_global(Control::GpuGovernor, Target::GpuGovernor(name.clone()))?;
            Ok(json!({"governor": name}))
        }
        "ufs.scheduler" => {
            let name = value.trim().to_string();
            service.apply_global(Control::UfsScheduler, Target::UfsScheduler(name.clone()))?;
            Ok(json!({"scheduler": name}))
        }
        "cpu.online" => {
            let cores: Vec<i32> = value
                .split_whitespace()
                .map(|token| {
                    token
                        .parse::<i32>()
                        .map_err(|_| format!("bad core {token}"))
                })
                .collect::<Result<_, _>>()?;
            service.apply_global(Control::CpuOnline, Target::CpuOnline(cores.clone()))?;
            Ok(json!({"online": cores}))
        }
        "charging.profile" => {
            let profile: i32 = value
                .trim()
                .parse()
                .map_err(|_| "charging profile must be an integer".to_string())?;
            service.apply_global(Control::Charging, Target::Charging(profile))?;
            Ok(json!({"profile": profile}))
        }
        "bypass" => {
            let parts: Vec<&str> = value.split_whitespace().collect();
            if parts.len() != 2 {
                return Err("expected bypass enabled and threshold".into());
            }
            let enabled = match parts[0] {
                "1" | "true" | "on" => true,
                "0" | "false" | "off" => false,
                other => return Err(format!("invalid bypass value {other}")),
            };
            let threshold: i32 = parts[1]
                .parse()
                .map_err(|_| "bypass threshold must be an integer".to_string())?;
            service.apply_global(Control::Bypass, Target::Bypass { enabled, threshold })?;
            let want =
                charging::bypass_target(enabled, threshold, charging::capacity().ok(), false)?;
            Ok(json!({"enabled": want, "threshold": threshold}))
        }
        "touch.profile" => {
            let hz: i32 = value
                .trim()
                .parse()
                .map_err(|_| "touch rate must be an integer in hertz".to_string())?;
            service.apply_global(Control::Touch, Target::Touch(hz))?;
            Ok(json!({"rate": hz}))
        }
        "display.color" => {
            let mode: i32 = value
                .trim()
                .parse()
                .map_err(|_| "display colour must be an integer".to_string())?;
            service.apply_global(Control::DisplayColor, Target::DisplayColor(mode))?;
            Ok(json!({"mode": mode}))
        }
        "display.temp" => {
            let mode: i32 = value
                .trim()
                .parse()
                .map_err(|_| "display temperature must be an integer".to_string())?;
            service.apply_global(Control::DisplayTemp, Target::DisplayTemp(mode))?;
            Ok(json!({"mode": mode}))
        }
        "system.colors" => {
            // `wallpaper`, or `seed STYLE_INDEX`.
            let parts: Vec<&str> = value.split_whitespace().collect();
            let selection = match parts.as_slice() {
                ["wallpaper"] => crate::system_colors::Selection::Wallpaper,
                [seed, style] => {
                    let seed = u32::from_str_radix(seed.trim_start_matches('#'), 16)
                        .map_err(|_| "seed colour must be hex".to_string())?;
                    let style: usize = style
                        .parse()
                        .map_err(|_| "style must be an index".to_string())?;
                    crate::system_colors::Selection::Custom { seed, style }
                }
                _ => return Err("expected `wallpaper` or `seed STYLE_INDEX`".into()),
            };
            crate::system_colors::plan(selection)
        }
        "system.contrast" => {
            let level: f64 = value
                .trim()
                .parse()
                .map_err(|_| "contrast must be a number".to_string())?;
            crate::system_colors::contrast_value(level)
        }
        "display.sunlight" | "display.silky" | "display.video" | "display.dolby" => {
            let enabled = match value.trim() {
                "1" | "true" | "on" => true,
                "0" | "false" | "off" => false,
                other => return Err(format!("invalid display toggle value {other}")),
            };
            let feature = target.trim_start_matches("display.").to_string();
            let control = match feature.as_str() {
                "sunlight" => Control::DisplaySunlight,
                "silky" => Control::DisplaySilky,
                "video" => Control::DisplayVideo,
                _ => Control::DisplayDolby,
            };
            service.apply_global(control, Target::DisplayToggle { feature, enabled })?;
            Ok(json!({"enabled": enabled}))
        }
        "display.expert" => {
            let parts: Vec<&str> = value.split_whitespace().collect();
            if parts.len() != 9 {
                return Err("expected gamut and 8 calibration channels".into());
            }
            let gamut: i32 = parts[0].parse().map_err(|_| "bad gamut".to_string())?;
            let channels: Vec<i32> = parts[1..]
                .iter()
                .map(|token| {
                    token
                        .parse::<i32>()
                        .map_err(|_| format!("bad channel {token}"))
                })
                .collect::<Result<_, _>>()?;
            service.apply_global(
                Control::DisplayExpert,
                Target::DisplayExpert { gamut, channels },
            )?;
            Ok(json!({"gamut": gamut}))
        }
        "resolution" => {
            let parts: Vec<&str> = value.split_whitespace().collect();
            if parts.len() != 3 {
                return Err("expected width, height and density".into());
            }
            let width: i64 = parts[0].parse().map_err(|_| "bad width".to_string())?;
            let height: i64 = parts[1].parse().map_err(|_| "bad height".to_string())?;
            let density: i64 = parts[2].parse().map_err(|_| "bad density".to_string())?;
            service.apply_global(
                Control::Resolution,
                Target::Resolution {
                    width,
                    height,
                    density,
                },
            )?;
            Ok(json!({"width": width, "height": height, "density": density}))
        }
        "zram" => {
            let parts: Vec<&str> = value.split_whitespace().collect();
            if parts.len() != 2 {
                return Err("expected size in MiB and algorithm".into());
            }
            let mb: i32 = parts[0].parse().map_err(|_| "bad size".to_string())?;
            let algorithm = parts[1].to_string();
            service.apply_global(Control::Zram, Target::Zram { mb, algorithm })?;
            Ok(json!({"sizeMB": mb}))
        }
        "memory.dvfs" => {
            let parts: Vec<&str> = value.split_whitespace().collect();
            if parts.len() != 2 {
                return Err("expected minimum and maximum memory frequency".into());
            }
            let min_hz: u64 = parts[0].parse().map_err(|_| "bad minimum".to_string())?;
            let max_hz: u64 = parts[1].parse().map_err(|_| "bad maximum".to_string())?;
            service.apply_global(Control::MemoryDvfs, Target::MemoryDvfs { min_hz, max_hz })?;
            Ok(json!({"minHz": min_hz, "maxHz": max_hz}))
        }
        "refresh" => {
            let hz: i32 = value
                .trim()
                .parse()
                .map_err(|_| "refresh needs a rate in hertz".to_string())?;
            service.apply_global(Control::Refresh, Target::Refresh(hz))?;
            Ok(json!({"hz": hz}))
        }
        "app.profile" => {
            let request: Value =
                serde_json::from_str(value).map_err(|error| format!("app.profile: {error}"))?;
            let package = request
                .get("package")
                .and_then(Value::as_str)
                .filter(|name| !name.is_empty())
                .ok_or_else(|| "app.profile needs a package".to_string())?;
            let profile = Profile::parse(
                request
                    .get("profile")
                    .ok_or_else(|| "app.profile needs a profile".to_string())?,
            )?;
            service.set_profile(package, profile.clone())?;
            Ok(json!({"package": package, "profile": profile}))
        }
        other => Err(format!("unknown setting {other}")),
    }
}

fn action(name: &str) -> Result<Value, String> {
    let (command, argument) = name.split_once(' ').unwrap_or((name, ""));
    let argument = argument.trim();
    match command {
        "release.all" | "service.disable" => {
            let mut service = service();
            let errors = service.release_all(None);
            Ok(json!({"released": true, "errors": errors}))
        }
        "selftest" => Ok(json!({
            "device": "dash",
            "gpuLadderSteps": crate::gpu::ladder_hz()?.len(),
            "cpuPolicies": dash::CPU_POLICIES.len(),
            "backlightMaxRaw": display::max_raw()?,
        })),
        "diagnostics.clear" => {
            diagnostics::clear();
            Ok(json!({"cleared": true}))
        }
        "resolution.reset" => {
            // `wm` keeps its own state, so a reset needs no ownership: the
            // override is dropped and the panel's mode is what remains.
            let live = crate::resolution::reset()?;
            Ok(json!({"width": live.width, "height": live.height}))
        }
        "zram.compact" => zram::compact(),
        "refresh.reset" => {
            crate::resolution::reset_refresh()?;
            Ok(json!({"refresh": crate::resolution::preferred_refresh()}))
        }
        "app.foreground" => {
            if argument.is_empty() || argument.len() > 256 {
                return Err("app.foreground needs a package".into());
            }
            let mut service = service();
            service.foreground(argument)?;
            Ok(json!({"activeApp": service.active_app, "owned": service.owned_names()}))
        }
        "app.leave" => {
            let mut service = service();
            let errors = service.release_all(Some(Owner::App));
            Ok(json!({"activeApp": service.active_app, "errors": errors}))
        }
        "app.clear" => {
            if argument.is_empty() || argument.len() > 256 {
                return Err("app.clear needs a package".into());
            }
            let mut service = service();
            let removed = service.clear_profile(argument)?;
            Ok(json!({"package": argument, "removed": removed}))
        }
        other => Err(format!("unknown action {other}")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_global_write_is_refused_for_an_owned_control() {
        let owned = ["gpu".to_string(), "brightness".to_string()];
        assert!(!global_write_allowed(&owned, "gpu"));
        assert!(!global_write_allowed(&owned, "brightness"));
        assert!(global_write_allowed(&owned, "swappiness"));
    }

    #[test]
    fn the_ownership_mask_names_each_control() {
        assert_eq!(control_bit(&Control::Gpu), 1 << 0);
        assert_eq!(control_bit(&Control::GpuRange), 1 << 1);
        assert_eq!(control_bit(&Control::GpuGovernor), 1 << 2);
        assert_eq!(control_bit(&Control::CpuOnline), 1 << 9);
        assert_eq!(control_bit(&Control::UfsScheduler), 1 << 10);
        assert_eq!(control_bit(&Control::Brightness), 1 << 11);
        assert_eq!(control_bit(&Control::Swappiness), 1 << 12);
    }

    #[test]
    fn every_cpu_cluster_has_its_own_ownership_bits() {
        let mut bits = Vec::new();
        for policy in dash::CPU_POLICIES {
            bits.push(control_bit(&Control::CpuRange(policy)));
            bits.push(control_bit(&Control::CpuGovernor(policy)));
        }
        bits.sort_unstable();
        bits.dedup();
        assert_eq!(bits.len(), dash::CPU_POLICIES.len() * 2, "{bits:?}");
        assert_eq!(Control::CpuRange(0).name(), "cpuRange0");
        assert_eq!(Control::CpuGovernor(7).name(), "cpuGovernor7");
    }

    #[test]
    fn cpu_online_refuses_core_zero_and_an_empty_set() {
        assert!(validate_control(&Control::CpuOnline, &Target::CpuOnline(vec![0, 1])).is_err());
        assert!(validate_control(&Control::CpuOnline, &Target::CpuOnline(vec![])).is_err());
        // One core of every policy must stay online: cpu1 (policy0), cpu4
        // (policy4) and cpu7 (policy7).
        assert!(validate_control(&Control::CpuOnline, &Target::CpuOnline(vec![1, 2, 3])).is_err());
        assert!(validate_control(&Control::CpuOnline, &Target::CpuOnline(vec![1, 4, 7])).is_ok());
    }

    #[test]
    fn a_new_control_has_its_own_ownership_bit() {
        let service = Service {
            owned: BTreeMap::from([(
                Control::GpuGovernor,
                Owned {
                    owner: Owner::Global,
                    original: Original::Text("simple_ondemand".into()),
                    applied: Target::GpuGovernor("performance".into()),
                },
            )]),
            active_app: None,
        };
        assert_eq!(service.owned_mask(), control_bit(&Control::GpuGovernor));
        assert_eq!(service.owned_names(), vec!["gpuGovernor"]);
        assert!(!global_write_allowed(&service.owned_names(), "gpuGovernor"));
        assert!(global_write_allowed(&service.owned_names(), "ufsScheduler"));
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

    /// Tests that touch the config file run under a shared lock because the
    /// state directory override is a process-wide environment variable.
    fn test_state_dir(name: &str) -> (std::sync::MutexGuard<'static, ()>, std::path::PathBuf) {
        static LOCK: std::sync::OnceLock<Mutex<()>> = std::sync::OnceLock::new();
        let guard = LOCK.get_or_init(|| Mutex::new(())).lock().unwrap();
        let dir = std::env::temp_dir().join(format!("dash-service-{}-{name}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        // SAFETY: the lock above serializes every reader and writer of the
        // override within this test binary.
        unsafe { std::env::set_var("DASH_MANAGER_STATE_DIR", &dir) };
        (guard, dir)
    }

    #[test]
    fn a_per_app_profile_is_saved_updated_and_cleared() {
        let (_guard, dir) = test_state_dir("profiles");
        let answer = handle(
            r#"SET app.profile {"package":"com.game","profile":{"enabled":true,"swappiness":60}}"#,
        );
        assert!(answer.starts_with("OK "), "{answer}");
        assert!(store::path().exists());

        let listed = handle("GET app.profiles");
        assert!(listed.contains(r#""com.game""#), "{listed}");

        let updated = handle(
            r#"SET app.profile {"package":"com.game","profile":{"enabled":false,"swappiness":80}}"#,
        );
        assert!(updated.starts_with("OK "), "{updated}");
        let config = store::load().unwrap();
        assert!(!config.profiles["com.game"].enabled);
        assert_eq!(config.profiles["com.game"].swappiness, Some(80));

        let cleared = handle("ACTION app.clear com.game");
        assert!(cleared.contains(r#""removed":true"#), "{cleared}");
        assert!(store::load().unwrap().profiles.is_empty());
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn an_invalid_app_profile_is_refused_without_saving() {
        let (_guard, dir) = test_state_dir("invalid");
        let answer = handle(
            r#"SET app.profile {"package":"com.game","profile":{"enabled":true,"brightness":0}}"#,
        );
        assert!(answer.starts_with("ERR "), "{answer}");
        assert!(!store::path().exists());
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn a_corrupt_profiles_file_is_reported() {
        let (_guard, dir) = test_state_dir("corrupt");
        std::fs::write(store::path(), "{broken").unwrap();
        let answer = handle("GET app.profiles");
        assert!(answer.starts_with("ERR "), "{answer}");
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn an_active_profile_owns_only_its_controls() {
        let mut service = Service {
            owned: BTreeMap::from([
                (
                    Control::Swappiness,
                    Owned {
                        owner: Owner::App,
                        original: Original::Text("100".into()),
                        applied: Target::Swappiness(60),
                    },
                ),
                (
                    Control::Brightness,
                    Owned {
                        owner: Owner::App,
                        original: Original::Text("120".into()),
                        applied: Target::Brightness(200),
                    },
                ),
            ]),
            active_app: Some("com.game".into()),
        };
        assert!(
            service
                .apply_global(Control::Swappiness, Target::Swappiness(90))
                .unwrap_err()
                .contains("owned")
        );
        assert!(
            service
                .apply_global(Control::Brightness, Target::Brightness(90))
                .unwrap_err()
                .contains("owned")
        );
        assert_eq!(
            service.owned_mask(),
            control_bit(&Control::Swappiness) | control_bit(&Control::Brightness)
        );
        let names = service.owned_names();
        assert!(!global_write_allowed(&names, "swappiness"));
        assert!(!global_write_allowed(&names, "brightness"));
        assert!(global_write_allowed(&names, "gpu"));
    }
}
