#!/usr/bin/env python3
"""Offline source-boundary and Universal 2 artifact checks. Does not launch either app."""
import hashlib
import plistlib
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from audit_scope import FONTS, SERVICES, FINDER, main_scope, helper_scope

ROOT = Path(__file__).resolve().parents[1]
CHECKS = 0
ARCHS = {"arm64", "x86_64"}
EXPECTED = {"com.apple.security." + key: True for key in
            ("app-sandbox", "files.bookmarks.app-scope", "files.user-selected.read-write", "device.camera")}
ART = {"MatrixFold.png","MatrixFoldSmall.png","MatrixLayers.png","MatrixLayersSmall.png","MatrixKnot.png","MatrixKnotSmall.png",
       "Planet.icns", "Planet.png", "PlanetStill.png", "newyear.png", "christmas.png", "aurora.png", "sakura.png",
       "onyx.png", "titanium.png", "jade.png", "pearl.png", "PrivacyInfo.xcprivacy"}
LANG = {"ru.lproj/ServicesMenu.strings", "en.lproj/ServicesMenu.strings"}


def run(*args):
    return subprocess.run([str(x) for x in args], capture_output=True, check=True)


def check(passed, title):
    global CHECKS
    if not passed:
        raise SystemExit("FAIL: " + title)
    print("OK  " + title)
    CHECKS += 1


def text(*args):
    return run(*args).stdout.decode()


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def privacy(path, helper):
    manifest = plistlib.loads(path.read_bytes())
    reasons = {e["NSPrivacyAccessedAPIType"]: set(e["NSPrivacyAccessedAPITypeReasons"])
               for e in manifest["NSPrivacyAccessedAPITypes"]}
    expected = {"NSPrivacyAccessedAPICategorySystemBootTime": {"35F9.1"},
                "NSPrivacyAccessedAPICategoryUserDefaults": {"CA92.1"}}
    if not helper:
        expected.update({"NSPrivacyAccessedAPICategoryFileTimestamp": {"3B52.1", "C617.1"},
                         "NSPrivacyAccessedAPICategoryDiskSpace": {"85F4.1"}})
    check(manifest["NSPrivacyTracking"] is False and not manifest["NSPrivacyTrackingDomains"]
          and not manifest["NSPrivacyCollectedDataTypes"] and reasons == expected
          and len(reasons) == len(manifest["NSPrivacyAccessedAPITypes"]),
          "Privacy manifest includes reviewed local API reasons and no declared tracking or collection")


def selection_services(entries, root):
    check(len(entries) == len(SERVICES | FINDER) and {e["NSUserData"] for e in entries} == SERVICES | FINDER,
          "Four text Services and three Finder review actions")
    names = {e["NSMenuItem"]["default"] for e in entries}
    check(len(names) == len(entries) and all(n.startswith("YSKlanet · ") for n in names),
          "No ambiguous service titles")
    for item in entries:
        name = item["NSMenuItem"]["default"]
        if item["NSUserData"] in FINDER:
            expected = {"NSMenuItem": {"default": name}, "NSMessage": "reviewSelection",
                        "NSPortName": "YSKlanet", "NSUserData": item["NSUserData"],
                        "NSSendTypes": ["public.file-url"],
                        "NSRequiredContext": {"NSApplicationIdentifier": "com.apple.finder"}, "NSTimeout": "6000"}
            check(item == expected, "Finder-only review with no return path · " + item["NSUserData"])
            continue
        expected = {"NSMenuItem": {"default": name}, "NSMessage": "transformSelection",
                    "NSPortName": "YSKlanet", "NSUserData": item["NSUserData"],
                    "NSSendTypes": ["public.utf8-plain-text"], "NSReturnTypes": ["public.utf8-plain-text"],
                    "NSRequiredContext": {"NSServiceCategory": "public.text"}, "NSTimeout": "6000"}
        check(item == expected, "Plain text input/output only · " + item["NSUserData"])
    for filename in sorted(LANG):
        table = plistlib.loads(run("/usr/bin/plutil", "-convert", "xml1", "-o", "-", root / filename).stdout)
        check(set(table) == names and all(table.values()), "Service localization · " + filename)


def metadata(folder, helper):
    info = plistlib.loads((folder / "Info.plist").read_bytes())
    executable = "OrbitWindows" if helper else "YSKlanet"
    identifier = "studio.ysk.planet.windows" if helper else "studio.ysk.edge"
    check(info["CFBundleIdentifier"] == identifier and info["CFBundleExecutable"] == executable
          and info["CFBundlePackageType"] == "APPL" and info["LSMinimumSystemVersion"] == "14.0"
          and info.get("LSUIElement", False) is (not helper),
          executable + " · bundle ID, minimum OS, activation and executable")
    check(not {"NSAppTransportSecurity", "CFBundleURLTypes", "CFBundleDocumentTypes", "NSAppleScriptEnabled",
               "LSEnvironment", "SMPrivilegedExecutables", "NSPrincipalClass", "NSExtension",
               "UTExportedTypeDeclarations", "UTImportedTypeDeclarations"}.intersection(info),
          "No document/URL handler, code environment, privileged service or transport exception")
    usage = {"NSAudioCaptureUsageDescription", "NSBluetoothAlwaysUsageDescription"} if helper else {"NSCameraUsageDescription"}
    check({key for key in info if key.endswith("UsageDescription")} == usage and all(info[k] for k in usage),
          "Explicit TCC purpose keys · " + ", ".join(sorted(usage)))
    if helper:
        check("NSServices" not in info, "No services in the unsandboxed companion")
    else:
        selection_services(info["NSServices"], folder / "Resources")
    return info


def trusted_report(report, team):
    lines = report.splitlines()
    return (re.fullmatch("[A-Z0-9]{10}", team) is not None
            and "TeamIdentifier=" + team in lines
            and "Authority=Apple Root CA" in lines
            and "Authority=Developer ID Certification Authority" in lines
            and any(line.startswith("Authority=Developer ID Application: ") and line.endswith(" ("+team+")") for line in lines)
            and any(line.startswith("Timestamp=") and len(line) > 10 for line in lines)
            and "Signature=adhoc" not in report)


def binary_checks(app, binary, helper, arch, team=None):
    tag = binary.name + " · " + arch + " · "
    ent = run("/usr/bin/codesign", "-d", "--arch", arch, "--entitlements", "-", "--xml", app)
    actual = plistlib.loads(ent.stdout) if ent.stdout else {}
    check(actual == ({} if helper else EXPECTED),
          tag + ("no entitlements, outside App Sandbox" if helper else "Sandbox, user selection, scoped bookmarks, camera only"))
    report = run("/usr/bin/codesign", "-dv", "--arch", arch, "--verbose=4", app).stderr.decode()
    check("runtime" in report and "sha256" in report, tag + "Hardened Runtime, SHA-256")
    if team is None:
        check("Signature=adhoc" in report, tag + "explicitly local ad hoc signature")
    else:
        check(trusted_report(report, team), tag + "Developer ID Application chain, team and timestamp")
    check("PIE" in text("/usr/bin/otool", "-arch", arch, "-hv", binary), tag + "PIE")
    libs = text("/usr/bin/otool", "-arch", arch, "-L", binary).splitlines()[1:]
    names = [line.strip().split(" (compatibility")[0] for line in libs if line.strip()]
    check(names and all(x.startswith(("/usr/lib/", "/System/Library/Frameworks/")) and "/../" not in x for x in names),
          f"{tag}{len(names)} Apple library references and no non-system library paths")
    cmds = text("/usr/bin/otool", "-arch", arch, "-l", binary)
    paths = re.findall(r"cmd LC_RPATH\s+cmdsize \d+\s+path (.*?) \(offset", cmds)
    check(set(paths) <= {"/usr/lib/swift"} and len(paths) == cmds.count("cmd LC_RPATH")
          and "cmd LC_DYLD_ENVIRONMENT" not in cmds, tag + "No writable rpaths or loader environment commands")
    symbols = set(text("/usr/bin/nm", "-arch", arch, "-uj", binary).splitlines())
    forbidden = {"_" + word for word in ("connect", "socket", "listen", "connectx", "accept", "recvfrom", "sendto",
                 "system", "execve", "execv", "fork", "popen", "posix_spawn", "posix_spawnp", "AuthorizationCreate",
                 "task_for_pid", "CGEventCreateKeyboardEvent", "SecItemCopyMatching", "SecItemAdd", "removexattr")}
    if not helper:
        forbidden |= {"_CGEventTapCreate", "_AXIsProcessTrusted", "_AXUIElementPerformAction",
                      "_IOHIDSetCFTypeParameter", "_AudioHardwareCreateProcessTap"}
    check(symbols and not symbols.intersection(forbidden), tag + "No direct imports from denied symbol list")


def bundle(app, helper, team=None, stapled=False):
    folder = app / "Contents"
    binary = folder / "MacOS" / ("OrbitWindows" if helper else "YSKlanet")
    resources = folder / "Resources"
    src = ROOT / ("Windows" if helper else "Resources")
    expected = {"Planet.icns", "PrivacyInfo.xcprivacy"} if helper else ART | LANG | {"Windows.sha256"}
    expected |= {"Fonts/" + name for name in FONTS}
    inventory = {binary, folder / "Info.plist", folder / "_CodeSignature/CodeResources"} | {resources / item for item in expected}
    if stapled:
        check(team is not None, "Stapling checks require a signed distribution candidate")
        ticket = folder / "CodeResources"
        if ticket.exists():
            check(ticket.is_file() and 0 < ticket.stat().st_size <= 1048576, "Bounded stapled ticket")
            inventory.add(ticket)
    directories = {d for file in inventory for d in file.parents if app in d.parents}
    check(app.is_dir() and not app.is_symlink() and binary.is_file(), "Local application · " + app.name)
    files = list(app.rglob("*"))
    check(not any(p.is_symlink() or p.stat().st_mode & 0o022 for p in [app, *files]),
          "No symlinks or group/world writable paths")
    check(set(files) == inventory | directories and all(p.is_dir() for p in directories)
          and all(p.is_file() and p.stat().st_nlink == 1 for p in inventory),
          f"Exact bundle inventory · {len(inventory)} regular single-link files")
    check({p for p in inventory if p.stat().st_mode & 0o111} == {binary}, "One executable, no additional payloads")
    run("/usr/bin/codesign", "--verify", "--strict", "--all-architectures", "--verbose=2", app)
    check(True, "Signature integrity for all architectures")
    check(set(text("/usr/bin/lipo", "-archs", binary).split()) == ARCHS, "Universal 2 · " + binary.name)
    check((folder / "Info.plist").read_bytes() == (src / "Info.plist").read_bytes(), "Info.plist byte-identical to source")
    info = metadata(folder, helper)
    for name in sorted(expected - {"Windows.sha256"}):
        origin = src if name == "PrivacyInfo.xcprivacy" else ROOT / "Resources"
        if digest(origin / name) != digest(resources / name):
            raise SystemExit("FAIL: changed resource · " + name)
    check(True, "Resources, fonts, licenses, privacy and optional localizations match source")
    privacy(resources / "PrivacyInfo.xcprivacy", helper)
    for arch in sorted(ARCHS):
        binary_checks(app, binary, helper, arch, team)
    raw = binary.read_bytes()
    check(not re.search(rb"/Users/[^/]+/",raw), "No embedded developer home path in " + binary.name)
    check(not any(t in raw for t in (b"EDGE_WEATHER_FRAMES", b"YSK_TOOLS_PREVIEW", b"CONTROL_PREVIEWS",
                                        b"YSK_AI_PREVIEW", b"YSK_INPUT_PREVIEW", b"YSK_EDGE_PREVIEW", b"YSK_AI_MOVIE",
                                        b"swap-test-", b"fixtureForScreenshots", b"YSK_SEVEN_PREVIEW", b"YSK_SEVEN_FAST",
                                        b"YSK_SEVEN_COMPARE", b"YSK_SEVEN_METRICS", b"fixture7.json")),
          "No preview exporter switches in release binary")
    print("Companion SHA256" if helper else "Executable SHA256", digest(binary))
    return info


def verify():
    if len(sys.argv) > 2:
        raise SystemExit("Usage: verify.py [--source | path/to/YSKlanet.app]")
    source_only = sys.argv[1:] == ["--source"]
    main_scope(check)
    helper_scope(check)
    check(plistlib.loads((ROOT / "Resources/Planet.entitlements").read_bytes()) == EXPECTED,
          "Four explicit main entitlements, no outbound or server network access, no audio input")
    check(all(digest(ROOT / "Resources/Fonts" / name) == expected for name,expected in FONTS.items()),
          "Six pinned typeface and license hashes")
    if source_only:
        print(f"PASS Source: {CHECKS} static checks. No binary assessment.")
        return
    app = Path(sys.argv[1]).absolute() if len(sys.argv) == 2 else ROOT / "Release/YSKlanet.app"
    companion = app.parent / "YSKlanet Windows.app"
    verify_pair(app, companion)
    print(f"PASS Release: {CHECKS} checks. Static heuristics and local integrity only.")
    print("Gatekeeper distribution assessment is a separate step. This script never overrides it.")


def verify_pair(app, companion, team=None, stapled=False):
    main = bundle(app, False, team, stapled)
    side = bundle(companion, True, team, stapled)
    check(all(main[k] == side[k] for k in ("CFBundleVersion","CFBundleShortVersionString"))
          and main["CFBundleShortVersionString"] == "7.1.1" and main["CFBundleVersion"] == "13",
          "Expected paired version 7.1.1 (13)")
    seal = app / "Contents/Resources/Windows.sha256"
    files = ["MacOS/OrbitWindows","Info.plist","_CodeSignature/CodeResources"]
    check(seal.read_bytes() == "".join(digest(companion / "Contents" / name)+"\n" for name in files).encode("ascii"),
          "Main receipt pins exact companion executable, metadata and code resource manifest")
    return main["CFBundleShortVersionString"]


if __name__ == "__main__":
    verify()
