#!/usr/bin/env bash
# Runs every test under sekaipop/tests and prints one line per test, then a summary.
#
#   bash sekaipop/tests/run-all.sh                 every test
#   bash sekaipop/tests/run-all.sh lock wheel      only tests whose path contains "lock" or "wheel"
#   JOBS=1 bash sekaipop/tests/run-all.sh          one at a time (default: the number of CPUs)
#   VERBOSE=1 bash sekaipop/tests/run-all.sh       print a failing test's output under its line
#
# What counts as a test: each top-level *.js, *.sh and *.py file in a tests/*-test/ folder, run
# from the sekaipop folder with node, sh / bash (by its #! line) or python3. A folder with a
# run-tests.sh is run through it alone (it runs that folder's tests, and its other files are
# helpers: analyzer-test's synth_song.py writes a song.raw where it is started). Files in a
# subfolder (fake modules, shader-sim) are helpers, not tests. The tools listed in SKIP below
# measure the live shell; they are not tests and are never run here.
#
# Every test gets its own TMPDIR (under $TMPDIR, default ~/.cache/test-tmp: on some machines /tmp
# is RAM), removed afterwards. The time zone and locale are left as they are: a test whose result
# depends on them is a broken test, and the runner should show it. If the run leaves a change in
# the git checkout (a new or modified file), it is listed as DIRTY and counts as a failure.
# Exit status: 0 when every test passed, 1 otherwise.
set -u

here=$(cd "$(dirname "$0")" && pwd)
top=$(cd "$here/.." && pwd)          # the sekaipop folder
cd "$top" || exit 2

skip_reason() {
    case "$1" in
        tests/perf-test/bisect-gpu.sh) echo "measures the running shell's GPU use" ;;
        tests/perf-test/gpu-attribution.py) echo "measures the running shell's GPU use" ;;
        tests/perf-test/perf-baseline.sh) echo "measures the running shell's CPU use" ;;
        tests/perf-test/qs-frames.py) echo "restarts the running shell to count frames" ;;
    esac
}
SKIP_TESTS=(
    tests/perf-test/bisect-gpu.sh
    tests/perf-test/gpu-attribution.py
    tests/perf-test/perf-baseline.sh
    tests/perf-test/qs-frames.py
)

base_tmp=${TMPDIR:-${XDG_CACHE_HOME:-$HOME/.cache}/test-tmp}
mkdir -p "$base_tmp" || exit 2
run_dir=$(mktemp -d "$base_tmp/sekaipop-tests.XXXXXX") || exit 2
trap 'rm -rf "$run_dir"' EXIT

# ---- collect ----
tests=()
for dir in tests/*-test; do
    [ -d "$dir" ] || continue
    if [ -f "$dir/run-tests.sh" ]; then
        tests+=("$dir/run-tests.sh")
        continue
    fi
    for f in "$dir"/*.js "$dir"/*.sh "$dir"/*.py; do
        [ -f "$f" ] || continue
        [ -n "$(skip_reason "$f")" ] && continue
        tests+=("$f")
    done
done
if [ $# -gt 0 ]; then
    picked=()
    for t in "${tests[@]}"; do
        for want in "$@"; do
            case "$t" in *"$want"*) picked+=("$t"); break ;; esac
        done
    done
    tests=("${picked[@]}")
fi

# ---- run one ----
run_one() {  # test path -> writes <id>.status and <id>.log
    local t=$1 id; id=$(tr '/' '_' <<<"$t")
    local tdir="$run_dir/$id.tmp"; mkdir -p "$tdir"
    local cmd
    case "$t" in
        *.js) cmd=(node "$t") ;;
        *.py) cmd=(python3 "$t") ;;
        *.sh) if head -1 "$t" | grep -q bash; then cmd=(bash "$t"); else cmd=(sh "$t"); fi ;;
    esac
    local start=$SECONDS
    if command -v timeout >/dev/null 2>&1; then
        TMPDIR="$tdir" timeout 600 "${cmd[@]}" </dev/null >"$run_dir/$id.log" 2>&1
    else
        TMPDIR="$tdir" "${cmd[@]}" </dev/null >"$run_dir/$id.log" 2>&1
    fi
    local rc=$?
    echo "$rc $((SECONDS - start))" >"$run_dir/$id.status"
    rm -rf "$tdir"
}
export -f run_one
export run_dir

dirty_before=$(git -C "$top" status --porcelain 2>/dev/null)

ncpu() { nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4; }
printf '%s\n' "${tests[@]}" | xargs -P "${JOBS:-$(ncpu)}" -I{} bash -c 'run_one "$1"' _ {}

# ---- report ----
pass=0 fail=0 failed=()
for t in "${tests[@]}"; do
    id=$(tr '/' '_' <<<"$t")
    read -r rc secs <"$run_dir/$id.status"
    if [ "$rc" = 0 ]; then
        pass=$((pass + 1)); printf 'PASS  %-60s %3ss\n' "$t" "$secs"
    else
        fail=$((fail + 1)); failed+=("$t")
        what="exit $rc"; [ "$rc" = 124 ] && what="timed out"
        printf 'FAIL  %-60s %3ss  (%s)\n' "$t" "$secs" "$what"
        if [ -n "${VERBOSE:-}" ]; then sed 's/^/      | /' "$run_dir/$id.log" | tail -40; fi
    fi
done
for f in "${SKIP_TESTS[@]}"; do printf 'SKIP  %-60s (%s)\n' "$f" "$(skip_reason "$f")"; done | sort

dirty_after=$(git -C "$top" status --porcelain 2>/dev/null)
if [ "$dirty_before" != "$dirty_after" ]; then
    echo
    echo "DIRTY: the run changed the checkout:"
    diff <(echo "$dirty_before") <(echo "$dirty_after") | grep '^>' | sed 's/^> /  /'
    fail=$((fail + 1))
fi

echo
echo "$pass passed, $fail failed, ${#SKIP_TESTS[@]} skipped"
[ "$fail" -eq 0 ]
