//! What the Dash device exposes, in one place.
//!
//! Every node path and policy number lives here so the rest of the daemon
//! never hard-codes hardware. The values are for the Dash board:
//! MediaTek MT6991 with a Mali Immortalis-G925.

use std::path::PathBuf;

/// CPU frequency policies published by the Dash kernel.
pub const CPU_POLICIES: [i32; 3] = [0, 4, 7];

/// Every CPU core the kernel can hotplug. Core 0 has no `online` node.
pub const CPU_CORES: [i32; 7] = [1, 2, 3, 4, 5, 6, 7];

/// The UFS logical units whose I/O scheduler is shared.
pub const UFS_BLOCK_DEVICES: [&str; 3] = ["sda", "sdb", "sdc"];

/// Which cores belong to each cpufreq policy. Core 0 is always online, so
/// policy0 survives any hotplug; policy4 and policy7 do not.
pub const CPU_POLICY_MEMBERS: [(i32, [i32; 4]); 3] =
    [(0, [0, 1, 2, 3]), (4, [4, 5, 6, -1]), (7, [7, -1, -1, -1])];

/// Whether keeping only `cores` online leaves every cpufreq policy with at
/// least one online core. A policy with no online core loses its cpufreq
/// directory, which would break every later read and restore.
pub fn keeps_every_policy_online(cores: &[i32]) -> bool {
    CPU_POLICY_MEMBERS.iter().all(|(_, members)| {
        members
            .iter()
            .any(|core| *core >= 0 && (cores.contains(core) || *core == 0))
    })
}

/// The UFS controller's devfreq node (ufshci@16810000).
pub const UFS_ROOT: &str = "/sys/class/devfreq/16810000.ufshci";

/// The DVFsrc memory controller.
pub const MEMORY_ROOT: &str = "/sys/class/devfreq/mtk-dvfsrc-devfreq";

/// The Mali GPU devfreq directory.
pub const GPU_ROOT: &str = "/sys/class/devfreq/48000000.mali";

/// The GPU working OPP ladder, fastest first. The GED nodes below carry an
/// index into it.
pub const GPU_OPP_LADDER: &str = "/proc/gpufreqv2/gpu_working_opp_table";

/// GED residency table; its starred row is the selected physical OPP in MHz.
pub const GPU_OPP_LOGS: &str = "/sys/kernel/ged/hal/opp_logs";

/// GED floor index, written for a GPU minimum.
pub const GPU_GED_BOOST: &str = "/sys/kernel/ged/hal/custom_boost_gpu_freq";

/// GED ceiling index, written for a GPU maximum.
pub const GPU_GED_UPBOUND: &str = "/sys/kernel/ged/hal/custom_upbound_gpu_freq";

/// MediaTek FPSGO frame scheduler switch.
pub const FPSGO_ENABLE: &str = "/sys/kernel/fpsgo/common/fpsgo_enable";

/// FPSGO's per-layer frame rate table, read-only.
pub const FPSGO_STATUS: &str = "/sys/kernel/fpsgo/fstb/fpsgo_status";

/// FPSGO's per-process load list, read-only.
pub const FPSGO_MINITOP: &str = "/sys/kernel/fpsgo/minitop/list";

/// GED GPU loading (`busy idle`), read-only.
pub const GPU_UTILIZATION: &str = "/sys/kernel/ged/hal/gpu_utilization";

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

/// The hotplug switch for one CPU core.
pub fn cpu_online_path(core: i32) -> PathBuf {
    PathBuf::from(format!("/sys/devices/system/cpu/cpu{core}/online"))
}

/// The I/O scheduler node for one UFS logical unit.
pub fn ufs_scheduler_path(device: &str) -> PathBuf {
    PathBuf::from(format!("/sys/block/{device}/queue/scheduler"))
}

/// The touch report-rate node. It takes hertz and reads back
/// `report_rate: <hz>`.
///
/// The node is owned by `system`, so the daemon reads it only when it may:
/// an unreadable node is answered as unknown, never as a crash.
pub const TOUCH_REPORT_RATE: &str = "/proc/xm_htc_report_rate";

/// The touch-boost switch, the only touch node the kernel publishes here.
pub const TOUCH_BOOST_ENABLE: &str = "/proc/touch_boost/enable";

/// The native panel mode, used before any override is set.
pub const NATIVE_WIDTH: i64 = 1280;
pub const NATIVE_HEIGHT: i64 = 2772;
pub const NATIVE_DENSITY: i64 = 520;

/// Android's window manager command, the only writer of an override.
pub const WM_COMMAND: &str = "/system/bin/cmd";

/// ZRAM statistics: original, compressed and used bytes.
pub fn zram_mm_stat_path() -> PathBuf {
    PathBuf::from(format!("{ZRAM}/mm_stat"))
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
        assert_eq!(
            cpu_online_path(7),
            PathBuf::from("/sys/devices/system/cpu/cpu7/online")
        );
        assert_eq!(
            ufs_scheduler_path("sda"),
            PathBuf::from("/sys/block/sda/queue/scheduler")
        );
        assert!(!CPU_CORES.contains(&0));
        assert_eq!(CPU_CORES.len(), 7);
    }

    #[test]
    fn hotplug_keeps_one_core_per_policy_online() {
        assert!(keeps_every_policy_online(&[1, 4, 7]));
        assert!(keeps_every_policy_online(&[1, 2, 3, 5, 7]));
        // policy4 would have no online core.
        assert!(!keeps_every_policy_online(&[1, 2, 3, 7]));
        // policy7 would have no online core.
        assert!(!keeps_every_policy_online(&[1, 4, 5, 6]));
    }
}
