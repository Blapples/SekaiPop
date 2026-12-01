#!/bin/sh

# Screens for the Displays card (services/DisplayService.qml).
#
#   displays.sh apply <spec>...     change the screens now (nothing is saved)
#   displays.sh save  <spec>...     write ~/.config/hypr/monitors.lua
#
# <spec> is  name|on|mode|x|y|scale   (mode like 1920x1080@144.00, or "preferred")
#         or name|on|mode|x|y|scale|<more>  (apply only: rotation, VRR, colour, mirror;
#                                            see extra_fields below)
#         or name|off            (or name|off|x|y: where to park it, see below)
#
# monitors.lua is the file nwg-displays writes and hyprland.lua loads, and this
# writes it in the same shape, so the two can be used side by side. Lines in an
# existing block that are not ours (transform, vrr, bitdepth, mirror ...) are carried
# over; the old file is kept as monitors.lua.bak. Every value is checked before it
# goes into a Lua line.

# HYPR_DIR: the folder (default ${XDG_CONFIG_HOME:-~/.config}/hypr; display-handler.sh
# and the tests pass their own).
dir="${HYPR_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/hypr}"
file="$dir/monitors.lua"

# The 7th field of an "on" spec (optional): more settings, comma separated, each
# key=value, checked one by one and turned into hl.monitor fields (the hyprmon display
# handler sends them; without it nothing changes):
#   transform=0..7  vrr=0..2  bitdepth=8|10  cm=auto|srgb|wide|edid|hdr|hdredid
#   sdrbrightness=<n.nn>  sdrsaturation=<n.nn>  mirror=<screen>
# -> ", transform = 1, cm = \"hdr\"" (empty when there are none); 1 for anything else.
extra_fields() {
    out=""
    old_ifs=$IFS
    IFS=','
    for kv in $1; do
        IFS=$old_ifs
        k=${kv%%=*}; v=${kv#*=}
        [ "$k" != "$kv" ] || return 1
        case "$k" in
            transform) case "$v" in [0-7]) out="$out, transform = $v" ;; *) return 1 ;; esac ;;
            vrr) case "$v" in [0-2]) out="$out, vrr = $v" ;; *) return 1 ;; esac ;;
            bitdepth) case "$v" in 8|10) out="$out, bitdepth = $v" ;; *) return 1 ;; esac ;;
            cm) case "$v" in auto|srgb|wide|edid|hdr|hdredid) out="$out, cm = \"$v\"" ;; *) return 1 ;; esac ;;
            sdrbrightness|sdrsaturation)
                case "$v" in ''|.*|*.|*[!0-9.]*|*.*.*) return 1 ;; esac
                out="$out, $k = $v" ;;
            mirror) valid_name "$v" || return 1; out="$out, mirror = \"$v\"" ;;
            *) return 1 ;;
        esac
        IFS=','
    done
    IFS=$old_ifs
    printf '%s' "$out"
    return 0
}

# name mode x y scale -> ok (0) or not (1)
valid_on() {
    case "$1" in ''|*[!A-Za-z0-9_.:-]*) return 1 ;; esac
    case "$2" in ''|*[!A-Za-z0-9@.]*) return 1 ;; esac
    case "$3" in ''|-|*[!0-9-]*) return 1 ;; esac
    case "$4" in ''|-|*[!0-9-]*) return 1 ;; esac
    case "$5" in ''|*[!0-9.]*) return 1 ;; esac
    return 0
}

# whole number, not negative
is_num() {
    case "$1" in ''|*[!0-9]*) return 1 ;; esac
    return 0
}

valid_name() {
    case "$1" in ''|*[!A-Za-z0-9_.:-]*) return 1 ;; esac
    return 0
}

# Lines inside an existing block for <name> that are not ours, one per line, with no
# trailing comma.
extras() {
    [ -f "$1" ] || return 0
    awk -v want="$2" '
        /hl\.monitor[ \t]*\(/ { inb = 1; name = ""; buf = ""; next }
        inb && /^[ \t]*\}[ \t]*\)/ { if (name == want) printf "%s", buf; inb = 0; next }
        inb {
            line = $0
            if (line ~ /^[ \t]*output[ \t]*=/) {
                s = line
                sub(/^[ \t]*output[ \t]*=[ \t]*"/, "", s)
                sub(/".*/, "", s)
                name = s
                next
            }
            if (line ~ /^[ \t]*(mode|position|scale|disabled)[ \t]*=/) next
            sub(/^[ \t]+/, "", line)
            sub(/,[ \t]*$/, "", line)
            if (line != "") buf = buf line "\n"
        }
    ' "$1"
}

case "$1" in
    apply)
        shift
        command -v hyprctl >/dev/null 2>&1 || exit 1
        # Check every spec before the first one is sent: a bad one further down must not
        # leave the screens before it changed.
        for spec in "$@"; do
            IFS='|' read -r name state mode x y scale more <<EOF2
$spec
EOF2
            case "$state" in
                on) valid_on "$name" "$mode" "$x" "$y" "$scale" && extra_fields "$more" >/dev/null \
                        || { echo "bad spec: $spec" >&2; exit 2; } ;;
                off) valid_name "$name" || { echo "bad spec: $spec" >&2; exit 2; } ;;
                *) echo "bad spec: $spec" >&2; exit 2 ;;
            esac
        done
        # Screens that come on first, then the ones that go off: never none.
        for pass in on off; do
            for spec in "$@"; do
                IFS='|' read -r name state mode x y scale more <<EOF2
$spec
EOF2
                [ "$state" = "$pass" ] || continue
                if [ "$state" = on ]; then
                    valid_on "$name" "$mode" "$x" "$y" "$scale" || { echo "bad spec: $spec" >&2; exit 2; }
                    fields=$(extra_fields "$more") || { echo "bad spec: $spec" >&2; exit 2; }
                    # `disabled = false` said outright: a rule without it leaves a screen
                    # turned off earlier in the session off (Hyprland 0.56; issue #109), and
                    # the countdown's revert, which re-applies the old screens, could not
                    # bring one back either.
                    hyprctl eval "hl.monitor({ output = \"$name\", mode = \"$mode\", position = \"${x}x${y}\", scale = $scale, disabled = false$fields })" >/dev/null 2>&1
                else
                    valid_name "$name" || { echo "bad spec: $spec" >&2; exit 2; }
                    hyprctl eval "hl.monitor({ output = \"$name\", disabled = true })" >/dev/null 2>&1
                    # Best effort: park it beside the others. An off screen is otherwise
                    # counted at 0, 0 and Hyprland warns that it overlaps. If Hyprland does
                    # not take a position on an off screen this changes nothing (it is
                    # already off), and nothing is saved from here.
                    px="$mode"; py="$x"
                    if is_num "$px" && is_num "$py"; then
                        hyprctl eval "hl.monitor({ output = \"$name\", disabled = true, position = \"${px}x${py}\" })" >/dev/null 2>&1
                    fi
                fi
            done
        done
        ;;
    save)
        shift
        # Check everything before anything is written.
        for spec in "$@"; do
            IFS='|' read -r name state mode x y scale <<EOF2
$spec
EOF2
            if [ "$state" = on ]; then
                valid_on "$name" "$mode" "$x" "$y" "$scale" || { echo "bad spec: $spec" >&2; exit 2; }
            elif [ "$state" = off ]; then
                valid_name "$name" || { echo "bad spec: $spec" >&2; exit 2; }
            else
                echo "bad spec: $spec" >&2; exit 2
            fi
        done
        mkdir -p "$dir" || exit 1
        old=""
        if [ -f "$file" ]; then
            cp -f "$file" "$file.bak" || exit 1
            old="$file.bak"
        fi
        tmp=$(mktemp "$dir/.monitors.XXXXXX") || exit 1
        {
            printf '%s\n\n' '-- Written by the sekaipop shell (Settings > Hyprland > Displays) in the format nwg-displays uses. Do not edit manually.'
            for spec in "$@"; do
                IFS='|' read -r name state mode x y scale <<EOF2
$spec
EOF2
                if [ "$state" = on ]; then
                    printf 'hl.monitor({\n    output = "%s",\n    mode = "%s",\n    position = "%sx%s",\n    scale = %s' "$name" "$mode" "$x" "$y" "$scale"
                    extras "$old" "$name" | while IFS= read -r line; do
                        printf ',\n    %s' "$line"
                    done
                    printf '\n})\n'
                else
                    printf 'hl.monitor({\n    output = "%s",\n    disabled = true\n})\n' "$name"
                fi
            done
        } > "$tmp" || { rm -f "$tmp"; exit 1; }
        chmod 644 "$tmp"
        mv -f "$tmp" "$file" || { rm -f "$tmp"; exit 1; }
        ;;
    *)
        echo "usage: $0 apply <spec>... | save <spec>..." >&2
        exit 2
        ;;
esac
exit 0
