#!/bin/bash
# Fail if the licence shipped inside the app has drifted from the repo's LICENSE,
# or if a licence text the About screen lists is missing.
set -euo pipefail
cd "$(dirname "$0")/.."

dir=App/Resources/Licences
view=App/Settings/AboutLicencesView.swift
status=0

if ! cmp -s LICENSE "$dir/licence-gpl-2.0.txt"; then
  echo "LICENSE and $dir/licence-gpl-2.0.txt differ" >&2
  status=1
fi

for name in $(grep -oE 'resource: "licence-[^"]+"' "$view" | sed -E 's/.*"(.*)"/\1/'); do
  if [[ ! -s "$dir/$name.txt" ]]; then
    echo "missing licence text: $dir/$name.txt (listed in $view)" >&2
    status=1
  fi
done

# Optional: pass a built .app to confirm the texts landed in the bundle.
if [[ $# -gt 0 ]]; then
  for file in "$dir"/*.txt; do
    if ! cmp -s "$file" "$1/$(basename "$file")"; then
      echo "not in the app bundle, or different: $(basename "$file")" >&2
      status=1
    fi
  done
fi

[[ $status -eq 0 ]] && echo "licences ok"
exit $status
