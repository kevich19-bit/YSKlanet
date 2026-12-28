#!/usr/bin/env python3
"""Build a public macOS ZIP only after signing, Apple notarization and two Gatekeeper checks.
Default mode checks local inputs. --rehearse is offline. Only --submit contacts Apple.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "Tools"))
import verify
from compare import files

MAIN = "YSKlanet.app"
HELPER = "YSKlanet Windows.app"
RELEASE = ROOT / "Release"
ORIGINALS = (MAIN, HELPER)
DITTO = "/usr/bin/ditto"
CODESIGN = "/usr/bin/codesign"
XCRUN = "/usr/bin/xcrun"


def require(predicate, message):
    if not predicate:
        raise ValueError(message)


def tool(*command, limit=120):
    # No shell, user-provided executable or inherited Python search path.
    env = {"PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": str(Path.home()), "LC_ALL": "C"}
    result = subprocess.run(list(map(str, command)), stdin=subprocess.DEVNULL, capture_output=True,
                            timeout=limit, env=env, check=False)
    require(result.returncode == 0, "Failed " + Path(command[0]).name +
            ((" " + command[1]) if command[0] == XCRUN else "") + ". No release produced.")
    return result.stdout


def credentials(args):
    require(bool(re.fullmatch(r"[A-Fa-f0-9]{40}", args.identity or "")), "Use the exact identity fingerprint.")
    require(bool(re.fullmatch(r"[A-Z0-9]{10}", args.team or "")), "Use a ten-character team ID.")
    require(bool(re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9._-]{0,62}", args.profile or "")),
            "Use an existing Keychain profile name, never a password.")


def identities(text):
    pattern = r'^\s*\d+\)\s+([0-9a-fA-F]{40})\s+"Developer ID Application: [^\n"]+ \(([A-Z0-9]{10})\)"\s*$'
    return re.findall(pattern, text, flags=re.MULTILINE)


def identity_matches(text, identity, team):
    return any(key.lower() == identity.lower() and group == team for key, group in identities(text))


def preflight():
    # Report availability only. Keep the identity names, team IDs and fingerprints out of the log.
    listing = tool("/usr/bin/security", "find-identity", "-v", "-p", "codesigning").decode()
    for name in ("stapler", "notarytool"):
        tool(XCRUN, "--find", name)
    count = len(set(identities(listing)))
    print("Found stapler and notarytool. Valid Developer ID Application identities:", count)
    require(count > 0, "Developer ID Application not available. No submission or public build.")
    return listing


def private_parent(path):
    item = path.lstat()
    require(stat.S_ISDIR(item.st_mode) and path == path.resolve() and item.st_uid == os.getuid()
            and not item.st_mode & 0o022, "Choose a local working directory you own.")


def stage(work):
    folder = work / "YSKlanet"
    folder.mkdir(mode=0o700)
    for name in ORIGINALS:
        tool(DITTO, RELEASE / name, folder / name)
    verify.verify_pair(folder / MAIN, folder / HELPER)
    require(files(folder) == files(RELEASE), "Staged pair changed.")
    return folder


def seal(folder):
    pins = ("MacOS/OrbitWindows", "Info.plist", "_CodeSignature/CodeResources")
    return "".join(verify.digest(folder / HELPER / "Contents" / name) + "\n" for name in pins).encode("ascii")


def sign(folder, args, *, rehearsal=False):
    root = folder / MAIN
    other = folder / HELPER
    if rehearsal:
        require(args is None, "Rehearsal does not use signing credentials.")
        identity, team, timestamp = "-", None, "--timestamp=none"
    else:
        credentials(args)
        identity, team, timestamp = args.identity, args.team, "--timestamp"
    common = [CODESIGN, "--force", "--options", "runtime", timestamp, "--sign", identity]
    tool(*common, other)
    verify.bundle(other, True, team=team)
    # Re-signing the companion changes both its executable and its resource seal.
    receipt = root / "Contents" / "Resources" / "Windows.sha256"
    require(receipt.is_file() and not receipt.is_symlink() and receipt.stat().st_nlink == 1, "Invalid companion receipt.")
    receipt.write_bytes(seal(folder))
    tool(*common, "--entitlements", ROOT / "Resources" / "Planet.entitlements", root)
    verify.verify_pair(root, other, team)


def archive(folder, target):
    require(not target.exists() and not target.is_symlink(), "Archive already exists.")
    tool(DITTO, "-c", "-k", "--keepParent", "--norsrc", folder, target)
    expected = {(folder.name + "/" + name.as_posix()) for name in files(folder)}
    with zipfile.ZipFile(target) as z:
        names = z.namelist()
        require(z.testzip() is None and len(set(names)) == len(names), "ZIP integrity failed.")
        require({n for n in names if not n.endswith("/")} == expected, "Unexpected ZIP entry.")
        for row in z.infolist():
            require(not stat.S_ISLNK(row.external_attr >> 16) and not row.filename.startswith(("/", "\\"))
                    and "\\" not in row.filename and ".." not in row.filename.split("/"), "Invalid ZIP path.")


def assess(folder, team):
    verify.verify_pair(folder / MAIN, folder / HELPER, team, stapled=True)
    for name in ORIGINALS:
        app = folder / name
        tool(XCRUN, "stapler", "validate", app)
        tool("/usr/bin/syspolicy_check", "distribution", app)
        tool("/usr/sbin/spctl", "--assess", "--type", "execute", "--verbose=4", app)


def roundtrip(folder, path, team=None):
    target = path.parent / "Restored"
    target.mkdir(mode=0o700)
    tool(DITTO, "-x", "-k", path, target)
    require({x.name for x in target.iterdir()} == {folder.name}, "Unexpected expanded objects.")
    pair = target / folder.name
    require({x.name for x in pair.iterdir()} == set(ORIGINALS), "Unexpected expanded application.")
    if team:
        assess(pair, team)
    else:
        verify.verify_pair(pair / MAIN, pair / HELPER)
    require(files(folder) == files(pair), "Round-trip changed the app files, signatures or permissions.")


def notarize(folder, work, args):
    source = work / "submission.zip"
    archive(folder, source)
    result = json.loads(tool(XCRUN, "notarytool", "submit", source, "--keychain-profile", args.profile,
                             "--wait", "--output-format", "json", limit=3600))
    require(isinstance(result, dict) and result.get("status") == "Accepted", "Apple did not accept the upload.")
    for name in (HELPER, MAIN):
        tool(XCRUN, "stapler", "staple", folder / name)
    assess(folder, args.team)


def publish_local(path, version):
    # Publish means copy just the checked ZIP to a new local directory. No remote upload.
    directory = RELEASE / ("Notarized-" + version)
    require(not directory.exists() and not directory.is_symlink(), "A public candidate already exists.")
    directory.mkdir(mode=0o700)
    private_parent(directory)
    dest = directory / path.name
    with path.open("rb") as src, dest.open("xb") as target:
        shutil.copyfileobj(src, target)
        target.flush()
        os.fsync(target.fileno())
    require(verify.digest(dest) == verify.digest(path), "Output copy mismatch.")
    with (directory / "SHA256SUMS").open("x", encoding="ascii") as output:
        output.write(verify.digest(dest) + "  " + dest.name + "\n")
    print("Validated local candidate:", dest.name)
    print("Test the actual download on a separate clean Mac before announcing it.")


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check-signing", action="store_true", help="Check local signing tools and identities only.")
    mode.add_argument("--rehearse", action="store_true", help="Re-sign copies ad hoc and check the ZIP offline.")
    mode.add_argument("--submit", action="store_true", help="Sign staged copies and upload them to Apple for notarization")
    parser.add_argument("--identity", help="40-hex Developer ID Application identity fingerprint")
    parser.add_argument("--team", help="Expected Apple Team ID")
    parser.add_argument("--profile", help="Existing notarytool Keychain profile name")
    args = parser.parse_args()
    require(sys.platform == "darwin" and os.getuid() != 0, "Use a regular macOS account.")
    if args.submit:
        credentials(args)
    else:
        require(not any((args.team, args.profile, args.identity)), "Signing parameters require explicit --submit.")
    if args.check_signing:
        preflight()
        print("Local prerequisites found. Notary credentials and Apple's decision have not been tested.")
        return
    private_parent(RELEASE)
    private_parent(ROOT / ".build")
    tool(sys.executable, "-I", "-B", ROOT / "Tools" / "verify.py", RELEASE / MAIN)
    version = verify.verify_pair(RELEASE / MAIN, RELEASE / HELPER)
    if not args.rehearse and not args.submit:
        print("Verified local inputs only. No signing, submission or public build.")
        return
    if args.submit:
        dest = RELEASE / ("Notarized-" + version)
        require(not dest.exists() and not dest.is_symlink(), "A public candidate already exists.")
        require(identity_matches(preflight(), args.identity, args.team), "No matching Developer ID Application identity.")
    with tempfile.TemporaryDirectory(dir=ROOT / ".build") as tmp:
        work = Path(tmp)
        folder = stage(work)
        if args.rehearse:
            sign(folder, None, rehearsal=True)
            path = work / "local-only.zip"
            archive(folder, path)
            roundtrip(folder, path)
            print("PASS offline ad-hoc re-sign and ZIP rehearsal. No Apple identity used. No public archive created.")
            return
        sign(folder, args)
        notarize(folder, work, args)
        final = work / ("YSKlanet-" + version + "-macOS.zip")
        archive(folder, final)
        roundtrip(folder, final, args.team)
        publish_local(final, version)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.SubprocessError, zipfile.BadZipFile) as exc:
        sys.exit("STOP: " + (str(exc) if isinstance(exc, ValueError) else type(exc).__name__))
