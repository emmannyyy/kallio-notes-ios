<!--
TODO (owner): confirm the exact legal copyright holder name. "The Kallio Notes authors" is a
placeholder. Update it here, in README.md and in App/Settings/AboutLicencesView.swift.
-->

# Notices

SPDX-License-Identifier: GPL-2.0-or-later

Kallio Notes for iPad
Copyright (C) 2026 The Kallio Notes authors

This program is free software; you can redistribute it and/or modify it under the terms of the
GNU General Public License as published by the Free Software Foundation; either version 2 of the
License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without
even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU
General Public License for more details.

The full text of version 2 is in [LICENSE](LICENSE).

## Xournal++

Portions of this program are derived from Xournal++ (<https://github.com/xournalpp/xournalpp>),
Copyright (C) the Xournal++ authors, licensed GPL-2.0-or-later. See the upstream
[`AUTHORS`](https://github.com/xournalpp/xournalpp/blob/master/AUTHORS) and
[`copyright.txt`](https://github.com/xournalpp/xournalpp/blob/master/copyright.txt) files.

Some of these ports reached Swift by way of the TypeScript code in the Kallio Notes web app, which
ported them from Xournal++ first. Upstream paths below are relative to the Xournal++ repository.

| File here | Derived from (Xournal++) |
|---|---|
| `Packages/XoppKit/Sources/XoppRender/Stroke/StrokeContour.swift` | `src/core/model/StrokeContour.h`, `StrokeContour.cpp` (`StrokeContour::addToCairo`, `StrokeContourDashes::addToCairo`) |
| `Packages/XoppKit/Sources/XoppRender/Stroke/StrokePainter.swift` | `src/core/control/xojfile/LoadHandler.cpp` (`fixNullPressureValues`) |
| `Packages/XoppKit/Sources/XoppCore/Ink/LineStyle.swift` | `src/core/model/StrokeStyle.cpp` |
| `Packages/XoppKit/Sources/XoppCore/Ink/Stabilizer.swift` | `src/core/control/tools/StrokeStabilizer.h`, `StrokeStabilizer.cpp` (Arithmetic and ArithmeticInertia stabilisers) |
| `Packages/XoppKit/Sources/XoppCore/Ink/Eraser.swift` | `src/core/model/Stroke.cpp`, `src/core/model/eraser/ErasableStroke.cpp`, `src/core/control/tools/EraseHandler.cpp` |
| `Packages/XoppKit/Sources/XoppCore/Ink/StrokeBuilder.swift` | `src/core/control/tools/StrokeHandler.cpp` (`StrokeHandler::paintTo`), `InputHandler.h` constants |
| `Packages/XoppKit/Sources/XoppCore/Format/ElementXml.swift` | `src/core/control/xojfile/SaveHandler.cpp` |
| `Packages/XoppKit/Sources/XoppCore/Format/StrokeXml.swift` | `src/core/control/xojfile/SaveHandler.cpp` (stroke attributes and their order) |
| `Packages/XoppKit/Sources/XoppCore/Format/Color.swift` | `src/util/include/util/Color.h` (named colours) |

Other files follow Xournal++'s behaviour so that `.xopp` notebooks open the same way in both. The
whole program is GPL-2.0-or-later, so those are under the same terms.

Kallio Notes is not affiliated with or endorsed by the Xournal++ project.

### Test files and reference renders from Xournal++

| Here | Origin |
|---|---|
| `Packages/XoppKit/Tests/Fixtures/public/{image-fileversion-4, image-fileversion-5, latex-fileversion-4, latex-fileversion-5, layers, linebreaksLatex, links-fileversion-5, pages, relativePaths, strokes, text-fileversion-4, text-fileversion-5}/doc.xopp` | Byte-identical copies of `test/files/load/<name>.xopp` |
| `Packages/XoppKit/Tests/Fixtures/public/pages/pages.xopp.bg_1.png` | Byte-identical copy of `test/files/load/pages.xopp.bg_1.png` |
| `Packages/XoppKit/Tests/Fixtures/goldens/expected/*.xml` | The same twelve test files, decompressed |
| `Packages/XoppKit/Tests/Fixtures/public/*/ref/*.png` | Pages of those test files rendered by desktop Xournal++ 1.2.7 |
| `Packages/XoppKit/Tests/XoppRenderTests/Reference/*.png` | Rendered by desktop Xournal++ 1.2.7 from files written for these tests |

The app bundle also contains `Fixtures/public/strokes/doc.xopp` (added by `project.yml`), which is
one of the Xournal++ test files above.

## Third-party components

Versions are the ones resolved on 7 December 2026. The full licence texts shipped inside the app
are in [`App/Resources/Licences/`](App/Resources/Licences/) and are shown under
Settings → Licences and source code.

### Linked into the app

| Component | Version | Source | SPDX id | Copyright |
|---|---|---|---|---|
| supabase-swift | 2.55.7 | <https://github.com/supabase/supabase-swift> | MIT | Copyright (c) 2021 Supabase |
| ↳ SwiftPhoenixClient code inside it | | | MIT | Copyright (c) 2021 David Stump |
| ↳ Alamofire code inside it | | | MIT | Copyright (c) 2014-2018 Alamofire Software Foundation |
| ↳ Vapor code inside it | | | MIT | Copyright (c) 2020 Qutheory, LLC |
| swift-crypto (on iPadOS it forwards to Apple CryptoKit; BoringSSL is not compiled in) | 4.5.2 | <https://github.com/apple/swift-crypto> | Apache-2.0 | Copyright 2019 The SwiftCrypto Project |
| swift-http-types | 1.8.0 | <https://github.com/apple/swift-http-types> | Apache-2.0 | Copyright 2023 The Swift HTTP Types Project |
| swift-clocks | 1.1.1 | <https://github.com/pointfreeco/swift-clocks> | MIT | Copyright (c) 2022 Point-Free |
| swift-concurrency-extras | 1.4.3 | <https://github.com/pointfreeco/swift-concurrency-extras> | MIT | Copyright (c) 2023 Point-Free |
| xctest-dynamic-overlay (its `IssueReporting` module is linked into the app, not only into tests) | 1.13.1 | <https://github.com/pointfreeco/xctest-dynamic-overlay> | MIT | Copyright (c) 2021 Point-Free, Inc. |
| SwiftMath | 1.7.3 | <https://github.com/mgriebling/SwiftMath> | MIT | Copyright (c) 2023 Computer Inspirations |
| ↳ derived from iosMath | | <https://github.com/kostub/iosMath> | MIT | Copyright (c) 2013 MathChat |
| zlib | system library | <https://zlib.net> | Zlib | Part of iPadOS (`libz`); not redistributed by this project |

### Fetched by SwiftPM but not linked into the app

| Component | Version | Source | SPDX id | Copyright |
|---|---|---|---|---|
| swift-asn1 | 1.7.6 | <https://github.com/apple/swift-asn1> | Apache-2.0 | Copyright 2022 The SwiftASN1 Project |

### Maths fonts bundled with SwiftMath

SwiftMath ships all of these inside the app.

| Font file | SPDX id | Copyright |
|---|---|---|
| `latinmodern-math.otf` | GUST Font License (LPPL-1.3c based) | B. Jackowski, P. Strzelczyk, P. Pianowski (TeX users groups), 2012-2014 |
| `texgyretermes-math.otf` | GUST Font License (LPPL-1.3c based) | B. Jackowski, P. Strzelczyk, P. Pianowski (TeX users groups), 2012-2014 |
| `Asana-Math.otf` | OFL-1.1 | Apostolos Syropoulos 2007-2019; Young Ryu 2000; Claudio Beccari 1997, 1999 |
| `Euler-Math.otf` | OFL-1.1 | American Mathematical Society 1997, 2009; Khaled Hosny 2009, 2021; Daniel Flipo 2022-2024 |
| `FiraMath-Regular.otf` | OFL-1.1 | Xiangdong Zeng 2018-2020 |
| `Garamond-Math.otf` | OFL-1.1 | Yuansheng Zhao and Xiangdong Zeng 2018-2022 |
| `KpMath-Light.otf` | OFL-1.1 | Christophe Caignaert 2007-2018; Daniel Flipo 2019-2024 |
| `KpMath-Sans.otf` | OFL-1.1 | KpMath family (the file carries no full copyright line) |
| `LeteSansMath.otf` | OFL-1.1 | Chenjing Bu, Daniel Flipo 2024 |
| `LibertinusMath-Regular.otf` | OFL-1.1 | The Libertinus Project Authors 2012-2024 |
| `NotoSansMath-Regular.otf` | OFL-1.1 | Google LLC 2022 |
| `xits-math.otf` | OFL-1.1 | STI Pub Companies 2001-2011; MicroPress, Inc. 1998-2003; Elsevier 1990 |

### Licence compatibility

- MIT and Zlib code can be combined with GPL-2.0-or-later code.
- **Apache-2.0 is compatible with GPL version 3 but not with GPL version 2.** The app links
  Apache-2.0 libraries (swift-crypto, swift-http-types). Because this program is licensed
  "version 2 or any later version", the combined app is distributed under the terms of GPL version
  3 as far as those parts are concerned. The source files written for this project stay
  GPL-2.0-or-later. The GPL version 3 text ships inside the app next to version 2.
- The OFL-1.1 and GUST fonts are separate data files that the app loads at run time. They keep
  their own licences and are not covered by the GPL.

### Apple platform components

The app uses Apple system frameworks and **SF Symbols**. SF Symbols are used under Apple's own
terms, only on Apple platforms. They are not part of this program's source and are not covered by
the GPL.

## Other bundled assets

| Asset | Origin |
|---|---|
| App icon (`AppIcon.appiconset`) and brand mark (`BrandMark.imageset`) | Original artwork made for Kallio Notes. See "Trademarks" below. |
| `App/Resources/three-pages.pdf` | Small test PDF made for this project |
| `App/Debug/mark.png` | Small test image made for this project |
| `App/Debug/Replays/*.json` | Recorded or generated pen input for this project's tests |
| Toolbar and library icons drawn in `App/Toolbar/Icons.swift` and `App/Library/LibraryIcons.swift` | Drawn for this project |
| `App/Resources/PrivacyInfo.xcprivacy` | Written for this project |
| Scribble-to-erase heuristic (`Squiggle.swift`) | Ported from XournalPad, an earlier app by the same author |

The app ships no fonts of its own beyond those listed under SwiftMath.

## Trademarks

The name "Kallio Notes" and the Kallio Notes logo and app icon belong to the project owner. The
GPL grants no trademark rights. A modified version or fork distributed to others must use a
different name and a different icon.

"Xournal++" refers to the Xournal++ project; the name is used here only to say what this program is
compatible with and derived from.
