"""Runs the QML logic tests when node is available, skips otherwise.

The plugin itself needs only python3; node is an optional test dependency,
absent on a plain Omarchy install, so the suite passes (skipped) without it.
"""

import shutil
import subprocess
import unittest
from pathlib import Path

NODE = shutil.which("node")
SCRIPT = Path(__file__).resolve().parent / "panel_logic.test.mjs"


class TestPanelLogic(unittest.TestCase):
    @unittest.skipUnless(NODE and SCRIPT.exists(), "node or the QML logic script is missing")
    def test_panel_logic(self):
        result = subprocess.run(
            [NODE, str(SCRIPT)], capture_output=True, text=True, timeout=60,
        )
        self.assertEqual(result.returncode, 0, msg=result.stdout + result.stderr)
        self.assertIn("all checks passed", result.stdout)


if __name__ == "__main__":
    unittest.main()
