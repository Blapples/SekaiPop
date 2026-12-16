#!/bin/sh
set -eu

# Compile and cache a macOS Swift helper on first run (or when source is newer)
# to avoid ~150-300ms JIT interpreter overhead on repeated calls.
if [ "$#" -lt 1 ]; then
    echo "Usage: run-swift.sh <script.swift> [args...]" >&2
    exit 2
fi

src="$1"
shift

name=$(basename "$src" .swift)
cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/sekaipop/bin"
bin="$cache_dir/$name"

if [ ! -x "$bin" ] || [ "$src" -nt "$bin" ]; then
    if command -v swiftc >/dev/null 2>&1; then
        mkdir -p "$cache_dir" 2>/dev/null || true
        tmp="$bin.tmp.$$"
        if swiftc -O "$src" -o "$tmp" >/dev/null 2>&1; then
            mv -f "$tmp" "$bin"
        else
            rm -f "$tmp"
        fi
    fi
fi

if [ -x "$bin" ]; then
    exec "$bin" "$@"
fi
exec /usr/bin/swift "$src" "$@"
