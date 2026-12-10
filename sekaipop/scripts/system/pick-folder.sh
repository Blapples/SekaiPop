#!/bin/sh
# Pick a folder without stat/realpath on a possibly disconnected network mount.
# The dialog is the only component that browses the filesystem. Cancel writes nothing.
start=${1:-$HOME}
title="Choose a folder for the Files stack"
chooser=""
for candidate in ${SEKAIPOP_CHOOSER:-} kdialog zenity yad; do
    case "$candidate" in kdialog|zenity|yad) ;; *) continue ;; esac
    if command -v "$candidate" >/dev/null 2>&1; then
        chooser=$candidate
        break
    fi
done
case "$chooser" in
    kdialog) path=$(kdialog --title "$title" --getexistingdirectory "$start" 2>/dev/null) || exit $? ;;
    zenity) path=$(zenity --file-selection --directory --title="$title" --filename="$start/" 2>/dev/null) || exit $? ;;
    yad) path=$(yad --file --directory --title="$title" --filename="$start/" 2>/dev/null) || exit $? ;;
    *) echo "Install kdialog, zenity or yad to choose a folder, or enter its path in Settings." >&2; exit 127 ;;
esac
case "$path" in /*) ;; "") exit 1 ;; *) echo "The folder chooser returned a non-local path." >&2; exit 2 ;; esac
while [ "$path" != "/" ] && [ "${path%/}" != "$path" ]; do path=${path%/}; done
printf '%s\n' "$path"
