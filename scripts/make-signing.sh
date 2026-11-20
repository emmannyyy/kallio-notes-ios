#!/bin/bash
# Write Config/Signing.local.xcconfig. The file is gitignored.
# Prints only "written".
set -euo pipefail
cd "$(dirname "$0")/.."

cat > Config/Signing.local.xcconfig <<'EOF'
// Local signing. Gitignored. Created by scripts/make-signing.sh.
DEVELOPMENT_TEAM = VCHP3V7CQM
EOF
echo written
