//! Bounded game session recording. This module reads telemetry and never owns
//! or writes kernel controls. Foreground heartbeats come from Accessibility.
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::BTreeMap;
use std::fs;
use std::io::Write;
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};

const MAX_SESSIONS: usize = 30;
const MAX_SAMPLES: usize = 3600;
const HEARTBEAT_MS: u64 = 8_000;
const CHECKPOINT_MS: u64 = 30_000;

#[derive(Clone, Copy, Default, Debug, PartialEq, Serialize, Deserialize)]
enum FpsSource {
    #[default]
    #[serde(rename = "fpsgo_scheduler")]
    Scheduler,
    #[serde(rename = "surfaceflinger_presentation")]
    Presentation,
}

impl FpsSource {
    fn name(self) -> &'static str {
        match self {
            Self::Scheduler => "fpsgo_scheduler",
            Self::Presentation => "surfaceflinger_presentation",
        }
    }
}

#[derive(Clone, Default, Debug, Serialize, Deserialize)]
#[serde(default, deny_unknown_fields, rename_all = "camelCase")]
struct Config {
    fps_source: FpsSource,
    auto_overlay: bool,
    auto_record_all: bool,
    games: BTreeMap<String, Game>,
}

#[derive(Clone, Default, Debug, Serialize, Deserialize)]
#[serde(default, deny_unknown_fields)]
struct Game {
    label: String,
    overlay: bool,
    record: bool,
}

#[derive(Clone, Default, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct Foreground {
    package: String,
    label: String,
    game: bool,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Sample {
    t_ms: u64,
    fps: Option<f64>,
    #[serde(default)]
    mean_present_interval_ms: Option<f64>,
    cpu_percent: Option<f64>,
    gpu_percent: Option<f64>,
    ram_percent: Option<f64>,
    cpu_temp_c: Option<f64>,
    gpu_temp_c: Option<f64>,
    battery_temp_c: Option<f64>,
    battery_power_w: Option<f64>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Summary {
    id: String,
    package: String,
    label: String,
    started_ms: u64,
    duration_ms: u64,
    reason: String,
    source: String,
    sample_count: usize,
    fps_count: usize,
    avg_fps: Option<f64>,
    min_fps: Option<f64>,
    max_fps: Option<f64>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct Session {
    #[serde(flatten)]
    summary: Summary,
    samples: Vec<Sample>,
}

struct Active {
    session: Session,
    started_boot_ms: u64,
    last_checkpoint_ms: u64,
    manual: bool,
}

struct Engine {
    root: PathBuf,
    config: Config,
    sessions: Vec<Summary>,
    active: Option<Active>,
    foreground: Foreground,
    last_heartbeat_ms: u64,
    armed: Option<(String, u64)>,
    suppressed: Option<String>,
    error: Option<String>,
    sequence: u64,
}

fn valid_package(value: &str) -> bool {
    !value.is_empty()
        && value.len() <= 255
        && value.split('.').all(|part| {
            let mut bytes = part.bytes();
            bytes
                .next()
                .is_some_and(|c| c.is_ascii_alphabetic() || c == b'_')
                && bytes.all(|c| c.is_ascii_alphanumeric() || c == b'_')
        })
}

fn valid_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 80
        && id.bytes().all(|b| b.is_ascii_digit() || b == b'-')
        && id.bytes().any(|b| b.is_ascii_digit())
}

fn valid_label(label: &str) -> bool {
    label.len() <= 512 && !label.chars().any(char::is_control)
}

fn read_json<T: serde::de::DeserializeOwned>(path: &Path) -> Result<Option<T>, String> {
    let bytes = match fs::read(path) {
        Ok(bytes) => bytes,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(format!("{}: {error}", path.display())),
    };
    serde_json::from_slice(&bytes)
        .map(Some)
        .map_err(|error| format!("{}: {error}", path.display()))
}

fn write_json(path: &Path, value: &impl Serialize) -> Result<(), String> {
    let parent = path.parent().ok_or("gaming path has no parent")?;
    fs::create_dir_all(parent).map_err(|e| format!("{}: {e}", parent.display()))?;
    let temporary = path.with_extension("json.tmp");
    let result = (|| {
        let mut file = fs::OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .mode(0o600)
            .open(&temporary)
            .map_err(|e| e.to_string())?;
        serde_json::to_writer(&mut file, value).map_err(|e| e.to_string())?;
        file.flush().map_err(|e| e.to_string())?;
        file.sync_all().map_err(|e| e.to_string())?;
        fs::rename(&temporary, path).map_err(|e| e.to_string())?;
        fs::File::open(parent)
            .and_then(|f| f.sync_all())
            .map_err(|e| e.to_string())
    })();
    if let Err(error) = result {
        let _ = fs::remove_file(&temporary);
        return Err(format!("{}: {error}", path.display()));
    }
    Ok(())
}

fn validate_config(config: &Config) -> Result<(), String> {
    if config.games.len() > 512 {
        return Err("gaming supports at most 512 game entries".into());
    }
    if config
        .games
        .iter()
        .any(|(package, game)| !valid_package(package) || !valid_label(&game.label))
    {
        return Err("gaming needs valid package names and labels of at most 512 bytes without control characters".into());
    }
    Ok(())
}

impl Engine {
    fn open(root: PathBuf) -> Result<Self, String> {
        let config: Config = read_json(&root.join("config.json"))?.unwrap_or_default();
        validate_config(&config)?;
        let sessions: Vec<Summary> = read_json(&root.join("history.json"))?.unwrap_or_default();
        if sessions.len() > MAX_SESSIONS
            || sessions
                .iter()
                .any(|s| !valid_id(&s.id) || !valid_package(&s.package))
        {
            return Err("gaming history index is invalid".into());
        }
        let mut engine = Self {
            root,
            config,
            sessions,
            active: None,
            foreground: Foreground::default(),
            last_heartbeat_ms: 0,
            armed: None,
            suppressed: None,
            error: None,
            sequence: 0,
        };
        if let Some(mut interrupted) = read_json::<Session>(&engine.root.join("active.json"))? {
            if !valid_id(&interrupted.summary.id)
                || !valid_package(&interrupted.summary.package)
                || interrupted.samples.len() > MAX_SAMPLES
            {
                return Err("gaming checkpoint is invalid".into());
            }
            // A crash after index persistence but before checkpoint removal is
            // already committed. Do not duplicate or replace that session.
            if !engine
                .sessions
                .iter()
                .any(|s| s.id == interrupted.summary.id)
            {
                interrupted.summary.reason = "interrupted".into();
                engine.persist_completed(&interrupted)?;
            }
            engine.remove_checkpoint()?;
        }
        Ok(engine)
    }

    fn remove_checkpoint(&self) -> Result<(), String> {
        match fs::remove_file(self.root.join("active.json")) {
            Ok(()) => Ok(()),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(()),
            Err(e) => Err(format!("gaming checkpoint cleanup: {e}")),
        }
    }

    fn persist_completed(&mut self, session: &Session) -> Result<(), String> {
        write_json(
            &self.root.join(format!("{}.json", session.summary.id)),
            session,
        )?;
        let mut index = self.sessions.clone();
        index.retain(|s| s.id != session.summary.id);
        index.insert(0, session.summary.clone());
        let removed = if index.len() > MAX_SESSIONS {
            index.split_off(MAX_SESSIONS)
        } else {
            Vec::new()
        };
        write_json(&self.root.join("history.json"), &index)?;
        self.sessions = index;
        for old in removed {
            fs::remove_file(self.root.join(format!("{}.json", old.id)))
                .map_err(|e| format!("gaming retention cleanup: {e}"))?;
        }
        Ok(())
    }

    fn finish(&mut self, reason: &str, now: u64) -> Result<(), String> {
        let Some(active) = &mut self.active else {
            return Ok(());
        };
        active.session.summary.duration_ms = now.saturating_sub(active.started_boot_ms);
        active.session.summary.reason = reason.into();
        let session = active.session.clone();
        // Keep the active in memory on failure so it can be retried. A write
        // failure must not discard samples or falsely report completion.
        self.persist_completed(&session)?;
        self.remove_checkpoint()?;
        self.active = None;
        self.error = None;
        Ok(())
    }

    fn record_wanted(&self) -> bool {
        if self.foreground.package.is_empty() {
            return false;
        }
        let explicit = self.config.games.get(&self.foreground.package);
        explicit.is_some_and(|game| game.record)
            || (self.config.auto_record_all && (self.foreground.game || explicit.is_some()))
    }

    fn foreground(&mut self, value: Foreground, now: u64, wall: u64) -> Result<Value, String> {
        if (!value.package.is_empty() && !valid_package(&value.package))
            || !valid_label(&value.label)
        {
            return Err("gaming foreground needs a valid package and label".into());
        }
        let changed = value.package != self.foreground.package;
        if changed {
            self.finish("left_game", now)?;
            self.suppressed = None;
        }
        self.foreground = value;
        self.last_heartbeat_ms = now;
        if self
            .armed
            .as_ref()
            .is_some_and(|(_, deadline)| now > *deadline)
        {
            self.armed = None;
        }
        let manual = self
            .armed
            .as_ref()
            .is_some_and(|(package, _)| *package == self.foreground.package);
        let wanted = self.record_wanted();
        if self.active.as_ref().is_some_and(|a| !a.manual && !wanted) {
            self.finish("disabled", now)?;
        }
        let eligible = !self.foreground.package.is_empty()
            && self.suppressed.as_deref() != Some(&self.foreground.package);
        if self.active.is_none() && eligible && (manual || wanted) {
            self.sequence += 1;
            let id = format!("{wall}-{now}-{}", self.sequence);
            let label = self
                .config
                .games
                .get(&self.foreground.package)
                .map(|g| g.label.as_str())
                .filter(|label| !label.is_empty())
                .unwrap_or(&self.foreground.label)
                .to_string();
            let session = Session {
                summary: Summary {
                    id,
                    package: self.foreground.package.clone(),
                    label,
                    started_ms: wall,
                    duration_ms: 0,
                    reason: "recording".into(),
                    source: self.config.fps_source.name().into(),
                    sample_count: 0,
                    fps_count: 0,
                    avg_fps: None,
                    min_fps: None,
                    max_fps: None,
                },
                samples: Vec::new(),
            };
            write_json(&self.root.join("active.json"), &session)?;
            self.active = Some(Active {
                session,
                started_boot_ms: now,
                last_checkpoint_ms: now,
                manual,
            });
            if manual {
                self.armed = None;
            }
            self.error = None;
        }
        let overlay = self.config.auto_overlay
            && self
                .config
                .games
                .get(&self.foreground.package)
                .is_some_and(|g| g.overlay);
        Ok(json!({"overlay": overlay}))
    }

    fn stop(&mut self, now: u64) -> Result<(), String> {
        self.armed = None;
        self.suppressed = Some(self.foreground.package.clone());
        self.finish("stopped", now)?;
        Ok(())
    }

    fn arm(&mut self, package: &str, now: u64) -> Result<(), String> {
        if !valid_package(package) {
            return Err("gaming.arm needs a valid package".into());
        }
        self.armed = Some((package.into(), now.saturating_add(30_000)));
        self.suppressed = None;
        Ok(())
    }

    fn foreground_package(&self, now: u64) -> Option<&str> {
        (!self.foreground.package.is_empty()
            && now
                .checked_sub(self.last_heartbeat_ms)
                .is_some_and(|age| age <= HEARTBEAT_MS))
        .then_some(self.foreground.package.as_str())
    }

    fn sample_target(&mut self, now: u64) -> Result<Option<(String, String, FpsSource)>, String> {
        if self
            .armed
            .as_ref()
            .is_some_and(|(_, deadline)| now > *deadline)
        {
            self.armed = None;
        }
        if let Some(reason) = self.active.as_ref().and_then(|active| {
            (active.session.summary.reason != "recording")
                .then(|| active.session.summary.reason.clone())
        }) {
            self.finish(&reason, now)?;
            return Ok(None);
        }
        if self.active.is_some() && now.saturating_sub(self.last_heartbeat_ms) > HEARTBEAT_MS {
            self.finish("foreground_lost", now)?;
            self.foreground = Foreground::default();
            return Ok(None);
        }
        Ok(self.active.as_ref().map(|a| {
            (
                a.session.summary.id.clone(),
                a.session.summary.package.clone(),
                self.config.fps_source,
            )
        }))
    }

    fn configure(&mut self, config: Config) -> Result<(), String> {
        validate_config(&config)?;
        if config.fps_source != self.config.fps_source
            && (self.active.is_some() || self.armed.is_some())
        {
            return Err("stop recording and cancel armed launch before changing FPS source".into());
        }
        write_json(&self.root.join("config.json"), &config)?;
        self.config = config;
        if self
            .active
            .as_ref()
            .is_some_and(|a| !a.manual && !self.record_wanted())
        {
            self.finish("disabled", monotonic_ms())?;
        }
        self.error = None;
        Ok(())
    }

    fn accept(&mut self, id: &str, mut sample: Sample, now: u64) -> Result<(), String> {
        let Some(active) = &mut self.active else {
            return Ok(());
        };
        if active.session.summary.id != id {
            return Ok(());
        }
        if now.saturating_sub(self.last_heartbeat_ms) > HEARTBEAT_MS {
            return self.finish("foreground_lost", now);
        }
        sample.t_ms = now.saturating_sub(active.started_boot_ms);
        let summary = &mut active.session.summary;
        summary.duration_ms = sample.t_ms;
        summary.sample_count += 1;
        if let Some(fps) = sample.fps {
            summary.fps_count += 1;
            summary.avg_fps = Some(
                summary.avg_fps.unwrap_or(0.0)
                    + (fps - summary.avg_fps.unwrap_or(0.0)) / summary.fps_count as f64,
            );
            summary.min_fps = Some(summary.min_fps.map_or(fps, |old| old.min(fps)));
            summary.max_fps = Some(summary.max_fps.map_or(fps, |old| old.max(fps)));
        }
        active.session.samples.push(sample);
        if active.session.samples.len() >= MAX_SAMPLES {
            return self.finish("sample_limit", now);
        }
        if now.saturating_sub(active.last_checkpoint_ms) >= CHECKPOINT_MS {
            write_json(&self.root.join("active.json"), &active.session)?;
            active.last_checkpoint_ms = now;
        }
        self.error = None;
        Ok(())
    }

    fn status(&self, now: u64) -> Value {
        let active = self.active.as_ref().map(|a| {
            let mut summary = a.session.summary.clone();
            summary.duration_ms = now.saturating_sub(a.started_boot_ms);
            summary
        });
        json!({"config": self.config, "active": active,
            "armed": self.armed.as_ref().filter(|(_, deadline)| now <= *deadline).map(|(p, _)| p),
            "error": self.error, "sessions": self.sessions})
    }

    fn session(&self, id: &str) -> Result<Session, String> {
        if !valid_id(id) || !self.sessions.iter().any(|s| s.id == id) {
            return Err("unknown gaming session".into());
        }
        let session = read_json::<Session>(&self.root.join(format!("{id}.json")))?
            .ok_or("gaming session file missing")?;
        if session.summary.id != id || session.samples.len() > MAX_SAMPLES {
            return Err("gaming session file is invalid".into());
        }
        Ok(session)
    }

    fn delete(&mut self, id: &str) -> Result<(), String> {
        if !valid_id(id) || !self.sessions.iter().any(|s| s.id == id) {
            return Err("unknown gaming session".into());
        }
        let next: Vec<Summary> = self
            .sessions
            .iter()
            .filter(|s| s.id != id)
            .cloned()
            .collect();
        write_json(&self.root.join("history.json"), &next)?;
        self.sessions = next;
        match fs::remove_file(self.root.join(format!("{id}.json"))) {
            Ok(()) => Ok(()),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(()),
            Err(e) => Err(format!("gaming session cleanup: {e}")),
        }
    }

    fn clear(&mut self, package: &str) -> Result<(), String> {
        if !package.is_empty() && !valid_package(package) {
            return Err("gaming.clear needs a valid package".into());
        }
        let removed: Vec<String> = self
            .sessions
            .iter()
            .filter(|s| package.is_empty() || s.package == package)
            .map(|s| s.id.clone())
            .collect();
        let kept: Vec<Summary> = self
            .sessions
            .iter()
            .filter(|session| !removed.contains(&session.id))
            .cloned()
            .collect();
        write_json(&self.root.join("history.json"), &kept)?;
        self.sessions = kept;
        for id in removed {
            match fs::remove_file(self.root.join(format!("{id}.json"))) {
                Ok(()) => {}
                Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
                Err(error) => return Err(format!("gaming session cleanup: {error}")),
            }
        }
        Ok(())
    }
}

fn monotonic_ms() -> u64 {
    static START: OnceLock<std::time::Instant> = OnceLock::new();
    START
        .get_or_init(std::time::Instant::now)
        .elapsed()
        .as_millis()
        .min(u128::from(u64::MAX)) as u64
}

fn wall_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis()
        .min(u128::from(u64::MAX)) as u64
}

fn engine() -> std::sync::MutexGuard<'static, Result<Engine, String>> {
    static ENGINE: OnceLock<Mutex<Result<Engine, String>>> = OnceLock::new();
    ENGINE
        .get_or_init(|| Mutex::new(Engine::open(crate::store::state_dir().join("gaming"))))
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

fn with_engine<T>(operation: impl FnOnce(&mut Engine) -> Result<T, String>) -> Result<T, String> {
    let mut state = engine();
    let engine = state.as_mut().map_err(|error| error.clone())?;
    let result = operation(engine);
    if let Err(error) = &result {
        engine.error = Some(error.clone());
    }
    result
}

/// The latest detected package, independent of profile or recording activation.
/// Expired heartbeats must not identify a foreground FPS reading.
pub fn foreground_package() -> Option<String> {
    with_engine(|engine| Ok(engine.foreground_package(monotonic_ms()).map(str::to_owned)))
        .ok()
        .flatten()
}

/// Requests are handled outside the tuning service mutex.
pub fn handle(verb: &str, target: &str) -> Result<Value, String> {
    let (name, argument) = target.split_once(' ').unwrap_or((target, ""));
    let argument = argument.trim();
    with_engine(|engine| match (verb, name) {
        ("GET", "gaming") if argument.is_empty() => Ok(engine.status(monotonic_ms())),
        ("GET", "gaming.session") => {
            Ok(serde_json::to_value(engine.session(argument)?).map_err(|e| e.to_string())?)
        }
        ("SET", "gaming.config") => {
            if argument.len() > 524_288 {
                return Err("gaming config is too large".into());
            }
            let config: Config =
                serde_json::from_str(argument).map_err(|e| format!("gaming config: {e}"))?;
            engine.configure(config)?;
            Ok(json!({"config": engine.config}))
        }
        ("ACTION", "gaming.foreground") => {
            if argument.len() > 2048 {
                return Err("gaming foreground metadata is too large".into());
            }
            let value: Foreground =
                serde_json::from_str(argument).map_err(|e| format!("gaming foreground: {e}"))?;
            engine.foreground(value, monotonic_ms(), wall_ms())
        }
        ("ACTION", "gaming.arm") => {
            engine.arm(argument, monotonic_ms())?;
            Ok(json!({"armed": argument}))
        }
        ("ACTION", "gaming.stop") if argument.is_empty() => {
            engine.stop(monotonic_ms())?;
            Ok(json!({"stopped": true}))
        }
        ("ACTION", "gaming.delete") => {
            engine.delete(argument)?;
            Ok(json!({"deleted": true}))
        }
        ("ACTION", "gaming.clear") => {
            engine.clear(argument)?;
            Ok(json!({"cleared": true}))
        }
        _ => Err("unknown gaming request".into()),
    })
}

/// Shared overlay choice; release the engine lock before compositor access.
pub fn fps_snapshot() -> Result<Value, String> {
    let source = with_engine(|engine| Ok(engine.config.fps_source))?;
    Ok(match source {
        FpsSource::Scheduler => crate::fps::snapshot(foreground_package().as_deref()),
        FpsSource::Presentation => json!({"measurement": crate::presentation::snapshot()}),
    })
}

fn presentation_sample(package: &str, reading: &Value) -> (Option<f64>, Option<f64>) {
    if reading["source"] != "surfaceflinger_presentation"
        || reading["access"] != "root_daemon"
        || reading["status"] != "available"
        || reading["package"].as_str() != Some(package)
        || !reading["frameAgeMs"]
            .as_f64()
            .is_some_and(|age| (0.0..=2000.0).contains(&age))
    {
        return (None, None);
    }
    match (
        reading["fps"].as_f64(),
        reading["meanPresentIntervalMs"].as_f64(),
    ) {
        (Some(rate), Some(interval))
            if rate.is_finite()
                && rate > 0.0
                && rate <= 1000.0
                && interval.is_finite()
                && interval > 0.0 =>
        {
            (Some(rate), Some(interval))
        }
        _ => (None, None),
    }
}

fn collect(package: &str, source: FpsSource) -> Sample {
    let telemetry = crate::telemetry::snapshot();
    let metric = |key: &str| {
        telemetry
            .get(key)
            .and_then(Value::as_f64)
            .filter(|value| value.is_finite())
    };
    let (fps, mean_present_interval_ms) = match source {
        FpsSource::Scheduler => (crate::fps::for_package(package).map(|fps| fps as f64), None),
        FpsSource::Presentation => presentation_sample(package, &crate::presentation::snapshot()),
    };
    Sample {
        fps,
        mean_present_interval_ms,
        cpu_percent: metric("cpuPercent"),
        gpu_percent: metric("gpuLoadPercent"),
        ram_percent: metric("memUsedPercent"),
        cpu_temp_c: metric("cpuTempC"),
        gpu_temp_c: metric("gpuTempC"),
        battery_temp_c: metric("batteryTempC"),
        battery_power_w: metric("batteryPowerMW").map(|mw| mw / 1000.0),
        ..Sample::default()
    }
}

/// One sampler, idle when no session is active. Slow telemetry reads happen
/// outside the engine lock; a foreground change invalidates the sample token.
pub fn start_background() {
    std::thread::spawn(|| {
        let period = std::time::Duration::from_secs(2);
        let mut next = std::time::Instant::now();
        loop {
            next += period;
            std::thread::sleep(next.saturating_duration_since(std::time::Instant::now()));
            if let Ok(Some((id, package, source))) =
                with_engine(|engine| engine.sample_target(monotonic_ms()))
            {
                let sample = collect(&package, source);
                let _ = with_engine(|engine| engine.accept(&id, sample, monotonic_ms()));
            }
            if std::time::Instant::now().saturating_duration_since(next) >= period {
                next = std::time::Instant::now();
            }
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicU64, Ordering};

    struct Fixture(PathBuf);
    impl Fixture {
        fn new() -> Self {
            static SEQUENCE: AtomicU64 = AtomicU64::new(0);
            Self(std::env::temp_dir().join(format!(
                "dash-gaming-{}-{}",
                std::process::id(),
                SEQUENCE.fetch_add(1, Ordering::Relaxed)
            )))
        }
        fn engine(&self) -> Engine {
            Engine::open(self.0.clone()).unwrap()
        }
    }
    impl Drop for Fixture {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }
    fn game(package: &str, recognized: bool) -> Foreground {
        Foreground {
            package: package.into(),
            label: "Game".into(),
            game: recognized,
        }
    }
    fn sample(fps: Option<f64>) -> Sample {
        Sample {
            fps,
            ..Sample::default()
        }
    }

    #[test]
    fn automation_is_off_by_default_and_idle_does_not_write() {
        let folder = Fixture::new();
        let mut engine = folder.engine();
        assert_eq!(
            engine.foreground(game("com.game", true), 0, 1000).unwrap(),
            json!({"overlay": false})
        );
        assert!(engine.sample_target(10_000).unwrap().is_none());
        assert!(engine.active.is_none());
        assert!(!folder.0.exists());
    }

    #[test]
    fn source_defaults_persists_and_cannot_change_during_recording_or_arm() {
        let folder = Fixture::new();
        let mut engine = folder.engine();
        assert_eq!(
            serde_json::from_str::<Config>("{}").unwrap().fps_source,
            FpsSource::Scheduler
        );
        assert!(serde_json::from_str::<Config>(r#"{"fpsSource":"shizuku"}"#).is_err());
        let mut config = engine.config.clone();
        config.fps_source = FpsSource::Presentation;
        engine.configure(config).unwrap();
        assert_eq!(folder.engine().config.fps_source, FpsSource::Presentation);
        engine.arm("com.game", 0).unwrap();
        let mut other = engine.config.clone();
        other.fps_source = FpsSource::Scheduler;
        assert!(engine.configure(other.clone()).is_err());
        engine.foreground(game("com.game", false), 0, 1000).unwrap();
        assert_eq!(
            engine.active.as_ref().unwrap().session.summary.source,
            "surfaceflinger_presentation"
        );
        assert!(engine.configure(other.clone()).is_err());
        let (id, package, source) = engine.sample_target(1000).unwrap().unwrap();
        assert_eq!(package, "com.game");
        assert_eq!(source, FpsSource::Presentation);
        engine
            .accept(
                &id,
                Sample {
                    fps: Some(120.4),
                    mean_present_interval_ms: Some(8.3),
                    ..Sample::default()
                },
                1000,
            )
            .unwrap();
        engine.stop(2000).unwrap();
        engine.configure(other).unwrap();
        let saved = engine.session(&id).unwrap();
        assert_eq!(saved.summary.source, "surfaceflinger_presentation");
        assert_eq!(saved.samples[0].mean_present_interval_ms, Some(8.3));
        let mut legacy = serde_json::to_value(&saved).unwrap();
        legacy["samples"][0]
            .as_object_mut()
            .unwrap()
            .remove("meanPresentIntervalMs");
        assert!(
            serde_json::from_value::<Session>(legacy).unwrap().samples[0]
                .mean_present_interval_ms
                .is_none()
        );
    }

    #[test]
    fn presentation_recording_rejects_unavailable_stale_and_other_package_readings() {
        let valid = json!({"source":"surfaceflinger_presentation","access":"root_daemon","status":"available","package":"com.game","fps":120.4,"meanPresentIntervalMs":8.3,"frameAgeMs":20});
        assert_eq!(
            presentation_sample("com.game", &valid),
            (Some(120.4), Some(8.3))
        );
        for (key, value) in [
            ("package", json!("com.other")),
            ("source", json!("fpsgo_scheduler")),
            ("access", json!("shell")),
            ("status", json!("busy")),
            ("frameAgeMs", json!(2001)),
            ("frameAgeMs", json!(-1)),
            ("fps", json!(0)),
            ("fps", json!(1001)),
            ("meanPresentIntervalMs", Value::Null),
        ] {
            let mut reading = valid.clone();
            reading[key] = value;
            assert_eq!(
                presentation_sample("com.game", &reading),
                (None, None),
                "{reading}"
            );
        }
    }

    #[test]
    fn foreground_identity_expires_even_when_recording_is_off() {
        let folder = Fixture::new();
        let mut engine = folder.engine();
        assert_eq!(engine.foreground_package(0), None);
        engine
            .foreground(game("com.game", true), 100, 1000)
            .unwrap();
        assert_eq!(engine.foreground_package(99), None);
        assert_eq!(engine.foreground_package(8100), Some("com.game"));
        assert_eq!(engine.foreground_package(8101), None);
        engine
            .foreground(game("com.other", false), 9000, 10_000)
            .unwrap();
        assert_eq!(engine.foreground_package(9000), Some("com.other"));
        engine
            .foreground(Foreground::default(), 9100, 10_100)
            .unwrap();
        assert_eq!(engine.foreground_package(9100), None);
        assert!(engine.active.is_none());
        assert!(!folder.0.exists());
    }

    #[test]
    fn auto_all_requires_recognized_or_explicit_games() {
        let folder = Fixture::new();
        let mut engine = folder.engine();
        engine.config.auto_record_all = true;
        engine.foreground(game("com.chat", false), 0, 1000).unwrap();
        assert!(engine.active.is_none());
        engine
            .foreground(game("com.game", true), 2000, 3000)
            .unwrap();
        assert!(engine.active.is_some());
        engine
            .foreground(game("com.chat", false), 4000, 5000)
            .unwrap();
        assert!(engine.active.is_none());
        engine
            .config
            .games
            .insert("com.custom".into(), Game::default());
        engine
            .foreground(game("com.custom", false), 6000, 7000)
            .unwrap();
        assert!(engine.active.is_some());
    }

    #[test]
    fn targeted_recording_and_overlay_are_independent() {
        let folder = Fixture::new();
        let mut engine = folder.engine();
        engine.config.games.insert(
            "com.game".into(),
            Game {
                label: "Chosen label".into(),
                overlay: true,
                record: false,
            },
        );
        assert_eq!(
            engine.foreground(game("com.game", false), 0, 1000).unwrap()["overlay"],
            false
        );
        engine.config.auto_overlay = true;
        assert_eq!(
            engine
                .foreground(game("com.game", false), 2000, 3000)
                .unwrap()["overlay"],
            true
        );
        assert!(engine.active.is_none());
        engine.config.games.get_mut("com.game").unwrap().record = true;
        engine
            .foreground(game("com.game", false), 4000, 5000)
            .unwrap();
        assert_eq!(
            engine.active.as_ref().unwrap().session.summary.label,
            "Chosen label"
        );
        assert_eq!(
            engine
                .foreground(game("com.other", true), 6000, 7000)
                .unwrap()["overlay"],
            false
        );
        assert!(engine.active.is_none());
    }

    #[test]
    fn foreground_changes_finalize_and_statistics_exclude_missing_fps() {
        let folder = Fixture::new();
        let mut engine = folder.engine();
        engine.config.auto_record_all = true;
        engine
            .foreground(game("com.first", true), 100, 1000)
            .unwrap();
        let id = engine.active.as_ref().unwrap().session.summary.id.clone();
        engine.accept(&id, sample(Some(30.0)), 2100).unwrap();
        engine.accept(&id, sample(None), 4100).unwrap();
        engine.accept(&id, sample(Some(60.0)), 6100).unwrap();
        engine
            .foreground(game("com.second", true), 8100, 9000)
            .unwrap();
        let first = engine.session(&id).unwrap();
        assert_eq!(first.summary.package, "com.first");
        assert_eq!(first.summary.duration_ms, 8000);
        assert_eq!(first.summary.reason, "left_game");
        assert_eq!(first.summary.sample_count, 3);
        assert_eq!(first.summary.fps_count, 2);
        assert_eq!(first.summary.avg_fps, Some(45.0));
        assert_eq!(first.summary.min_fps, Some(30.0));
        assert_eq!(first.summary.max_fps, Some(60.0));
        assert!(first.samples[1].fps.is_none());
        assert_eq!(
            engine.active.as_ref().unwrap().session.summary.package,
            "com.second"
        );
        engine
            .foreground(Foreground::default(), 10_000, 11_000)
            .unwrap();
        assert!(engine.active.is_none());
    }

    #[test]
    fn stop_suppresses_same_game_until_leave_or_explicit_arm() {
        let folder = Fixture::new();
        let mut engine = folder.engine();
        engine.config.auto_record_all = true;
        engine.foreground(game("com.game", true), 0, 1000).unwrap();
        engine.stop(2000).unwrap();
        engine
            .foreground(game("com.game", true), 4000, 5000)
            .unwrap();
        assert!(engine.active.is_none());
        engine.arm("com.game", 5000).unwrap();
        engine
            .foreground(game("com.game", true), 6000, 7000)
            .unwrap();
        assert!(engine.active.as_ref().unwrap().manual);
        engine.stop(8000).unwrap();
        engine
            .foreground(game("com.home", false), 10_000, 11_000)
            .unwrap();
        engine
            .foreground(game("com.game", true), 12_000, 13_000)
            .unwrap();
        assert!(engine.active.is_some());
    }

    #[test]
    fn arming_expires_and_manual_recording_survives_disabled_auto_settings() {
        let folder = Fixture::new();
        let mut engine = folder.engine();
        engine.arm("com.game", 0).unwrap();
        engine
            .foreground(game("com.game", false), 30_001, 40_000)
            .unwrap();
        assert!(engine.active.is_none());
        engine.arm("com.game", 40_000).unwrap();
        engine
            .foreground(game("com.game", false), 41_000, 50_000)
            .unwrap();
        assert!(engine.active.as_ref().unwrap().manual);
        engine
            .foreground(game("com.game", false), 43_000, 52_000)
            .unwrap();
        assert!(engine.active.is_some());
        engine.stop(45_000).unwrap();
        assert!(engine.armed.is_none());
    }

    #[test]
    fn missing_heartbeat_finishes_and_stale_inflight_sample_is_dropped() {
        let folder = Fixture::new();
        let mut engine = folder.engine();
        engine.config.auto_record_all = true;
        engine.foreground(game("com.game", true), 0, 1000).unwrap();
        let id = engine.active.as_ref().unwrap().session.summary.id.clone();
        engine
            .accept(&id, sample(Some(60.0)), HEARTBEAT_MS + 1)
            .unwrap();
        assert!(engine.active.is_none());
        assert_eq!(engine.sessions[0].reason, "foreground_lost");
        assert_eq!(engine.sessions[0].sample_count, 0);
        engine
            .foreground(game("com.other", true), 20_000, 21_000)
            .unwrap();
        engine.accept(&id, sample(Some(99.0)), 20_001).unwrap();
        assert_eq!(engine.active.as_ref().unwrap().session.samples.len(), 0);
        engine.sample_target(28_001).unwrap();
        assert!(engine.active.is_none());
    }

    #[test]
    fn checkpoint_batches_and_restart_recovers_interrupted_session() {
        let folder = Fixture::new();
        let mut engine = folder.engine();
        engine.arm("com.game", 0).unwrap();
        engine.foreground(game("com.game", false), 0, 1000).unwrap();
        let id = engine.active.as_ref().unwrap().session.summary.id.clone();
        engine.accept(&id, sample(Some(60.0)), 2000).unwrap();
        let initial: Session = read_json(&folder.0.join("active.json")).unwrap().unwrap();
        assert!(initial.samples.is_empty());
        engine
            .foreground(game("com.game", false), CHECKPOINT_MS, 31_000)
            .unwrap();
        engine.accept(&id, sample(None), CHECKPOINT_MS).unwrap();
        let checkpoint: Session = read_json(&folder.0.join("active.json")).unwrap().unwrap();
        assert_eq!(checkpoint.samples.len(), 2);
        let recovered = folder.engine();
        assert!(recovered.active.is_none());
        assert_eq!(recovered.sessions[0].reason, "interrupted");
        assert_eq!(recovered.session(&id).unwrap().samples.len(), 2);
        assert!(!folder.0.join("active.json").exists());
    }

    #[test]
    fn recovery_does_not_duplicate_a_committed_checkpoint() {
        let folder = Fixture::new();
        let mut engine = folder.engine();
        engine.arm("com.game", 0).unwrap();
        engine.foreground(game("com.game", false), 0, 1000).unwrap();
        let session = engine.active.as_ref().unwrap().session.clone();
        engine.finish("stopped", 2000).unwrap();
        write_json(&folder.0.join("active.json"), &session).unwrap();
        let recovered = folder.engine();
        assert_eq!(recovered.sessions.len(), 1);
        assert_eq!(recovered.sessions[0].reason, "stopped");
    }

    #[test]
    fn sample_limit_splits_eligible_automatic_recording() {
        let folder = Fixture::new();
        let mut engine = folder.engine();
        engine.config.auto_record_all = true;
        engine.foreground(game("com.game", true), 0, 1000).unwrap();
        let active = engine.active.as_mut().unwrap();
        let id = active.session.summary.id.clone();
        active.session.samples = vec![Sample::default(); MAX_SAMPLES - 1];
        active.session.summary.sample_count = MAX_SAMPLES - 1;
        engine.accept(&id, sample(None), 2000).unwrap();
        assert!(engine.active.is_none());
        assert_eq!(engine.sessions[0].reason, "sample_limit");
        assert_eq!(engine.session(&id).unwrap().samples.len(), MAX_SAMPLES);
        engine
            .foreground(game("com.game", true), 4000, 5000)
            .unwrap();
        assert!(engine.active.is_some());
    }

    #[test]
    fn retention_delete_and_clear_preserve_active_recording() {
        let folder = Fixture::new();
        let mut engine = folder.engine();
        let mut oldest = String::new();
        for index in 0..MAX_SESSIONS + 1 {
            engine.arm("com.game", index as u64 * 4000).unwrap();
            engine
                .foreground(
                    game("com.game", false),
                    index as u64 * 4000,
                    1000 + index as u64,
                )
                .unwrap();
            if index == 0 {
                oldest = engine.active.as_ref().unwrap().session.summary.id.clone();
            }
            engine.stop(index as u64 * 4000 + 2000).unwrap();
        }
        assert_eq!(engine.sessions.len(), MAX_SESSIONS);
        assert!(!folder.0.join(format!("{oldest}.json")).exists());
        let id = engine.sessions[0].id.clone();
        engine.delete(&id).unwrap();
        assert!(engine.session(&id).is_err());
        engine.arm("com.other", 200_000).unwrap();
        engine
            .foreground(game("com.other", false), 200_000, 300_000)
            .unwrap();
        engine.clear("com.game").unwrap();
        assert!(engine.sessions.is_empty());
        assert!(engine.active.is_some());
        engine.stop(202_000).unwrap();
        assert_eq!(engine.sessions.len(), 1);
        engine.clear("").unwrap();
        assert!(folder.engine().sessions.is_empty());
    }

    #[test]
    fn storage_failure_does_not_discard_active_recording() {
        let folder = Fixture::new();
        let mut engine = folder.engine();
        engine.arm("com.game", 0).unwrap();
        engine.foreground(game("com.game", false), 0, 1000).unwrap();
        let id = engine.active.as_ref().unwrap().session.summary.id.clone();
        engine.accept(&id, sample(Some(60.0)), 2000).unwrap();
        fs::create_dir_all(folder.0.join("history.json")).unwrap();
        assert!(engine.stop(4000).is_err());
        assert_eq!(engine.active.as_ref().unwrap().session.samples.len(), 1);
        fs::remove_dir(folder.0.join("history.json")).unwrap();
        engine.sample_target(5000).unwrap();
        assert_eq!(engine.session(&id).unwrap().samples.len(), 1);
        assert!(engine.active.is_none());
    }

    #[test]
    fn config_round_trips_and_corrupt_files_are_not_overwritten() {
        let folder = Fixture::new();
        let config = Config {
            auto_record_all: true,
            ..Config::default()
        };
        write_json(&folder.0.join("config.json"), &config).unwrap();
        assert!(folder.engine().config.auto_record_all);
        fs::write(folder.0.join("config.json"), b"{invalid").unwrap();
        assert!(Engine::open(folder.0.clone()).is_err());
        assert_eq!(fs::read(folder.0.join("config.json")).unwrap(), b"{invalid");
        fs::remove_file(folder.0.join("config.json")).unwrap();
        fs::write(folder.0.join("active.json"), b"{invalid").unwrap();
        assert!(Engine::open(folder.0.clone()).is_err());
    }

    #[test]
    fn package_id_and_config_boundaries_reject_traversal_and_unknown_fields() {
        for bad in [
            "",
            "../com.game",
            "com..game",
            "com.game/thing",
            "com.game\n",
            "com.game;id",
            "2com.game",
        ] {
            assert!(!valid_package(bad), "{bad}");
        }
        for bad in [
            "",
            "../config",
            "active",
            "history",
            "--",
            "12/34",
            "12.json",
        ] {
            assert!(!valid_id(bad), "{bad}");
        }
        let mut config = Config::default();
        for index in 0..513 {
            config
                .games
                .insert(format!("com.game{index}"), Game::default());
        }
        assert!(validate_config(&config).is_err());
        assert!(serde_json::from_str::<Config>(r#"{"autoRecordAll":"true"}"#).is_err());
        assert!(serde_json::from_str::<Config>(r#"{"unknown":true}"#).is_err());
        assert!(
            serde_json::from_str::<Config>(r#"{"games":{"com.game":{"unknown":true}}}"#).is_err()
        );
        let folder = Fixture::new();
        let mut engine = folder.engine();
        assert!(engine.arm("../game", 0).is_err());
        assert!(engine.delete("../config").is_err());
        assert!(engine.clear("../game").is_err());
        assert!(
            engine
                .foreground(
                    Foreground {
                        package: "com.game".into(),
                        label: "bad\nlabel".into(),
                        game: true
                    },
                    0,
                    0
                )
                .is_err()
        );
    }
}
