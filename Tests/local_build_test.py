"""Offline local build tests. No compiler, installer or app is launched here."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from io import StringIO
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).absolute().parents[1] / "Tools"))
import local as build


class LocalBuildTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve() / "Проекты 07"
        for name in build.PARTS:
            (self.root / name).mkdir(parents=True)
        for name in ("test.sh", "build.sh", "plans-test.sh", "windows.sh", "stay-awake-test.sh",
                     "vitals-test.sh", "storage-test.sh", "link-test.sh", "traffic-test.sh"):
            script = self.root / "Tools" / name
            script.write_bytes(b"example")
            script.chmod(0o700)

    def perform(self, check=False, failure=None, lang=0):
        self.commands = []

        def run(*args, **kwargs):
            self.commands.append(args[0])
            self.assertEqual(kwargs["cwd"], self.root)
            self.assertEqual(kwargs["stdin"], subprocess.DEVNULL)
            self.assertNotIn("shell", kwargs)
            self.assertNotIn("SERVICE_TOKEN", kwargs["env"])
            return subprocess.CompletedProcess(args, int(len(self.commands) == failure), b"PASS example\n")

        with patch.object(build, "requires_tools"), patch.object(build.subprocess, "run", run), \
                patch.dict(os.environ, {"SERVICE_TOKEN": "fixture"}), redirect_stdout(StringIO()) as out:
            build.perform(self.root, lang, check)
            return out.getvalue()

    def test_globs_use_the_same_order_in_different_locales(self):
        # Exercise only the fixed locale prologue and the actual paths, never the build commands.
        prologue = "unset LC_ALL\nexport LC_COLLATE=C LC_CTYPE=en_US.UTF-8\n"
        base = Path(__file__).absolute().parents[1]
        for script, folder in (("build.sh", "Sources"), ("windows.sh", "Windows")):
            contents = (base / "Tools" / script).read_text()
            self.assertIn(prologue, contents.split("cd ", 1)[0])
            self.assertIn(folder + "/*.swift", contents)
            wanted = sorted(str(path.relative_to(base)) for path in (base / folder).glob("*.swift"))
            self.assertTrue(wanted)
            for locale in ("C", "en_US.UTF-8", "ru_RU.UTF-8"):
                actual = subprocess.check_output(
                    ["/bin/bash", "-c", prologue + 'printf "%s\\n" ' + folder + '/*.swift'],
                    cwd=base, env=dict(build.clean_environment(), LC_ALL=locale), text=True)
                self.assertEqual(actual.splitlines(), wanted)

    def test_check_only(self):
        self.assertIn("Проверка пройдена", self.perform(check=True))
        self.assertEqual(self.commands, [(*build.PYTHON, "--source")])
        self.assertTrue(all(not (self.root / n).exists() for n in build.OUTPUTS))

    def test_offline_build(self):
        self.assertIn("Open Release/YSKlanet.app", self.perform(lang=1))
        self.assertEqual(self.commands, [(*build.PYTHON, "--source"), ("./Tools/test.sh",),
                                         ("./Tools/stay-awake-test.sh",), ("./Tools/vitals-test.sh",),
                                         ("./Tools/storage-test.sh",), ("./Tools/link-test.sh",),
                                         ("./Tools/traffic-test.sh",), ("./Tools/plans-test.sh",),
                                         ("./Tools/build.sh", "--universal"),
                                         build.PYTHON])
        for name in build.OUTPUTS:
            self.assertEqual((self.root / name).stat().st_mode & 0o777, 0o700)
        with self.assertRaises(build.Stop):
            self.perform()
        self.assertFalse(self.commands)

    def test_incomplete_measurement_suite_stops_before_build(self):
        for name in ("stay-awake-test.sh", "vitals-test.sh", "storage-test.sh", "link-test.sh", "traffic-test.sh"):
            with self.subTest(script=name):
                script = self.root / "Tools" / name
                script.chmod(0o600)
                with self.assertRaises(build.Stop):
                    self.perform()
                self.assertFalse(self.commands)
                script.chmod(0o700)

    def test_existing_output(self):
        old = self.root / "Release"
        old.write_bytes(b"do not replace")
        with self.assertRaises(build.Stop):
            self.perform()
        self.assertEqual(old.read_bytes(), b"do not replace")
        self.assertFalse(self.commands)

    def test_broken_symlink(self):
        (self.root / ".build").symlink_to(self.root / "missing")
        with self.assertRaises(build.Stop):
            self.perform()
        self.assertFalse(self.commands)

    def test_linked_source(self):
        (self.root / "Sources/test.swift").symlink_to(self.root / "Tests")
        with self.assertRaises(build.Stop):
            self.perform()
        self.assertFalse(self.commands)

    def test_missing_mode(self):
        (self.root / "Tools/windows.sh").chmod(0o600)
        with self.assertRaises(build.Stop):
            self.perform()
        self.assertFalse(self.commands)

    def test_verifier_refusal(self):
        with self.assertRaises(build.Stop):
            self.perform(failure=1)
        self.assertEqual(len(self.commands), 1)
        self.assertTrue(all(not (self.root / n).exists() for n in build.OUTPUTS))

    def test_failed_tests(self):
        with self.assertRaises(build.Stop):
            self.perform(failure=3)
        self.assertEqual(len(self.commands), 3)

    def test_clean_environment(self):
        with patch.dict(os.environ, {"TMPDIR": str(self.root), "BASH_ENV": "fixture", "PYTHONPATH": "fixture"}):
            self.root.chmod(0o755)
            self.assertEqual(set(build.clean_environment()), {"PATH", "LC_ALL", "HOME"})
            self.root.chmod(0o700)
            self.assertEqual(build.clean_environment()["TMPDIR"], str(self.root) + "/")
            self.assertEqual(build.clean_environment()["PATH"], "/usr/bin:/bin:/usr/sbin:/sbin")

    @patch.object(build.sys, "platform", "darwin")
    @patch.object(build.os, "geteuid", return_value=0)
    def test_refuse_privileged_user(self, mock_id):
        with self.assertRaises(build.Stop), patch.object(build, "query") as q:
            build.requires_tools()
        q.assert_not_called()

    @patch.object(build.sys, "platform", "darwin")
    @patch.object(build.os, "geteuid", return_value=501)
    def test_compiler_version(self, mock_id):
        with self.assertRaises(build.Stop), patch.object(build, "query", side_effect=["14.2", "CLT",
                                                                  "Apple Swift version 5.9", "14.1"]):
            build.requires_tools()


if __name__ == "__main__":
    unittest.main()
