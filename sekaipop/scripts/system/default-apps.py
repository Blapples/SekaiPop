#!/usr/bin/env python3
"""Read XDG defaults; change them only on an explicit `set KIND DESKTOP_ID`.

No desktop entry is launched. Defaults live in mimeapps.list, not shell settings,
so presets, shell resets and restarts leave the user's choices alone.
"""

from collections import Counter
import configparser
import json
import locale
import os
from pathlib import Path
import shutil
import subprocess
import sys


# The first MIME type is the default displayed in Settings. Media choices also
# cover the other types of that family which the chosen app declares it supports.
KINDS = {
    "files": ("File manager", ("inode/directory",), ""),
    "browser": ("Web browser", ("x-scheme-handler/https", "x-scheme-handler/http",
                               "text/html", "application/xhtml+xml"), ""),
    "mail": ("Email", ("x-scheme-handler/mailto",), ""),
    "text": ("Text editor", ("text/plain",), ""),
    "pdf": ("PDF viewer", ("application/pdf",), ""),
    "images": ("Image viewer", ("image/png",), "image/"),
    "audio": ("Music player", ("audio/mpeg",), "audio/"),
    "video": ("Video player", ("video/mp4",), "video/"),
}


def applications():
    home = os.environ.get("XDG_DATA_HOME") or str(Path.home() / ".local/share")
    dirs = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    seen = set()
    apps = {}
    language = locale.getlocale()[0] or ""
    languages = [language, language.split("_")[0]]
    for directory in [home, *dirs.split(":")]:
        if not os.path.isabs(directory):
            continue
        base = Path(directory) / "applications"
        for path in sorted(base.rglob("*.desktop")):
            desktop_id = str(path.relative_to(base)).replace("/", "-")
            if desktop_id in seen:
                continue
            # A Hidden=true user entry masks the system entry with the same ID.
            seen.add(desktop_id)
            parser = configparser.ConfigParser(interpolation=None, strict=False)
            parser.optionxform = str
            try:
                parser.read_string(path.read_text(encoding="utf-8"))
                entry = parser["Desktop Entry"]
                if entry.get("Type") != "Application" or entry.get("Hidden", "").lower() == "true":
                    continue
                if not entry.get("Exec") and entry.get("DBusActivatable", "").lower() != "true":
                    continue
                executable = entry.get("TryExec", "")
                if executable and not shutil.which(executable):
                    continue
                name = next((entry.get("Name[" + lang + "]") for lang in languages
                             if lang and entry.get("Name[" + lang + "]")), entry.get("Name", desktop_id))
                apps[desktop_id] = {
                    "id": desktop_id, "label": name,
                    "mimes": set(entry.get("MimeType", "").split(";")) - {""},
                    "noDisplay": entry.get("NoDisplay", "").lower() == "true",
                }
            except (OSError, UnicodeError, configparser.Error, KeyError):
                continue
    return apps


def xdg(*args):
    try:
        result = subprocess.run(["xdg-mime", *args], capture_output=True, text=True,
                                timeout=15, check=False)
    except FileNotFoundError as error:
        raise RuntimeError("Install xdg-utils to manage default apps.") from error
    except subprocess.TimeoutExpired as error:
        raise RuntimeError("xdg-mime timed out; try refreshing.") from error
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or "xdg-mime failed.")
    return result.stdout.strip()


def snapshot(apps):
    rows = []
    for kind, (label, mimes, _prefix) in KINDS.items():
        current = xdg("query", "default", mimes[0])
        options = [{"id": app["id"], "label": app["label"]}
                   for app in apps.values()
                   if mimes[0] in app["mimes"] and (not app["noDisplay"] or app["id"] == current)]
        options.sort(key=lambda app: (app["label"].casefold(), app["id"]))
        name = apps[current]["label"] if current in apps else current
        counts = Counter(option["label"] for option in options)
        for option in options:
            if counts[option["label"]] > 1:
                option["label"] = f'{option["label"]} ({option["id"]})'
                if option["id"] == current:
                    name = option["label"]
        rows.append({"id": kind, "label": label, "current": current, "options": options,
                     "detail": ("Current: " + name if current else "No default set")
                     + (". No compatible apps installed" if not options else "")})
    return {"rows": rows}


def main(args):
    if args != ["list"] and not (len(args) == 3 and args[0] == "set" and args[1] in KINDS):
        raise RuntimeError("Usage: default-apps.py list | set KIND DESKTOP_ID")
    apps = applications()
    if args[0] == "set":
        kind, desktop_id = args[1:]
        _label, mimes, prefix = KINDS[kind]
        app = apps.get(desktop_id)
        if not app or mimes[0] not in app["mimes"]:
            raise RuntimeError("That app is no longer installed or does not support this file type.")
        targets = set(mimes)
        if prefix:
            targets.update(mime for mime in app["mimes"] if mime.startswith(prefix))
        xdg("default", desktop_id, *sorted(targets))
        # Some xdg-mime backends report success even when a write failed.
        failed = [mime for mime in sorted(targets) if xdg("query", "default", mime) != desktop_id]
        if failed:
            raise RuntimeError("Could not save the default for: " + ", ".join(failed))
    print(json.dumps(snapshot(apps), ensure_ascii=False))


if __name__ == "__main__":
    try:
        locale.setlocale(locale.LC_ALL, "")
    except locale.Error:
        pass
    try:
        main(sys.argv[1:])
    except (OSError, RuntimeError) as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
