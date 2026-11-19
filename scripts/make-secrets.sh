#!/bin/bash
# Write Config/Secrets.xcconfig from xournal-web's env file. Prints only "written".
set -euo pipefail
cd "$(dirname "$0")/.."

env_file="../xournal-web/.env.local"
out="Config/Secrets.xcconfig"

if [[ ! -f "$env_file" ]]; then
  echo "missing ../xournal-web/.env.local" >&2
  exit 1
fi

python3 - "$env_file" "$out" <<'PY'
import sys
from pathlib import Path

env_path, out_path = sys.argv[1], sys.argv[2]
vals = {}
for line in Path(env_path).read_text().splitlines():
    line = line.strip()
    if not line or line.startswith("#") or "=" not in line:
        continue
    key, value = line.split("=", 1)
    vals[key.strip()] = value.strip().strip('"').strip("'")

url = vals.get("VITE_SUPABASE_URL", "")
anon = vals.get("VITE_SUPABASE_ANON_KEY", "")
host = url.split("://", 1)[-1].split("/", 1)[0].split(":", 1)[0]
bad = (
    not host
    or not anon
    or "/" in host
    or "//" in anon
    or any(ch.isspace() for ch in anon)
    or any(ch.isspace() for ch in host)
)
if bad:
    sys.stderr.write("could not read supabase settings\n")
    sys.exit(1)

path = Path(out_path)
path.write_text(f"SUPABASE_HOST = {host}\nSUPABASE_ANON_KEY = {anon}\n")
path.chmod(0o600)
print("written")
PY
