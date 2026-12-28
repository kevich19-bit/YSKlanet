"""Behavior checks with isolated fixtures and a mocked Homebrew. No process runs."""
import importlib.util
import json
import os
import time
from pathlib import Path
import tempfile
import contextlib
import io
import unittest
from unittest.mock import patch, Mock

src = Path(__file__).resolve().parents[1] / "Tools/brew_plan.py"
spec = importlib.util.spec_from_file_location("brew_plan", src)
tool = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tool)


class Review(unittest.TestCase):
    def setUp(self):
        self.home = tempfile.TemporaryDirectory()
        self.addCleanup(self.home.cleanup)
        self.root = Path(self.home.name).resolve(strict=True)
        self.path = self.root / "plan.json"
        self.line = dict(name="testlib@2", installed=["1.2"], reported="2.0")
        self.plan = dict(format="ysklanet.brew.1", kind="Cellar", entries=[self.line])
        self.rows = [dict(name="testlib@2", current_version="2.0", installed_versions=["1.2"], pinned=False)]
        self.path.write_text(json.dumps(self.plan))
        self.path.chmod(0o600)
        self.item = self.root / "Cellar/testlib@2/1.2"
        self.item.mkdir(parents=True)

    def test_roundtrip(self):
        self.assertEqual(tool.read_plan(self.path), self.plan)
        tool.match_report(self.rows, self.plan)
        tool.check_installed(self.root, self.plan)

    def test_never_launch_on_review(self):
        with patch.object(tool.subprocess, "run") as run, patch.object(tool.sys, "argv", ["review", str(self.path)]):
            self.assertEqual(tool.main(), 0)
            run.assert_not_called()

    def test_no_option_command_or_path(self):
        for name in ["-runtime", "x/../y", "x;y", "a..b", "foo bar", "foo\n", "a$(id)", "Ж", "x"*91]:
            with self.assertRaises(tool.Stopped):
                tool.decode(json.dumps(dict(self.plan, entries=[dict(self.line, name=name)])).encode())

    def test_limits(self):
        for change in [dict(entries=[]), dict(entries=[self.line]*13), dict(kind="brew"), dict(command="foo"),
                       dict(entries=[self.line, self.line]), dict(format="unknown")]:
            with self.assertRaises(tool.Stopped):
                tool.decode(json.dumps(dict(self.plan, **change)).encode())
        for entry in [dict(reported="1.2"), dict(installed=["a", "a"]), dict(installed=["invalid\n"]),
                      dict(reported="latest"), dict(reported="x;foo"), dict(path="file")]:
            with self.assertRaises(tool.Stopped):
                tool.decode(json.dumps(dict(self.plan, entries=[dict(self.line, **entry)])).encode())
        with self.assertRaises(tool.Stopped):
            tool.decode(b'{"kind":"Cellar","kind":"Caskroom"}')
        with self.assertRaises(tool.Stopped):
            tool.decode(b'a' * (tool.MAX_BYTES + 1))

    def test_file_boundaries(self):
        self.path.chmod(0o666)
        with self.assertRaises(tool.Stopped):
            tool.read_plan(self.path)
        self.path.chmod(0o600)
        other = self.root / "other.json"
        other.symlink_to(self.path)
        with self.assertRaises(OSError):
            tool.read_plan(other)
        self.item.rename(self.root / "Cellar/testlib@2/1.3")
        with self.assertRaises(tool.Stopped):
            tool.check_installed(self.root, self.plan)

    def test_report_drift(self):
        for fields in [dict(name="vendor/tap/testlib@2"), dict(current_version="2.1"),
                       dict(pinned=True), dict(installed_versions=["1.1"]), dict(installed_versions=["1.2", "1.2"]), dict(pinned=1)]:
            with self.assertRaises(tool.Stopped):
                tool.match_report([dict(self.rows[0], **fields)], self.plan)
        with self.assertRaises(tool.Stopped):
            tool.match_report(self.rows*2, self.plan)

    def test_disabled_noninteractive(self):
        with patch.object(tool.sys.stdin, "isatty", return_value=False), patch.object(tool.subprocess, "run") as run:
            with self.assertRaises(tool.Stopped):
                tool.apply(self.plan)
            with self.assertRaises(tool.Stopped):
                tool.apply(dict(self.plan, kind="Caskroom"))
            run.assert_not_called()

    def test_no_short_apply(self):
        for suffix in ("--a", "--ap", "--app", "--appl"):
            with patch.object(tool.sys, "argv", ["review", str(self.path), suffix]), patch.object(tool, "apply") as apply:
                with self.assertRaises(SystemExit), contextlib.redirect_stderr(io.StringIO()):
                    tool.main()
                apply.assert_not_called()

    def test_bounded_report(self):
        for data in (b"", b"xyz", b"12345", b"123456"):
            rd, wr = os.pipe()
            with os.fdopen(rd, "rb") as stream, patch.object(tool, "MAX_REPORT", 5):
                os.write(wr, data)
                os.close(wr)
                if 1 <= len(data) <= 5:
                    self.assertEqual(tool.read_output(stream, time.monotonic() + 1), data)
                else:
                    with self.assertRaises(tool.Stopped):
                        tool.read_output(stream, time.monotonic() + 1)

    def test_query_deadline(self):
        rd, wr = os.pipe()
        with os.fdopen(rd, "rb") as stream, os.fdopen(wr, "wb"):
            with self.assertRaises(tool.Stopped):
                tool.read_output(stream, time.monotonic() - 0.1)

    def test_live_versions(self):
        rd, wr = os.pipe()
        with os.fdopen(rd, "rb") as stream, patch.object(tool.subprocess, "Popen") as start:
            os.write(wr, json.dumps(dict(formulae=self.rows)).encode())
            os.close(wr)
            query = start.return_value.__enter__.return_value
            query.stdout = stream
            query.wait.return_value = 1
            query.poll.return_value = 1
            program = self.root / "bin/brew"
            result = tool.live_versions(self.root, program, tool.environment(), ["testlib@2"], self.plan)
            self.assertEqual(result, [("testlib@2", ("1.2",), "2.0")])
            self.assertEqual(start.call_args.args[0], [str(program), "outdated", "--json=v2", "--formula", "testlib@2"])
            query.kill.assert_not_called()

    def test_confirmation_gate(self):
        command = (self.root, self.root / "bin/brew", (10, 20, 30, 40))
        simulated = Mock(returncode=1, stdout=json.dumps(dict(formulae=self.rows)).encode())
        with patch.object(tool.sys.stdin, "isatty", return_value=True), \
             patch.object(tool.sys.stdout, "isatty", return_value=True), \
             patch.object(tool.sys.stderr, "isatty", return_value=True), \
             patch.object(tool, "checked_brew", return_value=command), \
             patch.object(tool, "live_versions", return_value=["2.0"]) as live, \
             patch.object(tool.subprocess, "run", return_value=simulated) as run:
            with patch("builtins.input", return_value="no"), self.assertRaises(tool.Stopped):
                tool.apply(self.plan)
            self.assertEqual(run.call_count, 1)
            self.assertEqual(live.call_count, 1)
            self.assertIn("--dry-run", run.call_args.args[0])
            self.assertEqual(run.call_args.args[0], [str(command[1]), "upgrade", "--dry-run", "--formula", "testlib@2"])
            live.reset_mock()
            run.reset_mock()
            with patch("builtins.input", return_value="UPGRADE testlib@2"):
                tool.apply(self.plan)
            self.assertEqual(run.call_count, 2)
            self.assertEqual(live.call_count, 2)
            self.assertEqual(run.call_args.args[0], [str(command[1]), "upgrade", "--formula", "testlib@2"])
            for call in run.call_args_list:
                self.assertNotIn("shell", call.kwargs)
                self.assertEqual(call.kwargs["env"]["HOMEBREW_NO_ANALYTICS"], "1")
            run.reset_mock()
            live.side_effect = [["2.0"], ["2.1"]]
            with patch("builtins.input", return_value="UPGRADE testlib@2"), self.assertRaises(tool.Stopped):
                tool.apply(self.plan)
            self.assertEqual(run.call_count, 1)
            self.assertIn("--dry-run", run.call_args.args[0])


if __name__ == "__main__":
    unittest.main()
