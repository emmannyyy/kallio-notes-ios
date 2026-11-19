#!/bin/bash
# Placeholder. Filled in M1a (stroke builder and stabiliser) and M2b (expected.xml).
set -euo pipefail

cat <<'EOF'
gen-goldens.sh is not implemented yet.

Plan (docs/PLAN.md section 3.5): this script runs a small TypeScript program
that lives in xournal-ios/scripts, executed with
../xournal-web/node_modules/.bin/tsx. It imports xournal-web modules read-only
(no browser) and writes JSON into Packages/XoppKit/Tests/Fixtures/vectors/.

The vectors are inputs and the web code's outputs for the stroke builder,
stabiliser, eraser split, squiggle, recogniser, shapes, number formatting,
and the web's re-serialised XML for each public fixture (expected.xml).
The JSON is committed, so swift test never needs Node. Swift must produce
the same numbers (tolerance 1e-9) and the same XML.

M1a fills the stroke-builder and stabiliser vectors.
M2b writes expected.xml per fixture and the edit-case goldens.
EOF
