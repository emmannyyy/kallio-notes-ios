#!/bin/bash
# Exit 0 only when it is safe to boot the one simulator. Wait up to 10 minutes.
set -euo pipefail

deadline=$((SECONDS + 600))

free_gb() {
  df -g /System/Volumes/Data | awk 'NR==1 { for (i = 1; i <= NF; i++) if ($i == "Available") col = i } NR == 2 { print $col }'
}

browser_busy() {
  # Look at executable paths, not command lines: a queued `lockf … npx playwright`
  # (or an agent's shell wrapper that mentions playwright) is not a running browser,
  # and waiting on it while we hold the build lock deadlocks. Playwright's browsers
  # live under ms-playwright; headless Chrome is chrome-headless-shell.
  ps -axo comm= | grep -E 'ms-playwright|chrome-headless-shell|headless_shell' >/dev/null
}

while true; do
  reasons=()
  if browser_busy; then
    reasons+=("playwright or chrome-headless is running")
  fi
  if pgrep -x xcodebuild >/dev/null 2>&1; then
    reasons+=("xcodebuild is running")
  fi
  listing="$(xcrun simctl list devices booted)"
  booted="$(printf '%s\n' "$listing" | grep -c '(Booted)' || true)"
  if [[ "${booted:-0}" -gt 0 ]]; then
    reasons+=("a simulator is already booted")
  fi
  avail="$(free_gb)"
  if [[ "${avail:-0}" -lt 3 ]]; then
    reasons+=("only ${avail:-?} GB free on /System/Volumes/Data (need 3)")
  fi

  if [[ ${#reasons[@]} -eq 0 ]]; then
    exit 0
  fi

  if (( SECONDS >= deadline )); then
    echo "sim-guard: still blocked after 10 minutes:" >&2
    for reason in "${reasons[@]}"; do
      echo "  - ${reason}" >&2
    done
    exit 1
  fi

  echo "sim-guard: waiting (${reasons[*]})" >&2
  sleep 30
done
