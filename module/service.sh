#!/system/bin/sh

MODDIR=${0%/*}
DASH_ROOT=/data/adb/dash-manager
DASH_DAEMON="$MODDIR/bin/dashd"
DASH_LOG="$DASH_ROOT/backend.log"
DASH_LOG_OLD="$DASH_ROOT/backend.log.1"
DASH_UID_FILE="$DASH_ROOT/app.uid"
DASH_PACKAGE=com.afrizal1211.dashmanager

until [ "$(getprop sys.boot_completed)" = "1" ]; do
    sleep 1
done
sleep 5

umask 077
mkdir -p "$DASH_ROOT"
chmod 0700 "$DASH_ROOT" 2>/dev/null

if [ -f "$DASH_LOG" ]; then
    mv -f "$DASH_LOG" "$DASH_LOG_OLD" 2>/dev/null
fi

# The daemon refuses every peer but this UID (and root).
# The package manager is the authority: reinstalling the APK can assign a new
# UID, so a cached app.uid must never win over it. The data directory is only
# created at the app's first launch, so it is a fallback, not the source.
DASH_UID="$(pm list packages -U 2>/dev/null | sed -n "s/^package:$DASH_PACKAGE uid:\([0-9]*\)$/\1/p" | head -1)"
if [ -z "$DASH_UID" ]; then
    DASH_UID="$(stat -c %u "/data/data/$DASH_PACKAGE" 2>/dev/null)"
fi
if [ -z "$DASH_UID" ]; then
    DASH_UID="$(cat "$DASH_UID_FILE" 2>/dev/null)"
fi
if [ -z "$DASH_UID" ]; then
    echo "dashd: $DASH_PACKAGE is not installed; the socket stays closed" >> "$DASH_LOG"
    exit 1
fi
printf '%s\n' "$DASH_UID" > "$DASH_UID_FILE"
chmod 0600 "$DASH_UID_FILE" 2>/dev/null

if [ ! -x "$DASH_DAEMON" ]; then
    echo "dashd: missing $DASH_DAEMON" >> "$DASH_LOG"
    exit 1
fi

nohup "$DASH_DAEMON" >> "$DASH_LOG" 2>&1 &
