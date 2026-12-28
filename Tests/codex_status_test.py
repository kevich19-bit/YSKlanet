"""Offline checks with synthetic databases and no changes to the user's Codex app."""
import json
from pathlib import Path
import sqlite3
import os
import signal
import subprocess
import sys
import tempfile
import time
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0,str(Path(__file__).resolve().parents[1] / "Tools"))
import codex_status as feed


class FeedTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.out = self.root / "YSK Status"
        self.path = self.out / "codex.json"
        self.state = self.root / feed.STATE
        self.history = self.root / feed.HISTORY
        self.sql(self.state, """
        CREATE TABLE projects(id,name);
        CREATE TABLE project_roots(project_id,path);
        CREATE TABLE threads(id,cwd,name,project_id,updated_at,creator_account_id,archived,thread_source,
                             first_user_message,title,preview);
        INSERT INTO projects VALUES('a','Sample'),('b','Other');
        INSERT INTO project_roots VALUES('a','/working'),('b','/working/nested');
        INSERT INTO threads VALUES('root','/working/nested/d','Visible title',NULL,100,'one',0,'user','private','private','private'),
         ('second','/working',NULL,NULL,50,'one',0,'user','private','private','private'),
         ('archive','/working','private',NULL,80,'one',1,'user','private','private','private'),
         ('child','/working','private',NULL,70,'one',0,'subagent','private','private','private'),
         ('no-project','/workingElse','Loose',NULL,60,'one',0,'user','private','private','private');
        """)
        self.sql(self.history, """
        CREATE TABLE thread_turns(thread_id,turn_id,rollout_ordinal,status,started_at,completed_at,error_json);
        INSERT INTO thread_turns VALUES ('root','x',1,'completed',10,20,'private'),
         ('root','y',2,'inProgress',90,NULL,'private'),('second','z',1,'interrupted',40,50,'private');
        CREATE TABLE thread_items(item_json);
        INSERT INTO thread_items VALUES ('private');
        """)

    def sql(self,path,txt):
        db = sqlite3.connect(path)
        db.executescript(txt)
        db.close()

    def test_metadata(self):
        feed.sync(self.root,self.out,False)
        raw = self.path.read_text()
        self.assertNotIn("private",raw)
        self.assertNotIn("/working",raw)
        self.assertNotIn("progress",raw)
        self.assertEqual(self.path.stat().st_mode & 0o777,0o600)
        data = json.loads(raw)
        self.assertFalse(data["live"])
        self.assertEqual(len(data["chats"]),3)
        rows = {r["id"]:r for r in data["chats"]}
        self.assertEqual(rows[feed.key("root")]["project"],"Other")
        self.assertEqual(rows[feed.key("root")]["state"],"running")
        self.assertEqual(rows[feed.key("second")]["state"],"cancelled")
        self.assertEqual(rows[feed.key("no-project")]["project"],"Без проекта")
        self.assertEqual(rows[feed.key("no-project")]["state"],"unknown")

    def test_access(self):
        for path, query in [(self.state,"SELECT title FROM threads"),(self.state,"SELECT preview FROM threads"),
                            (self.history,"SELECT item_json FROM thread_items"),(self.history,"SELECT error_json FROM thread_turns"),
                            (self.state,"UPDATE threads SET name='override'")]:
            with feed.database(path) as db, self.assertRaises(sqlite3.DatabaseError):
                db.execute(query)

    def test_missing_column(self):
        feed.sync(self.root,self.out,False)
        prior = self.path.read_bytes()
        self.sql(self.state,"ALTER TABLE threads RENAME COLUMN name TO ren;")
        with self.assertRaises(sqlite3.DatabaseError):
            feed.sync(self.root,self.out,False)
        self.assertEqual(prior,self.path.read_bytes())

    def test_account(self):
        self.sql(self.state,"UPDATE threads SET creator_account_id='two' WHERE id='root'")
        with self.assertRaises(ValueError):
            feed.collect(self.root)

    def test_monitor(self):
        proc = subprocess.Popen([sys.executable,"-I",feed.__file__,"--home",self.root,"--folder",self.out,"--watch"],
                                stdout=subprocess.DEVNULL)
        def wait(target):
            for _ in range(120):
                if self.path.is_file():
                    data = json.loads(self.path.read_text())
                    if target(data):
                        return True
                time.sleep(.06)
            return False
        try:
            self.assertTrue(wait(lambda d:d["live"]))
            with self.assertRaises(ValueError):
                feed.sync(self.root,self.out,False)
            self.sql(self.history,"UPDATE thread_turns SET status='completed',completed_at=110 WHERE turn_id='y'")
            self.assertTrue(wait(lambda d:d["chats"][0]["state"]=="answered"))
        finally:
            proc.send_signal(signal.SIGINT)
            proc.wait(timeout=5)
        self.assertEqual(proc.returncode,0)
        self.assertFalse(json.loads(self.path.read_text())["live"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
