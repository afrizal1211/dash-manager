//! Dash Manager's privileged daemon.
//!
//! The daemon is the only component that touches kernel and vendor nodes. The
//! Android app never runs as root: it reaches the daemon over a local socket
//! that the daemon checks against the installed app's UID.
//!
//! This crate is written for the Dash (Xiaomi Dash / MT6991) device tree.

pub mod charging;
pub mod cpu;
pub mod dash;
pub mod diagnostics;
pub mod display;
pub mod display_studio;
pub mod fps;
pub mod gaming;
pub mod gpu;
pub mod lock;
pub mod memory;
pub mod node;
pub mod per_app;
pub mod presentation;
pub mod protocol;
pub mod resolution;
pub mod service;
pub mod state;
pub mod store;
pub mod system_colors;
pub mod telemetry;
pub mod thermal_guard;
pub mod touch;
pub mod touch_resampler;
pub mod ufs;
pub mod zram;

// The vendor HAL bridge links `libbinder_ndk`, which only Android ships.
#[cfg(target_os = "android")]
pub mod vendor_binder;
#[cfg(not(target_os = "android"))]
#[path = "vendor_binder_stub.rs"]
pub mod vendor_binder;
