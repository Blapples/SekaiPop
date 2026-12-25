#!/usr/bin/env bash
# One-click install of Maple Mono NF CN into the user's font directory.
#
# Prints one of:
#   installed               already available to fontconfig (nothing downloaded)
#   installed-now           downloaded, extracted and fc-cache'd
#   installed-unregistered  extracted, but fc-list does not see it (Qt can still FontLoader it)
#   download-failed | extract-failed | curl-missing
set -euo pipefail

FAMILY="Maple Mono NF CN"
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/fonts/MapleMono-NF-CN"
URL="https://github.com/subframe7536/maple-font/releases/latest/download/MapleMono-NF-CN.zip"

have_family() {
    command -v fc-list >/dev/null 2>&1 || return 1
    # No grep -q here: with pipefail, grep exiting early sends SIGPIPE to fc-list and the
    # pipeline reports 141 even though the family was found.
    fc-list : family 2>/dev/null | grep -iF "$FAMILY" >/dev/null
}

if have_family; then
    echo "installed"
    exit 0
fi

if ! command -v curl >/dev/null 2>&1; then
    echo "curl-missing"
    exit 1
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
zip="$tmp/MapleMono-NF-CN.zip"

echo "downloading" >&2
if ! curl -fsSL --retry 2 --connect-timeout 15 -o "$zip" "$URL"; then
    echo "download-failed"
    exit 1
fi

mkdir -p "$DEST"
want="MapleMono-NF-CN-Regular.ttf MapleMono-NF-CN-Medium.ttf MapleMono-NF-CN-SemiBold.ttf MapleMono-NF-CN-Bold.ttf MapleMono-NF-CN-ExtraBold.ttf MapleMono-NF-CN-Italic.ttf MapleMono-NF-CN-BoldItalic.ttf"

if command -v python3 >/dev/null 2>&1; then
    if ! python3 - "$zip" "$DEST" <<'PY'
import os, sys, zipfile

zip_path, dest = sys.argv[1], sys.argv[2]
want = {
    "MapleMono-NF-CN-Regular.ttf", "MapleMono-NF-CN-Medium.ttf",
    "MapleMono-NF-CN-SemiBold.ttf", "MapleMono-NF-CN-Bold.ttf",
    "MapleMono-NF-CN-ExtraBold.ttf", "MapleMono-NF-CN-Italic.ttf",
    "MapleMono-NF-CN-BoldItalic.ttf", "LICENSE.txt",
}
found = 0
try:
    with zipfile.ZipFile(zip_path) as z:
        for name in z.namelist():
            base = os.path.basename(name)
            if base in want:
                with z.open(name) as src, open(os.path.join(dest, base), "wb") as out:
                    out.write(src.read())
                found += 1
except Exception as e:
    print("extract-failed", e, file=sys.stderr)
    sys.exit(1)
if found == 0:
    print("extract-failed no fonts in archive", file=sys.stderr)
    sys.exit(1)
PY
    then
        echo "extract-failed"
        exit 1
    fi
elif command -v unzip >/dev/null 2>&1; then
    if ! unzip -j -o "$zip" $want -d "$DEST" >/dev/null 2>&1; then
        echo "extract-failed"
        exit 1
    fi
else
    echo "extract-failed"
    exit 1
fi

if [ -z "$(find "$DEST" -name 'MapleMono-NF-CN-*.ttf' -print -quit 2>/dev/null)" ]; then
    echo "extract-failed"
    exit 1
fi

if command -v fc-cache >/dev/null 2>&1; then
    fc-cache -f "$DEST" >/dev/null 2>&1 || fc-cache -f >/dev/null 2>&1 || true
fi

if have_family; then
    echo "installed-now"
else
    echo "installed-unregistered"
fi
