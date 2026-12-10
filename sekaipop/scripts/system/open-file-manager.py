"""Open home with the saved folder default, or the first installed file manager."""

import configparser
import os
from pathlib import Path
import shutil
import sys


def has_folder_default():
    config = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    associations = configparser.ConfigParser(interpolation=None, strict=False)
    try:
        associations.read(config / "mimeapps.list", encoding="utf-8")
        entries = associations.get("Default Applications", "inode/directory", fallback="")
    except (configparser.Error, UnicodeError):
        return False
    return any(entry.strip() for entry in entries.split(";"))


if __name__ == "__main__":
    if has_folder_default():
        os.execlp("xdg-open", "xdg-open", str(Path.home()))
    for manager in ("dolphin", "nautilus", "nemo", "thunar"):
        if shutil.which(manager):
            os.execlp(manager, manager, str(Path.home()))
    sys.exit("No file manager found.")
