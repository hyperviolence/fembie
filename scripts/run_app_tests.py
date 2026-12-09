#!/usr/bin/env python3
"""Run app unit tests on an owned simulator, independent of default devices."""

import json
from pathlib import Path
import re
import subprocess
import sys
import uuid


PROJECT_ARGUMENTS = ["-project", "fembie.xcodeproj", "-scheme", "fembie"]
ROOT = Path(__file__).resolve().parent.parent
BOOT_TIMEOUT_SECONDS = 600
TEST_TIMEOUT_SECONDS = 900


def version_number(value):
    """Compare numeric OS versions without treating 26.10 as older than 26.5."""
    if not isinstance(value, str) or not re.fullmatch(r"\d+(?:\.\d+){0,2}", value):
        raise ValueError(f"Invalid OS version: {value!r}")
    parts = tuple(int(part) for part in value.split("."))
    return parts + (0,) * (3 - len(parts))


def app_deployment_target(settings):
    """Use the app target's resolved build setting, rather than a duplicated minimum."""
    if not isinstance(settings, list) or any(not isinstance(entry, dict) for entry in settings):
        raise ValueError("Xcode build settings must be a list of target objects.")
    targets = [entry for entry in settings if entry.get("target") == "fembie"]
    if len(targets) != 1:
        raise ValueError("Expected exactly one fembie app target in Xcode build settings.")
    build_settings = targets[0].get("buildSettings")
    if not isinstance(build_settings, dict):
        raise ValueError("The fembie target must contain a buildSettings object.")
    minimum = build_settings["IPHONEOS_DEPLOYMENT_TARGET"]
    version_number(minimum)
    return minimum


def runtime_inventory(value):
    """Reject malformed simctl inventory before logging or selecting from it."""
    if not isinstance(value, dict) or not isinstance(value.get("runtimes"), list):
        raise ValueError("simctl inventory must contain a runtimes list.")
    for runtime in value["runtimes"]:
        if not isinstance(runtime, dict):
            raise ValueError("Each simctl runtime must be an object.")
        devices = runtime.get("supportedDeviceTypes", [])
        if not isinstance(devices, list) or any(not isinstance(device, dict) for device in devices):
            raise ValueError("Runtime supportedDeviceTypes must be a list of device objects.")
    return value["runtimes"]


def select_simulator(runtimes, minimum, sdk):
    """Select an installed iOS runtime and an iPhone type that it supports."""
    lower, upper = version_number(minimum), version_number(sdk)
    candidates = []
    for runtime in runtimes:
        if runtime.get("platform") != "iOS" or runtime.get("isAvailable") is not True:
            continue
        version = version_number(runtime["version"])
        phones = [device for device in runtime.get("supportedDeviceTypes", [])
                  if device.get("productFamily") == "iPhone" and device.get("identifier")]
        if lower <= version <= upper and phones and runtime.get("identifier"):
            candidates.append((version, runtime["identifier"], runtime, phones[0]))
    if not candidates:
        raise RuntimeError(
            f"No available iPhone simulator runtime between app minimum iOS {minimum} "
            f"and selected SDK {sdk}. Install a compatible runtime in Xcode Components."
        )
    _, _, runtime, phone = max(candidates, key=lambda candidate: candidate[:2])
    return runtime, phone


def capture(arguments):
    return subprocess.run(arguments, cwd=ROOT, check=True, text=True,
                          stdout=subprocess.PIPE, timeout=120).stdout.strip()


def run_tests():
    sdk = capture(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"])
    settings = json.loads(capture([
        "xcodebuild", *PROJECT_ARGUMENTS, "-destination", "generic/platform=iOS Simulator",
        "-showBuildSettings", "-json",
    ]))
    minimum = app_deployment_target(settings)
    inventory = json.loads(capture(["xcrun", "simctl", "list", "runtimes", "--json"]))
    runtimes = runtime_inventory(inventory)
    print(f"App deployment minimum: iOS {minimum}; selected simulator SDK: {sdk}", flush=True)
    print("Installed runtime inventory:", flush=True)
    for runtime in runtimes:
        phone_count = sum(device.get("productFamily") == "iPhone"
                          for device in runtime.get("supportedDeviceTypes", []))
        print(f"  {runtime.get('name')} ({runtime.get('identifier')}): "
              f"version={runtime.get('version')}, available={runtime.get('isAvailable')}, "
              f"supported iPhone types={phone_count}",
              flush=True)
    runtime, phone = select_simulator(runtimes, minimum, sdk)
    print(f"Creating {phone['name']} on {runtime['name']} ({runtime['identifier']})", flush=True)
    simulator_id = capture([
        "xcrun", "simctl", "create", f"fembie-ci-{uuid.uuid4()}",
        phone["identifier"], runtime["identifier"],
    ])
    # Never send an unvalidated command result to a destructive cleanup operation.
    if not re.fullmatch(r"[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}", simulator_id):
        raise RuntimeError(
            f"simctl create returned an invalid device UUID: {simulator_id!r}. "
            "Automatic cleanup is unsafe without a valid owned UUID; inspect fembie-ci devices."
        )
    try:
        subprocess.run(["xcrun", "simctl", "bootstatus", simulator_id, "-b"],
                       cwd=ROOT, check=True, timeout=BOOT_TIMEOUT_SECONDS)
        print(f"Testing on owned iPhone simulator {simulator_id}", flush=True)
        subprocess.run([
            "xcodebuild", "test", *PROJECT_ARGUMENTS,
            "-destination", f"platform=iOS Simulator,id={simulator_id}",
            "-only-testing:fembieTests", "CODE_SIGNING_ALLOWED=NO",
        ], cwd=ROOT, check=True, timeout=TEST_TIMEOUT_SECONDS)
    finally:
        failed = sys.exc_info()[0] is not None
        # shutdown can report failure when Xcode has already stopped the device.
        cleanup_errors = []
        for action in ("shutdown", "delete"):
            try:
                subprocess.run(["xcrun", "simctl", action, simulator_id],
                               cwd=ROOT, check=action == "delete", timeout=30)
            except (subprocess.SubprocessError, OSError) as error:
                cleanup_errors.append(error)
                print(f"::warning::Simulator {action} failed for owned device {simulator_id}: {error}",
                      file=sys.stderr, flush=True)
        if cleanup_errors and not failed:
            raise cleanup_errors[0]


def main():
    try:
        run_tests()
    except (ValueError, KeyError, RuntimeError, subprocess.SubprocessError, OSError) as error:
        print(f"::error::{error}", file=sys.stderr, flush=True)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
