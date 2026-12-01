#!/usr/bin/env python3
"""Test the real picker script with fake dialogs; never open a desktop window."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/system/pick-folder.sh"


class FolderPickerTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="folder-picker-", dir="/tmp/opencode")
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name)
        self.bin = self.base / "bin"
        self.bin.mkdir()
        self.log = self.base / "args.json"
        self.env = {**os.environ, "HOME": str(self.base), "PATH": str(self.bin),
                    "SEKAIPOP_CHOOSER": "", "TEST_LOG": str(self.log),
                    "TEST_PICK": "/mnt/my folder/", "TEST_CODE": "0"}

    def dialog(self, name):
        tool = self.bin / name
        tool.write_text(f"""#!{sys.executable}
import json, os, sys
with open(os.environ["TEST_LOG"], "w") as log:
    json.dump(sys.argv, log)
if os.environ["TEST_CODE"] == "0":
    print(os.environ["TEST_PICK"])
sys.exit(int(os.environ["TEST_CODE"]))
""")
        tool.chmod(0o755)

    def run_picker(self, start="/home/test"):
        return subprocess.run(["/bin/sh", str(SCRIPT), start], env=self.env,
                              capture_output=True, text=True, timeout=5)

    def test_all_supported_dialogs_and_network_path_without_stat(self):
        for name in ["kdialog", "zenity", "yad"]:
            with self.subTest(name=name):
                self.dialog(name)
                self.env["SEKAIPOP_CHOOSER"] = name
                self.env["TEST_PICK"] = "/a/nonexistent/mounted/folder/"
                result = self.run_picker()
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout, "/a/nonexistent/mounted/folder\n")
                self.assertEqual(Path(json.loads(self.log.read_text())[0]).name, name)

    def test_paths_are_arguments_not_shell_programs(self):
        self.dialog("kdialog")
        path = "/mnt/quotes ' spaces $() ; # media"
        self.env["TEST_PICK"] = path
        result = self.run_picker(path)
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout, path + "\n")
        self.assertEqual(json.loads(self.log.read_text())[-1], path)

    def test_cancel_is_silent(self):
        self.dialog("zenity")
        self.env["TEST_CODE"] = "1"
        result = self.run_picker()
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stdout, "")
        self.assertEqual(result.stderr, "")

    def test_missing_chooser_explains_manual_fallback(self):
        result = self.run_picker()
        self.assertEqual(result.returncode, 127)
        self.assertIn("enter its path", result.stderr)

    def test_root_folder_is_preserved(self):
        self.dialog("yad")
        self.env["TEST_PICK"] = "/"
        self.assertEqual(self.run_picker().stdout, "/\n")

    def test_relative_or_remote_uri_is_rejected(self):
        self.dialog("kdialog")
        self.env["TEST_PICK"] = "sftp://server/music"
        result = self.run_picker()
        self.assertEqual(result.returncode, 2)
        self.assertEqual(result.stdout, "")


if __name__ == "__main__":
    unittest.main()
