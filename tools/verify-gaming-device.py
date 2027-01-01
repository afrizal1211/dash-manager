#!/usr/bin/env python3
"""Exercise real gaming recording on an authorized rooted Android device.

Launches the supplied installed games, temporarily enables their recording
preferences, and restores the original configuration in finally. Recorded
sessions remain available for visual inspection. Never edits tuning profiles.
"""

import argparse
import copy
import json
import re
import shlex
import subprocess
import time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--package", required=True, action="append")
    parser.add_argument("--seconds", type=int, default=10)
    args = parser.parse_args()
    if not 6 <= args.seconds <= 120:
        parser.error("--seconds must be 6..120")
    if not all(re.fullmatch(r"[A-Za-z0-9_]+(?:\.[A-Za-z0-9_]+)+", p)
               for p in args.package):
        parser.error("invalid package")
    base = ["adb", "-s", args.serial]
    binary = "/data/adb/modules/dash-manager/bin/dashd"

    def adb(*command):
        return subprocess.check_output(base + list(command), text=True, timeout=25).strip()

    def root(command):
        return adb("shell", shlex.join(["su", "-c", command]))

    def request(verb, target):
        raw = root(binary + " request " + verb + " " + shlex.quote(target))
        if not raw.startswith("OK "):
            raise RuntimeError(raw)
        return json.loads(raw[3:])

    def save(config):
        return request("SET", "gaming.config " + json.dumps(config, separators=(",", ":")))

    def until(predicate, description, timeout=20):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            state = request("GET", "gaming")
            if state.get("error"):
                raise RuntimeError(state["error"])
            if predicate(state):
                return state
            time.sleep(0.5)
        raise AssertionError(description)

    original = request("GET", "gaming")
    assert original.get("active") is None, "Stop the existing recording first"
    assert not original.get("armed"), "Cancel the existing armed recording first"
    assert not original.get("error"), original.get("error")
    before = request("GET", "settings")
    assert before["activeApp"] is None and not before["owned"], "Start from Home"
    profile_hash = root("sha256sum /data/adb/dash-manager/app-profiles.json").split()[0]
    config = copy.deepcopy(original["config"])
    config["autoOverlay"] = False
    config["autoRecordAll"] = False
    results = []
    try:
        for package in args.package:
            config["games"][package] = {
                "label": "", "overlay": False, "record": True,
            }
        save(config)
        for index, package in enumerate(args.package):
            adb("shell", "monkey", "-p", package, "-c",
                "android.intent.category.LAUNCHER", "1")
            state = until(
                lambda s: (s.get("active") or {}).get("package") == package,
                "Automatic recording did not start for " + package,
            )
            session_id = state["active"]["id"]
            time.sleep(args.seconds)
            if index == 0:
                request("ACTION", "gaming.stop")
                time.sleep(3)
                assert request("GET", "gaming")["active"] is None, (
                    "Automatic recording restarted after Stop"
                )
            adb("shell", "input", "keyevent", "KEYCODE_HOME")
            state = until(lambda s: s.get("active") is None, "Recording did not stop on Home")
            session = request("GET", "gaming.session " + session_id)
            assert session["package"] == package
            assert session["source"] == "fpsgo_scheduler"
            assert session["durationMs"] >= args.seconds * 1000
            assert session["sampleCount"] == len(session["samples"]) >= 2
            assert session["fpsCount"] == sum(s.get("fps") is not None for s in session["samples"])
            assert session["reason"] == ("stopped" if index == 0 else "left_game")
            for sample in session["samples"]:
                assert 0 <= sample["tMs"] <= session["durationMs"]
                assert sample.get("fps") is None or 0 <= sample["fps"] <= 1000
            results.append({key: session[key] for key in [
                "id", "package", "durationMs", "reason", "sampleCount",
                "fpsCount", "avgFps", "minFps", "maxFps",
            ]})
    finally:
        try:
            request("ACTION", "gaming.stop")
            adb("shell", "input", "keyevent", "KEYCODE_HOME")
        finally:
            save(original["config"])
    time.sleep(2)
    assert request("GET", "gaming")["config"] == original["config"]
    after = request("GET", "settings")
    assert after["activeApp"] == before["activeApp"]
    assert after["owned"] == before["owned"]
    assert after["applied"] == before["applied"]
    assert root("sha256sum /data/adb/dash-manager/app-profiles.json").split()[0] == profile_hash
    print(json.dumps({"sessions": results, "preferencesRestored": True,
                      "profileUnchanged": True, "ownershipUnchanged": True}, indent=2))


if __name__ == "__main__":
    main()
