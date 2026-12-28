"""Integration checks with a temporary feed. Run with python3 Tests/status_test.py."""
import json
import os
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "Skills/ysklanet-status/scripts/status.py"


class StatusTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.folder = Path(directory.name) / "YSK Status"
        self.path = self.folder / "status.json"
        self.call("init")

    def call(self, *args, data="", fail=False):
        result = subprocess.run([sys.executable, SCRIPT, "--folder", self.folder, *args],
                                text=True, input=data, capture_output=True)
        self.assertEqual(result.returncode == 0, not fail, result.stderr)
        return result.stdout

    def start(self, name):
        return self.call("set", name, "running", "--title", "Test", "--detail", "One", "--units", "2", "3")

    def test_update(self):
        self.assertEqual(json.loads(self.start("one"))["progress"], 66)
        self.call("set", "one", "review", "--detail", "Check")
        self.assertNotIn("progress", json.loads(self.call("show","one")))
        self.call("set", "one", "complete", "--detail", "OK")
        jobs = json.loads(self.call("show"))
        self.assertEqual(len(jobs),1)
        self.assertEqual(jobs[0]["progress"],100)
        self.assertEqual(self.folder.stat().st_mode & 0o777, 0o700)
        self.assertEqual(self.path.stat().st_mode & 0o777, 0o600)
        self.assertEqual(json.loads(self.start("one"))["progress"],66)

    def test_concurrent(self):
        with ThreadPoolExecutor(5) as pool:
            list(pool.map(self.start, [f"job-{i}" for i in range(20)]))
        self.assertEqual(len(json.loads(self.call("show"))),20)

    def test_stream(self):
        self.start("render")
        self.call("frames","render","1200",data="frame= 720\nprogress=continue\n")
        self.assertEqual(json.loads(self.call("show","render"))["progress"],60)
        self.call("frames","render","1200",data="frame=1200\nprogress=end\n")
        job = json.loads(self.call("show","render"))
        self.assertEqual((job["progress"],job["state"]),(99,"running"))
        self.call("frames","render","1200",data="",fail=True)

    def test_agent(self):
        path = self.folder.parent / "queue.sqlite3"
        db = sqlite3.connect(path)
        db.executescript("""
        CREATE TABLE tasks(id,command,status,updated);
        CREATE TABLE task_steps(task_id,position,state);
        INSERT INTO tasks VALUES ('alpha','private-text','running','2026-01-03T22:00:00+00:00');
        INSERT INTO task_steps VALUES ('alpha',1,'done'),('alpha',2,'running');
        """)
        db.close()
        self.call("sync-agent","--db",path)
        self.assertNotIn("private-text",self.path.read_text())
        self.assertEqual(json.loads(self.call("show","ysk-alpha"))["progress"],50)

    def test_invalid(self):
        self.start("job")
        for args in [("--progress","100"),("--units","1","0"),("--progress","-1")]:
            self.call("set","job","running","--detail","test",*args,fail=True)
        self.assertEqual(json.loads(self.call("show","job"))["progress"],66)
        self.path.write_bytes(b"bad")
        self.call("init",fail=True)
        self.assertEqual(self.path.read_bytes(),b"bad")
        self.path.unlink()
        self.path.symlink_to(SCRIPT)
        self.call("init",fail=True)

    def test_tokens(self):
        self.start("render")
        update = ("set","render","running","--detail","test")
        self.call(*update,"--tokens","1200","350","--token-budget","5000")
        self.call("frames","render","1200",data="frame= 720\nprogress=continue\n")
        read = lambda: json.loads(self.call("show","render"))
        self.assertEqual(read()["usage"],dict(input=1200,output=350,budget=5000))
        self.call(*update,"--tokens","1500","390")
        self.call("set","render","complete","--detail","done")
        self.assertEqual(read()["usage"], dict(input=1500,output=390,budget=5000))
        self.call(*update,"--clear-usage")
        self.assertNotIn("usage",read())
        self.call(*update,"--tokens","1000000000","0")
        self.assertEqual(read()["usage"],dict(input=10**9,output=0))

    def test_invalid_usage(self):
        self.start("job")
        for args in [("--tokens","1","-1"),("--token-budget","1"),("--tokens","1000000001","1"),
                     ("--tokens","1","1","--token-budget","0"),("--tokens","0","0","--clear-usage")]:
            self.call("set","job","running","--detail","test",*args,fail=True)
        data = json.loads(self.path.read_text())
        self.assertNotIn("usage",data["tasks"][0])
        for corrupt in [dict(usage=dict(input=True,output=1)),dict(usage=dict(input=1,output=1,budget=2.2)),
                        dict(usage=dict(input=1,output=0,raw="never")),dict(threadKey="chat")]:
            invalid = dict(data,tasks=[dict(data["tasks"][0],**corrupt)])
            self.path.write_text(json.dumps(invalid))
            self.call("show",fail=True)

    def test_links_and_results(self):
        self.start("private")
        doc = self.folder.parent / "notes.md"
        doc.write_text("test")
        args = ("set","private","complete","--detail","Test","--result",doc)
        twin = doc.with_name("copy.md")
        os.link(doc,twin)
        self.call(*args,fail=True)
        twin.unlink()
        doc.chmod(0o700)
        self.call(*args,fail=True)
        doc.unlink()
        doc.symlink_to(self.path)
        self.call(*args,fail=True)
        doc.unlink()
        os.mkfifo(doc)
        self.call(*args,fail=True)
        self.assertEqual(list(self.folder.glob("result-*")),[])
        os.link(self.path,twin)
        self.call("show",fail=True)

    def test_result(self):
        self.start("job")
        source = self.folder.parent / "note.md"
        source.write_text("test")
        args = ("set","job","complete","--detail","Test","--result")
        self.call(*args,SCRIPT,fail=True)
        self.call(*args,source)
        name = json.loads(self.call("show","job"))["result"]
        self.assertEqual((self.folder / name).read_text(),"test")


if __name__ == "__main__":
    unittest.main(verbosity=2)
