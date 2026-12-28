"""Make a Finder drag-install image from an already built pair. No upload or app launch."""
import argparse
import hashlib
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile

import dmgbuild
from ds_store import DSStore

ROOT = Path(__file__).resolve().parents[1]
PACK = ROOT / "Packaging"
VOL = "YSKlanet 7.1.1"
NAME = "YSKlanet-7.1.1-Universal.dmg"
APPS = ("YSKlanet.app", "YSKlanet Windows.app")
GUIDE = "Install.txt"
LOCATIONS = {APPS[0]: (127, 163), "Applications": (593, 163),
             APPS[1]: (127, 361), GUIDE: (593, 361)}


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def require(ok, message):
    if not ok:
        raise RuntimeError(message)


def verify_image(path, reference, work):
    run("/usr/bin/hdiutil", "verify", "-quiet", path)
    mount = work / "mounted"
    mount.mkdir()
    raw = run("/usr/bin/hdiutil", "attach", "-readonly", "-nobrowse", "-noautoopen",
              "-plist", "-mountpoint", mount, path, stdout=subprocess.PIPE).stdout
    try:
        volumes = plistlib.loads(raw)["system-entities"]
        require(any(x.get("mount-point") == str(mount) for x in volumes), "Unexpected mount path")
        require(os.statvfs(mount).f_flag & os.ST_RDONLY, "Expected read-only volume")
        require(os.readlink(mount / "Applications") == "/Applications", "Invalid destination")
        require({p.name for p in mount.iterdir() if not p.name.startswith(".")} == set(LOCATIONS),
                "Unexpected disk contents")
        require((mount / GUIDE).read_bytes() == (work / GUIDE).read_bytes(), "Invalid instructions")
        require((mount / ".background.tiff").read_bytes() == (work / "finder.tiff").read_bytes(),
                "Missing Finder background")
        with DSStore.open(str(mount / ".DS_Store"), "r") as store:
            require(store["."]["icvp"]["backgroundImageAlias"], "Missing Finder alias")
            for name, pos in LOCATIONS.items():
                require(tuple(store[name]["Iloc"]) == pos, "Incorrect icon layout")
        for p in mount.iterdir():
            if p.name.startswith(".") and p.is_file():
                data = p.read_bytes()
                require(all(s not in data for s in (b"/Users/", str(ROOT).encode(), b"/private/var/")),
                        "Local build path in volume metadata")
        run(sys.executable, "-I", "-B", ROOT / "Tools/compare.py", "--reference", reference, mount)
        copy = work / "Copy"
        copy.mkdir()
        for app in APPS:
            run("/usr/bin/ditto", mount / app, copy / app)
        run(sys.executable, "-I", "-B", ROOT / "Tools/compare.py", "--reference", reference, copy)
    finally:
        run("/usr/bin/hdiutil", "detach", "-quiet", mount)


def build(source, dest):
    require(sys.platform == "darwin" and os.geteuid() != 0, "Use a standard macOS account")
    require(source.is_dir() and dest.is_dir(), "Use existing directories")
    require(not os.path.lexists(dest / NAME) and not os.path.lexists(dest / (NAME + ".sha256")),
            "An output with this name already exists")
    run(sys.executable, "-I", "-B", ROOT / "Tools/verify.py", source / APPS[0])
    with tempfile.TemporaryDirectory(prefix="ysk-dmg-") as tmp:
        work = Path(tmp).resolve()
        image = work / NAME
        guide = work / GUIDE
        guide.write_bytes((PACK / GUIDE).read_bytes() + b"\n" + (ROOT / "LICENSE").read_bytes())
        painter = work / "paint"
        run("/usr/bin/xcrun", "swiftc", PACK / "Background.swift", "-o", painter)
        run(painter, ROOT / "Resources/MatrixFoldSmall.png", work)
        run("/usr/bin/tiffutil", "-cathidpicheck", work / "finder-1x.png", work / "finder-2x.png",
            "-out", work / "finder.tiff")
        dmgbuild.build_dmg(str(image), VOL, lookForHiDPI=False, settings={
            "format": "UDZO", "compression_level": 9, "filesystem": "HFS+",
            "files": [str(source / a) for a in APPS] + [str(guide)],
            "symlinks": {"Applications": "/Applications"},
            "icon": str(ROOT / "Resources/Planet.icns"),
            "background": str(work / "finder.tiff"),
            "window_rect": ((246, 140), (720, 512)), "icon_size": 96,
            "grid_spacing": 72, "text_size": 13, "icon_locations": LOCATIONS,
        })
        verify_image(image, source, work)
        checksum = hashlib.sha256(image.read_bytes()).hexdigest()
        with (dest / NAME).open("xb") as f, image.open("rb") as src:
            shutil.copyfileobj(src, f)
        require(hashlib.sha256((dest / NAME).read_bytes()).hexdigest() == checksum, "Copy changed")
        with (dest / (NAME + ".sha256")).open("x", encoding="ascii") as f:
            f.write(checksum + "  " + NAME + "\n")
        print("Verified local disk image:", NAME, checksum)
        print("No Developer ID, notarization, installation or publishing step.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=ROOT / "Release")
    parser.add_argument("--output", type=Path, default=ROOT / "Release")
    args = parser.parse_args()
    build(args.source.resolve(), args.output.resolve())
