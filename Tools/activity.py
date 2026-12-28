#!/usr/bin/env python3
"""Independent, local, opt-in progress adapter for YSKlanet. Python 3.9+."""
import argparse
import contextlib
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import secrets
import stat
import sys
import time
import unicodedata

DEFAULT = Path.home() / "YSK Activity"
DEST = "activity.json"
LIMIT = 65536
MAX_ROWS = 64
DAY = 86400000
STATES = ("queued", "running", "waiting", "review", "blocked", "deferred", "failed", "complete", "cancelled")
CLIENTS = ("codex", "claude")
JOBS = ("render", "generation", "build")
EVENTS = {"UserPromptSubmit": "running", "PostToolUse": "running", "PermissionRequest": "waiting",
          "Stop": "review", "StopFailure": "failed", "Interrupt": "cancelled"}
DIR = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
READ = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
CREATE = os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW


def require(condition):
    if not condition:
        raise ValueError("Invalid input")


def checked(info, limit):
    require(stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid() and info.st_nlink == 1
            and info.st_mode & 0o7777 == 0o600 and info.st_size <= limit)
    return info


def info_at(fd, name, limit):
    try:
        return checked(os.stat(name, dir_fd=fd, follow_symlinks=False), limit)
    except FileNotFoundError:
        return None


def same(current, expected):
    return expected is not None and current is not None and os.path.samestat(current, expected)


def write_new(fd, name, data):
    out = os.open(name, CREATE, 0o600, dir_fd=fd)
    with os.fdopen(out, "wb") as file:
        origin = checked(os.fstat(out), len(data))
        file.write(data)
        file.flush()
        os.fsync(out)
        require(same(origin, info_at(fd, name, len(data))))
    return origin


@contextlib.contextmanager
def directory(path, initialize):
    require(path.anchor == "/" and len(path.parts) >= 3 and ".." not in path.parts)
    fd = os.open("/", DIR)
    try:
        for i, part in enumerate(path.parts[1:], 1):
            if initialize and i == len(path.parts)-1:
                try:
                    os.mkdir(part, 0o700, dir_fd=fd)
                except FileExistsError:
                    pass
            child = os.open(part, DIR, dir_fd=fd)
            os.close(fd)
            fd = child
        parent = os.fstat(fd)
        require(parent.st_uid == os.getuid() and parent.st_mode & 0o7777 == 0o700)
        name = ".activity.lock"
        info_at(fd, name, 0)
        lock = os.open(name, READ | os.O_CREAT, 0o600, dir_fd=fd)
        with os.fdopen(lock, "rb"):
            start = time.monotonic()
            while True:
                try:
                    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    break
                except BlockingIOError:
                    require(time.monotonic()-start < 1)
                    time.sleep(0.015)
            require(same(checked(os.fstat(lock), 0), info_at(fd, name, 0)))
            if initialize and info_at(fd, "status.json", 1048576) is None:
                write_new(fd, "status.json", b'{"version":1,"tasks":[]}\n')
            require(info_at(fd, "status.json", 1048576) is not None)
            yield fd
    finally:
        os.close(fd)


def exact(pairs):
    result = dict(pairs)
    require(len(pairs) == len(result))
    return result


def short_label(value):
    return (isinstance(value, str) and 0 < len(value) <= 48 and value == value.strip()
            and all(unicodedata.category(c)[0] in "LN" or c in " ._-()–—" for c in value))


def validate(row, now):
    fields = {"source", "key", "state", "started", "updated"}
    require(isinstance(row, dict) and fields <= row.keys() <= fields | {"label", "done", "total"})
    require(row["source"] in CLIENTS + JOBS and row["state"] in STATES
            and re.fullmatch("[0-9a-f]{24}", row["key"]))
    for key in ("started", "updated"):
        require(type(row[key]) is int and 0 < row[key] <= now+120000)
    require(row["started"] <= row["updated"])
    if row["source"] in CLIENTS:
        require(row.keys() == fields and row["state"] in EVENTS.values())
    if "label" in row:
        require(short_label(row["label"]))
    if "total" in row or "done" in row:
        require(type(row.get("done")) is int and type(row.get("total")) is int
                and 0 <= row["done"] <= row["total"] <= 1000000000 and row["total"] > 0
                and (row["state"] != "complete" or row["done"] == row["total"]))


def stamp(info):
    if info is None:
        return None
    return (info.st_dev, info.st_ino, info.st_mode, info.st_size, info.st_mtime_ns, info.st_ctime_ns)


def read(fd, now):
    old = info_at(fd, DEST, LIMIT)
    result = {}
    if old is not None:
        with os.fdopen(os.open(DEST, READ, dir_fd=fd), "rb") as f:
            require(os.path.samestat(old, checked(os.fstat(f.fileno()), LIMIT)))
            raw = f.read(LIMIT+1)
            require(len(raw) == old.st_size and stamp(os.fstat(f.fileno())) == stamp(old))
        data = json.loads(raw.decode("utf-8"), object_pairs_hook=exact)
        require(isinstance(data, dict) and set(data) == {"version", "events"}
                and type(data["version"]) is int and data["version"] == 1
                and isinstance(data["events"], list) and len(data["events"]) <= MAX_ROWS)
        for row in data["events"]:
            validate(row, now)
            index = (row["source"], row["key"])
            require(index not in result)
            if now-row["updated"] < DAY:
                result[index] = row
    return old, result


def update(args, identity=None, state=None, units=None, new=False):
    key = hashlib.sha256(identity.encode("utf-8")).hexdigest()[:24] if identity else None
    with directory(args.folder, args.mode == "init") as fd:
        now = time.time_ns() // 1000000
        previous, rows = read(fd, now)
        if args.mode == "clear":
            rows = {k: v for k, v in rows.items() if not (k[0] == args.source and (not key or k[1] == key))}
        elif state:
            index = (args.source, key)
            before = rows.get(index, {})
            if before.get("state") in ("complete", "cancelled", "failed", "review") and state in ("queued", "running"):
                new = True
            row = {"source": args.source, "key": key, "state": state,
                   "started": now if new else min(now, before.get("started", now)), "updated": now}
            label = getattr(args, "label", None) or before.get("label")
            if label is not None:
                row["label"] = label
            if units:
                row.update(done=units[0], total=units[1])
            validate(row, now)
            rows[index] = row
        events = sorted(rows.values(), key=lambda r: -r["updated"])[:MAX_ROWS]
        raw = json.dumps({"version": 1, "events": events}, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode()+b"\n"
        require(len(raw) <= LIMIT)
        name = ".activity-"+secrets.token_hex(16)
        tmp = write_new(fd, name, raw)
        try:
            require(same(tmp, info_at(fd, name, LIMIT)) and stamp(info_at(fd, DEST, LIMIT)) == stamp(previous))
            os.replace(name, DEST, src_dir_fd=fd, dst_dir_fd=fd)
        finally:
            with contextlib.suppress(FileNotFoundError):
                os.unlink(name, dir_fd=fd)


def hook(args):
    # No stdout or decisions. Unknown and oversized events are intentionally ignored.
    raw = sys.stdin.buffer.read(262145)
    require(len(raw) <= 262144)
    data = json.loads(raw.decode("utf-8"), object_pairs_hook=exact)
    require(isinstance(data, dict))
    event = data.get("hook_event_name")
    identity = data.get("session_id")
    require(isinstance(identity, str) and re.fullmatch(r"[a-zA-Z0-9._:-]{1,160}", identity))
    if event in EVENTS and not data.get("agent_id") and not data.get("subagent_type"):
        update(args, identity, EVENTS[event], new=event == "UserPromptSubmit")


def frames(args):
    require(0 < args.total <= 1000000000)
    args.source = "render"
    value = None
    last = -1.0
    while True:
        line = sys.stdin.buffer.readline(4097)
        if not line:
            break
        require(len(line) <= 4096)
        match = re.fullmatch(rb"frame=[ \t]*([0-9]{1,10})", line.rstrip(b"\r\n"))
        if match:
            count = int(match[1])
            require(count <= args.total)
            if value is not None and count <= value:
                continue
            value = count
            if time.monotonic()-last >= 0.5:
                update(args, args.id, "running", (value, args.total))
                last = time.monotonic()
    require(value is not None)
    # EOF, progress=end and a complete frame count are not proof that the file is usable.
    update(args, args.id, "review", (value, args.total))


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("--folder", type=Path, default=DEFAULT, help="Absolute path of a local 0700 folder")
    sub = parser.add_subparsers(dest="mode", required=True)
    sub.add_parser("init", help="Prepare the feed without overwriting status.json")
    sub.add_parser("hook", help="Optional observer on stdin").add_argument("source", choices=CLIENTS)
    emit = sub.add_parser("emit", help="Publish a state. IDs are hashed locally")
    emit.add_argument("source", choices=JOBS)
    emit.add_argument("id")
    emit.add_argument("state", choices=STATES)
    emit.add_argument("--label")
    emit.add_argument("--units", type=int, nargs=2, metavar=("DONE", "TOTAL"))
    stream = sub.add_parser("frames", help="Read FFmpeg -progress output on stdin")
    stream.add_argument("id")
    stream.add_argument("--total", type=int, required=True)
    stream.add_argument("--label")
    clear = sub.add_parser("clear", help="Drop local events from one source, optionally by ID")
    clear.add_argument("source", choices=CLIENTS+JOBS)
    clear.add_argument("id", nargs="?")
    args = parser.parse_args()
    try:
        if getattr(args, "id", None) is not None:
            require(re.fullmatch(r"[a-zA-Z0-9._:-]{1,160}", args.id))
        if args.mode == "hook":
            hook(args)
        elif args.mode == "frames":
            frames(args)
        elif args.mode == "emit":
            update(args, args.id, args.state, args.units)
        else:
            update(args, getattr(args, "id", None))
    except (OSError, ValueError, TypeError, RecursionError, OverflowError):
        if args.mode == "hook":
            return 0
        if args.mode == "frames" and not sys.stdin.isatty():
            # A save error must not close the progress pipe under a live renderer.
            # Discard the remainder in bounded chunks without recording any bytes.
            with contextlib.suppress(OSError):
                while sys.stdin.buffer.read(16384):
                    pass
        print("No update. Check init, local 0700 folder, 0600 files, labels and counts.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
