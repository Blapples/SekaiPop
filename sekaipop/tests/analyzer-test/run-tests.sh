#!/bin/sh
# Made-up song -> analyzer -> chart rules. Needs python3 + numpy and node.
# Everything it writes goes in a folder of its own under $TMPDIR, removed at the end, so two
# runs at once don't read each other's half-written files, and nothing lands in the checkout
# (no __pycache__ either).
set -e
cd "$(dirname "$0")"
SEKAI_TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/sekai-analyzer.XXXXXX")
export SEKAI_TEST_DIR PYTHONDONTWRITEBYTECODE=1
trap 'rm -rf "$SEKAI_TEST_DIR"' EXIT
python3 evaluate.py
python3 ../../scripts/cava/sekai_analyzer.py --file "$SEKAI_TEST_DIR/sekai_test_song.raw" > "$SEKAI_TEST_DIR/sekai_frames.jsonl"
node chart_test.js "$SEKAI_TEST_DIR/sekai_frames.jsonl"
node chart_unit.js
node keybed_test.js
# the aubio glue, against a stand-in with the same API (NOT real aubio)
PYTHONPATH=fake_aubio python3 evaluate.py aubio
node chart_test.js "$SEKAI_TEST_DIR/sekai_frames_aubio.jsonl" | tail -1
