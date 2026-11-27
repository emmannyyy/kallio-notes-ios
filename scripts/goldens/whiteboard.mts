/**
 * Cross-app whiteboard golden (xournal-ios#14, xournal-web#30 / PR #34). Imports xournal-web
 * read-only and writes, with the web's own code, a whiteboard that was grown, drawn on near
 * the start and far out, and saved: `web-board.xopp` (gzip, mtime 0) and `web-board.xml`.
 * XoppCoreTests/WhiteboardCrossAppTests opens it and checks a byte-identical round trip.
 *
 * usage: XW_WEB=<xournal-web checkout on feat/whiteboard> <web>/node_modules/.bin/tsx \
 *          scripts/goldens/whiteboard.mts Packages/XoppKit/Tests/Fixtures/goldens/whiteboard
 * Never writes into xournal-web.
 */
import { mkdirSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const web = path.resolve(process.env.XW_WEB ?? path.resolve(here, "../../../xournal-web"));
const outDir = path.resolve(process.argv[2] ?? "");
if (!process.argv[2] || outDir === web || outDir.startsWith(web + path.sep)) {
  console.error("usage: tsx scripts/goldens/whiteboard.mts <out-dir outside xournal-web>");
  process.exit(1);
}
const load = (p: string) => import(path.join(web, "src", p));
const { whiteboardDocument } = await load("format/create.ts");
const { modelFromRoot } = await load("format/model.ts");
const { serializeXml } = await load("format/xml.ts");
const { encodeXopp } = await load("format/io.ts");
const { insertStroke, insertElements } = await load("edit/document.ts");
const { createText } = await load("edit/objects.ts");
const { roomFor, prepareBoardForSave } = await load("edit/whiteboard.ts");
const { isWhiteboard } = await load("format/whiteboard.ts");

const BLUE = { r: 51, g: 51, b: 204, a: 255 };
const RED = { r: 220, g: 38, b: 38, a: 255 };
function line(x0: number, y0: number, x1: number, y1: number, width: number, color = BLUE, z = -1) {
  const points = Array.from({ length: 11 }, (_, i) => ({ x: x0 + ((x1 - x0) * i) / 10, y: y0 + ((y1 - y0) * i) / 10, z }));
  return { kind: "stroke", tool: "pen", color, width, points, fill: -1, cap: "round", dashes: [] };
}

const xml = whiteboardDocument();
const model = modelFromRoot(xml.root);
const page = model.pages[0];
// The view wandered far right and down: the open page grew (not saved).
const grown = roomFor(page, { x: 6000, y: 5000, w: 1200, h: 800 });
page.width = grown.width;
page.height = grown.height;
insertStroke(model, 0, line(50, 60, 400, 80, 1.41));
insertStroke(model, 0, line(300, 900, 700, 950, 2.26, RED, 3.1));
// Text sits well inside the strokes, so the saved size does not depend on font metrics.
insertElements(model, 0, [createText(320, 400, "Revision plan", "Sans", 24, BLUE)]);
insertStroke(model, 0, line(6200, 5300, 6800, 5600, 2.26));
// No CoreText/canvas here: a stub measure is enough because the text is not the outermost ink.
const measure = (box: { text: string; size: number }) => ({ width: box.text.length * box.size * 0.6, height: box.size * 1.2 });
const size = prepareBoardForSave(model, measure);
if (!isWhiteboard(model) || !size) throw new Error("not a whiteboard");

const text = serializeXml(xml);
mkdirSync(outDir, { recursive: true });
writeFileSync(path.join(outDir, "web-board.xml"), text);
writeFileSync(path.join(outDir, "web-board.xopp"), encodeXopp(text, 0));
writeFileSync(path.join(outDir, "web-board.json"), JSON.stringify({ width: size.width, height: size.height, strokes: 3, texts: 1 }, null, 2) + "\n");
console.log(`whiteboard golden ${size.width} x ${size.height}`);
