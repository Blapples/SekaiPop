#!/usr/bin/env python3
"""Read folder metadata out of process; never mount, unmount or change files."""

import errno
import json
import os
from pathlib import Path
import re
import shlex
import stat
import sys


PLACES = {
    "DOWNLOAD": ("Downloads",),
    "DOCUMENTS": ("Documents",),
    "PICTURES": ("Pictures", "Images"),
    "VIDEOS": ("Videos", "Movies"),
    "MUSIC": ("Music", "Musics"),
    "DESKTOP": ("Desktop",),
}


def normalize(path):
    # Deliberately lexical: realpath/stat can hang on a disconnected FUSE mount.
    return os.path.normpath(path)


def mount_paths(text):
    remote = []
    for line in text.splitlines():
        fields = line.split()
        try:
            fs_type = fields[fields.index("-") + 1]
            path = re.sub(r"\\([0-7]{3})", lambda m: chr(int(m[1], 8)), fields[4])
        except (ValueError, IndexError):
            continue
        if fs_type.startswith(("fuse.", "nfs", "cifs", "smb", "9p", "ceph", "afs")) or fs_type == "fuse":
            remote.append(normalize(path))
    return remote


def user_dirs(text, home):
    result = {}
    for line in text.splitlines():
        match = re.match(r"^\s*XDG_([A-Z]+)_DIR=(.*)$", line)
        if not match:
            continue
        try:
            values = shlex.split(match[2], comments=True)
        except ValueError:
            continue
        if len(values) != 1:
            continue
        path = values[0]
        if path == "$HOME" or path.startswith("$HOME/"):
            path = home + path[5:]
        elif path == "${HOME}" or path.startswith("${HOME}/"):
            path = home + path[7:]
        if path.startswith("/"):
            result[match[1]] = normalize(path)
    return result


def paths(home, config_text, mounts_text):
    configured = user_dirs(config_text, home)
    mounts = mount_paths(mounts_text)
    resolved = {}
    for key, names in PLACES.items():
        path = configured.get(key, "")
        # Keep a disabled Downloads directory pointing to Home (the stack's
        # historic start). Other disabled places use the usual media folders.
        if not path or (key != "DOWNLOAD" and path == normalize(home)):
            candidates = [normalize(home + "/" + name) for name in names]
            path = next((candidate for candidate in candidates if candidate in mounts), candidates[0])
        resolved[key] = path
    return {"places": resolved, "mounts": mounts}


def read_optional(path):
    try:
        return Path(path).read_text(encoding="utf-8")
    except (OSError, UnicodeError):
        return ""


def can_watch(path, mounts_text):
    # Only called in the timed reader: resolving a symlink may itself block.
    folder = os.path.realpath(path, strict=True)
    for mount in mount_paths(mounts_text):
        if os.path.commonpath([folder, mount]) == mount or os.path.dirname(mount) == folder:
            return False
    return bool(mounts_text.strip())


def listing(path, hidden, sort_by, reverse, folders_first, limit):
    rows = []
    truncated = False
    with os.scandir(path) as entries:
        for entry in entries:
            if not hidden and entry.name.startswith("."):
                continue
            if len(rows) >= limit:
                truncated = True
                break
            try:
                info = entry.stat()  # follows symlinks, including symlinks to directories
            except FileNotFoundError:
                try:
                    info = entry.stat(follow_symlinks=False)  # retain broken links
                except FileNotFoundError:
                    continue
            full_path = os.path.join(path, entry.name)
            rows.append({
                "fileName": entry.name, "filePath": full_path,
                "fileUrl": Path(full_path).as_uri(),
                "fileIsDir": stat.S_ISDIR(info.st_mode),
                "fileSize": info.st_size,
                "fileModified": info.st_mtime * 1000,
            })
    def key(row):
        name = row["fileName"].casefold()
        if sort_by == "date":
            return (row["fileModified"], name)
        if sort_by == "type":
            return (os.path.splitext(name)[1], name)
        return (name,)
    rows.sort(key=key, reverse=(sort_by == "date") != reverse)
    if folders_first:
        rows.sort(key=lambda row: not row["fileIsDir"])
    return {"state": "ready", "rows": rows,
            "note": f"Showing {limit} entries; raise the entry limit in Settings to see more." if truncated else ""}


def error_result(error):
    state = {errno.ENOENT: "missing", errno.ENOTDIR: "notdir",
             errno.EACCES: "denied", errno.EPERM: "denied"}.get(error.errno, "unavailable")
    return {"state": state, "rows": [], "note": str(error)}


def main(args):
    if args == ["paths"]:
        home = os.environ.get("HOME") or str(Path.home())
        config = os.environ.get("XDG_CONFIG_HOME") or home + "/.config"
        return paths(home, read_optional(config + "/user-dirs.dirs"),
                     read_optional("/proc/self/mountinfo"))
    if len(args) == 7 and args[0] in ("auto", "list") and os.path.isabs(args[1]):
        _, path, hidden, sort_by, reverse, folders_first, limit = args
        try:
            if args[0] == "auto" and can_watch(path, read_optional("/proc/self/mountinfo")):
                return {"state": "live", "rows": [], "path": path}
            return listing(path, hidden == "1", sort_by, reverse == "1",
                           folders_first == "1", max(100, min(50000, int(limit))))
        except OSError as error:
            return error_result(error)
    raise ValueError("Usage: files-stack.py paths | {auto,list} PATH HIDDEN SORT REVERSE FOLDERS_FIRST LIMIT")


if __name__ == "__main__":
    try:
        print(json.dumps(main(sys.argv[1:]), ensure_ascii=True))
    except (OSError, ValueError) as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
