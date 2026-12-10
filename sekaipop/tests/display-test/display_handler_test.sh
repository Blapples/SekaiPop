#!/bin/sh
# sh tests/display-test/display_handler_test.sh   (run from the sekaipop folder)
# scripts/hyprland/display-handler.sh against a throwaway hypr folder.
S="$(cd "$(dirname "$0")/../.." && pwd)/scripts/hyprland/display-handler.sh"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
# never the real config: HOME and XDG_CONFIG_HOME point into the throwaway folder too
export HOME="$T/home" XDG_CONFIG_HOME="$T/xdg" HYPR_DIR="$T/hypr"
mkdir -p "$HYPR_DIR"
fails=0
same() { [ "$2" = "$3" ] || { fails=$((fails + 1)); echo "FAIL $1"; echo "   got  $2"; echo "   want $3"; }; }
files() { (cd "$HYPR_DIR" && ls -1 | sort | tr '\n' ' '); }

echo 'hl.monitor({ output = "DP-1", disabled = true })' > "$HYPR_DIR/hyprmon.lua"
echo '-- ours' > "$HYPR_DIR/monitors.lua"

# to SekaiPop: hyprmon's rules set aside, a stand-in left, monitors.lua kept
sh "$S" use sekaipop || fails=$((fails + 1))
same "files after use sekaipop" "$(files)" "hyprmon.lua hyprmon.lua.sekaipop-off monitors.lua "
same "the stand-in sets nothing" "$(grep -c 'hl.monitor' "$HYPR_DIR/hyprmon.lua")" "0"
same "hyprmon's rules kept aside" "$(cat "$HYPR_DIR/hyprmon.lua.sekaipop-off")" 'hl.monitor({ output = "DP-1", disabled = true })'
# again: nothing changes (the stand-in is not set aside over the real one)
sh "$S" use sekaipop
same "use sekaipop twice" "$(cat "$HYPR_DIR/hyprmon.lua.sekaipop-off")" 'hl.monitor({ output = "DP-1", disabled = true })'

# to hyprmon: monitors.lua set aside, hyprmon's back
sh "$S" use hyprmon || fails=$((fails + 1))
same "files after use hyprmon" "$(files)" "hyprmon.lua monitors.lua.hyprmon-off "
same "hyprmon's rules back" "$(cat "$HYPR_DIR/hyprmon.lua")" 'hl.monitor({ output = "DP-1", disabled = true })'

# hyprmon applied by hand while SekaiPop is the handler: its new file is not overwritten
sh "$S" use sekaipop
echo 'hl.monitor({ output = "DP-9" })' > "$HYPR_DIR/hyprmon.lua"
sh "$S" use hyprmon
same "a hyprmon.lua written by hyprmon meanwhile wins" "$(cat "$HYPR_DIR/hyprmon.lua")" 'hl.monitor({ output = "DP-9" })'

# to SekaiPop with no monitors.lua ever saved: the screens as they are now are saved
rm -f "$HYPR_DIR"/*
echo 'hl.monitor({ output = "DP-1" })' > "$HYPR_DIR/hyprmon.lua"
sh "$S" use sekaipop "DP-1|on|1920x1080@60.00|0|0|1.00" "eDP-1|off" || fails=$((fails + 1))
same "monitors.lua written from the screens now" "$(grep -c 'output = "DP-1"' "$HYPR_DIR/monitors.lua")" "1"
same "and the off one" "$(grep -c 'output = "eDP-1"' "$HYPR_DIR/monitors.lua")" "1"

# to SekaiPop with a monitors.lua from another desk: kept, and the screens it misses named
rm -f "$HYPR_DIR"/*
printf 'hl.monitor({\n    output = "eDP-1",\n    mode = "preferred"\n})\n' > "$HYPR_DIR/monitors.lua"
out=$(sh "$S" use sekaipop "eDP-1|on|1920x1200@59.95|0|0|1.00" "DP-2|on|1920x1080@60.00|1920|0|1.00" "DP-9|off")
same "names the screens on that it does not know" "$out" "missing DP-2"
same "and does not overwrite it" "$(grep -c 'DP-2' "$HYPR_DIR/monitors.lua")" "0"
out=$(sh "$S" use sekaipop "eDP-1|on|1920x1200@59.95|0|0|1.00")
same "says nothing when it knows them all" "$out" ""

# carry (install.sh re-run): the handler's files go to the new folder, and hyprmon's
# require line is put back in the fresh hyprland.lua when it is needed
OLD="$T/old" NEW="$T/new"
fresh() { rm -rf "$OLD" "$NEW"; mkdir -p "$OLD" "$NEW"; printf -- '-- SekaiPop: Hyprland configuration\nload("monitors", true)\n' > "$NEW/hyprland.lua"; }
req() { grep -c '^require("hyprmon")$' "$NEW/hyprland.lua"; }
# hyprmon keeps the screens: hyprmon.lua and SekaiPop's set-aside layout carried, require kept
fresh
printf 'load("monitors", true)\n\n-- hyprmon: managed monitor profile include\nrequire("hyprmon")\n' > "$OLD/hyprland.lua"
echo 'hl.monitor({ output = "DP-1" })' > "$OLD/hyprmon.lua"
echo '-- ours' > "$OLD/monitors.lua.hyprmon-off"
sh "$S" carry "$OLD" "$NEW" || fails=$((fails + 1))
same "hyprmon: files carried" "$(cd "$NEW" && ls -1 | sort | tr '\n' ' ')" "hyprland.lua hyprmon.lua monitors.lua.hyprmon-off "
same "hyprmon: rules intact" "$(cat "$NEW/hyprmon.lua")" 'hl.monitor({ output = "DP-1" })'
same "hyprmon: require put back once" "$(req)" "1"
same "hyprmon: as hyprmon writes it (its comment too)" "$(tail -n 2 "$NEW/hyprland.lua" | head -n 1)" "-- hyprmon: managed monitor profile include"
sh "$S" carry "$OLD" "$NEW"
same "carry twice: still one require" "$(req)" "1"
# hyprmon's rules there but the old hyprland.lua lost the line: put back anyway (else never loaded)
fresh
echo 'load("monitors", true)' > "$OLD/hyprland.lua"
echo 'hl.monitor({ output = "DP-1" })' > "$OLD/hyprmon.lua"
sh "$S" carry "$OLD" "$NEW"
same "real hyprmon.lua: require added" "$(req)" "1"
# SekaiPop keeps the screens: the stand-in and hyprmon's set-aside rules carried; require
# kept as it was (hyprmon would add it again on its next apply)
fresh
printf 'x\nrequire("hyprmon")\n' > "$OLD/hyprland.lua"
echo 'hl.monitor({ output = "DP-1" })' > "$OLD/hyprmon.lua"
HYPR_DIR="$OLD" sh "$S" use sekaipop >/dev/null
echo '-- ours' > "$OLD/monitors.lua"
sh "$S" carry "$OLD" "$NEW"
same "sekaipop: stand-in and set-aside rules carried" "$(cd "$NEW" && ls -1 | sort | tr '\n' ' ')" "hyprland.lua hyprmon.lua hyprmon.lua.sekaipop-off "
same "sekaipop: require kept (it was there)" "$(req)" "1"
# never used hyprmon: nothing carried, hyprland.lua untouched
fresh
echo 'load("monitors", true)' > "$OLD/hyprland.lua"
before=$(cat "$NEW/hyprland.lua")
sh "$S" carry "$OLD" "$NEW"
same "no hyprmon: nothing carried" "$(cd "$NEW" && ls -1 | tr '\n' ' ')" "hyprland.lua "
same "no hyprmon: hyprland.lua untouched" "$(cat "$NEW/hyprland.lua")" "$before"
# a stand-in with no require in the old file: not added (nothing to load)
fresh
echo 'load("monitors", true)' > "$OLD/hyprland.lua"
HYPR_DIR="$OLD" sh "$S" use sekaipop >/dev/null
sh "$S" carry "$OLD" "$NEW"
same "stand-in, no old require: none added" "$(req)" "0"
sh "$S" carry 2>/dev/null; same "carry with no folders refused" "$?" "2"

# bad input
sh "$S" use neither 2>/dev/null; same "unknown handler refused" "$?" "2"

if [ "$fails" -gt 0 ]; then echo "$fails failed"; exit 1; fi
echo "display_handler_test: all passed"
