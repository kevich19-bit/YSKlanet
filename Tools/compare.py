#!/usr/bin/env python3
"""Compare two local YSKlanet builds without launching either application."""
import argparse
import hashlib
from pathlib import Path
import stat
import subprocess
import sys

ROOT = Path(__file__).absolute().parents[1]
APPS = ("YSKlanet.app", "YSKlanet Windows.app")


def files(folder):
    """Only call after verify.py has checked the exact inventory of both bundles."""
    result = {}
    for bundle in APPS:
        for path in sorted((folder / bundle).rglob("*")):
            info = path.lstat()
            if stat.S_ISDIR(info.st_mode):
                continue
            if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
                raise ValueError("Unexpected file type")
            sha = hashlib.sha256()
            with path.open("rb") as stream:
                for block in iter(lambda: stream.read(1024 * 512), b""):
                    sha.update(block)
            result[path.relative_to(folder)] = (sha.digest(), info.st_size, info.st_mode & 0o111)
    return result


def compare(reference, candidate):
    if reference.is_symlink() or candidate.is_symlink() or reference.samefile(candidate):
        raise ValueError("Choose two distinct, real directories containing paired apps")
    for folder in (reference, candidate):
        # Always use the verifier from this trusted source tree.
        subprocess.run([sys.executable, "-B", str(ROOT / "Tools/verify.py"), str(folder / APPS[0])],
                       check=True, stdout=subprocess.DEVNULL)
    for app in APPS:
        if (reference / app).samefile(candidate / app):
            raise ValueError("Cannot compare an app with itself")
    a, b = files(reference), files(candidate)
    different = [path for path in sorted(a.keys() | b.keys()) if a.get(path) != b.get(path)]
    if not a or different:
        for path in different:
            print("DIFFERENT:", path, file=sys.stderr)
        raise ValueError("Builds differ. Check the source revision, compiler, SDK and local signing options.")
    print("PASS:", len(a), "matching files in two verified app pairs (SHA-256, size and execute bits).")
    print("This result does not assess notarization or trust in the publisher.")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("other", type=Path, help="another Release or Applications directory")
    p.add_argument("--reference", type=Path, default=ROOT / "Release", help="use instead of this build")
    args = p.parse_args()
    try:
        compare(args.reference.absolute(), args.other.absolute())
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        raise SystemExit("FAIL: " + str(error)) from None
