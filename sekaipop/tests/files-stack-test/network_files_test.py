#!/usr/bin/env python3
"""Folder-reader tests using local throwaway data, not the user's remote mounts."""

import errno
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/system/files-stack.py"
spec = importlib.util.spec_from_file_location("files_stack", SCRIPT)
reader = importlib.util.module_from_spec(spec)
spec.loader.exec_module(reader)


def mount(path, fs_type="fuse.sshfs"):
    escaped = path.replace("\\", "\\134").replace(" ", "\\040").replace("\t", "\\011")
    return f"10 1 0:1 / {escaped} rw - {fs_type} source rw\n"


class NetworkFilesTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="files-stack-")
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name)

    def list(self, **kwargs):
        return reader.listing(str(self.base), kwargs.get("hidden", False),
                              kwargs.get("sort", "name"), kwargs.get("reverse", False),
                              kwargs.get("folders_first", False), kwargs.get("limit", 5000))

    def test_disabled_xdg_places_find_media_mounts_but_download_stays_home(self):
        home = "/home/test"
        config = "\n".join(f'XDG_{key}_DIR="$HOME"' for key in reader.PLACES)
        mounts = "".join(mount(home + "/" + name, "fuse.rclone")
                         for name in ["Pictures", "Musics", "Movies", "Documents"])
        places = reader.paths(home, config, mounts)["places"]
        self.assertEqual(places["PICTURES"], home + "/Pictures")
        self.assertEqual(places["MUSIC"], home + "/Musics")
        self.assertEqual(places["VIDEOS"], home + "/Movies")
        self.assertEqual(places["DOCUMENTS"], home + "/Documents")
        self.assertEqual(places["DOWNLOAD"], home)

    def test_auto_checks_current_mounts_symlinks_and_direct_children(self):
        drive = self.base / "remote"
        drive.mkdir()
        alias = self.base / "Drive"
        alias.symlink_to(drive)
        args = ["auto", str(alias), "0", "name", "0", "0", "100"]
        with patch.object(reader, "read_optional", side_effect=[
                mount("/", "ext4"), mount(str(drive)), mount(str(drive)), ""]):
            self.assertEqual(reader.main(args)["state"], "live")
            self.assertEqual(reader.main(args)["state"], "ready")
            args[1] = str(self.base)
            self.assertEqual(reader.main(args)["state"], "ready")
            self.assertEqual(reader.main(args)["state"], "ready")

    def test_explicit_xdg_paths_win_over_detected_aliases(self):
        config = 'XDG_MUSIC_DIR="/mnt/my music/"\nXDG_VIDEOS_DIR="${HOME}/my movies"\n'
        result = reader.paths("/home/test", config, mount("/home/test/Musics"))
        self.assertEqual(result["places"]["MUSIC"], "/mnt/my music")
        self.assertEqual(result["places"]["VIDEOS"], "/home/test/my movies")

    def test_escaped_paths_and_invalid_config(self):
        dirs = reader.user_dirs('XDG_PICTURES_DIR="$HOME/a \\"quote\\""\n'
                                'XDG_MUSIC_DIR="unterminated\n'
                                'XDG_VIDEOS_DIR="$(touch /tmp/nope)"\n'
                                'XDG_DOCUMENTS_DIR="/data/docs" # fine\n', "/home/test")
        self.assertEqual(dirs, {"PICTURES": '/home/test/a "quote"', "DOCUMENTS": "/data/docs"})

    def test_mount_escapes_and_network_types(self):
        text = mount("/media/my files") + mount("/mnt/nfs", "nfs4")
        text += mount("/mnt/smb", "cifs") + mount("/mnt/local", "ext4") + "malformed\n"
        self.assertEqual(reader.mount_paths(text), ["/media/my files", "/mnt/nfs", "/mnt/smb"])

    def test_paths_never_probe_mounted_files(self):
        with patch.object(reader.os, "stat", side_effect=AssertionError("must not stat")):
            result = reader.paths("/home/test", "", mount("/home/test/Movies"))
        self.assertEqual(result["places"]["VIDEOS"], "/home/test/Movies")

    def test_filenames_urls_symlinks_and_hidden_files(self):
        (self.base / "folder").mkdir()
        (self.base / "link").symlink_to(self.base / "folder", target_is_directory=True)
        (self.base / "broken").symlink_to(self.base / "missing")
        (self.base / ".hidden").write_text("")
        (self.base / "é #?.mp3").write_text("hello")
        result = self.list()
        rows = {row["fileName"]: row for row in result["rows"]}
        self.assertEqual(result["state"], "ready")
        self.assertNotIn(".hidden", rows)
        self.assertTrue(rows["link"]["fileIsDir"])
        self.assertFalse(rows["broken"]["fileIsDir"])
        self.assertEqual(rows["é #?.mp3"]["fileSize"], 5)
        self.assertTrue(rows["é #?.mp3"]["fileUrl"].endswith("/%C3%A9%20%23%3F.mp3"))
        self.assertIn(".hidden", [row["fileName"] for row in self.list(hidden=True)["rows"]])

    def test_sort_reverse_and_folders_first(self):
        for i, name in enumerate(["B.txt", "a.mp3", "c.txt"]):
            path = self.base / name
            path.write_text("")
            os.utime(path, (100 + i, 100 + i))
        (self.base / "zdir").mkdir()
        result = self.list(folders_first=True)
        self.assertEqual([row["fileName"] for row in result["rows"]],
                         ["zdir", "a.mp3", "B.txt", "c.txt"])
        self.assertEqual([row["fileName"] for row in self.list(sort="date")["rows"]][1:],
                         ["c.txt", "a.mp3", "B.txt"])
        self.assertEqual(self.list(sort="date", reverse=True)["rows"][0]["fileName"], "B.txt")
        self.assertEqual(self.list(sort="type")["rows"][1]["fileName"], "a.mp3")

    def test_entry_cap_is_reported_not_silently_empty(self):
        for i in range(5):
            (self.base / str(i)).write_text("")
        result = self.list(limit=3)
        self.assertEqual(len(result["rows"]), 3)
        self.assertIn("Showing 3 entries", result["note"])

    def test_errno_states_include_disconnected_fuse(self):
        for code, expected in [(errno.ENOENT, "missing"), (errno.ENOTDIR, "notdir"),
                               (errno.EACCES, "denied"), (errno.ENOTCONN, "unavailable"),
                               (errno.EIO, "unavailable"), (errno.ESTALE, "unavailable")]:
            with self.subTest(code=code):
                with patch.object(reader.os, "scandir", side_effect=OSError(code, "test")):
                    result = reader.main(["list", str(self.base), "0", "name", "0", "0", "100"])
                self.assertEqual(result["state"], expected)
                self.assertEqual(result["rows"], [])

    def test_cli_lists_local_fixture_without_launching_anything(self):
        (self.base / "file.txt").write_text("test")
        result = subprocess.run([sys.executable, str(SCRIPT), "list", str(self.base),
                                 "0", "name", "0", "0", "100"],
                                check=True, capture_output=True, text=True, timeout=5)
        self.assertEqual(json.loads(result.stdout)["rows"][0]["fileName"], "file.txt")


if __name__ == "__main__":
    unittest.main()
