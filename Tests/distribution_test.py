"""Distribution guard rails. All external command calls in this file are simulated."""
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
import distribute as dist
import verify


class DistributionTests(unittest.TestCase):
    def setUp(self):
        self.args = SimpleNamespace(team="ABCDEFGHIJ", identity="A"*40, profile="LocalNotary")
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.work = Path(self.tmp.name).resolve()
        self.folder = self.work / "YSKlanet"
        self.receipt = self.folder / dist.MAIN / "Contents" / "Resources" / "Windows.sha256"
        self.receipt.parent.mkdir(parents=True)
        self.receipt.write_bytes(b"0"*195)
        for name in ("MacOS/OrbitWindows", "Info.plist", "_CodeSignature/CodeResources"):
            item = self.folder / dist.HELPER / "Contents" / name
            item.parent.mkdir(parents=True, exist_ok=True)
            item.write_bytes(name.encode())

    def test_allowed_parameters(self):
        dist.credentials(self.args)
        for field, value in (("team", "-"), ("profile", "--help"), ("profile", "x/y"), ("identity", "-"),
                             ("identity", "Developer ID Application"), ("team", "12345678")):
            with self.subTest(field=field, value=value):
                bad = SimpleNamespace(**vars(self.args))
                setattr(bad, field, value)
                with self.assertRaises(ValueError):
                    dist.credentials(bad)

    def test_team_identity(self):
        line = '  1) ' + self.args.identity + ' "Developer ID Application: Example (ABCDEFGHIJ)"\n'
        match = lambda text: dist.identity_matches(text, self.args.identity, self.args.team)
        self.assertTrue(match(line))
        self.assertFalse(match(line.replace("ABCDE", "ZZZAB")))
        self.assertFalse(match(line.replace("Application", "Installer")))
        self.assertFalse(match(line.replace("A"*40, "B"*40)))
        self.assertFalse(match(line.replace("Developer ID Application", "Apple Development")))
        self.assertFalse(match(line.rstrip()+" (invalid)"))

    def test_adhoc_never_distributable(self):
        report = ("TeamIdentifier=ABCDEFGHIJ\nAuthority=Developer ID Application: Example (ABCDEFGHIJ)\n"
                  "Authority=Developer ID Certification Authority\nAuthority=Apple Root CA\nTimestamp=Jan 1\n")
        self.assertTrue(verify.trusted_report(report, self.args.team))
        for part in report.splitlines():
            self.assertFalse(verify.trusted_report(report.replace(part, ""), self.args.team))
        self.assertFalse(verify.trusted_report(report + "Signature=adhoc\n", self.args.team))

    def test_signing_order(self):
        sequence = []
        def check(*args):
            sequence.append(Path(args[-1]).name)
            self.assertIn("--timestamp", args)
            self.assertIn("runtime", args)
            if args[-1].name == dist.HELPER:
                self.assertNotIn("--entitlements", args)
                item = args[-1] / "Contents" / "MacOS" / "OrbitWindows"
                item.write_bytes(b"signed")
            else:
                self.assertIn("--entitlements", args)
                self.assertEqual(self.receipt.read_bytes(), dist.seal(self.folder))
        with patch.object(dist, "tool", side_effect=check), patch.object(verify, "bundle"), patch.object(verify, "verify_pair"):
            dist.sign(self.folder, self.args)
        self.assertEqual(sequence, [dist.HELPER, dist.MAIN])
        self.assertEqual(len(self.receipt.read_bytes()), 195)

    def test_rejection_stops_staple(self):
        for state in (b'{"status":"Rejected"}', b'{"status":"Pending"}', b"[]", b"!"):
            with patch.object(dist, "archive"), patch.object(dist, "tool", return_value=state) as call:
                with self.assertRaises(ValueError):
                    dist.notarize(self.folder, self.work, self.args)
                self.assertEqual(call.call_count, 1)
                self.assertIn("submit", call.call_args.args)

    def test_both_tickets_and_gatekeeper(self):
        with patch.object(dist, "archive"), patch.object(verify, "verify_pair"), \
                patch.object(dist, "tool", return_value=b'{"status":"Accepted"}') as call:
            dist.notarize(self.folder, self.work, self.args)
            for name in dist.ORIGINALS:
                app = self.folder / name
                for flag in ("staple", "validate", "--assess", "distribution"):
                    self.assertTrue(any(flag in args.args and args.args[-1] == app for args in call.call_args_list))

    def test_check_signing_private_and_offline(self):
        for kind, allowed in (("Developer ID Application", True), ("Apple Development", False)):
            line = '  1) ' + self.args.identity + ' "' + kind + ': TestOwner (ABCDEFGHIJ)"\n'
            with patch.object(dist, "tool", side_effect=[line.encode(), b"ok", b"ok"]) as calls, \
                    patch("builtins.print") as output, patch.object(sys, "argv", ["test", "--check-signing"]):
                if allowed:
                    dist.main()
                else:
                    with self.assertRaises(ValueError):
                        dist.main()
                for token in ("TestOwner", self.args.identity, self.args.team):
                    self.assertNotIn(token, str(output.call_args_list))
                self.assertEqual([call.args[1] for call in calls.call_args_list], ["find-identity", "--find", "--find"])

    def test_rehearsal_seals_staged_copies_only(self):
        with patch.object(dist, "tool") as calls, patch.object(verify, "bundle"), patch.object(verify, "verify_pair") as pair:
            dist.sign(self.folder, None, rehearsal=True)
            self.assertEqual(self.receipt.read_bytes(), dist.seal(self.folder))
            self.assertEqual([call.args[-1] for call in calls.call_args_list],
                             [self.folder / dist.HELPER, self.folder / dist.MAIN])
            for call in calls.call_args_list:
                self.assertIn("--timestamp=none", call.args)
                self.assertEqual(call.args[call.args.index("--sign")+1], "-")
            pair.assert_called_once_with(self.folder / dist.MAIN, self.folder / dist.HELPER, None)
            with self.assertRaises(ValueError):
                dist.sign(self.folder, self.args, rehearsal=True)

    def test_rehearsal_cannot_submit_or_publish(self):
        with patch.object(sys, "argv", ["test", "--rehearse"]), patch.object(dist, "private_parent"), \
                patch.object(dist, "ROOT", self.work), patch.object(dist, "tool"), patch.object(verify, "verify_pair"), \
                patch.object(dist, "sign") as sign, patch.object(dist, "stage", return_value=self.folder), \
                patch.object(dist, "notarize") as upload, patch.object(dist, "publish_local") as publish, \
                patch.object(dist, "archive"), patch.object(dist, "roundtrip"), patch("builtins.print"):
            (self.work / ".build").mkdir()
            dist.main()
            sign.assert_called_once_with(self.folder, None, rehearsal=True)
            upload.assert_not_called()
            publish.assert_not_called()

    def test_files_not_overwritten(self):
        path = self.work / "sample.zip"
        path.write_bytes(b"prior")
        with self.assertRaises(ValueError):
            dist.archive(self.folder, path)
        self.assertEqual(path.read_bytes(), b"prior")


if __name__ == "__main__":
    unittest.main(verbosity=2)
