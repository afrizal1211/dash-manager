//! The touch input device on Dash.
//!
//! Dash's touch frames come from `/dev/input/event*` (event4,
//! `NVTCapacitiveTouchScreen`). The daemon opens the device directly as root;
//! when that fails it falls back to duplicating the touch feature service's
//! descriptor through `pidfd_open`/`pidfd_getfd`.

use super::{
    ABS_MT_POSITION_X, ABS_MT_POSITION_Y, ATTACHMENT_PATH, EV_SYN, INJECTED_FRAMES, InputEvent,
    LAST_ERROR, MARKER_CODES, PHYSICAL_FRAMES, READY_HZ, SLOTS, SYN_REPORT, Slot, TARGET_HZ,
    Tracker, apply_frame, build_frame, frame_is_injected, marker_axis, parse_events,
};
use std::fs::{File, OpenOptions};
use std::io::Read;
use std::mem::size_of;
use std::os::fd::{AsRawFd, FromRawFd, RawFd};
use std::os::raw::{c_int, c_long};
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::Ordering;

const O_NONBLOCK: i32 = 0x800;
const O_CLOEXEC: i32 = 0x80000;
const CLOCK_MONOTONIC: i32 = 1;
const TIMER_ABSTIME: i32 = 1;
const PRIO_PROCESS: i32 = 0;
const SYS_PIDFD_OPEN: c_long = 434;
const SYS_PIDFD_GETFD: c_long = 438;
const EVIOCSCLOCKID: c_long = 0x4004_45a0;

const TOUCH_SERVICE: &str = "vendor.xiaomi.hw.touchfeature-service";

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct TimeSpec {
    sec: i64,
    nsec: i64,
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct InputAbsInfo {
    value: i32,
    minimum: i32,
    maximum: i32,
    fuzz: i32,
    flat: i32,
    resolution: i32,
}

unsafe extern "C" {
    fn syscall(number: c_long, ...) -> c_long;
    fn clock_gettime(clock_id: c_int, time: *mut TimeSpec) -> c_int;
    fn clock_nanosleep(
        clock_id: c_int,
        flags: c_int,
        request: *const TimeSpec,
        remain: *mut TimeSpec,
    ) -> c_int;
    fn ioctl(fd: c_int, request: c_long, ...) -> c_int;
    fn setpriority(which: c_int, who: u32, priority: c_int) -> c_int;
    fn close(fd: c_int) -> c_int;
}

fn monotonic_ns() -> i64 {
    let mut now = TimeSpec::default();
    // SAFETY: the kernel writes one timespec into the buffer we own.
    unsafe {
        clock_gettime(CLOCK_MONOTONIC, &mut now);
    }
    now.sec.saturating_mul(1_000_000_000) + now.nsec
}

fn sleep_until_ns(deadline: i64) {
    let request = TimeSpec {
        sec: deadline / 1_000_000_000,
        nsec: deadline % 1_000_000_000,
    };
    // SAFETY: a valid absolute CLOCK_MONOTONIC deadline, no remainder wanted.
    unsafe {
        clock_nanosleep(
            CLOCK_MONOTONIC,
            TIMER_ABSTIME,
            &request,
            std::ptr::null_mut(),
        );
    }
}

fn touch_service_pid() -> Option<u32> {
    let entries = std::fs::read_dir("/proc").ok()?;
    for entry in entries.flatten() {
        let Ok(pid) = entry.file_name().to_string_lossy().parse::<u32>() else {
            continue;
        };
        let Ok(cmdline) = std::fs::read(format!("/proc/{pid}/cmdline")) else {
            continue;
        };
        let name = cmdline.split(|byte| *byte == 0).next().unwrap_or_default();
        if name == TOUCH_SERVICE.as_bytes()
            || name.ends_with(format!("/{TOUCH_SERVICE}").as_bytes())
        {
            return Some(pid);
        }
    }
    None
}

fn ev_iocgabs(code: u16) -> c_long {
    // _IOR('E', 0x40 + code, struct input_absinfo)
    (0x8000_0000u32
        | ((size_of::<InputAbsInfo>() as u32) << 16)
        | (0x45u32 << 8)
        | (0x40u32 + code as u32)) as c_long
}

fn axis_info(fd: RawFd, code: u16) -> Option<InputAbsInfo> {
    let mut info = InputAbsInfo::default();
    // SAFETY: the kernel writes one input_absinfo into the buffer we own.
    let result = unsafe { ioctl(fd, ev_iocgabs(code), &mut info) };
    (result == 0).then_some(info)
}

fn has_axis(fd: RawFd, code: u16) -> bool {
    axis_info(fd, code).is_some_and(|info| info.maximum > info.minimum)
}

fn axis_range(fd: RawFd, code: u16) -> (i32, i32) {
    match axis_info(fd, code) {
        Some(info) if info.maximum > info.minimum => (info.minimum, info.maximum),
        _ if code == ABS_MT_POSITION_X => (0, 127_999),
        _ => (0, 277_199),
    }
}

fn marker_axis_of(fd: RawFd) -> Option<u16> {
    let present: Vec<u16> = MARKER_CODES
        .into_iter()
        .filter(|code| has_axis(fd, *code))
        .collect();
    marker_axis(&present)
}

fn is_multitouch_device(fd: RawFd) -> bool {
    has_axis(fd, ABS_MT_POSITION_X)
        && has_axis(fd, ABS_MT_POSITION_Y)
        && marker_axis_of(fd).is_some()
}

/// Duplicate the touch feature service's evdev descriptor.
fn service_output_handle(pid: u32) -> Result<(File, PathBuf), i32> {
    let entries = std::fs::read_dir(format!("/proc/{pid}/fd")).map_err(|_| -1)?;
    let mut candidates = Vec::new();
    for entry in entries.flatten() {
        let Ok(fd_number) = entry.file_name().to_string_lossy().parse::<i32>() else {
            continue;
        };
        let Ok(path) = std::fs::read_link(entry.path()) else {
            continue;
        };
        if path.to_string_lossy().starts_with("/dev/input/event") {
            candidates.push((fd_number, path));
        }
    }
    candidates.sort_by(|left, right| left.1.cmp(&right.1));

    // SAFETY: plain syscalls on this process and the root-owned service pid.
    let pidfd = unsafe { syscall(SYS_PIDFD_OPEN, pid as c_int, 0 as c_int) } as i32;
    if pidfd < 0 {
        return Err(-3);
    }
    for (target_fd, path) in candidates {
        // SAFETY: duplicates one descriptor out of the pidfd; the fd is ours.
        let duplicate = unsafe { syscall(SYS_PIDFD_GETFD, pidfd, target_fd, 0 as c_int) } as i32;
        if duplicate < 0 {
            continue;
        }
        // SAFETY: `pidfd_getfd` returned a fresh descriptor owned by us.
        let file = unsafe { File::from_raw_fd(duplicate) };
        if is_multitouch_device(file.as_raw_fd()) {
            // SAFETY: pidfd is open and no longer needed.
            unsafe {
                close(pidfd);
            }
            return Ok((file, path));
        }
    }
    // SAFETY: pidfd is open and no longer needed.
    unsafe {
        close(pidfd);
    }
    Err(-4)
}

/// Open the first multitouch input device directly.
fn direct_output_handle() -> Result<(File, PathBuf), i32> {
    let mut paths: Vec<PathBuf> = std::fs::read_dir("/dev/input")
        .map_err(|_| -10)?
        .flatten()
        .map(|entry| entry.path())
        .filter(|path| {
            path.file_name()
                .and_then(|name| name.to_str())
                .is_some_and(|name| name.starts_with("event"))
        })
        .collect();
    paths.sort();
    for path in paths {
        let Ok(file) = OpenOptions::new()
            .read(true)
            .write(true)
            .custom_flags(O_NONBLOCK | O_CLOEXEC)
            .open(&path)
        else {
            continue;
        };
        if is_multitouch_device(file.as_raw_fd()) {
            return Ok((file, path));
        }
    }
    Err(-11)
}

/// Returns the handle, its path, the route (1 the touch feature service, 2
/// the input device directly) and the service pid when the route is the
/// service.
fn output_handle() -> Result<(File, PathBuf, i32, Option<u32>), i32> {
    if let Ok((file, path)) = direct_output_handle() {
        return Ok((file, path, 2, None));
    }
    if let Some(pid) = touch_service_pid()
        && let Ok((file, path)) = service_output_handle(pid)
    {
        return Ok((file, path, 1, Some(pid)));
    }
    Err(-10)
}

/// Run until the target changes or the device goes away.
///
/// Error codes: -1 fd listing failed, -3 pidfd_open failed, -4 no multitouch
/// device in the service, -6 no input device, -7 the device hung up, -8 read
/// failed, -9 the touch service restarted, -10 no `/dev/input` device, -11 no
/// direct multitouch device, -12 device path vanished, -13 no marker axis.
pub fn run(initial_target: i32) -> Result<(), i32> {
    let (mut device, path, attachment, service_pid) = output_handle()?;
    let clock_id: c_int = CLOCK_MONOTONIC;
    // SAFETY: valid open fd and clock id; makes the kernel stamp every event
    // on the monotonic clock.
    unsafe {
        ioctl(device.as_raw_fd(), EVIOCSCLOCKID, &clock_id);
    }
    let x_range = axis_range(device.as_raw_fd(), ABS_MT_POSITION_X);
    let y_range = axis_range(device.as_raw_fd(), ABS_MT_POSITION_Y);
    let marker_code = marker_axis_of(device.as_raw_fd()).ok_or(-13)?;
    let marker_range = axis_range(device.as_raw_fd(), marker_code);
    // SAFETY: setpriority takes a pid of 0 for the calling thread.
    unsafe {
        setpriority(PRIO_PROCESS, 0, -10);
    }

    let mut slots = [Slot::default(); SLOTS];
    let mut frame: Vec<InputEvent> = Vec::with_capacity(128);
    let mut current_slot = 0usize;
    let mut tracker = Tracker::default();
    let mut last_source_frame = 0i64;
    let mut service_check = monotonic_ns() + 500_000_000;
    let mut read_buffer = [0u8; size_of::<InputEvent>() * 64];

    LAST_ERROR.store(0, Ordering::Release);
    ATTACHMENT_PATH.store(attachment, Ordering::Release);
    READY_HZ.store(initial_target, Ordering::Release);

    loop {
        let target = TARGET_HZ.load(Ordering::Acquire);
        if target == 0 || target != initial_target {
            return Ok(());
        }

        loop {
            let bytes = match device.read(&mut read_buffer) {
                Ok(0) => return Err(-7),
                Ok(bytes) => bytes,
                Err(error) if error.kind() == std::io::ErrorKind::WouldBlock => break,
                Err(error) if error.kind() == std::io::ErrorKind::Interrupted => continue,
                Err(_) => return Err(-8),
            };
            for event in parse_events(&read_buffer[..bytes]) {
                frame.push(event);
                if event.event_type != EV_SYN || event.code != SYN_REPORT {
                    continue;
                }
                if !frame_is_injected(&frame, marker_code) {
                    let frame_ns = monotonic_ns();
                    last_source_frame = frame_ns;
                    let active =
                        apply_frame(&mut slots, &frame, marker_code, frame_ns, &mut current_slot);
                    if active {
                        PHYSICAL_FRAMES.fetch_add(1, Ordering::AcqRel);
                    }
                    tracker.on_source_frame(active, frame_ns, target);
                }
                frame.clear();
            }
        }

        let now = monotonic_ns();
        // A screen-off transition or an interrupted gesture can omit the last
        // tracking-id release. Never keep synthesizing from stale coordinates
        // after the panel stopped reporting.
        tracker.expire(now, last_source_frame);

        while let Some((tick, behind)) = tracker.due_tick(now, target) {
            if behind
                && let Some(events) =
                    build_frame(&slots, tick, x_range, y_range, marker_code, marker_range)
            {
                // SAFETY: the events are a plain contiguous array.
                let bytes = unsafe {
                    std::slice::from_raw_parts(
                        events.as_ptr().cast::<u8>(),
                        size_of::<InputEvent>() * events.len(),
                    )
                };
                if std::io::Write::write_all(&mut device, bytes).is_ok() {
                    tracker.mark_injected();
                    INJECTED_FRAMES.fetch_add(1, Ordering::AcqRel);
                }
            }
        }

        if now >= service_check {
            if service_pid.is_some() && touch_service_pid() != service_pid {
                return Err(-9);
            }
            if !Path::new(&path).exists() {
                return Err(-12);
            }
            service_check = now + 500_000_000;
        }

        // Poll closely only while a finger is active so source frames and
        // 1 ms deadlines are not lost to wake latency; otherwise let the
        // kernel wake us on the next input event, with a short timeout so the
        // target is checked regularly.
        match tracker.due_tick_deadline() {
            Some(deadline) => sleep_until_ns(deadline.min(now + 250_000)),
            None => {
                let mut descriptor = PollFd {
                    fd: device.as_raw_fd(),
                    events: POLLIN,
                    revents: 0,
                };
                // SAFETY: one valid pollfd.
                unsafe {
                    poll(&mut descriptor, 1, 2);
                }
            }
        }
    }
}

const POLLIN: i16 = 0x001;

#[repr(C)]
struct PollFd {
    fd: RawFd,
    events: i16,
    revents: i16,
}

unsafe extern "C" {
    fn poll(fds: *mut PollFd, nfds: u64, timeout: c_int) -> c_int;
}
