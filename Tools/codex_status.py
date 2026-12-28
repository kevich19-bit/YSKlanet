#!/usr/bin/env python3
"""Read only local Codex metadata. No hooks, network access, logs, or automatic startup."""
import argparse
import contextlib
import fcntl
import hashlib
import json
import os
from pathlib import Path
import signal
import sqlite3
import stat
import sys
import tempfile
import time
import unicodedata

# These are local implementation details of the tested desktop version.
# Deliberately fail on schema changes. Never fall back to prompts or transcripts.
STATE = "state_5.sqlite"
HISTORY = "thread_history_1.sqlite"
ALLOWED = {
    "threads": {"id", "cwd", "name", "project_id", "updated_at", "archived", "thread_source", "creator_account_id"},
    "project_roots": {"project_id", "path"},
    "projects": {"id", "name"},
    "thread_turns": {"thread_id", "status", "started_at", "completed_at", "rollout_ordinal"},
}
STATES = {"completed": "answered", "failed": "failed", "inProgress": "running", "interrupted": "cancelled"}
DEFAULT_FOLDER = Path(__file__).resolve().parents[2] / "YSK Status"


def permit(operation, table, column, database, source):
    if operation in (sqlite3.SQLITE_SELECT, sqlite3.SQLITE_TRANSACTION):
        return sqlite3.SQLITE_OK
    if operation == sqlite3.SQLITE_READ and column in ALLOWED.get(table, ()):
        return sqlite3.SQLITE_OK
    return sqlite3.SQLITE_DENY


@contextlib.contextmanager
def database(path):
    if not stat.S_ISREG(path.lstat().st_mode) or path.stat().st_uid != os.getuid():
        raise ValueError("Проверьте локальный файл Codex")
    with contextlib.closing(sqlite3.connect(path.absolute().as_uri() + "?mode=ro", uri=True, timeout=0.4)) as db:
        db.execute("PRAGMA query_only=ON")
        db.execute("PRAGMA trusted_schema=OFF")
        db.execute("PRAGMA temp_store=MEMORY")
        db.set_authorizer(permit)
        db.execute("BEGIN")
        yield db


def label(text, limit, fallback):
    safe = "".join(c for c in (text or "") if unicodedata.category(c) not in {"Cc", "Cf"})
    safe = " ".join(safe.split())[:limit].strip()
    if not safe or len(safe.encode()) > limit * 8:
        return fallback
    return safe


def key(thread_id):
    return "codex-" + hashlib.sha256(thread_id.encode()).hexdigest()[:24]


def collect(home):
    with database(home / STATE) as state, database(home / HISTORY) as history:
        projects = dict(state.execute("SELECT id,name FROM projects"))
        roots = sorted(state.execute("SELECT path,project_id FROM project_roots"), key=lambda r: -len(r[0]))
        threads = state.execute("""SELECT id,cwd,name,project_id,updated_at,creator_account_id FROM threads
                          WHERE archived=0 AND thread_source='user' ORDER BY updated_at DESC,id LIMIT 4001""").fetchall()
        if len(threads) > 4000:
            raise ValueError("Число чатов превысило размер поддерживаемой ленты")
        if len({r[-1] for r in threads if r[-1]}) > 1:
            raise ValueError("Несколько аккаунтов Codex. Общая выгрузка отключена.")
        cards = []
        for ident, cwd, name, project, updated, _ in threads:
            if project not in projects:
                project = next((p for path, p in roots if path and (cwd == path or (cwd or "").startswith(path.rstrip("/") + "/"))), None)
            row = history.execute("""SELECT status,started_at,completed_at FROM thread_turns
                                WHERE thread_id=? ORDER BY rollout_ordinal DESC LIMIT 1""", (ident,)).fetchone()
            status, started, ended = row if row else (None, None, None)
            tag = key(ident)
            phase = STATES.get(status, "unknown")
            if phase == "running" and (ended or not started):
                phase = "unknown"
            cards.append(dict(id=tag, title=label(name, 130, "Codex · " + tag[-6:]),
                              project=label(projects.get(project), 85, "Без проекта"),
                              state=phase, started=started or 0, updated=max(updated or 0, started or 0, ended or 0)))
        return cards


def export(folder, cards, live):
    data = json.dumps(dict(version=1, checked=time.time(), live=live, chats=cards),
                      ensure_ascii=False, allow_nan=False, separators=(",", ":")).encode()
    if len(data) > 4_194_304:
        raise ValueError("Слишком большой список чатов")
    path = None
    try:
        with tempfile.NamedTemporaryFile(dir=folder, delete=False) as out:
            path = Path(out.name)
            out.write(data)
            out.flush()
            os.fsync(out.fileno())
        os.replace(path, folder / "codex.json")
    finally:
        if path:
            path.unlink(missing_ok=True)


def claim(folder):
    folder.mkdir(mode=0o700, exist_ok=True)
    info = folder.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise ValueError("Нужна личная папка статусов с правами 700")
    fd = os.open(folder / ".codex.lock", os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600)
    try:
        attr = os.fstat(fd)
        if not stat.S_ISREG(attr.st_mode) or attr.st_uid != os.getuid() or attr.st_mode & 0o077:
            raise ValueError("Неверные права блокировки")
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BaseException:
        os.close(fd)
        raise
    return fd


def sync(home, folder, watch):
    try:
        fd = claim(folder)
    except BlockingIOError:
        raise ValueError("Наблюдение уже запущено") from None
    previous = None
    last_export = 0.0
    try:
        while True:
            cards = collect(home)
            if cards != previous or time.monotonic() - last_export >= 25:
                export(folder, cards, watch)
                last_export = time.monotonic()
                if previous is None:
                    print(f"Чатов в снимке — {len(cards)}. Активных — {sum(t['state']=='running' for t in cards)}.", flush=True)
                previous = cards
            if not watch:
                return
            time.sleep(4)
    except KeyboardInterrupt:
        pass
    finally:
        try:
            if watch and previous is not None:
                export(folder, previous, False)
                print("Наблюдение остановлено. Сохранён снимок.")
        finally:
            os.close(fd)


def stop(*_):
    raise KeyboardInterrupt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--home",type=Path,default=Path(os.environ.get("CODEX_HOME") or Path.home()/".codex"))
    parser.add_argument("--folder",type=Path,default=DEFAULT_FOLDER)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--watch",action="store_true",help="Обновлять, пока открыто окно терминала")
    mode.add_argument("--once",action="store_true",help="Только снимок, затем выход")
    args = parser.parse_args()
    os.umask(0o077)
    for event in (signal.SIGTERM,signal.SIGHUP):
        signal.signal(event,stop)
    if args.watch:
        print("YSKlanet · Обновление каждые 4 секунды. Для остановки нажмите Control+C.",flush=True)
    try:
        sync(args.home,args.folder,args.watch)
    except (OSError, sqlite3.Error, ValueError, TypeError) as error:
        sys.exit("YSKlanet · " + (str(error) if isinstance(error,ValueError) else
                "Проверьте доступ и версию локальных баз Codex. " + type(error).__name__))


if __name__ == "__main__":
    main()
