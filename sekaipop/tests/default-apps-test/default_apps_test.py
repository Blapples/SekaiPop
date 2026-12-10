#!/usr/bin/env python3
"""Sandboxed integration tests. Never read or write the real user's defaults."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/system/default-apps.py"


class DefaultAppsTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="default-apps-")
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name)
        self.user = self.base / "data"
        self.system = self.base / "system"
        self.state = self.base / "defaults.json"
        self.calls = self.base / "calls.jsonl"
        self.state.write_text("{}")
        bin_dir = self.base / "bin"
        bin_dir.mkdir()
        # A real subprocess boundary, but with a fake xdg-mime and isolated XDG
        # directories. The real xdg-mime is deliberately absent from PATH.
        stub = bin_dir / "xdg-mime"
        stub.write_text(f"""#!{sys.executable}
import json, os, pathlib, sys
args = sys.argv[1:]
state = pathlib.Path(os.environ["TEST_STATE"])
with open(os.environ["TEST_CALLS"], "a") as log:
    log.write(json.dumps(args) + "\\n")
data = json.loads(state.read_text())
if args[:2] == ["query", "default"]:
    print(data.get(args[2], ""))
elif args[0] == "default":
    if os.environ.get("TEST_FAIL"):
        print("permission denied", file=sys.stderr)
        sys.exit(1)
    if not os.environ.get("TEST_SILENT_FAIL"):
        for mime in args[2:]:
            data[mime] = args[1]
        state.write_text(json.dumps(data))
else:
    sys.exit(2)
""")
        stub.chmod(0o755)
        self.env = {
            **os.environ, "HOME": str(self.base), "PATH": str(bin_dir),
            "XDG_CONFIG_HOME": str(self.base / "config"),
            "XDG_DATA_HOME": str(self.user), "XDG_DATA_DIRS": str(self.system),
            "XDG_CACHE_HOME": str(self.base / "cache"),
            "TEST_STATE": str(self.state), "TEST_CALLS": str(self.calls),
            "LC_ALL": "C",
        }

    def app(self, desktop_id, name, mimes, extra="", system=False):
        directory = (self.system if system else self.user) / "applications"
        path = directory / desktop_id
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("[Desktop Entry]\nType=Application\n"
                        f"Name={name}\nExec=unused %U\nMimeType={mimes}\n{extra}")
        return path

    def run_script(self, *args, success=True):
        result = subprocess.run([sys.executable, str(SCRIPT), *args],
                                env=self.env, capture_output=True, text=True, timeout=15)
        if success:
            self.assertEqual(result.returncode, 0, result.stderr)
            return json.loads(result.stdout)
        self.assertNotEqual(result.returncode, 0)
        return result.stderr

    def rows(self):
        return {row["id"]: row for row in self.run_script("list")["rows"]}

    def history(self):
        return [json.loads(line) for line in self.calls.read_text().splitlines()]

    def test_list_is_read_only_and_lists_compatible_apps(self):
        self.app("files.desktop", "Files", "inode/directory;")
        self.app("browser.desktop", "Browser", "x-scheme-handler/https;text/html;")
        self.app("editor.desktop", "Editor", "text/plain;")
        rows = self.rows()
        self.assertEqual(len(rows), 8)
        self.assertEqual(rows["files"]["options"], [{"id": "files.desktop", "label": "Files"}])
        self.assertEqual(rows["files"]["current"], "")
        self.assertEqual(rows["images"]["options"], [])
        self.assertIn("No compatible apps installed", rows["images"]["detail"])
        self.assertTrue(all(args[:2] == ["query", "default"] for args in self.history()))
        self.assertEqual(json.loads(self.state.read_text()), {})

    def test_set_file_manager_preserves_other_defaults(self):
        self.app("files.desktop", "Files", "inode/directory;")
        self.state.write_text(json.dumps({"application/pdf": "pdf.desktop"}))
        rows = self.run_script("set", "files", "files.desktop")["rows"]
        self.assertEqual(rows[0]["current"], "files.desktop")
        self.assertEqual(json.loads(self.state.read_text()), {
            "inode/directory": "files.desktop", "application/pdf": "pdf.desktop"})

    def test_browser_sets_both_schemes_and_html(self):
        self.app("browser.desktop", "Browser", "x-scheme-handler/https;")
        self.run_script("set", "browser", "browser.desktop")
        self.assertEqual(json.loads(self.state.read_text()), {
            mime: "browser.desktop" for mime in [
                "x-scheme-handler/https", "x-scheme-handler/http",
                "text/html", "application/xhtml+xml"]})

    def test_media_sets_supported_family_only(self):
        self.app("viewer.desktop", "Viewer", "image/png;image/jpeg;image/webp;application/pdf;")
        self.run_script("set", "images", "viewer.desktop")
        self.assertEqual(json.loads(self.state.read_text()), {
            mime: "viewer.desktop" for mime in ["image/png", "image/jpeg", "image/webp"]})

    def test_override_hidden_and_nested_desktop_ids(self):
        self.app("same.desktop", "System", "inode/directory;", system=True)
        self.app("same.desktop", "User", "inode/directory;")
        self.app("gone.desktop", "Gone", "inode/directory;", system=True)
        self.app("gone.desktop", "Masked", "", "Hidden=true\n")
        self.app("vendor/files.desktop", "Nested", "inode/directory;")
        options = self.rows()["files"]["options"]
        self.assertEqual(options, [
            {"id": "vendor-files.desktop", "label": "Nested"},
            {"id": "same.desktop", "label": "User"}])
        self.run_script("set", "files", "vendor-files.desktop")
        self.assertEqual(json.loads(self.state.read_text())["inode/directory"], "vendor-files.desktop")

    def test_missing_tryexec_and_malformed_entries_are_ignored(self):
        self.app("missing.desktop", "Missing", "inode/directory;",
                 "TryExec=not-an-installed-program\n")
        path = self.app("broken.desktop", "Broken", "inode/directory;")
        path.write_text("not a desktop entry")
        self.assertEqual(self.rows()["files"]["options"], [])

    def test_names_are_disambiguated_only_in_rows_where_they_collide(self):
        self.app("nvim.desktop", "Neovim", "text/plain;application/pdf;")
        self.app("wrapper.desktop", "Neovim", "text/plain;")
        self.state.write_text('{"text/plain": "wrapper.desktop"}')
        rows = self.rows()
        self.assertEqual(rows["text"]["options"], [
            {"id": "nvim.desktop", "label": "Neovim (nvim.desktop)"},
            {"id": "wrapper.desktop", "label": "Neovim (wrapper.desktop)"}])
        self.assertEqual(rows["text"]["detail"], "Current: Neovim (wrapper.desktop)")
        self.assertEqual(rows["pdf"]["options"][0]["label"], "Neovim")

    def test_nodisplay_current_default_is_still_visible(self):
        self.app("hidden.desktop", "Helper", "inode/directory;", "NoDisplay=true\n")
        self.assertEqual(self.rows()["files"]["options"], [])
        self.state.write_text('{"inode/directory": "hidden.desktop"}')
        self.assertEqual(self.rows()["files"]["options"],
                         [{"id": "hidden.desktop", "label": "Helper"}])

    def test_missing_current_app_is_reported_without_becoming_a_choice(self):
        self.state.write_text('{"inode/directory": "removed.desktop"}')
        row = self.rows()["files"]
        self.assertIn("removed.desktop", row["detail"])
        self.assertEqual(row["options"], [])

    def test_unicode_spaces_and_shell_characters_are_data(self):
        desktop_id = "a; touch nope.desktop"
        self.app(desktop_id, "Éditeur % & <b>", "text/plain;")
        self.run_script("set", "text", desktop_id)
        self.assertEqual(json.loads(self.state.read_text())["text/plain"], desktop_id)
        self.assertFalse((self.base / "nope.desktop").exists())

    def test_rejects_missing_unsupported_and_invalid_choices(self):
        self.app("editor.desktop", "Editor", "text/plain;")
        self.assertIn("no longer installed", self.run_script("set", "files", "missing.desktop", success=False))
        self.assertIn("does not support", self.run_script("set", "files", "editor.desktop", success=False))
        self.assertIn("Usage", self.run_script("set", "unknown", "editor.desktop", success=False))
        self.assertEqual(json.loads(self.state.read_text()), {})

    def test_write_errors_and_silent_failures_are_not_success(self):
        self.app("files.desktop", "Files", "inode/directory;")
        self.env["TEST_FAIL"] = "1"
        self.assertIn("permission denied", self.run_script("set", "files", "files.desktop", success=False))
        del self.env["TEST_FAIL"]
        self.env["TEST_SILENT_FAIL"] = "1"
        self.assertIn("Could not save", self.run_script("set", "files", "files.desktop", success=False))

    def test_missing_xdg_utils_is_actionable(self):
        (self.base / "bin/xdg-mime").unlink()
        self.assertIn("Install xdg-utils", self.run_script("list", success=False))

    def test_shortcut_only_uses_xdg_open_for_an_explicit_folder_default(self):
        config = Path(self.env["XDG_CONFIG_HOME"])
        config.mkdir()
        for program in ("xdg-open", "dolphin", "nautilus", "nemo", "thunar"):
            stub = self.base / "bin" / program
            stub.write_text('#!/bin/sh\nprintf "%s\\n" "${0##*/}" "$@"\n')
            stub.chmod(0o755)

        def check_opens_with(program):
            result = subprocess.run([sys.executable, ROOT / "scripts/system/open-file-manager.py"],
                                    env=self.env, capture_output=True, text=True, check=True)
            self.assertEqual(result.stdout.splitlines(), [program, self.env["HOME"]])

        self.state.write_text('{"inode/directory": "kitty-open.desktop"}')
        check_opens_with("dolphin")
        mimeapps = config / "mimeapps.list"
        mimeapps.write_text("[Default Applications]\ninode/directory=;\n"
                            "[Added Associations]\ninode/directory=kitty-open.desktop;\n")
        for program in ("dolphin", "nautilus", "nemo", "thunar"):
            check_opens_with(program)
            (self.base / "bin" / program).unlink()
        mimeapps.write_text("[Default Applications]\ninode/directory=files.desktop;\n")
        check_opens_with("xdg-open")

    def test_settings_and_shortcut_wiring(self):
        page = (ROOT / "modules/sekai/settings/SettingsPageGeneral.qml").read_text()
        service = (ROOT / "services/DefaultAppsService.qml").read_text()
        variables = (ROOT.parent / "hypr/hyprland/variables.lua").read_text()
        self.assertIn('title: "Default apps"', page)
        self.assertIn("DefaultAppsService.choose(modelData.id, id)", page)
        self.assertIn('["python3", root.script, "set", kind, desktopId]', service)
        self.assertNotIn("SettingsService.set", service)
        self.assertNotIn("execDetached", service)
        self.assertIn('fileManager = \'python3 "${XDG_CONFIG_HOME:-$HOME/.config}'
                      '/quickshell/sekaipop/scripts/system/open-file-manager.py"\'', variables)


if __name__ == "__main__":
    unittest.main()
