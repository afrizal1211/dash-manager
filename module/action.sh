#!/system/bin/sh
# KernelSU / Magisk action: restart the daemon.
MODDIR=${0%/*}
DASH_ROOT=/data/adb/dash-manager

pid="$(pidof dashd 2>/dev/null)"
if [ -n "$pid" ]; then
    kill "$pid" 2>/dev/null
    sleep 1
fi
rm -f "$DASH_ROOT/dashd.lock"

echo "- Restarting Dash Manager daemon"
sh "$MODDIR/service.sh"
