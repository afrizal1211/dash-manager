#!/usr/bin/env python3
"""Verify automatic profile activation and release on a connected rooted device."""

import argparse
import json
import re
import subprocess
import time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--package", required=True, help="App with an enabled saved profile")
    args = parser.parse_args()
    if not re.fullmatch(r"[A-Za-z0-9_]+(?:\.[A-Za-z0-9_]+)+", args.package):
        parser.error("Invalid Android package name")

    def shell(command):
        return subprocess.run(
            ["adb", "-s", args.serial, "shell", command],
            check=True, capture_output=True, text=True, timeout=15,
        ).stdout.strip()

    def profiles():
        return shell("su -c 'cat /data/adb/dash-manager/app-profiles.json'")

    def settings():
        answer = shell(
            "su -c '/data/adb/modules/dash-manager/bin/dashd request GET settings'"
        )
        assert answer.startswith("OK "), answer
        return json.loads(answer[3:])

    saved = profiles()
    profile = json.loads(saved)["profiles"][args.package]
    assert profile.get("enabled", True), "Saved profile must be enabled"
    shell("input keyevent 3")
    time.sleep(1)
    baseline = settings()
    assert baseline["activeApp"] is None, "Home must not have an active profile"
    try:
        shell(f"monkey -p {args.package} -c android.intent.category.LAUNCHER 1")
        deadline = time.monotonic() + 12
        while True:
            state = settings()
            if state["activeApp"] == args.package:
                break
            assert time.monotonic() < deadline, f"Profile did not activate: {state}"
            time.sleep(0.5)
        # Game assistant panels often appear after the initial activity event.
        for _ in range(5):
            time.sleep(1)
            state = settings()
            assert state["activeApp"] == args.package, f"Profile was lost: {state}"
        print(f"PASS automatic activation remains active: {args.package}")
    finally:
        shell("input keyevent 3")
        time.sleep(1)
        restored = settings()
        assert restored["activeApp"] is None, "Profile was not released on Home"
        for key in ("owned", "applied"):
            assert restored[key] == baseline[key], f"Ownership was not restored: {key}"
        assert profiles() == saved, "Saved profiles changed during verification"
    print("PASS Home releases profile; saved profiles unchanged")


if __name__ == "__main__":
    main()
