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

set_perm "$MODPATH" 0 0 0755
set_perm "$MODPATH/bin" 0 0 0755
set_perm "$MODPATH/bin/dashd" 0 0 0755

ui_print "- Device: $DASH_PRODUCT"
ui_print "- Daemon installed: bin/dashd"
ui_print "- Install the Dash Manager app, open it once, then reboot."
