//! The vendor HALs on a build host.
//!
//! There is no binder and no Xiaomi service on a desktop, so every vendor
//! route reports itself as unavailable. The real bridge lives in
//! `vendor_binder.rs` and is compiled only for Android; this stub keeps the
//! rest of the daemon buildable and testable off-device.

/// The touch HAL is never reachable on the host.
pub fn touch_available() -> bool {
    false
}

/// The display HAL is never reachable on the host.
pub fn display_available() -> bool {
    false
}

/// Nothing is sent to a touch HAL on the host.
pub fn set_touch_mode(_display_id: i32, _mode: i32, _value: i32) -> bool {
    false
}

/// Nothing is sent to a display HAL on the host.
pub fn set_display_feature(_case_id: i32, _mode_id: i32, _cookie: i32) -> bool {
    false
}
