#!/system/bin/sh

ui_print "***************************************"
ui_print "            Dash Manager"
ui_print "      KernelSU Next / Magisk"
ui_print "***************************************"

if [ "${KSU:-false}" = "true" ]; then
    ui_print "- Root manager: KernelSU Next ${KSU_VER:-unknown}"
elif [ -n "${MAGISK_VER_CODE:-}" ]; then
    ui_print "- Root manager: Magisk ${MAGISK_VER:-unknown}"
else
    abort "! Install from KernelSU Next Manager or the Magisk app"
fi

if [ "$BOOTMODE" != "true" ]; then
    abort "! Install from the root manager while Android is running"
fi

if [ "$ARCH" != "arm64" ]; then
    abort "! Dash Manager requires an arm64 device"
fi

DASH_PRODUCT="$(getprop ro.product.device)"
DASH_VENDOR="$(getprop ro.product.vendor.device)"
case "$DASH_PRODUCT $DASH_VENDOR" in
    *dash*) ;;
    *) abort "! Unsupported device: $DASH_PRODUCT / $DASH_VENDOR" ;;
esac

[ -f "$MODPATH/bin/dashd" ] || abort "! Missing Dash Manager daemon"
[ -f "$MODPATH/app/DashManager.apk" ] || abort "! Missing Dash Manager APK"
[ -x /system/bin/pm ] || abort "! Android package manager is unavailable"

set_perm "$MODPATH" 0 0 0755
set_perm "$MODPATH/bin" 0 0 0755
set_perm "$MODPATH/bin/dashd" 0 0 0755
set_perm "$MODPATH/app" 0 0 0755
set_perm "$MODPATH/app/DashManager.apk" 0 0 0644

ui_print "- Installing Dash Manager app"
# An existing install can carry a different signature (a debug-signed build).
# Replacing it is safe: per-app profiles live in /data/adb/dash-manager, not
# in the app's data directory.
if ! pm install -r "$MODPATH/app/DashManager.apk"; then
    ui_print "- Signature mismatch; replacing the existing install"
    pm uninstall com.afrizal1211.dashmanager >/dev/null 2>&1
    pm install "$MODPATH/app/DashManager.apk" || abort "! APK installation failed"
fi

DASH_STATE=/data/adb/dash-manager
umask 077
mkdir -p "$DASH_STATE"
chmod 0700 "$DASH_STATE" 2>/dev/null
# The package manager is the authority; the data directory only appears at
# the app's first launch.
DASH_UID="$(pm list packages -U 2>/dev/null | sed -n 's/^package:com.afrizal1211.dashmanager uid:\([0-9]*\)$/\1/p' | head -1)"
[ -n "$DASH_UID" ] || DASH_UID="$(stat -c %u /data/data/com.afrizal1211.dashmanager 2>/dev/null)"
if [ -n "$DASH_UID" ]; then
    printf '%s\n' "$DASH_UID" > "$DASH_STATE/app.uid"
    chmod 0600 "$DASH_STATE/app.uid" 2>/dev/null
else
    ui_print "! Could not resolve app UID; service.sh will retry after boot"
fi

# System Colors stores a secure setting as the app's own user, which needs
# WRITE_SECURE_SETTINGS. A signature permission cannot be declared, so it is
# granted here as root; without it the screen reports the denial.
if ! pm grant com.afrizal1211.dashmanager android.permission.WRITE_SECURE_SETTINGS 2>/dev/null; then
    ui_print "! Could not grant WRITE_SECURE_SETTINGS; System Colors will be read-only"
fi

ui_print "- Device: $DASH_PRODUCT"
ui_print "- Daemon installed: bin/dashd"
ui_print "- Enable the Dash Manager accessibility service for per-app profiles."
ui_print "- Reboot to start the daemon."
