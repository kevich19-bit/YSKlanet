"""Optional, standalone terminal tool. Never imported or launched by YSKlanet.

    python3 -I Tools/brew_plan.py Plan.json
    python3 -I Tools/brew_plan.py Plan.json --apply

Review is offline and does not launch a child process. Apply is restricted to
formulae and an interactive terminal. Only use with a trusted Homebrew install.
Homebrew can access the network, install dependencies and run package code.
"""
import argparse
import json
import os
from pathlib import Path
import pwd
import re
import selectors
import stat
import subprocess
import sys
import time

MAX_BYTES = 192 * 1024
MAX_REPORT = 2_097_152
TOKEN = re.compile(r"[a-z0-9][a-z0-9+_.@-]{0,89}")
VERSION = re.compile(r"[A-Za-z0-9+,:_~-][A-Za-z0-9+.,:_~-]{0,109}")


class Stopped(Exception):
    pass


def require(value):
    if not value:
        raise Stopped("Invalid, changed or ineligible plan. No further actions.")


def exact_object(pairs):
    result = dict(pairs)
    require(len(pairs) == len(result))
    return result


def decode(data):
    require(0 < len(data) <= MAX_BYTES)
    plan = json.loads(data.decode("utf-8"), object_pairs_hook=exact_object)
    require(type(plan) is dict and set(plan) == {"format", "kind", "entries"})
    require(plan["format"] == "ysklanet.brew.1" and plan["kind"] in ("Cellar", "Caskroom"))
    entries = plan["entries"]
    require(type(entries) is list and 1 <= len(entries) <= 12)
    names = set()
    for entry in entries:
        require(type(entry) is dict and set(entry) == {"name", "installed", "reported"})
        name, installed, target = entry["name"], entry["installed"], entry["reported"]
        require(type(name) is str and TOKEN.fullmatch(name) and ".." not in name and name not in names)
        names.add(name)
        require(type(installed) is list and 1 <= len(installed) <= 64)
        require(all(type(s) is str and VERSION.fullmatch(s) for s in installed + [target]))
        require(target not in installed and target.lower() != "latest" and len(set(installed)) == len(installed))
    return plan


def read_plan(path):
    if not os.path.isabs(path):
        path = os.path.abspath(path)
    flags = os.O_RDONLY | os.O_NONBLOCK | os.O_CLOEXEC | os.O_NOFOLLOW
    fd = os.open(path, flags)
    with os.fdopen(fd, "rb") as stream:
        first = os.fstat(fd)
        require(stat.S_ISREG(first.st_mode) and first.st_uid == os.getuid() and first.st_nlink == 1
                and not (first.st_mode & 0o022) and 0 < first.st_size <= MAX_BYTES)
        data = stream.read(MAX_BYTES + 1)
        last = os.fstat(fd)
        require(len(data) == first.st_size == last.st_size and first.st_ctime_ns == last.st_ctime_ns)
    return decode(data)


def checked_brew():
    require(sys.platform == "darwin" and sys.flags.isolated and os.getuid() == os.geteuid() != 0)
    prefix = Path("/opt/homebrew") if os.uname().machine == "arm64" else Path("/usr/local")
    program = (prefix / "bin/brew").resolve(strict=True)
    require(program in (prefix / "bin/brew", prefix / "Homebrew/bin/brew"))
    require(program.is_file() and os.access(program, os.X_OK))
    for node in (prefix, prefix / "bin", prefix / "Cellar", program.parent.parent, program.parent, program):
        info = node.lstat()
        require(node == node.resolve(strict=True) and info.st_uid in (0, os.getuid())
                and (info.st_mode & 0o6002) == 0)
    info = program.stat()
    require((info.st_mode & 0o022) == 0)
    return prefix, program, (info.st_dev, info.st_ino, info.st_ctime_ns, info.st_size)


def check_installed(prefix, plan):
    require(plan["kind"] == "Cellar")
    for entry in plan["entries"]:
        path = prefix / "Cellar" / entry["name"]
        require(path == path.resolve(strict=True) and path.is_dir() and path.stat().st_uid == os.getuid())
        versions = []
        for child in path.iterdir():
            if child.name.startswith("."):
                continue
            require(not child.is_symlink() and child.is_dir() and len(versions) < 64)
            versions.append(child.name)
        require(sorted(versions) == sorted(entry["installed"]))


def environment():
    account = pwd.getpwuid(os.getuid())
    return {
        "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
        "HOME": account.pw_dir,
        "USER": account.pw_name,
        "LOGNAME": account.pw_name,
        "SHELL": "/bin/zsh",
        "LANG": "en_US.UTF-8",
        "HOMEBREW_NO_AUTO_UPDATE": "1",
        "HOMEBREW_NO_ANALYTICS": "1",
        "HOMEBREW_NO_ENV_HINTS": "1",
        "HOMEBREW_NO_INSTALL_CLEANUP": "1",
        "HOMEBREW_NO_COLOR": "1",
    }


def match_report(rows, plan):
    require(type(rows) is list and len(rows) <= 5000)
    for entry in plan["entries"]:
        matches = [r for r in rows if type(r) is dict and type(r.get("name")) is str
                   and r["name"].split("/")[-1] == entry["name"]]
        require(len(matches) == 1)
        row = matches[0]
        require(row["name"] == entry["name"] and row.get("current_version") == entry["reported"]
                and row.get("pinned", False) is False)
        live = row.get("installed_versions")
        require(type(live) is list and 1 <= len(live) <= 64
                and all(type(v) is str and v in entry["installed"] for v in live)
                and len(set(live)) == len(live))


def read_output(pipe, deadline):
    """Stop as soon as the command exceeds the byte or time budget."""
    data = bytearray()
    with selectors.DefaultSelector() as selector:
        selector.register(pipe, selectors.EVENT_READ)
        while True:
            remaining = deadline - time.monotonic()
            require(remaining > 0 and selector.select(remaining))
            block = os.read(pipe.fileno(), min(MAX_REPORT + 1 - len(data), 65536))
            if not block:
                require(data)
                return bytes(data)
            data.extend(block)
            require(len(data) <= MAX_REPORT)


def live_versions(prefix, program, env, names, plan):
    deadline = time.monotonic() + 90
    with subprocess.Popen([str(program), "outdated", "--json=v2", "--formula", *names], env=env,
                          cwd=prefix, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE) as query:
        try:
            payload = read_output(query.stdout, deadline)
            require(query.wait(timeout=max(0.1, deadline - time.monotonic())) in (0, 1))
        finally:
            if query.poll() is None:
                query.kill()
    current = json.loads(payload, object_pairs_hook=exact_object)
    require(type(current) is dict)
    match_report(current.get("formulae"), plan)
    return sorted((entry["name"], tuple(sorted(entry["installed_versions"])), entry["current_version"])
                  for entry in current["formulae"] if type(entry) is dict and entry.get("name") in names)


def review(plan):
    for item in plan["entries"]:
        print(item["name"], ", ".join(item["installed"]), "->", item["reported"])


def apply(plan):
    require(plan["kind"] == "Cellar" and sys.stdin.isatty() and sys.stdout.isatty() and sys.stderr.isatty())
    prefix, program, baseline = checked_brew()
    env = environment()
    names = [entry["name"] for entry in plan["entries"]]
    check_installed(prefix, plan)
    reviewed = live_versions(prefix, program, env, names, plan)
    require(checked_brew() == (prefix, program, baseline))
    subprocess.run([str(program), "upgrade", "--dry-run", "--formula", *names], env=env,
                   cwd=prefix, stdin=subprocess.DEVNULL, timeout=180, check=True)
    review(plan)
    print("Homebrew may change dependencies, access the network and execute package code.")
    print("The approved version is a report snapshot. Homebrew resolves the final versions.")
    phrase = "UPGRADE " + " ".join(names)
    stamp = time.monotonic()
    require(input("Type " + phrase + " to proceed: ") == phrase and time.monotonic() - stamp <= 120)
    require(checked_brew() == (prefix, program, baseline))
    check_installed(prefix, plan)
    require(reviewed == live_versions(prefix, program, env, names, plan))
    require(time.monotonic() - stamp <= 120 and checked_brew() == (prefix, program, baseline))
    check_installed(prefix, plan)
    subprocess.run([str(program), "upgrade", "--formula", *names], env=env, cwd=prefix, check=True)


def main():
    parser = argparse.ArgumentParser(allow_abbrev=False, description="Review a YSKlanet Homebrew plan locally")
    parser.add_argument("plan")
    parser.add_argument("--apply", action="store_true", help="Interactive Homebrew formula upgrades only")
    args = parser.parse_args()
    try:
        plan = read_plan(args.plan)
        if args.apply:
            apply(plan)
        else:
            review(plan)
            print("Offline review only. No packages changed.")
        return 0
    except (OSError, ValueError, RecursionError, Stopped, EOFError, KeyboardInterrupt, subprocess.SubprocessError):
        print("Stopped. Verify the plan, local versions and Homebrew output.", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
