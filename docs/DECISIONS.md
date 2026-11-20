# Owner decisions

- **2026-11-20 — Rotated / non-uniform text compatibility:** write the `matrix` attribute (web / Xournal++ 1.3 parity) AND also write legacy `x`/`y` (and size) so desktop Xournal++ 1.2 can open the file without aborting. Must stay byte-equal to the web for non-rotated text. Applies from M4e/M4g.
- **2026-11-20 — Minimum OS:** iPadOS 17 (plan default; not yet confirmed by owner).
- **2026-11-20 — Rotated images:** same rule as rotated text (owner left compatibility calls to the orchestrator): write `matrix` and also the legacy `left/top/right/bottom` frame so Xournal++ 1.2 opens the file, after confirming with `scripts/xournalpp-check.sh` that 1.2 rejects matrix-only images. Byte-equal to the web for unrotated images.
