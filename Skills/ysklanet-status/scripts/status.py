#!/usr/bin/env python3
"""Local status writer for YSKlanet. Only the writer needs write access."""
import argparse
import contextlib
import datetime
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import sqlite3
import stat
import sys
import tempfile
import time
import unicodedata
import uuid

# Project installation in .agents/skills or the source copy in YSKlanet/Skills.
BASE = Path(__file__).resolve().parents[4]
ROOT = BASE / "YSK Status"
FILE = "status.json"
STATES = "queued running waiting review blocked deferred failed complete cancelled".split()
CLOSED = {"complete", "cancelled"}
LIMITS = {"title": 130, "agent": 45, "project": 85, "detail": 380}
MAX_SIZE = 1024 * 1024
MAX_ATTACHMENT = 512 * 1024 * 1024
NO_LINK = os.O_NOFOLLOW | getattr(os, "O_NOFOLLOW_ANY", 0) | os.O_NONBLOCK | os.O_CLOEXEC
FORMATS = "png jpg jpeg webp pdf txt md mov mp4 wav mp3 m4a".split()


def clean(value, limit):
    value = " ".join(value.split())
    if not value or len(value) > limit or any(unicodedata.category(c) in ("Cc", "Cf") for c in value):
        raise ValueError(f"Нужен непустой текст до {limit} знаков без управляющих символов")
    return value


def private_file(path, flags):
    fd = os.open(path, flags | NO_LINK, 0o600)
    info = os.fstat(fd)
    if (not stat.S_ISREG(info.st_mode) or info.st_nlink != 1
            or info.st_uid != os.getuid() or info.st_mode & 0o177):
        os.close(fd)
        raise ValueError("Проверьте владельца и права файла")
    return fd


@contextlib.contextmanager
def locked():
    ROOT.mkdir(mode=0o700, exist_ok=True)
    info = ROOT.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise ValueError("Нужна личная папка YSK Status с правами 700")
    with os.fdopen(private_file(ROOT / ".lock", os.O_RDWR | os.O_CREAT), "r+") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            fd = private_file(ROOT / FILE, os.O_RDONLY)
        except FileNotFoundError:
            yield {}
            return
        with os.fdopen(fd, "rb") as f:
            data = f.read(MAX_SIZE + 1)
        if len(data) > MAX_SIZE:
            raise ValueError("Слишком большой файл статусов")
        obj = json.loads(data)
        if obj["version"] != 1 or not isinstance(obj["tasks"], list):
            raise ValueError("Неизвестный формат")
        jobs = {t["id"]: t for t in obj["tasks"]}
        if len(jobs) != len(obj["tasks"]):
            raise ValueError("Повтор ID")
        for t in jobs.values():
            validate(t)
        yield jobs


def validate(t):
    if not re.fullmatch(r"[a-zA-Z0-9._-]{1,80}", t["id"]) or t["state"] not in STATES:
        raise ValueError("Проверьте ID и статус")
    for field, limit in LIMITS.items():
        clean(t[field], limit)
    if not 0 < t["updated"] < 4102444800:
        raise ValueError("Дата вне диапазона")
    p = t.get("progress")
    if p is not None and (type(p) is not int or not 0 <= p <= 100):
        raise ValueError("Процент должен быть от 0 до 100")
    if (t["state"] == "complete") != (p == 100):
        raise ValueError("100% только при complete")
    if "threadKey" in t and not re.fullmatch(r"codex-[a-f0-9]{24}", t["threadKey"]):
        raise ValueError("Неверная связь с чатом")
    if "usage" in t:
        counts = t["usage"]
        if (not isinstance(counts, dict) or set(counts) not in ({"input", "output"}, {"input", "output", "budget"})
                or any(type(counts[k]) is not int or not 0 <= counts[k] <= 10**9 for k in ("input", "output"))
                or ("budget" in counts and (type(counts["budget"]) is not int or not 1 <= counts["budget"] <= 2*10**9))):
            raise ValueError("Проверьте счётчики токенов и порог задачи")
    if "result" in t and t["state"] != "complete":
        raise ValueError("Результат доступен только при complete")
    if "result" in t and not re.fullmatch(r"result-[0-9a-f]{32}\.(" + "|".join(FORMATS) + ")", t["result"]):
        raise ValueError("Неизвестный формат результата")


def save(jobs):
    recent = sorted(jobs.values(), key=lambda t: -t["updated"])
    active = [t for t in recent if t["state"] not in CLOSED]
    if len(active) > 120:
        raise ValueError("Сначала завершите часть активных задач")
    items = active + [t for t in recent if t["state"] in CLOSED][:120]
    for t in items:
        validate(t)
    data = json.dumps({"version": 1, "tasks": items}, ensure_ascii=False, allow_nan=False).encode()
    if len(data) > MAX_SIZE:
        raise ValueError("Слишком много данных")
    with tempfile.NamedTemporaryFile(dir=ROOT, delete=False) as out:
        out.write(data)
        out.flush()
        os.fsync(out.fileno())
    os.replace(out.name, ROOT / FILE)


def identity(info):
    return (info.st_dev, info.st_ino, info.st_mode, info.st_nlink, info.st_size,
            info.st_uid, info.st_mtime_ns, info.st_ctime_ns)


def attach(path):
    ext = path.suffix[1:].lower()
    before = path.lstat()
    if (ext not in FORMATS or not stat.S_ISREG(before.st_mode) or before.st_mode & 0o111
            or before.st_nlink != 1 or before.st_uid != os.getuid() or before.st_size > MAX_ATTACHMENT):
        raise ValueError("Нужен собственный документ до 512 МиБ без ссылок и признака исполнения")
    name = f"result-{uuid.uuid4().hex}.{ext}"
    target = ROOT / name
    with os.fdopen(os.open(path, os.O_RDONLY | NO_LINK), "rb") as src:
        if identity(os.fstat(src.fileno())) != identity(before):
            raise ValueError("Файл изменился перед чтением")
        fd = private_file(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL)
        created = os.fstat(fd)
        try:
            with os.fdopen(fd, "wb") as dst:
                remaining = before.st_size
                while remaining:
                    data = src.read(min(remaining, 1024 * 1024))
                    if not data:
                        raise ValueError("Не удалось прочитать весь файл")
                    dst.write(data)
                    remaining -= len(data)
                dst.flush()
                os.fsync(dst.fileno())
                if (identity(os.fstat(src.fileno())) != identity(before) or identity(path.lstat()) != identity(before)
                        or not os.path.samestat(created, target.lstat()) or os.fstat(dst.fileno()).st_nlink != 1):
                    raise ValueError("Файл изменился при копировании")
        except BaseException:
            with contextlib.suppress(OSError):
                if os.path.samestat(created, target.lstat()):
                    target.unlink()
            raise
    return name


def update(args):
    with locked() as jobs:
        job = jobs.get(args.id, {"id": args.id, "agent": "Codex", "project": "YSK"})
        for key in LIMITS:
            value = getattr(args, key)
            if value is not None:
                job[key] = clean(value, LIMITS[key])
        if "title" not in job:
            raise ValueError("Для новой задачи укажите --title")
        job.update(state=args.state, updated=time.time())
        if getattr(args, "tokens", None) is not None:
            usage = dict(zip(("input", "output"), args.tokens))
            budget = args.token_budget if args.token_budget is not None else job.get("usage", {}).get("budget")
            if budget is not None:
                usage["budget"] = budget
            job["usage"] = usage
        elif getattr(args, "token_budget", None) is not None:
            raise ValueError("С порогом укажите оба счётчика через --tokens")
        elif getattr(args, "clear_usage", False):
            job.pop("usage", None)
        thread = os.environ.get("CODEX_THREAD_ID")
        if thread:
            job["threadKey"] = "codex-" + hashlib.sha256(thread.encode()).hexdigest()[:24]
        job.pop("progress", None)
        if args.state == "complete":
            job["progress"] = 100
        else:
            job.pop("result", None)
            if args.result:
                raise ValueError("Результат доступен только при complete")
            if args.units:
                job["progress"] = fraction(*args.units)
            elif args.progress is not None:
                job["progress"] = args.progress
        validate(job)
        if args.result:
            job["result"] = attach(args.result)
        jobs[args.id] = job
        save(jobs)
        print(json.dumps(job, ensure_ascii=False))


def fraction(done, total):
    if not 0 <= done <= total or total <= 0:
        raise ValueError("Проверьте количество выполненных и общее число")
    return min(99, done * 100 // total)


def frames(args):
    # ffmpeg -progress pipe:1. EOF is not proof of success.
    seen = -1
    args.state, args.progress, args.result = "running", None, None
    for line in sys.stdin:
        match = re.fullmatch(r"frame=\s*(\d+)", line.strip())
        if match:
            n = int(match[1])
            pct = fraction(n, args.total)
            if pct > seen:
                args.units, args.detail = (n, args.total), f"Кадры · {n} / {args.total}"
                update(args)
                seen = pct
    if seen < 0:
        raise ValueError("Не получены данные frame=")


def sync_agent(path):
    # Never fetch commands, step labels, contacts or responses.
    with contextlib.closing(sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True)) as db:
        rows = db.execute("""SELECT t.id,t.status,t.updated,count(s.position),sum(s.state='done')
              FROM tasks t LEFT JOIN task_steps s ON s.task_id=t.id GROUP BY t.id
              ORDER BY t.updated DESC LIMIT 50""").fetchall()
    with locked() as jobs:
        for ident, state, stamp, total, done in rows:
            key = "ysk-" + ident
            timestamp = datetime.datetime.fromisoformat(stamp).timestamp()
            task = dict(id=key, state="complete" if state == "done" else state, agent="YSK Agent",
                        project="YSK Agent", title="Задача " + ident[:8], updated=timestamp,
                        detail=f"Шаги · {done} / {total}" if total else "Локальная очередь")
            if state == "done":
                task["progress"] = 100
            elif state == "running" and total:
                task["progress"] = fraction(done, total)
            jobs[key] = task
        save(jobs)
    print("YSK Agent ·", len(rows))


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--folder", type=Path, help="Отдельная папка статусов")
    sub = parser.add_subparsers(dest="action", required=True)
    for name in ("set", "frames"):
        cmd = sub.add_parser(name)
        cmd.add_argument("id")
        for field in ("title", "project", "agent"):
            cmd.add_argument("--" + field)
        if name == "frames":
            cmd.add_argument("total", type=int)
            continue
        cmd.add_argument("state", choices=STATES)
        cmd.add_argument("--detail", required=True)
        cmd.add_argument("--result", type=Path, help="Сохранить копию небольшого файла в YSK Status")
        counts = cmd.add_mutually_exclusive_group()
        counts.add_argument("--tokens", nargs=2, type=int, metavar=("INPUT", "OUTPUT"),
                            help="Всего токенов за задачу, отдельно вход и выход")
        counts.add_argument("--clear-usage", action="store_true", help="Убрать счётчики и порог")
        cmd.add_argument("--token-budget", type=int, help="Личный порог текущей задачи")
        group = cmd.add_mutually_exclusive_group()
        group.add_argument("--progress", type=int)
        group.add_argument("--units", type=int, nargs=2)
    sub.add_parser("sync-agent").add_argument("--db", type=Path, default=BASE / "ysk-agent/var/tasks.sqlite3")
    sub.add_parser("show").add_argument("id", nargs="?")
    sub.add_parser("init")
    args = parser.parse_args()
    global ROOT
    if args.folder:
        ROOT = args.folder
    if args.action == "set":
        update(args)
    elif args.action == "frames":
        frames(args)
    elif args.action == "sync-agent":
        sync_agent(args.db)
    else:
        with locked() as jobs:
            if args.action == "init":
                save(jobs)
                print(ROOT)
            else:
                print(json.dumps(jobs[args.id] if args.id else list(jobs.values()), ensure_ascii=False, indent=2))


if __name__ == "__main__":
    try:
        main()
    except (OSError, sqlite3.Error, ValueError, KeyError, TypeError, OverflowError) as error:
        sys.exit(f"YSKlanet · {error}")
