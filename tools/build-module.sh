#!/usr/bin/env bash
# Assemble a KernelSU Next / Magisk module ZIP from the daemon ELF and APK.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="${DASH_BIN:-$ROOT/target/aarch64-linux-android/release/dashd}"
APK="${DASH_APK:-$ROOT/app/build/app/outputs/flutter-apk/app-release.apk}"
VERSION="$(sed -n 's/^version=v//p' "$ROOT/module/module.prop")"
OUT="${DASH_OUT:-$ROOT/out/Dash-Manager-${VERSION}-KernelSU-Next-Magisk.zip}"
STAGE="$ROOT/out/module-stage"

[ -f "$BIN" ] || { echo "missing daemon binary: $BIN" >&2; exit 1; }
[ -f "$APK" ] || { echo "missing APK: $APK" >&2; exit 1; }

if command -v file >/dev/null 2>&1; then
    grep -q 'ARM aarch64' < <(file "$BIN") || {
        echo "daemon binary is not arm64: $BIN" >&2
        exit 1
    }
fi
if command -v readelf >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
    python3 - "$BIN" <<'PY'
import subprocess, sys
out = subprocess.check_output(['readelf', '-lW', sys.argv[1]], text=True)
aligns = [int(line.split()[-1], 16) for line in out.splitlines()
          if line.strip().startswith('LOAD')]
if not aligns or min(aligns) < 16384:
    raise SystemExit(f'ELF LOAD alignment below 16 KB: {aligns}')
PY
fi

rm -rf "$STAGE" "$OUT" "$OUT.sha256"
mkdir -p "$STAGE/bin" "$STAGE/app"
cp "$ROOT/module/module.prop" "$ROOT/module/customize.sh" \
   "$ROOT/module/service.sh" "$ROOT/module/uninstall.sh" \
   "$ROOT/module/action.sh" "$ROOT/module/skip_mount" "$STAGE/"
cp "$BIN" "$STAGE/bin/dashd"
cp "$APK" "$STAGE/app/DashManager.apk"
chmod 0755 "$STAGE/bin/dashd" "$STAGE"/*.sh

mkdir -p "$(dirname "$OUT")"
(
    cd "$STAGE"
    # Store, do not deflate, so the ELF page alignment survives extraction.
    zip -q -0 -r "$OUT" .
)
unzip -t "$OUT" >/dev/null
if command -v zipalign >/dev/null 2>&1; then
    # -P takes page size in KB (16 = 16 KB pages).
    zipalign -P 16 -f 4 "$OUT" "$OUT.aligned"
    mv -f "$OUT.aligned" "$OUT"
    unzip -t "$OUT" >/dev/null
fi
# Record the bare file name so `sha256sum -c` works wherever it is downloaded.
(cd "$(dirname "$OUT")" && sha256sum "$(basename "$OUT")") > "$OUT.sha256"

echo "MODULE=$OUT"
cat "$OUT.sha256"
