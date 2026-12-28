"""Build against the local package and always remove the private test device."""
from contextlib import contextmanager
import json
import os
import subprocess


def run(*args, output=False):
    return subprocess.run(args, check=True, text=True, stdout=subprocess.PIPE if output else None).stdout


def simulator(tablet=False):
    family = "iPad" if tablet else "iPhone"
    records = json.loads(run("xcrun", "simctl", "list", "runtimes", "-j", output=True))
    for runtime in sorted(records["runtimes"], key=lambda r: tuple(map(int, r["version"].split("."))), reverse=True):
        if not (runtime["isAvailable"] and ".iOS-" in runtime["identifier"] and int(runtime["version"].split(".")[0]) >= 18):
            continue
        candidates = [d for d in runtime["supportedDeviceTypes"] if d["name"].startswith(family)]
        if candidates:
            preferred = "iPad Pro 11-inch" if tablet else "iPhone 17 Pro"
            device = next((d for d in candidates if d["name"].startswith(preferred)), candidates[0])
            return device["identifier"], runtime["identifier"]
    raise SystemExit(f"Install an iOS 18 or newer {family} simulator runtime.")


def build(folder, scheme):
    common = ("-project", folder/(scheme+".xcodeproj"), "-scheme", scheme,
              "-derivedDataPath", folder/"Build", "-jobs", "1", "-parallel-testing-enabled", "NO")
    run("xcodebuild", "build-for-testing", *common, "-destination", "generic/platform=iOS Simulator",
        "ARCHS="+os.uname().machine)
    return common


@contextmanager
def temporary_device(label, device, runtime):
    udid = run("xcrun", "simctl", "create", label, device, runtime, output=True).strip()
    print("Test simulator", udid, device, runtime, flush=True)
    try:
        run("xcrun", "simctl", "boot", udid)
        run("xcrun", "simctl", "bootstatus", udid)
        yield udid
    finally:
        subprocess.run(["xcrun", "simctl", "shutdown", udid])
        run("xcrun", "simctl", "delete", udid)
        print("Test simulator removed", udid, flush=True)
