# line-styles-web

`doc.xml` was written by xournal-web's own writer on `feat/dotted-pen` (web PR #32, commit ccf36c3), not by hand:
`dashesFor` + `beginStroke`/`extendStroke`/`finishStroke` + `insertStroke`, then `decodeXopp(writeXoppXml(doc))`.
It holds every named style (`dot`, `dash`, `dashdot`), width-scaled `cust:` pen and highlighter patterns, and a pressure (fountain) dash.
`StrokeStyleTests.testWebFileRoundTripsByteIdentically` checks iOS reads it, writes it back byte for byte, and makes the same stroke XML from the same inputs.

Generator (run with `tsx` from an archive of that branch, never inside the web checkout):

```ts
import { writeFileSync } from "node:fs";
import { insertStroke } from "./src/edit/document";
import { decodeXopp, writeXoppXml } from "./src/format/io";
import { modelFromRoot } from "./src/format/model";
import { parseXml } from "./src/format/xml";
import { dashesFor, type LineStyle } from "./src/ink/lineStyle";
import { beginStroke, extendStroke, finishStroke } from "./src/ink/strokeInput";

const doc = parseXml(`<?xml version="1.0" standalone="no"?>
<xournal creator="xournal-web" fileversion="4">
<title>Line styles from the web</title>
<page width="595.27559100" height="841.88976400">
<background type="solid" color="#ffffffff" style="plain"/>
<layer/>
</page>
</xournal>`);
const model = modelFromRoot(doc.root);
let y = 60;
function add(style: LineStyle, width: number, pressure: number | null, tool: "pen" | "highlighter", color = { r: 0x33, g: 0x33, b: 0xcc, a: 255 }) {
  const draft = beginStroke(tool, color, width, { x: 50, y, pressure }, { pressure: pressure !== null, dashes: dashesFor(style, width) });
  for (let i = 1; i <= 12; i++) extendStroke(draft, { x: 50 + i * 37.5, y: y + (i % 3) * 1.25, pressure });
  insertStroke(model, 0, finishStroke(draft, null));
  y += 40;
}
add("solid", 0.85, null, "pen");
add("dot", 0.85, null, "pen");
add("dash", 1.41, null, "pen");
add("dashdot", 0.85, null, "pen");
add("dot", 2.26, null, "pen");
add("dashdot", 2.26, null, "pen");
add("dash", 1.41, 0.6, "pen");
add("dot", 8.5, null, "highlighter", { r: 255, g: 255, b: 0, a: 255 });
writeFileSync(process.argv[2]!, decodeXopp(writeXoppXml(doc)));
```
