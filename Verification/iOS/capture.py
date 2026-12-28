"""Capture the same SVG inputs and native control observations in a headless iPhone."""
import json
from pathlib import Path
import shutil
import tempfile
import zipfile
from .simulator import build, run, simulator, temporary_device


def build_capture(repo, folder, plan):
    scheme = "MobileCapture"
    shutil.copyfile(Path(__file__).with_name(scheme+".swift"), folder/(scheme+".swift"))
    for file in ("TiledSnapshot.swift", "EventSnapshot.swift"):
        shutil.copyfile(repo/"Verification"/file, folder/file)
    (folder/"plan.json").write_text(json.dumps(plan))
    spec = {
        "name": scheme,
        "packages": {"SwiftSVG": {"path": str(repo)}},
        "targets": {scheme: {
            "type": "bundle.unit-test", "platform": "iOS",
            "settings": {"base": {
                "GENERATE_INFOPLIST_FILE": "YES", "IPHONEOS_DEPLOYMENT_TARGET": "18.0",
                "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) PUBLIC_VIEW",
                "SWIFT_VERSION": "6.0", "TARGETED_DEVICE_FAMILY": "1",
                "PRODUCT_BUNDLE_IDENTIFIER": "local.swiftsvg.MobileCapture",
            }},
            "sources": [scheme+".swift", "TiledSnapshot.swift", "EventSnapshot.swift", {"path":"plan.json","buildPhase":"resources"}],
            "dependencies": [{"package": "SwiftSVG", "product": "SwiftSVG"}],
            "scheme": {"testTargets": [scheme]},
        }},
    }
    spec_file = folder / "project.json"
    spec_file.write_text(json.dumps(spec))
    run("xcodegen", "generate", "--spec", spec_file)
    return build(folder, scheme)


def capture(repo, out, plan):
    if not shutil.which("xcodegen"):
        raise ValueError("The iPhone capture needs XcodeGen.")
    device, runtime = simulator()
    with tempfile.TemporaryDirectory(prefix="SwiftSVG-Phone-", dir="/private/tmp") as tmp:
        folder = Path(tmp)
        common = build_capture(repo, folder, plan)
        result = folder / "Capture.xcresult"
        try:
            with temporary_device("SwiftSVG Offscreen Capture", device, runtime) as udid:
                run("xcodebuild", "test-without-building", *common, "-destination", "platform=iOS Simulator,id="+udid,
                    "-resultBundlePath", result)
        finally:
            if result.exists():
                shutil.move(result, out/result.name)
        attachments = folder/"attachments"
        run("xcrun", "xcresulttool", "export", "attachments", "--path", out/result.name, "--output-path", attachments)
        archives = [file for file in attachments.iterdir() if file.is_file() and zipfile.is_zipfile(file)]
        if len(archives) != 1:
            raise ValueError("Expected one capture archive, got "+str([file.name for file in attachments.iterdir()]))
        wanted = {f"{s['group']}/{s['name']}@{scale}x.png" for s in plan["shots"] for scale in [1,2]}
        wanted.update(f"positioned/{shot['name']}@{scale}x.png"
                      for batch in plan["batches"] for shot in batch for scale in [1, 2])
        wanted.update(f"events/{c['name']}-{i}@{scale}x.png"
                      for c in plan['events'] for i in range(len(c['steps'])) for scale in [1, 2])
        wanted.update(["actions.json", "events/events.json"])
        with zipfile.ZipFile(archives[0]) as archive:
            for item in archive.infolist():
                if item.is_dir() or "__MACOSX" in item.filename:
                    continue
                path = Path(item.filename)
                key = "actions.json" if path.name=="actions.json" else "/".join(path.parts[-2:])
                if key not in wanted or ".." in path.parts or path.is_absolute():
                    raise ValueError("Unexpected capture "+str(path))
                wanted.remove(key)
                (out/key).parent.mkdir(exist_ok=True)
                (out/key).write_bytes(archive.read(item))
        if wanted:
            raise ValueError(f"{len(wanted)} missing iPhone captures")
    return dict(device=device,runtime=runtime)
