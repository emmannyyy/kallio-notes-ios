# XoppFind test fixtures

- `handwriting.xopp`: 2 A4 pages of synthetic "handwriting" pen strokes (8 lines each), generated from
  single-line SVG fonts with small jitter (0.25 pt) and slight line slope. Fonts from npm
  `hersheytext@2.0.0` (`svg_fonts/`):
  - page 1: Hershey Script 1 (Hershey fonts, free use with attribution: Dr. A. V. Hershey, U.S. National
    Bureau of Standards);
  - page 2: EMS Readability (SIL Open Font License, Sheldon B. Michaels).
- `handwriting.expected.json`: the text of every line.

Line `i` (from 0) has its baseline at about y = 90 + 48·i pt and starts at x = 50 pt.
No real student writing is used.
