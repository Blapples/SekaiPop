#!/bin/sh
# sh tests/display-test/hyprmon_script_test.sh   (run from the sekaipop folder)
# scripts/hyprland/hyprmon.sh against a throwaway hyprmon folder. When hyprmon is
# installed it is also asked to read what was written (never to apply anything).
S="$(cd "$(dirname "$0")/../.." && pwd)/scripts/hyprland/hyprmon.sh"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export HYPRMON_CFG="$T/hyprmon"
mkdir -p "$HYPRMON_CFG/profiles"
fails=0
check() { # check <message> <command...>
    msg=$1; shift
    if "$@" >/dev/null 2>&1; then :; else fails=$((fails + 1)); echo "FAIL $msg"; fi
}
same() { # same <message> <got> <want>
    [ "$2" = "$3" ] || { fails=$((fails + 1)); echo "FAIL $1"; echo "   got  $2"; echo "   want $3"; }
}

P="$HYPRMON_CFG/profiles"
cat > "$P/Laptop.json" <<'EOF'
{ "name": "Laptop", "monitors": [ { "name": "eDP-1", "hardware_id": "LG Display/0x06B3", "make": "LG Display", "model": "0x06B3",
  "PxW": 1920, "PxH": 1200, "Hz": 59.95, "Scale": 1, "X": 0, "Y": 0, "Active": true, "EDIDName": "LG Display 0x06B3",
  "Modes": [ { "W": 1920, "H": 1200, "Hz": 59.95 } ], "BitDepth": 0, "ColorMode": "", "SDRBrightness": 0, "SDRSaturation": 0,
  "VRR": 0, "Transform": 0, "IsMirrored": false, "MirrorSource": "", "MirrorTargets": null, "Dragging": false, "DragOffX": 0, "DragOffY": 0 } ],
  "created_at": "2026-07-29T07:01:00+02:00", "updated_at": "2026-07-29T07:01:00+02:00" }
EOF
sed 's/"Laptop"/"Work"/' "$P/Laptop.json" > "$P/Work.json"
sed 's/"Laptop"/"Home"/' "$P/Laptop.json" > "$P/Home.json"
printf '["Work", "Gone", "Laptop"]\n' > "$P/.profile_order"
echo 'not json' > "$P/Broken.json"

# list: the order first (a name with no file skipped), then the rest by name; a broken file skipped
same "list order" "$(sh "$S" list | jq -c 'map(.name)')" '["Work","Laptop","Home"]'
same "list carries monitors" "$(sh "$S" list | jq -r '.[1].monitors[0].hardware_id')" "LG Display/0x06B3"

# save a new one: goes last in the order, created now
printf '{ "monitors": [ { "name": "DP-7", "hardware_id": "Iiyama/PL3480WQ/1", "PxW": 3440, "PxH": 1440, "Hz": 60, "Scale": 1, "X": 0, "Y": 0, "Active": true } ] }\n' > "$T/new.json"
check "save new" sh "$S" save "Desk 9" "$T/new.json"
same "saved name inside" "$(jq -r .name "$P/Desk 9.json")" "Desk 9"
# ...after the profiles missing from the order file too (list shows those after the ordered
# ones, so adding only the new name put it before Home): they are written in where list
# showed them, and the rest of the file is kept (Gone too)
same "new one goes after the profiles missing from the order" "$(jq -c . "$P/.profile_order")" '["Work","Gone","Laptop","Broken","Home","Desk 9"]'
same "and list shows it last" "$(sh "$S" list | jq -c 'map(.name)')" '["Work","Laptop","Home","Desk 9"]'
same "file mode" "$(stat -c %a "$P/Desk 9.json" 2>/dev/null || stat -f %Lp "$P/Desk 9.json")" "600"

# overwrite: created_at kept, a backup made
check "save over" sh "$S" save Laptop "$T/new.json"
same "created_at kept" "$(jq -r .created_at "$P/Laptop.json")" "2026-07-29T07:01:00+02:00"
same "monitors replaced" "$(jq -r '.monitors[0].name' "$P/Laptop.json")" "DP-7"
same "a backup of the old one" "$(ls "$HYPRMON_CFG"/backups/*/Laptop.json | wc -l | tr -d ' ')" "1"

# rename: file, name inside, order
check "rename" sh "$S" rename Work "Work desk"
same "renamed file" "$(ls "$P" | grep -c '^Work desk.json$')" "1"
same "old file gone" "$(ls "$P" | grep -c '^Work.json$')" "0"
same "name inside" "$(jq -r .name "$P/Work desk.json")" "Work desk"
same "order follows" "$(jq -c . "$P/.profile_order")" '["Work desk","Gone","Laptop","Broken","Home","Desk 9"]'
check "rename onto an existing one refused" sh -c "! sh '$S' rename Home Laptop"

# order, delete
check "order" sh "$S" order Laptop "Desk 9" Home "Work desk"
same "new order" "$(sh "$S" list | jq -c 'map(.name)')" '["Laptop","Desk 9","Home","Work desk"]'
check "delete" sh "$S" delete Home
same "deleted" "$(ls "$P" | grep -c '^Home.json$')" "0"
same "out of the order" "$(jq -c . "$P/.profile_order")" '["Laptop","Desk 9","Work desk"]'
check "deleting what is not there is fine" sh "$S" delete Nope

# bad input
check "a name with a slash is refused" sh -c "! sh '$S' save '../x' '$T/new.json'"
check "a dot name is refused" sh -c "! sh '$S' delete .profile_order"
printf '{ "monitors": [] }\n' > "$T/empty.json"
check "a profile with no monitors is refused" sh -c "! sh '$S' save Empty '$T/empty.json'"
check "unknown command" sh -c "! sh '$S' frobnicate"
nl='
'
check "a name with a newline is refused" sh -c "! sh '$S' save 'a${nl}b' '$T/new.json'"
check "a name with a tab is refused" sh -c "! sh '$S' save \"\$(printf 'a\\tb')\" '$T/new.json'"
check "an empty name is refused" sh -c "! sh '$S' save '' '$T/new.json'"

# names made in hyprmon's own app (it takes any name): saved, listed, renamed, ordered,
# deleted as they are; shell characters in them stay characters (never run: `ran` would
# appear in the folder they run in)
cd "$T" || exit 1
for n in "Laptop (solo)" "Büro" "Desk+TV" 'x$(touch ran);y' "a'b\"c" "-dash"; do
    check "save $n" sh "$S" save "$n" "$T/new.json"
    same "saved $n under its own name" "$(jq -r .name "$P/$n.json" 2>/dev/null)" "$n"
    same "listed $n" "$(sh "$S" list | jq --arg n "$n" 'map(.name) | index($n) != null')" "true"
done
check "rename to a name with ( )" sh "$S" rename "Laptop (solo)" "Laptop (alone)"
same "renamed with ( )" "$(jq -r .name "$P/Laptop (alone).json" 2>/dev/null)" "Laptop (alone)"
check "order with such names" sh "$S" order "Büro" "Desk+TV" Laptop
same "ordered" "$(sh "$S" list | jq -c 'map(.name) | .[0:2]')" '["Büro","Desk+TV"]'
same "nothing in a name was run" "$(ls "$T" | grep -c '^ran$')" "0"
for n in "Laptop (alone)" "Büro" "Desk+TV" 'x$(touch ran);y' "a'b\"c" "-dash"; do
    check "delete $n" sh "$S" delete "$n"
done
same "all deleted" "$(sh "$S" list | jq -c 'map(.name)')" '["Laptop","Desk 9","Work desk"]'

# apply: hyprmon's failure is passed on (a fake hyprmon that fails)
mkdir -p "$T/bin"
printf '#!/bin/sh\necho "failed to apply profile" >&2\nexit 1\n' > "$T/bin/hyprmon"; chmod +x "$T/bin/hyprmon"
check "a failed hyprmon apply is a failure" sh -c "! PATH='$T/bin:$PATH' sh '$S' apply Laptop"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/hyprmon"
check "a hyprmon apply that works is a success" env PATH="$T/bin:$PATH" sh "$S" apply Laptop
rm -rf "$T/bin"

# hyprmon put in Go's bin folder by `go install`, which the shell's PATH often lacks:
# `which` finds it there, and apply runs it from there
mkdir -p "$T/gohome/go/bin"
printf '#!/bin/sh\necho "$*" > "%s/go-args"\nexit 0\n' "$T" > "$T/gohome/go/bin/hyprmon"; chmod +x "$T/gohome/go/bin/hyprmon"
bare="/usr/bin:/bin"
same "which: found in ~/go/bin" "$(env -u GOBIN -u GOPATH HOME="$T/gohome" PATH="$bare" sh "$S" which)" "$T/gohome/go/bin/hyprmon"
check "apply runs hyprmon from ~/go/bin" env -u GOBIN -u GOPATH HOME="$T/gohome" PATH="$bare" sh "$S" apply Laptop
same "with the profile" "$(cat "$T/go-args" 2>/dev/null)" "-cfg $HYPRMON_CFG -profile Laptop"
mv "$T/gohome/go/bin" "$T/gohome/gobin"
same "which: GOBIN when set" "$(env -u GOPATH GOBIN="$T/gohome/gobin" HOME="$T/nowhere" PATH="$bare" sh "$S" which)" "$T/gohome/gobin/hyprmon"
check "which: not found is a failure" sh -c "! env -u GOBIN -u GOPATH HOME='$T/nowhere' PATH='$bare' sh '$S' which"
rm -rf "$T/gohome"

# apply with a mirror whose source screen is on another connector now: hyprmon gets a copy
# with the source renamed (from a private folder); the profile file is left alone
mkdir -p "$T/bin"
cat > "$T/bin/hyprctl" <<'EOF2'
#!/bin/sh
cat <<'J'
[ { "name": "eDP-1", "make": "LG Display", "model": "0x06B3", "serial": "" },
  { "name": "DP-7", "make": "Acme", "model": "Big", "serial": "7" },
  { "name": "DP-2", "make": "Twin", "model": "T", "serial": "" },
  { "name": "DP-1", "make": "Twin", "model": "T", "serial": "" } ]
J
EOF2
cat > "$T/bin/hyprmon" <<EOF2
#!/bin/sh
# record the arguments, and the profile hyprmon would read
echo "\$*" > "$T/hm-args"
[ "\$1" = -cfg ] && cp "\$2/profiles/\$4.json" "$T/hm-got.json"
exit 0
EOF2
chmod +x "$T/bin/hyprctl" "$T/bin/hyprmon"
cat > "$P/Mirrored.json" <<'EOF2'
{ "name": "Mirrored", "monitors": [
  { "name": "eDP-1", "hardware_id": "LG Display/0x06B3", "Active": true, "IsMirrored": true, "MirrorSource": "DP-3" },
  { "name": "DP-3", "hardware_id": "Acme/Big/7", "Active": true, "IsMirrored": false, "MirrorSource": "" } ] }
EOF2
orig=$(cat "$P/Mirrored.json")
rm -f "$T/hm-got.json"
check "apply with a moved mirror source" env PATH="$T/bin:$PATH" sh "$S" apply Mirrored
same "hyprmon got the source renamed to where it is now" "$(jq -r '.monitors[0].MirrorSource' "$T/hm-got.json" 2>/dev/null)" "DP-7"
same "the profile file is unchanged" "$(cat "$P/Mirrored.json")" "$orig"
same "the private folder is gone afterwards" "$(ls -d "$(sed -E 's/^-cfg ([^ ]+) .*/\1/' "$T/hm-args")" 2>/dev/null | wc -l | tr -d ' ')" "0"
# twins are told apart by connector name, as hyprmon does (DP-1 is /#1, DP-2 is /#2)
cat > "$P/Twins.json" <<'EOF2'
{ "name": "Twins", "monitors": [
  { "name": "DP-9", "hardware_id": "Twin/T/#2", "Active": true, "IsMirrored": true, "MirrorSource": "DP-8" },
  { "name": "DP-8", "hardware_id": "Twin/T/#1", "Active": true, "IsMirrored": false, "MirrorSource": "" } ] }
EOF2
check "apply twins" env PATH="$T/bin:$PATH" sh "$S" apply Twins
same "twin source by its /#N id" "$(jq -r '.monitors[0].MirrorSource' "$T/hm-got.json")" "DP-1"
# nothing to rename: hyprmon reads the real folder, no copy
cat > "$P/Plain.json" <<'EOF2'
{ "name": "Plain", "monitors": [
  { "name": "eDP-1", "hardware_id": "LG Display/0x06B3", "Active": true, "IsMirrored": true, "MirrorSource": "DP-7" },
  { "name": "DP-7", "hardware_id": "Acme/Big/7", "Active": true, "IsMirrored": false, "MirrorSource": "" } ] }
EOF2
check "apply with the source where it was" env PATH="$T/bin:$PATH" sh "$S" apply Plain
same "no copy when nothing moved" "$(cat "$T/hm-args")" "-cfg $HYPRMON_CFG -profile Plain"
rm -rf "$T/bin" "$P/Mirrored.json" "$P/Twins.json" "$P/Plain.json"

# XDG_CONFIG_HOME does not move the folder (hyprmon ignores it): list reads ~/.config/hyprmon
mkdir -p "$T/home/.config/hyprmon/profiles" "$T/xdg/hyprmon/profiles"
cp "$P/Laptop.json" "$T/home/.config/hyprmon/profiles/AtHome.json"
cp "$P/Laptop.json" "$T/xdg/hyprmon/profiles/AtXdg.json"
same "default folder is ~/.config/hyprmon, not XDG's" \
    "$(env -u HYPRMON_CFG HOME="$T/home" XDG_CONFIG_HOME="$T/xdg" sh "$S" list | jq -c 'map(.name)')" '["AtHome"]'

# hyprmon reads what was written (list only, nothing applied)
if command -v hyprmon >/dev/null 2>&1; then
    rm -f "$P/Broken.json"
    got=$(hyprmon -cfg "$HYPRMON_CFG" -list-profiles 2>/dev/null | sed 's/ \*$//' | sort | tr '\n' ',')
    same "hyprmon lists them" "$got" "Desk 9,Laptop,Work desk,"
fi

if [ "$fails" -gt 0 ]; then echo "$fails failed"; exit 1; fi
echo "hyprmon_script_test: all passed"
