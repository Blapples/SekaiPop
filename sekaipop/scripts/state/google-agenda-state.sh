#!/bin/sh

# Helper for GoogleCalendarService.qml: runs gcalcli and keeps a copy of what it
# answered, so the calendar still has its Google entries after a restart (or
# while offline) without asking Google again.
#
#   google-agenda-state.sh fetch <gcalcli> [args...]   run <gcalcli> [args...]
#   google-agenda-state.sh load                        print the kept copy (or nothing)
#   google-agenda-state.sh clear                       delete the kept copy (switched off)
#
# `fetch` prints what the service reads:
#   - on success the kept copy: a "# synced YYYY-MM-DD HH:MM" line, then gcalcli's tsv
#   - __GCAL_MISSING__ if <gcalcli> is not installed (nothing is run)
#   - gcalcli's own message, then __GCAL_FAILED__, if it failed (the kept copy stays)
#   - __GCAL_TIMEOUT__ if gcalcli gave no answer within $GCAL_TIMEOUT seconds (default 60):
#     gcalcli's HTTP layer otherwise waits about a minute per try on a dead network
#
# The copy lives in ${XDG_STATE_HOME:-~/.local/state}/sekaipop/google-agenda.tsv, its own
# file (not in calendarcard.json, which holds the card's own entries), written to a temp
# file and moved into place so a crash mid-save cannot leave half a file. The answer is never
# passed as an argument, so a big calendar has no size limit. It is a cache: delete it freely.
# It holds the titles of private events, so it is readable by its owner only (umask 077),
# and `clear` removes it when Google Calendar is switched off.

umask 077
mode="$1"
dir="${XDG_STATE_HOME:-$HOME/.local/state}/sekaipop"
file="$dir/google-agenda.tsv"

case "$mode" in
    fetch)
        shift
        command -v "$1" >/dev/null 2>&1 || { echo "__GCAL_MISSING__"; exit 0; }
        err=$(mktemp 2>/dev/null) || err=/dev/null
        limit="${GCAL_TIMEOUT:-60}"
        if command -v timeout >/dev/null 2>&1; then
            set -- timeout "$limit" "$@"
        fi
        out=$("$@" 2>"$err")
        code=$?
        if [ "$code" -eq 0 ]; then
            copy=$(printf '# synced %s\n%s\n' "$(date '+%Y-%m-%d %H:%M')" "$out")
            if mkdir -p "$dir" 2>/dev/null && printf '%s\n' "$copy" > "$file.tmp" 2>/dev/null; then
                mv "$file.tmp" "$file"
            fi
            printf '%s\n' "$copy"
        elif [ "$code" -eq 124 ] && [ "$1" = timeout ]; then
            echo "__GCAL_TIMEOUT__"
        else
            cat "$err"
            echo "__GCAL_FAILED__"
        fi
        [ "$err" = /dev/null ] || rm -f "$err"
        ;;
    load)
        [ -f "$file" ] && cat "$file"
        exit 0
        ;;
    clear)
        rm -f "$file" "$file.tmp"
        exit 0
        ;;
    *)
        echo "usage: $0 fetch <gcalcli> [args...]|load|clear" >&2
        exit 2
        ;;
esac
