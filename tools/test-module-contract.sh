#!/usr/bin/env bash
# Catch version drift and missing module parts before packaging.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

version="$(sed -n 's/^version=v//p' "$ROOT/module/module.prop")"
code="$(sed -n 's/^versionCode=//p' "$ROOT/module/module.prop")"
[ -n "$version" ] && [ -n "$code" ] || { echo "module.prop is incomplete" >&2; exit 1; }

pubspec="$(sed -n 's/^version: //p' "$ROOT/app/pubspec.yaml")"
[ "$pubspec" = "$version+$code" ] || {
    echo "version mismatch: module.prop $version/$code vs pubspec $pubspec" >&2
    exit 1
}

for file in customize.sh service.sh action.sh uninstall.sh module.prop; do
    [ -f "$ROOT/module/$file" ] || { echo "missing module/$file" >&2; exit 1; }
done
echo "MODULE_CONTRACT=PASS ($version / $code)"
