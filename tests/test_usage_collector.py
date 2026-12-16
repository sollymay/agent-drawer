"""Tests for bin/agent-drawer-usage, the plugin's usage collector.

The collector runs end-to-end against fake XDG directories so no test ever
touches the real opencode.db, Omarchy's shared usage record, or the plugin's
cache. The module has no .py extension, so it is loaded with SourceFileLoader
for the unit tests and run as a subprocess for the end-to-end ones.
"""

import importlib.machinery
import importlib.util
import json
import os
import sqlite3
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

PLUGIN_DIR = Path(__file__).resolve().parents[1]
MOD_PATH = PLUGIN_DIR / "bin" / "agent-drawer-usage"

XDG_KEYS = ("XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME")

LIMITS = [
    {"label": "Rolling (5h)", "percent": 0.49, "resetsAt": "2099-01-01T00:00:00.000Z"},
    {"label": "Weekly (7-day)", "percent": 0.19, "resetsAt": "2099-01-02T00:00:00.000Z"},
    {"label": "Monthly", "percent": 0.09, "resetsAt": "2099-01-03T00:00:00.000Z"},
]

MESSAGE_DATA = json.dumps({
    "model": {"providerID": "opencode", "id": "test-model"},
    "tokens": {"input": 100, "output": 20, "reasoning": 0, "cache": {"read": 30, "write": 0}},
    "cost": 0.01,
})


def load_module():
    loader = importlib.machinery.SourceFileLoader("agent_drawer_usage", str(MOD_PATH))
    spec = importlib.util.spec_from_loader("agent_drawer_usage", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


class IsolatedXdgTestCase(unittest.TestCase):
    """Four throwaway XDG dirs per test, restored afterwards."""

    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory(prefix="agent-drawer-test-")
        root = Path(self._tmp.name)
        self.config, self.data = root / "config", root / "data"
        self.state, self.cache = root / "state", root / "cache"
        for path in (self.config, self.data, self.state, self.cache):
            path.mkdir(parents=True)
        self._saved = {key: os.environ.get(key) for key in XDG_KEYS}
        os.environ.update(self.xdg_env())
        self.mod = load_module()

    def tearDown(self):
        for key, value in self._saved.items():
            if value is None:
                os.environ.pop(key, None)
            else:
                os.environ[key] = value
        self._tmp.cleanup()

    def xdg_env(self):
        return {
            "XDG_CONFIG_HOME": str(self.config),
            "XDG_DATA_HOME": str(self.data),
            "XDG_STATE_HOME": str(self.state),
            "XDG_CACHE_HOME": str(self.cache),
        }

    # ---- fakes

    def set_default_agent(self, agent):
        path = self.config / "omarchy" / "defaults" / "agent"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(agent)

    def write_opencode_db(self):
        db_path = self.data / "opencode" / "opencode.db"
        db_path.parent.mkdir(parents=True, exist_ok=True)
        conn = sqlite3.connect(db_path)
        try:
            conn.execute(
                "CREATE TABLE session_message ("
                "id TEXT PRIMARY KEY, session_id TEXT, type TEXT, data TEXT, time_created INTEGER)"
            )
            conn.execute(
                "INSERT INTO session_message VALUES ('m1', 's1', 'assistant', ?, ?)",
                (MESSAGE_DATA, int(time.time() * 1000)),
            )
            conn.commit()
        finally:
            conn.close()
        return db_path

    def write_shared_record(self, agent, payload):
        path = self.state / "omarchy" / "agents" / "usage" / f"{agent}.json"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(payload))
        return path

    def run_collector(self):
        result = subprocess.run(
            [sys.executable, str(MOD_PATH)],
            env={**os.environ, **self.xdg_env()},
            capture_output=True, text=True, timeout=30,
        )
        self.assertEqual(result.returncode, 0, msg=result.stderr)
        return json.loads(result.stdout)


class TestOpenCodeMerge(IsolatedXdgTestCase):
    def test_opencode_record_merges_shared_limits(self):
        self.set_default_agent("opencode")
        self.write_opencode_db()
        self.write_shared_record("opencode", {
            "tierLabel": "Go",
            "limitsFetchedAt": 1797000000000,
            "limitsStale": False,
            "limits": LIMITS,
        })

        record = self.run_collector()

        self.assertEqual(record["agentId"], "opencode")
        self.assertEqual(record["today"]["tokens"], 150)
        self.assertTrue(record["available"])
        self.assertEqual(record["limits"], LIMITS)
        self.assertEqual(record["tierLabel"], "Go")
        self.assertEqual(record["limitsFetchedAt"], 1797000000000)
        self.assertIs(record["limitsStale"], False)

    def test_merge_shared_limits_missing_file(self):
        record = self.mod.empty_record("opencode", "OpenCode", "test")
        before = json.dumps(record, sort_keys=True)

        self.mod.merge_shared_limits(record, "opencode")

        self.assertEqual(json.dumps(record, sort_keys=True), before)

    def test_merge_shared_limits_unreadable(self):
        path = self.state / "omarchy" / "agents" / "usage" / "opencode.json"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("not json")
        record = self.mod.empty_record("opencode", "OpenCode", "test")
        before = json.dumps(record, sort_keys=True)

        self.mod.merge_shared_limits(record, "opencode")

        self.assertEqual(json.dumps(record, sort_keys=True), before)

    def test_merge_shared_limits_minimal_source(self):
        self.write_shared_record("opencode", {"limits": LIMITS})
        record = self.mod.empty_record("opencode", "OpenCode", "test")

        self.mod.merge_shared_limits(record, "opencode")

        self.assertEqual(record["limits"], LIMITS)
        self.assertEqual(record["tierLabel"], "")
        self.assertEqual(record["statusText"], "")

    def test_merge_skips_malformed_limit_entries(self):
        # One bad window must not take the token counts down with it: the
        # merge drops what it cannot read and keeps the rest.
        self.write_shared_record("opencode", {
            "limits": [
                {"label": "Good", "percent": 0.5, "resetsAt": "2099-01-01T00:00:00.000Z"},
                {"label": "Bad percent", "percent": "abc", "resetsAt": "whenever"},
                "not even a dict",
            ],
            "limitsFetchedAt": "nope",
        })
        record = self.mod.empty_record("opencode", "OpenCode", "test")

        self.mod.merge_shared_limits(record, "opencode")

        self.assertEqual(len(record["limits"]), 1)
        self.assertEqual(record["limits"][0]["label"], "Good")
        self.assertEqual(record["limitsFetchedAt"], 0)

    def test_markup_label_passes_through_verbatim(self):
        label = "<img src=x>Weekly"
        self.write_shared_record("opencode", {
            "limits": [{"label": label, "percent": 0.5, "resetsAt": "2099-01-01T00:00:00.000Z"}],
        })
        record = self.mod.empty_record("opencode", "OpenCode", "test")

        self.mod.merge_shared_limits(record, "opencode")

        self.assertEqual(record["limits"][0]["label"], label)


class TestSharedRecordPath(IsolatedXdgTestCase):
    def test_shared_record_path_carries_staleness(self):
        self.set_default_agent("claude")
        self.write_shared_record("claude", {
            "name": "Claude",
            "usageStatusText": "Waiting for auth",
            "limits": [{"label": "Weekly", "percent": 0.5, "resetsAt": "2099-01-01T00:00:00.000Z"}],
            "limitsStale": True,
            "limitsFetchedAt": 1797000000000,
        })

        record = self.run_collector()

        self.assertEqual(record["limits"][0]["label"], "Weekly")
        self.assertIs(record["limitsStale"], True)
        self.assertEqual(record["limitsFetchedAt"], 1797000000000)
        self.assertEqual(record["statusText"], "Waiting for auth")


if __name__ == "__main__":
    unittest.main()
