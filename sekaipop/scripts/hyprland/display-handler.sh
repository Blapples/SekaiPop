#!/bin/sh
# Which tool's monitor rules Hyprland loads, for the Display handler choice in
# Settings > Hyprland > Displays (services/HyprmonService.qml, useHandler()).
#
# hyprland.lua loads monitors.lua (written by the SekaiPop card) and then hyprmon.lua
# (written by hyprmon, which also puts `require("hyprmon")` in hyprland.lua whenever it
# applies a profile). Both would apply on every reload; the later one wins screen by
# screen, and a screen only one of them lists gets that one's rule. So the handler that
# is not chosen has its file set aside, and comes back when it is chosen again:
#
#   display-handler.sh use sekaipop [<spec>...]
#       hyprmon.lua            -> hyprmon.lua.sekaipop-off, and a stand-in that sets
#                                 nothing (hyprmon's `require` errors on a missing file)
#       monitors.lua.hyprmon-off -> monitors.lua (when there is no monitors.lua)
#       no monitors.lua at all: the <spec>s (displays.sh's form, the screens as they are
#       now) are saved as monitors.lua, so the next reload does not move them; one that
#       does not list every screen on now is kept, and "missing <name>..." is printed
#       (the card then offers to save the screens as they are)
#   display-handler.sh use hyprmon
#       monitors.lua            -> monitors.lua.hyprmon-off
#       hyprmon.lua.sekaipop-off -> hyprmon.lua (over the stand-in)
#
# Running hyprmon by hand afterwards writes its own hyprmon.lua again: that is a choice
# made in hyprmon, and it wins as before. Nothing is reloaded here (the screens as they
# are now stay); the files decide the next reload or login.
#
# HYPR_DIR: the folder (default ${XDG_CONFIG_HOME:-~/.config}/hypr, as Hyprland and hyprmon).

dir="${HYPR_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/hypr}"
here=$(cd "$(dirname "$0")" && pwd)
STUB_MARK='-- sekaipop:display-handler:stand-in'

is_stub() { [ -f "$1" ] && head -n 1 "$1" | grep -qF -e "$STUB_MARK"; }

case "$1:$2" in
    use:sekaipop)
        shift 2
        mkdir -p "$dir" || exit 1
        if [ -f "$dir/hyprmon.lua" ] && ! is_stub "$dir/hyprmon.lua"; then
            mv -f "$dir/hyprmon.lua" "$dir/hyprmon.lua.sekaipop-off" || exit 1
        fi
        if [ ! -f "$dir/hyprmon.lua" ]; then
            {
                printf '%s\n' "$STUB_MARK"
                printf '%s\n' '-- SekaiPop is the display handler (Settings > Hyprland > Displays), so hyprmon'"'"'s'
                printf '%s\n' '-- rules are set aside in hyprmon.lua.sekaipop-off. Pick hyprmon there to bring them back.'
            } > "$dir/hyprmon.lua" || exit 1
        fi
        if [ ! -f "$dir/monitors.lua" ] && [ -f "$dir/monitors.lua.hyprmon-off" ]; then
            mv -f "$dir/monitors.lua.hyprmon-off" "$dir/monitors.lua" || exit 1
        fi
        if [ ! -f "$dir/monitors.lua" ] && [ "$#" -gt 0 ]; then
            HYPR_DIR="$dir" sh "$here/displays.sh" save "$@" || exit 1
        else
            # The saved layout may be from another desk: name the screens on now that it
            # does not know ("missing DP-2 DP-4"), so the card can offer to save these.
            # Nothing is written here.
            missing=""
            for spec in "$@"; do
                name=${spec%%|*}; rest=${spec#*|}; state=${rest%%|*}
                [ "$state" = on ] || continue
                grep -qF -e "output = \"$name\"" "$dir/monitors.lua" 2>/dev/null || missing="$missing $name"
            done
            [ -n "$missing" ] && echo "missing$missing"
        fi
        ;;
    use:hyprmon)
        mkdir -p "$dir" || exit 1
        if [ -f "$dir/monitors.lua" ]; then
            mv -f "$dir/monitors.lua" "$dir/monitors.lua.hyprmon-off" || exit 1
        fi
        if [ -f "$dir/hyprmon.lua.sekaipop-off" ] && { [ ! -f "$dir/hyprmon.lua" ] || is_stub "$dir/hyprmon.lua"; }; then
            mv -f "$dir/hyprmon.lua.sekaipop-off" "$dir/hyprmon.lua" || exit 1
        fi
        ;;
    *)
        echo "usage: $0 use sekaipop [<spec>...] | use hyprmon" >&2
        exit 2
        ;;
esac
exit 0
