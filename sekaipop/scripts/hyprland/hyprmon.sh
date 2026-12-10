#!/bin/sh
# hyprmon's profiles for the Displays card when hyprmon is the display handler
# (services/HyprmonService.qml). hyprmon (github.com/erans/hyprmon) keeps each profile as
# ~/.config/hyprmon/profiles/<name>.json and their order in profiles/.profile_order; its
# command line can only apply one and say which is active, so saving, renaming, deleting
# and reordering are done here, on the same files, in the same shape. Applying is always
# hyprmon's own `-profile`, which also moves workspaces off screens that went away and
# writes ~/.config/hypr/hyprmon.lua.
#
#   hyprmon.sh which                where hyprmon is (exit 1: not found)
#   hyprmon.sh list                 every profile as one JSON array, in the user's order
#   hyprmon.sh active               the profile hyprmon says is on now (empty: none)
#   hyprmon.sh apply  <name>        hyprmon -profile <name>
#   hyprmon.sh save   <name> <file> <file> is { "monitors": [...] }: write the profile
#                                   (created_at kept when it exists), new ones go last
#   hyprmon.sh rename <old> <new>
#   hyprmon.sh delete <name>
#   hyprmon.sh order  <name>...     the new order
#
# HYPRMON_CFG: hyprmon's folder (default ~/.config/hyprmon, as hyprmon; the tests use their own,
# and it is passed to hyprmon as -cfg).
# Before a profile is changed or deleted it is copied to <folder>/backups/<time>/.
# Needs jq. Exit 2 = bad arguments, 1 = it did not work.
#
# Profile names are any name hyprmon can keep as a file (valid_name); they are only ever
# passed on as quoted arguments, never through a shell's parsing.
#
# hyprmon installed with `go install` lands in Go's bin folder, which the shell's PATH
# (started by Hyprland, not a login shell) often does not have: that folder is looked in
# too, here and for every hyprmon run below.
if ! command -v hyprmon >/dev/null 2>&1; then
    gobin="${GOBIN:-${GOPATH:-$HOME/go}}"
    [ -n "$GOBIN" ] || gobin="${gobin%%:*}/bin"
    if [ -x "$gobin/hyprmon" ]; then
        PATH="$gobin:$PATH"
        export PATH
    fi
fi

# hyprmon's own default is ~/.config/hyprmon whatever XDG_CONFIG_HOME says, so the same here:
# the files written below must be the ones `hyprmon -profile` reads.
cfg="${HYPRMON_CFG:-$HOME/.config/hyprmon}"
dir="$cfg/profiles"
order="$dir/.profile_order"

# A name hyprmon can keep as profiles/<name>.json (HyprmonMath.js validName says the same):
# not empty, no "/", no leading ".", no control characters (hyprmon's own app allows
# "Laptop (solo)", "Büro", "Desk+TV").
valid_name() {
    case "$1" in ''|.*|*/*|*[[:cntrl:]]*) return 1 ;; esac
    return 0
}

# `hyprctl -j monitors all` on stdin -> { "<hardware id>": "<connector>" }, ids built as
# hyprmon builds them (make/model/serial trimmed; twins get /#1, /#2 by connector name).
current_ids() {
    jq -c '
        def t: (. // "" | tostring | gsub("^\\s+|\\s+$"; ""));
        map({ name, id: ((.make | t) as $mk | (.model | t) as $md | (.serial | t) as $sr
              | if $mk == "" and $md == "" then "" elif $sr == "" then "\($mk)/\($md)" else "\($mk)/\($md)/\($sr)" end) })
        | (map(select(.id != "")) | group_by(.id) | map(select(length > 1) | sort_by(.name) | to_entries
              | map({ key: .value.name, value: "\(.value.id)/#\(.key + 1)" })) | add // [] | from_entries) as $twin
        | map(.id = ($twin[.name] // .id)) | map(select(.id != "") | { key: .id, value: .name }) | from_entries'
}

# A profile on stdin, its mirror sources renamed to the connector their screen is on now
# ($1: current_ids). A source whose screen is not plugged in is left as it is.
remap_mirrors() {
    jq -c --argjson now "$1" '
        (.monitors | map({ key: .name, value: (.hardware_id // "") }) | from_entries) as $hw
        | .monitors |= map(
            if .IsMirrored and (.MirrorSource // "") != ""
            then ($hw[.MirrorSource] // "") as $h | (if $h != "" and $now[$h] then .MirrorSource = $now[$h] else . end)
            else . end)'
}

need_jq() {
    command -v jq >/dev/null 2>&1 || { echo "jq is not installed" >&2; exit 1; }
}

hm() { # hyprmon with the same folder
    if [ -n "$HYPRMON_CFG" ]; then hyprmon -cfg "$HYPRMON_CFG" "$@"; else hyprmon "$@"; fi
}

backup() { # backup <name>
    [ -f "$dir/$1.json" ] || return 0
    b="$cfg/backups/$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$b" && cp -p "$dir/$1.json" "$b/" || return 1
    # keep the last 30 backup folders
    ls -1d "$cfg"/backups/*/ 2>/dev/null | sort | head -n -30 | while IFS= read -r old; do rm -rf "$old"; done
    return 0
}

write_order() { # write_order <json array>
    tmp=$(mktemp "$dir/.order.XXXXXX") || return 1
    printf '%s\n' "$1" > "$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$order" || { rm -f "$tmp"; return 1; }
}

current_order() { # the saved order as a JSON array (missing file: [])
    if [ -f "$order" ]; then jq -c 'if type == "array" then map(strings) else [] end' "$order" 2>/dev/null || echo '[]'; else echo '[]'; fi
}

# The profiles' names (their files), one JSON array, in no order. `profile_names <name>`
# leaves that one out.
profile_names() {
    names=$(cd "$dir" 2>/dev/null && ls -1 -- *.json 2>/dev/null | sed 's/\.json$//')
    # kept in a variable: no temporary file to guess or follow
    printf '%s\n' "$names" | jq -R -s -c --arg skip "${1-}" 'split("\n") | map(select(length > 0 and . != $skip))'
}

case "$1" in
    which)
        command -v hyprmon 2>/dev/null || exit 1
        ;;
    list)
        need_jq
        mkdir -p "$dir" 2>/dev/null
        # profiles named in the order first, in that order, then the rest by name
        ordered=$(profile_names | jq -c --argjson ord "$(current_order)" '
            . as $all | ($ord | map(select(. as $n | $all | index($n)))) + ($all - $ord | sort)')
        first=1
        printf '['
        for n in $(printf '%s' "$ordered" | jq -r '.[] | @base64'); do
            name=$(printf '%s' "$n" | base64 -d)
            f="$dir/$name.json"
            jq -e . "$f" >/dev/null 2>&1 || continue
            [ "$first" = 1 ] || printf ','
            first=0
            jq -c --arg n "$name" '{ name: $n, monitors: (.monitors // []), created_at, updated_at }' "$f"
        done
        printf ']\n'
        ;;
    active)
        command -v hyprmon >/dev/null 2>&1 || exit 1
        out=$(hm -active-profile 2>/dev/null) || exit 1
        case "$out" in "No active profile"*|"") echo "" ;; *) printf '%s\n' "$out" | tail -n 1 ;; esac
        ;;
    apply)
        valid_name "$2" || { echo "bad profile name" >&2; exit 2; }
        [ -f "$dir/$2.json" ] || { echo "no profile $2" >&2; exit 1; }
        command -v hyprmon >/dev/null 2>&1 || { echo "hyprmon is not installed" >&2; exit 1; }
        # hyprmon finds each screen by its hardware id, but sends a mirror's source by the
        # connector name saved in the profile: once that screen is on another connector
        # (DP-3 today, DP-7 tomorrow) the mirror points at nothing. When that is the case,
        # hyprmon is given a copy of the profile with the sources renamed, from a private
        # folder made for this apply; the profile file itself is left as it is.
        if command -v jq >/dev/null 2>&1 && command -v hyprctl >/dev/null 2>&1 \
            && jq -e '[.monitors[]? | select(.IsMirrored and (.MirrorSource // "") != "")] | length > 0' "$dir/$2.json" >/dev/null 2>&1; then
            now=$(hyprctl -j monitors all 2>/dev/null | current_ids) || now='{}'
            fixed=$(remap_mirrors "$now" < "$dir/$2.json") || fixed=""
            if [ -n "$fixed" ] && [ "$fixed" != "$(jq -c . "$dir/$2.json")" ]; then
                tmpcfg=$(mktemp -d) || exit 1
                trap 'rm -rf "$tmpcfg"' EXIT
                mkdir -p "$tmpcfg/profiles" || exit 1
                printf '%s\n' "$fixed" > "$tmpcfg/profiles/$2.json" || exit 1
                [ -f "$cfg/settings.json" ] && cp -p "$cfg/settings.json" "$tmpcfg/"
                hyprmon -cfg "$tmpcfg" -profile "$2" || exit 1
                exit 0
            fi
        fi
        # hyprmon's own status: a failed apply must not read as one that worked
        hm -profile "$2" || exit 1
        ;;
    save)
        need_jq
        valid_name "$2" || { echo "bad profile name" >&2; exit 2; }
        [ -f "$3" ] || { echo "no file $3" >&2; exit 2; }
        jq -e '.monitors | type == "array" and length > 0' "$3" >/dev/null 2>&1 || { echo "no monitors in $3" >&2; exit 2; }
        mkdir -p "$dir" || exit 1
        now=$(date +%Y-%m-%dT%H:%M:%S%:z)
        created="$now"
        isnew=1
        if [ -f "$dir/$2.json" ]; then
            isnew=0
            created=$(jq -r '.created_at // empty' "$dir/$2.json" 2>/dev/null)
            [ -n "$created" ] || created="$now"
            backup "$2" || exit 1
        fi
        tmp=$(mktemp "$dir/.save.XXXXXX") || exit 1
        jq --arg n "$2" --arg c "$created" --arg u "$now" \
            '{ name: $n, monitors: .monitors, created_at: $c, updated_at: $u }' "$3" > "$tmp" \
            && chmod 600 "$tmp" && mv -f "$tmp" "$dir/$2.json" || { rm -f "$tmp"; exit 1; }
        if [ "$isnew" = 1 ]; then
            # A new profile goes last as `list` shows them: after the profiles missing from
            # the order file too (they are listed after the ordered ones, by name, so adding
            # only the new name would have put it before them). Those are written into the
            # order where `list` showed them; the rest of the file is kept as it was.
            ord=$(current_order)
            write_order "$(profile_names "$2" | jq -c --argjson ord "$ord" --arg n "$2" '
                (. - $ord | sort) as $rest | $ord + $rest + (if ($ord | index($n)) then [] else [$n] end)')" || exit 1
        fi
        ;;
    rename)
        need_jq
        valid_name "$2" && valid_name "$3" || { echo "bad profile name" >&2; exit 2; }
        [ -f "$dir/$2.json" ] || { echo "no profile $2" >&2; exit 1; }
        [ "$2" = "$3" ] && exit 0
        [ -e "$dir/$3.json" ] && { echo "a profile $3 is already there" >&2; exit 1; }
        backup "$2" || exit 1
        tmp=$(mktemp "$dir/.save.XXXXXX") || exit 1
        jq --arg n "$3" '.name = $n' "$dir/$2.json" > "$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$dir/$3.json" \
            || { rm -f "$tmp"; exit 1; }
        rm -f "$dir/$2.json"
        ord=$(current_order)
        write_order "$(printf '%s' "$ord" | jq -c --arg o "$2" --arg n "$3" 'map(if . == $o then $n else . end)')" || exit 1
        ;;
    delete)
        need_jq
        valid_name "$2" || { echo "bad profile name" >&2; exit 2; }
        [ -f "$dir/$2.json" ] || exit 0
        backup "$2" || exit 1
        rm -f "$dir/$2.json" || exit 1
        ord=$(current_order)
        write_order "$(printf '%s' "$ord" | jq -c --arg o "$2" 'map(select(. != $o))')" || exit 1
        ;;
    order)
        need_jq
        shift
        for n in "$@"; do valid_name "$n" || { echo "bad profile name: $n" >&2; exit 2; }; done
        mkdir -p "$dir" || exit 1
        write_order "$(jq -c -n '$ARGS.positional' --args "$@")" || exit 1
        ;;
    *)
        echo "usage: $0 which | list | active | apply <name> | save <name> <file> | rename <old> <new> | delete <name> | order <name>..." >&2
        exit 2
        ;;
esac
exit 0
