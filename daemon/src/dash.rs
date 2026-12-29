//! What the Dash device exposes, in one place.
//!
//! Every node path and policy number lives here so the rest of the daemon
//! never hard-codes hardware. The values are for the Dash board:
//! MediaTek MT6991 with a Mali Immortalis-G925.

use std::path::PathBuf;

/// CPU frequency policies published by the Dash kernel.
pub const CPU_POLICIES: [i32; 3] = [0, 4, 7];

/// The UFS controller's devfreq node (ufshci@16810000).
pub const UFS_ROOT: &str = "/sys/class/devfreq/16810000.ufshci";

/// The DVFsrc memory controller.
pub const MEMORY_ROOT: &str = "/sys/class/devfreq/mtk-dvfsrc-devfreq";

/// The Mali GPU devfreq directory.
pub const GPU_ROOT: &str = "/sys/class/devfreq/48000000.mali";

/// The GPU working OPP ladder, fastest first. The GED nodes below carry an
/// index into it.
pub const GPU_OPP_LADDER: &str = "/proc/gpufreqv2/gpu_working_opp_table";

/// GED floor index, written for a GPU minimum.
pub const GPU_GED_BOOST: &str = "/sys/kernel/ged/hal/custom_boost_gpu_freq";

/// GED ceiling index, written for a GPU maximum.
pub const GPU_GED_UPBOUND: &str = "/sys/kernel/ged/hal/custom_upbound_gpu_freq";

/// MediaTek FPSGO frame scheduler switch.
pub const FPSGO_ENABLE: &str = "/sys/kernel/fpsgo/common/fpsgo_enable";

/// Kernel swap aggressiveness.
pub const SWAPPINESS: &str = "/proc/sys/vm/swappiness";

/// ZRAM block device.
pub const ZRAM: &str = "/sys/block/zram0";

/// Backlight nodes, in the order Dash exposes them.
pub const BACKLIGHT_NODES: [&str; 3] = [
    "/sys/class/leds/lcd-backlight/brightness",
    "/sys/class/backlight/lcd-backlight/actual_brightness",
    "/sys/class/backlight/lcd-backlight/brightness",
];

/// The Android system brightness setting, the same value the stock slider
/// writes. Game Space and per-app profiles both go through it.
pub const BRIGHTNESS_SETTING: &str = "screen_brightness";

/// MediaTek PowerHAL CPU frequency request. `-1 -1` releases a policy.
pub const POWERHAL_CPU_FREQ: &str = "/proc/powerhal_cpu_ctrl/perfserv_freq";

/// Xiaomi thermal CPU limits. `cpuN -1` releases a policy.
pub const THERMAL_CPU_LIMITS: &str = "/sys/devices/virtual/thermal/thermal_message/cpu_limits";

/// cpufreq policy directory for one cluster.
pub fn policy_dir(policy: i32) -> PathBuf {
    PathBuf::from(format!("/sys/devices/system/cpu/cpufreq/policy{policy}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn policy_dirs_name_the_dash_clusters() {
        assert_eq!(
            policy_dir(0),
            PathBuf::from("/sys/devices/system/cpu/cpufreq/policy0")
        );
        assert_eq!(
            policy_dir(7),
            PathBuf::from("/sys/devices/system/cpu/cpufreq/policy7")
        );
        assert_eq!(CPU_POLICIES, [0, 4, 7]);
    }
}
