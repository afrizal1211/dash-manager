//! 1000 Hz touch output.
//!
//! The panel itself reports at 120 or 240 Hz. 1000 Hz works the way the
//! vendor stack does it: read the touch frames from `/dev/input/event*`,
//! interpolate each finger between two real samples and write the
//! interpolated frames back to the same input device, so Android sees a
//! steady 1 ms cadence. The panel is never asked for more than 240 Hz.
//!
//! The output frame ends with a temporary width value followed by the
//! original value, both before `SYN_REPORT`. Android only ever sees the
//! restored value, and the resampler recognises its own frames by that pair
//! so it never feeds on its own output.

use std::sync::OnceLock;
use std::sync::atomic::{AtomicI32, AtomicU64, Ordering};
use std::time::Duration;

/// The only target supported.
pub const OUTPUT_HZ: i32 = 1000;

/// The panel rate used while the 1000 Hz output is on.
pub const PANEL_HZ: i32 = 240;

/// How many touch slots are tracked.
pub const SLOTS: usize = 10;

static TARGET_HZ: AtomicI32 = AtomicI32::new(0);
static READY_HZ: AtomicI32 = AtomicI32::new(0);
static LAST_ERROR: AtomicI32 = AtomicI32::new(0);
static ATTACHMENT_PATH: AtomicI32 = AtomicI32::new(0);
static PHYSICAL_FRAMES: AtomicU64 = AtomicU64::new(0);
static INJECTED_FRAMES: AtomicU64 = AtomicU64::new(0);

/// One evdev event, the same layout the kernel uses.
#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct InputEvent {
    pub sec: i64,
    pub usec: i64,
    pub event_type: u16,
    pub code: u16,
    pub value: i32,
}

/// Event constants used by the resampler.
pub const EV_SYN: u16 = 0;
pub const EV_ABS: u16 = 3;
pub const SYN_REPORT: u16 = 0;
pub const ABS_MT_SLOT: u16 = 0x2f;
pub const ABS_MT_TOUCH_MAJOR: u16 = 0x30;
pub const ABS_MT_WIDTH_MAJOR: u16 = 0x32;
pub const ABS_MT_WIDTH_MINOR: u16 = 0x33;
pub const ABS_MT_POSITION_X: u16 = 0x35;
pub const ABS_MT_POSITION_Y: u16 = 0x36;
pub const ABS_MT_TRACKING_ID: u16 = 0x39;

/// The marker axes, in the order they are tried.
pub const MARKER_CODES: [u16; 3] = [ABS_MT_WIDTH_MINOR, ABS_MT_WIDTH_MAJOR, ABS_MT_TOUCH_MAJOR];

/// One tracked finger.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Slot {
    pub active: bool,
    pub x: i32,
    pub y: i32,
    pub previous_x: i32,
    pub previous_y: i32,
    pub marker: i32,
    pub point_ns: i64,
    pub previous_ns: i64,
}

/// Where a finger is at an arbitrary moment, between its last two samples.
///
/// Returns `None` when no slot is active or when no slot moves at this
/// moment. Each pair is `(slot index, x, y)`.
pub fn interpolate(slots: &[Slot; SLOTS], now_ns: i64) -> Option<Vec<(usize, i32, i32)>> {
    let mut active = Vec::new();
    for (index, slot) in slots.iter().enumerate() {
        if !slot.active {
            continue;
        }
        let (x, y) = interpolated_position(slot, now_ns);
        active.push((index, x, y));
    }
    if active.is_empty() {
        None
    } else {
        Some(active)
    }
}

/// Linear extrapolation of one finger from its last two samples.
///
/// The step is capped at one source interval, so a finger that stopped
/// moving is never projected further than the panel's own grid, and a gap
/// longer than 50 ms is treated as a stale sample.
pub fn interpolated_position(slot: &Slot, now_ns: i64) -> (i32, i32) {
    let source_delta = slot.point_ns - slot.previous_ns;
    let future_delta = now_ns - slot.point_ns;
    if source_delta > 0 && source_delta < 50_000_000 && future_delta > 0 {
        let step = future_delta.min(source_delta);
        let x = slot.x as i64 + (slot.x as i64 - slot.previous_x as i64) * step / source_delta;
        let y = slot.y as i64 + (slot.y as i64 - slot.previous_y as i64) * step / source_delta;
        return (x as i32, y as i32);
    }
    (slot.x, slot.y)
}

/// Whether a frame is already one of ours.
///
/// Our frames end with the marker axis written twice with two different
/// values before `SYN_REPORT`.
pub fn frame_is_injected(events: &[InputEvent], marker_code: u16) -> bool {
    let mut payload = events
        .iter()
        .rev()
        .skip_while(|event| event.event_type == EV_SYN && event.code == SYN_REPORT);
    let Some(last) = payload.next() else {
        return false;
    };
    let Some(previous) = payload.next() else {
        return false;
    };
    last.event_type == EV_ABS
        && last.code == marker_code
        && previous.event_type == EV_ABS
        && previous.code == marker_code
        && last.value != previous.value
}

/// Build one interpolated frame for `slots` at `now_ns`.
///
/// Returns `None` when nothing is active or nothing moved since the last real
/// sample. The last two events are the marker pair the frame
/// recognition looks for.
pub fn build_frame(
    slots: &[Slot; SLOTS],
    now_ns: i64,
    x_range: (i32, i32),
    y_range: (i32, i32),
    marker_code: u16,
    marker_range: (i32, i32),
) -> Option<Vec<InputEvent>> {
    let active = interpolate(slots, now_ns)?;
    let mut events = Vec::with_capacity(SLOTS * 3 + 4);
    let mut push = |event_type: u16, code: u16, value: i32| {
        events.push(InputEvent {
            event_type,
            code,
            value,
            ..InputEvent::default()
        });
    };
    let mut changed = false;
    let mut final_slot = 0usize;
    for (index, x, y) in active {
        let slot = &slots[index];
        let x = x.clamp(x_range.0, x_range.1);
        let y = y.clamp(y_range.0, y_range.1);
        // A frame that repeats the last real sample adds nothing.
        changed |= x != slot.x || y != slot.y;
        push(EV_ABS, ABS_MT_SLOT, index as i32);
        push(EV_ABS, ABS_MT_POSITION_X, x);
        push(EV_ABS, ABS_MT_POSITION_Y, y);
        final_slot = index;
    }
    if !changed {
        return None;
    }
    push(EV_ABS, ABS_MT_SLOT, final_slot as i32);
    let original = slots[final_slot]
        .marker
        .clamp(marker_range.0, marker_range.1);
    let temporary = if original < marker_range.1 {
        original + 1
    } else {
        original - 1
    };
    push(EV_ABS, marker_code, temporary);
    push(EV_ABS, marker_code, original);
    push(EV_SYN, SYN_REPORT, 0);
    Some(events)
}

/// Pick the first marker axis the device publishes.
pub fn marker_axis(axes: &[u16]) -> Option<u16> {
    MARKER_CODES.into_iter().find(|code| axes.contains(code))
}

/// The target for one tick of a session.
///
/// Ticks are laid out from the session start on the exact 1 ms grid so
/// rounding never accumulates.
pub fn tick_time(session_start_ns: i64, ideal_count: u64, target_hz: i32) -> i64 {
    session_start_ns + ((ideal_count - 1) * 1_000_000_000u64 / target_hz.max(1) as u64) as i64
}

/// Whether a session with no real frame for this long is stale.
pub const STALE_NS: i64 = 40_000_000;

/// Parse raw evdev bytes into events.
pub fn parse_events(bytes: &[u8]) -> Vec<InputEvent> {
    let size = std::mem::size_of::<InputEvent>();
    bytes
        .chunks_exact(size)
        .map(|chunk| unsafe { std::ptr::read_unaligned(chunk.as_ptr().cast::<InputEvent>()) })
        .collect()
}

/// Turn one real frame into the slot state.
///
/// Returns whether at least one finger is active. `position_changed` reports
/// which slots moved so their sample times advance.
pub fn apply_frame(
    slots: &mut [Slot; SLOTS],
    frame: &[InputEvent],
    marker_code: u16,
    frame_ns: i64,
    current_slot: &mut usize,
) -> bool {
    let mut parsed_slot = *current_slot;
    let mut position_changed = [false; SLOTS];
    for item in frame {
        if item.event_type != EV_ABS {
            continue;
        }
        match item.code {
            ABS_MT_SLOT if (0..SLOTS as i32).contains(&item.value) => {
                parsed_slot = item.value as usize;
            }
            ABS_MT_TRACKING_ID => {
                slots[parsed_slot].active = item.value >= 0;
            }
            ABS_MT_POSITION_X if slots[parsed_slot].x != item.value => {
                slots[parsed_slot].previous_x = slots[parsed_slot].x;
                slots[parsed_slot].x = item.value;
                position_changed[parsed_slot] = true;
            }
            ABS_MT_POSITION_Y if slots[parsed_slot].y != item.value => {
                slots[parsed_slot].previous_y = slots[parsed_slot].y;
                slots[parsed_slot].y = item.value;
                position_changed[parsed_slot] = true;
            }
            code if code == marker_code => {
                slots[parsed_slot].marker = item.value;
            }
            _ => {}
        }
    }
    *current_slot = parsed_slot;
    for (index, slot) in slots.iter_mut().enumerate() {
        if position_changed[index] {
            slot.previous_ns = slot.point_ns;
            slot.point_ns = frame_ns;
        }
    }
    slots.iter().any(|slot| slot.active)
}

/// What one real frame does to the session.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Session {
    pub active: bool,
    pub session_start_ns: i64,
    pub ideal_count: u64,
    pub actual_count: u64,
    pub next_tick_ns: i64,
}

/// A tracking session of 1 ms output ticks.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Tracker {
    pub session: Option<Session>,
}

impl Tracker {
    /// Feed a real frame; `active` and `frame_ns` come from the parsed slots.
    pub fn on_source_frame(&mut self, active: bool, frame_ns: i64, target_hz: i32) {
        match (&mut self.session, active) {
            (None, true) => self.start(frame_ns, target_hz),
            (Some(session), true) => {
                session.actual_count += 1;
            }
            (Some(_), false) => self.session = None,
            (None, false) => {}
        }
    }

    fn start(&mut self, frame_ns: i64, target_hz: i32) {
        let ideal_count = 2;
        self.session = Some(Session {
            active: true,
            session_start_ns: frame_ns,
            ideal_count,
            actual_count: 1,
            next_tick_ns: tick_time(frame_ns, ideal_count, target_hz),
        });
    }

    /// Drop a session whose panel stopped reporting.
    pub fn expire(&mut self, now_ns: i64, last_source_ns: i64) {
        if self.session.is_some() && now_ns.saturating_sub(last_source_ns) > STALE_NS {
            self.session = None;
        }
    }

    /// The next tick, once `now_ns` has reached it, plus whether output is
    /// behind the target at that tick.
    pub fn due_tick(&mut self, now_ns: i64, target_hz: i32) -> Option<(i64, bool)> {
        let session = self.session.as_mut()?;
        if now_ns < session.next_tick_ns {
            return None;
        }
        let tick = session.next_tick_ns;
        let behind = session.actual_count < session.ideal_count;
        session.ideal_count += 1;
        session.next_tick_ns = tick_time(session.session_start_ns, session.ideal_count, target_hz);
        Some((tick, behind))
    }

    /// When the next tick is due, if a session is running.
    pub fn due_tick_deadline(&self) -> Option<i64> {
        self.session.map(|session| session.next_tick_ns)
    }

    pub fn mark_injected(&mut self) {
        if let Some(session) = self.session.as_mut() {
            session.actual_count += 1;
        }
    }
}

/// Read the target in hertz; 0 is off.
pub fn target_hz() -> i32 {
    TARGET_HZ.load(Ordering::Acquire)
}

/// The target the worker has attached for; 0 when not running.
pub fn ready_hz() -> i32 {
    READY_HZ.load(Ordering::Acquire)
}

/// The last attach failure code; 0 when the last attach worked.
pub fn last_error() -> i32 {
    LAST_ERROR.load(Ordering::Acquire)
}

/// The route the input handle was opened through: 0 none, 1 the touch
/// feature service, 2 the input device directly.
pub fn attachment_path() -> i32 {
    ATTACHMENT_PATH.load(Ordering::Acquire)
}

/// Real frames fed into the resampler.
pub fn physical_frames() -> u64 {
    PHYSICAL_FRAMES.load(Ordering::Acquire)
}

/// Frames the resampler wrote.
pub fn injected_frames() -> u64 {
    INJECTED_FRAMES.load(Ordering::Acquire)
}

/// Check a requested target.
pub fn validate_target(target: i32) -> Result<(), String> {
    if target == 0 || target == OUTPUT_HZ {
        Ok(())
    } else {
        Err(format!("unsupported Dash resampling target {target}"))
    }
}

/// Turn the output on or off.
pub fn set_target_hz(target: i32) -> Result<(), String> {
    validate_target(target)?;
    start_background();
    if target != 0
        && TARGET_HZ.load(Ordering::Acquire) == target
        && READY_HZ.load(Ordering::Acquire) == target
    {
        return Ok(());
    }
    TARGET_HZ.store(target, Ordering::Release);
    if target == 0 {
        for _ in 0..50 {
            if READY_HZ.load(Ordering::Acquire) == 0 {
                return Ok(());
            }
            std::thread::sleep(Duration::from_millis(5));
        }
        return Ok(());
    }
    for _ in 0..200 {
        if READY_HZ.load(Ordering::Acquire) == target {
            return Ok(());
        }
        if TARGET_HZ.load(Ordering::Acquire) != target {
            return Err(format!(
                "Dash touch resampler did not attach (code {})",
                LAST_ERROR.load(Ordering::Acquire)
            ));
        }
        std::thread::sleep(Duration::from_millis(5));
    }
    Err(format!(
        "Dash touch resampler did not attach (code {})",
        LAST_ERROR.load(Ordering::Acquire)
    ))
}

/// Start the background worker once. Safe to call from several places.
pub fn start_background() {
    static START: OnceLock<()> = OnceLock::new();
    START.get_or_init(|| {
        std::thread::spawn(worker);
    });
}

fn worker() {
    loop {
        let target = TARGET_HZ.load(Ordering::Acquire);
        if target == 0 {
            READY_HZ.store(0, Ordering::Release);
            ATTACHMENT_PATH.store(0, Ordering::Release);
            std::thread::sleep(Duration::from_millis(25));
            continue;
        }
        let result = run(target);
        READY_HZ.store(0, Ordering::Release);
        if let Err(code) = result {
            LAST_ERROR.store(code, Ordering::Release);
        }
        std::thread::sleep(Duration::from_millis(100));
    }
}

#[cfg(target_os = "android")]
mod device;
#[cfg(target_os = "android")]
use device::run;
#[cfg(not(target_os = "android"))]
fn run(_target: i32) -> Result<(), i32> {
    Err(-100)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_off_and_1000_are_valid_targets() {
        assert!(validate_target(0).is_ok());
        assert!(validate_target(1000).is_ok());
        assert_eq!(
            validate_target(480).unwrap_err(),
            "unsupported Dash resampling target 480"
        );
        assert_eq!(
            validate_target(240).unwrap_err(),
            "unsupported Dash resampling target 240"
        );
    }

    #[test]
    fn interpolation_never_overshoots_one_source_interval() {
        // Moving 100 px over a 40 ms interval (40 px per tick? 100/40000us).
        let slot = Slot {
            active: true,
            x: 100,
            y: 50,
            previous_x: 0,
            previous_y: 0,
            point_ns: 40_000_000,
            previous_ns: 0,
            ..Slot::default()
        };
        // Halfway between the samples.
        assert_eq!(interpolated_position(&slot, 60_000_000), (150, 75));
        // Past the sample: held at one full interval, never further.
        assert_eq!(interpolated_position(&slot, 200_000_000), (200, 100));
        // Before the sample: the raw value.
        assert_eq!(interpolated_position(&slot, 10_000_000), (100, 50));
        // A gap of 50 ms or more is stale: no projection.
        let stale = Slot {
            point_ns: 50_000_000,
            ..slot
        };
        assert_eq!(interpolated_position(&stale, 60_000_000), (100, 50));
    }

    #[test]
    fn a_stationary_finger_produces_no_frame() {
        let mut slots = [Slot::default(); SLOTS];
        slots[0] = Slot {
            active: true,
            x: 500,
            y: 600,
            previous_x: 500,
            previous_y: 600,
            point_ns: 10_000_000,
            ..Slot::default()
        };
        assert_eq!(
            build_frame(
                &slots,
                15_000_000,
                (0, 127999),
                (0, 277199),
                ABS_MT_WIDTH_MINOR,
                (0, 255)
            ),
            None
        );
    }

    #[test]
    fn a_frame_ends_with_the_marker_pair_and_is_recognised() {
        let mut slots = [Slot::default(); SLOTS];
        slots[0] = Slot {
            active: true,
            x: 100,
            y: 200,
            previous_x: 0,
            previous_y: 0,
            marker: 10,
            point_ns: 10_000_000,
            previous_ns: 0,
        };
        let frame = build_frame(
            &slots,
            15_000_000,
            (0, 127999),
            (0, 277199),
            ABS_MT_WIDTH_MINOR,
            (0, 255),
        )
        .unwrap();
        let tail = &frame[frame.len() - 3..];
        assert_eq!(tail[0].event_type, EV_ABS);
        assert_eq!(tail[0].code, ABS_MT_WIDTH_MINOR);
        assert_eq!(tail[0].value, 11);
        assert_eq!(tail[1].code, ABS_MT_WIDTH_MINOR);
        assert_eq!(tail[1].value, 10);
        assert_eq!(tail[2].event_type, EV_SYN);
        assert_eq!(tail[2].code, SYN_REPORT);
        assert!(frame_is_injected(&frame, ABS_MT_WIDTH_MINOR));
        // The real frame the marker came from is not ours.
        assert!(!frame_is_injected(
            &[
                InputEvent {
                    event_type: EV_ABS,
                    code: ABS_MT_POSITION_X,
                    value: 100,
                    ..InputEvent::default()
                },
                InputEvent {
                    event_type: EV_ABS,
                    code: ABS_MT_WIDTH_MINOR,
                    value: 10,
                    ..InputEvent::default()
                },
                InputEvent {
                    event_type: EV_SYN,
                    code: SYN_REPORT,
                    value: 0,
                    ..InputEvent::default()
                },
            ],
            ABS_MT_WIDTH_MINOR
        ));
    }

    #[test]
    fn the_marker_falls_back_to_the_next_available_axis() {
        assert_eq!(
            marker_axis(&[ABS_MT_TOUCH_MAJOR, ABS_MT_WIDTH_MINOR]),
            Some(ABS_MT_WIDTH_MINOR)
        );
        assert_eq!(
            marker_axis(&[ABS_MT_TOUCH_MAJOR, ABS_MT_WIDTH_MAJOR]),
            Some(ABS_MT_WIDTH_MAJOR)
        );
        assert_eq!(marker_axis(&[ABS_MT_TOUCH_MAJOR]), Some(ABS_MT_TOUCH_MAJOR));
        assert_eq!(marker_axis(&[ABS_MT_POSITION_X]), None);
    }

    #[test]
    fn ticks_lie_on_an_exact_1ms_grid() {
        assert_eq!(tick_time(1_000_000_000, 2, 1000), 1_001_000_000);
        assert_eq!(tick_time(1_000_000_000, 3, 1000), 1_002_000_000);
        assert_eq!(tick_time(1_000_000_000, 1001, 1000), 2_000_000_000);
    }

    #[test]
    fn a_session_starts_on_the_first_finger_and_expires_when_stale() {
        let mut tracker = Tracker::default();
        tracker.on_source_frame(false, 1_000_000_000, 1000);
        assert!(tracker.session.is_none());
        tracker.on_source_frame(true, 1_000_000_000, 1000);
        let session = tracker.session.unwrap();
        assert_eq!(session.actual_count, 1);
        assert_eq!(session.ideal_count, 2);
        assert_eq!(session.next_tick_ns, 1_001_000_000);
        assert!(tracker.due_tick(1_000_500_000, 1000).is_none());
        assert_eq!(
            tracker.due_tick(1_001_000_000, 1000),
            Some((1_001_000_000, true))
        );
        assert_eq!(tracker.session.unwrap().ideal_count, 3);
        assert_eq!(tracker.session.unwrap().next_tick_ns, 1_002_000_000);
        // No interpolation was written, so the next tick is still behind.
        assert_eq!(
            tracker.due_tick(1_002_000_000, 1000),
            Some((1_002_000_000, true))
        );
        tracker.mark_injected();
        tracker.mark_injected();
        // Two real samples caught up: at this tick output is on target.
        tracker.session.as_mut().unwrap().actual_count = 4;
        assert_eq!(
            tracker.due_tick(1_003_000_000, 1000),
            Some((1_003_000_000, false))
        );
        // No real frame for more than 40 ms: the session ends.
        tracker.expire(1_041_000_001, 1_000_000_000);
        assert!(tracker.session.is_none());
        // A fresh finger restarts the grid from its own timestamp.
        tracker.on_source_frame(true, 2_000_000_000, 1000);
        assert_eq!(tracker.session.unwrap().next_tick_ns, 2_001_000_000);
    }

    #[test]
    fn a_real_frame_updates_slot_position_and_sample_time() {
        let mut slots = [Slot::default(); SLOTS];
        let mut current = 0usize;
        let frame = [
            InputEvent {
                event_type: EV_ABS,
                code: ABS_MT_SLOT,
                value: 1,
                ..InputEvent::default()
            },
            InputEvent {
                event_type: EV_ABS,
                code: ABS_MT_TRACKING_ID,
                value: 7,
                ..InputEvent::default()
            },
            InputEvent {
                event_type: EV_ABS,
                code: ABS_MT_POSITION_X,
                value: 300,
                ..InputEvent::default()
            },
            InputEvent {
                event_type: EV_ABS,
                code: ABS_MT_POSITION_Y,
                value: 400,
                ..InputEvent::default()
            },
            InputEvent {
                event_type: EV_ABS,
                code: ABS_MT_WIDTH_MINOR,
                value: 12,
                ..InputEvent::default()
            },
        ];
        assert!(apply_frame(
            &mut slots,
            &frame,
            ABS_MT_WIDTH_MINOR,
            5_000_000,
            &mut current
        ));
        assert_eq!(current, 1);
        let slot = slots[1];
        assert!(slot.active);
        assert_eq!((slot.x, slot.y), (300, 400));
        assert_eq!(slot.point_ns, 5_000_000);
        assert_eq!(slot.marker, 12);
        // Releasing the finger deactivates the slot.
        let release = [InputEvent {
            event_type: EV_ABS,
            code: ABS_MT_TRACKING_ID,
            value: -1,
            ..InputEvent::default()
        }];
        assert!(!apply_frame(
            &mut slots,
            &release,
            ABS_MT_WIDTH_MINOR,
            6_000_000,
            &mut current
        ));
    }

    #[test]
    fn raw_bytes_parse_into_events() {
        let events = [
            InputEvent {
                sec: 1,
                usec: 2,
                event_type: EV_ABS,
                code: ABS_MT_POSITION_X,
                value: 42,
            },
            InputEvent {
                event_type: EV_SYN,
                code: SYN_REPORT,
                value: 0,
                ..InputEvent::default()
            },
        ];
        let bytes = unsafe {
            std::slice::from_raw_parts(events.as_ptr().cast::<u8>(), std::mem::size_of_val(&events))
        };
        assert_eq!(parse_events(bytes), events);
    }
}
