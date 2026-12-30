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
pub mod display;
pub mod gpu;
pub mod lock;
pub mod memory;
pub mod node;
pub mod per_app;
pub mod protocol;
pub mod service;
pub mod store;
pub mod ufs;
