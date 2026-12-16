# Tests

SekaiPop's tests live in `sekaipop/tests/`, one folder per area (`lock-calendar-test/`,
`wheel-test/`, ...). Quickshell can't run outside a session, so most of them read the QML as
text, or cut the real function bodies out of it and run them in Node against stand-ins. A few
run a script for real (`*.sh`, `*.py`) against a scratch folder.

## Running them

All of them, from the repository root:

```sh
bash sekaipop/tests/run-all.sh
```

It prints `PASS` / `FAIL` per test, then a count, and exits 1 if anything failed. Some options:

```sh
bash sekaipop/tests/run-all.sh lock wheel     # only tests whose path has "lock" or "wheel" in it
VERBOSE=1 bash sekaipop/tests/run-all.sh      # print the end of a failing test's output
JOBS=1 bash sekaipop/tests/run-all.sh         # one at a time (default: one per CPU)
```

One test on its own, from the `sekaipop` folder (each file's first lines say how):

```sh
cd sekaipop
node tests/wheel-test/wheel_source_test.js
sh tests/analyzer-test/run-tests.sh
```

They need `node`, `python3` with `numpy` (the analyzer test), `sh` and `bash`. Nothing needs a
running shell, a network or a display.

## macOS

`sekaipop/tests/run-all.sh` runs cleanly under macOS's system `/bin/bash` (3.2+) and BSD coreutils (`sysctl hw.ncpu`, optional `timeout`, BSD `stat`/`date`/`md5`). Platform-specific `macos-*-test/` checks run automatically on macOS, while Linux-only suites are skipped. If `numpy` is not installed in `python3`, `tests/analyzer-test/run-tests.sh` fails on the missing `numpy` import.

## What the runner counts as a test

- Every top-level `*.js`, `*.sh` and `*.py` in a `tests/*-test/` folder, run from `sekaipop/`
  with `node`, `python3`, or `sh` / `bash` by the file's `#!` line.
- A folder with a `run-tests.sh` (`analyzer-test/`) is run through that script alone: it runs
  the folder's tests itself, and its other files are its helpers.
- Files in a subfolder (`fake_aubio/`, `shader-sim/`) are helpers, never run on their own.
- The perf-test tools (`perf-baseline.sh`, `bisect-gpu.sh`, `gpu-attribution.py`,
  `qs-frames.py`) measure or restart the running shell. They are not tests, and the runner
  lists them as `SKIP`. Run them by hand, as their own headers say.

## What a test may and may not do

- **Write only under `$TMPDIR`.** The runner gives each test its own `TMPDIR` and removes it
  afterwards (under `~/.cache/test-tmp` unless `TMPDIR` is set; on machines where `/tmp` is
  RAM, that keeps leftovers off it). Never a fixed path like `/tmp/name`: two runs at once then
  read each other's half-written files (the analyzer test failed now and then for exactly that).
- **Leave the checkout as it was.** If a run adds or changes a file in the git checkout, the
  runner prints `DIRTY` with the files and counts it as a failure. Python's `__pycache__` folders
  are ignored (`sekaipop/tests/.gitignore`) and never committed.
- **Not depend on the machine's time zone, language or date.** The runner leaves them as they
  are on purpose, so such a test fails where it should. Fixed dates in the test's own data are
  fine.

## When a test fails on `main`

Find out which of these it is before changing anything (`git log -S` / `git log -L` on the
lines the test reads tell you who changed them and why):

1. **The code changed on purpose and the test wasn't updated.** Update the test to check the
   new behaviour, keeping what it was there to protect, and say in a comment which commit made
   the change.
2. **The test caught a real bug.** Fix the code, not the test.
3. **The test depends on the machine** (time zone, locale, a path, a tool). Make it
   deterministic.

Never loosen a check just so it passes, and never delete one without saying why.
