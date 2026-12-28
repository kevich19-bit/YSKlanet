#!/usr/bin/env python3
"""Local synthetic-only tests. No editor, agent or process discovery."""
import concurrent.futures
import json
import hashlib
import pathlib
import sys
import subprocess
import tempfile
import time
import unittest

TOOL = pathlib.Path(__file__).resolve().parents[1] / "Tools" / "activity.py"


class ActivityTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = pathlib.Path(tmp.name).resolve()
        self.folder = self.root / "source"
        self.path = self.folder / "activity.json"
        self.original = self.folder / "status.json"
        self.invoke("init")

    def invoke(self, *args, data=b"", success=True):
        result = subprocess.run([sys.executable, "-I", "-B", str(TOOL), "--folder", str(self.folder), *args],
                                input=data, capture_output=True, timeout=5)
        self.assertEqual(result.returncode == 0, success, result.stderr)
        self.assertEqual(result.stdout, b"")
        self.assertNotIn(b"secret", result.stderr)
        self.assertNotIn(b"Traceback", result.stderr)
        return result

    def rows(self):
        self.assertEqual(self.path.stat().st_mode & 0o7777, 0o600)
        return json.loads(self.path.read_bytes())["events"]

    def test_scoped(self):
        self.assertEqual(self.folder.stat().st_mode & 0o7777, 0o700)
        self.assertEqual(self.original.stat().st_mode & 0o7777, 0o600)
        self.assertEqual(self.rows(), [])
        custom = b'{"version":1,"tasks":[],"note":"secret"}'
        self.original.write_bytes(custom)
        self.invoke("init")
        self.invoke("emit", "generation", "job.secret", "running", "--units", "25", "40", "--label", "Отбор 2")
        self.assertEqual(self.rows()[0]["done"], 25)
        self.invoke("emit", "generation", "job.secret", "complete")
        self.assertEqual(len(self.rows()), 1)
        self.assertEqual(self.rows()[0]["label"], "Отбор 2")
        self.assertNotIn(b"secret", self.path.read_bytes())
        self.assertEqual(self.original.read_bytes(), custom)

    def test_hooks(self):
        for app in ("codex", "claude"):
            for name, state in [("UserPromptSubmit", "running"), ("PermissionRequest", "waiting"),
                                ("PostToolUse", "running"), ("Stop", "review"), ("StopFailure", "failed")]:
                value = dict(hook_event_name=name, session_id="secret", prompt="secret", tool_input={"cmd": "secret"},
                             cwd="/private/secret", last_assistant_message="secret", transcript_path="secret")
                result = self.invoke("hook", app, data=json.dumps(value).encode())
                self.assertEqual(result.stderr, b"")
                self.assertNotIn(b"secret", self.path.read_bytes())
                row = next(r for r in self.rows() if r["source"] == app)
                self.assertEqual(set(row), {"source", "key", "started", "updated", "state"})
                self.assertEqual(row["state"], state)
                self.assertEqual(row["key"], hashlib.sha256(b"secret").hexdigest()[:24])
        self.assertEqual(len(self.rows()), 2)
        self.invoke("clear", "codex")
        self.assertEqual(self.rows()[0]["source"], "claude")
        self.invoke("clear", "claude", "secret")
        self.assertFalse(self.rows())

    def test_fail_open_hooks(self):
        for raw in (b"secret", b"secret"*50000, b"\xff", b"[]", b"["*1400, b'{"session_id":"x","hook_event_name":"Future"}',
                    b'{"hook_event_name":"Stop","session_id":"secret","agent_id":"x"}',
                    b'{"session_id":"bad","session_id":"good","hook_event_name":"Stop"}'):
            self.assertEqual(self.invoke("hook", "codex", data=raw).stderr, b"")
        self.assertFalse(self.rows())

    def test_stream(self):
        self.invoke("frames", "clip", "--total", "64", "--label", "Кино", data=b"frame=1\nprivate=secret\nframe= 64\nprogress=end\n")
        row = self.rows()[0]
        self.assertEqual((row["state"], row["done"], row["total"]), ("review", 64, 64))
        self.invoke("frames", "clip", "--total", "13", data=b"frame=14\n", success=False)
        self.invoke("frames", "clip", "--total", "13", data=b"progress=end\n", success=False)
        self.assertEqual(self.rows()[0], row)
        self.assertNotIn(b"secret", self.path.read_bytes())

    def test_renderer_can_finish_when_adapter_rejects_input(self):
        # A writer should see no EPIPE even when the first update is invalid.
        with tempfile.TemporaryFile() as log:
            command = [sys.executable, "-I", "-B", str(TOOL), "--folder", str(self.folder),
                       "frames", "clip", "--total", "10"]
            with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=log, stderr=log) as reader:
                reader.stdin.write(b"frame=11\n")
                for _ in range(32):
                    reader.stdin.write(b"frame=13\nprivate=secret\n" * 2048)
                reader.stdin.close()
                self.assertEqual(reader.wait(timeout=4), 1)
            log.seek(0)
            self.assertNotIn(b"secret", log.read())
        self.assertEqual(self.rows(), [])

    def test_refusals(self):
        for args in (("--units", "-1", "3"), ("--units", "1", "0"), ("--units", "8", "6"),
                     ("--units", "2", "6"), ("--units", "1", "99999999999"),
                     ("--label", "secret\nline"), ("--label", "a\u202eb"), ("--label", "/private/secret")):
            self.invoke("emit", "render", "r", "complete", *args, success=False)
        self.assertFalse(self.rows())
        self.path.chmod(0o644)
        self.invoke("init", success=False)
        self.path.chmod(0o600)
        self.folder.chmod(0o755)
        self.invoke("init", success=False)

    def test_link_defense(self):
        import os
        kept = self.path.read_bytes()
        new = self.root / "other"
        os.link(self.path, new)
        self.invoke("emit", "render", "one", "complete", success=False)
        self.path.unlink()
        self.path.symlink_to(new)
        self.invoke("init", success=False)
        self.assertEqual(new.read_bytes(), kept)
        self.path.unlink()
        self.path.write_bytes(kept)
        self.path.chmod(0o600)
        lock = self.folder / ".activity.lock"
        lock.unlink()
        lock.symlink_to(new)
        self.invoke("init", success=False)
        lock.unlink()
        (self.root / "alias").symlink_to(self.folder)
        self.folder = self.root / "alias"
        self.invoke("init", success=False)

    def test_atomic(self):
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
            list(pool.map(lambda i: self.invoke("emit", "build", str(i), "queued"), range(24)))
        self.assertEqual(len(self.rows()), 24)
        self.assertEqual(len(set(r["key"] for r in self.rows())), 24)

    def test_retention(self):
        old = int(time.time()*1000)-86400100
        fixture = [{"started": old, "updated": old, "key": "1"*24, "source": "build", "state": "running"}]
        self.path.write_text(json.dumps({"events": fixture, "version": 1}))
        self.invoke("init")
        self.assertFalse(self.rows())
        now = int(time.time()*1000)
        fixture = [dict(fixture[0], started=now-i, updated=now-i, key=f"{i:024x}") for i in range(64)]
        self.path.write_text(json.dumps({"events": fixture, "version": 1}))
        self.invoke("emit", "render", "new", "queued")
        self.assertEqual(len(self.rows()), 64)
        self.assertTrue(any(r["source"] == "render" for r in self.rows()))
        for value in (b"invalid", b" "*65537, b'{"events":[],"version":1,"version":1}', b'{"events":[],"other":3,"version":1}'):
            self.path.write_bytes(value)
            self.invoke("init", success=False)
            self.assertEqual(self.path.read_bytes(), value)


if __name__ == "__main__":
    unittest.main(verbosity=2)
