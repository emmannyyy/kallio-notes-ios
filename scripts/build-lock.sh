# Sourced by every build/test script. Serialises builds, tests and simulator
# runs across agents working in this repo at the same time (16 GB Mac:
# never two builds or two simulators at once). Waits for the other job.
if [[ -z "${XW_BUILD_LOCKED:-}" ]]; then
  export XW_BUILD_LOCKED=1
  echo "[build-lock] waiting for /tmp/xournal-ios-build.lock …" >&2
  exec /usr/bin/lockf -k /tmp/xournal-ios-build.lock "scripts/$(basename "$0")" "$@"
fi
