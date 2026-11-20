/**
 * Golden XML for M2b. Imports xournal-web read-only.
 * Writes expected.xml per public fixture and the edit-case documents.
 * Never writes into xournal-web. Never reads fixtures/private.
 */
import { mkdirSync, readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { applyEdit, insertElements, replaceElement, revertEdit } from "../../../xournal-web/src/edit/document.ts";
import { textToNode } from "../../../xournal-web/src/format/elementXml.ts";
import { readXoppXml } from "../../../xournal-web/src/format/io.ts";
import { modelFromRoot, type StrokeModel, type TextModel } from "../../../xournal-web/src/format/model.ts";
import { strokeToNode } from "../../../xournal-web/src/format/strokeXml.ts";
import { parseXml, serializeXml, type XmlElement } from "../../../xournal-web/src/format/xml.ts";

const here = path.dirname(fileURLToPath(import.meta.url));
const webRoot = path.resolve(here, "../../../xournal-web");
const fixturesDir = path.resolve(here, "../../Packages/XoppKit/Tests/Fixtures/public");
const outDir = path.resolve(process.argv[2] ?? "");

if (!outDir || outDir === path.resolve(".")) {
  console.error("usage: tsx scripts/goldens/m2b.ts <goldens-dir>");
  process.exit(1);
}
for (const dir of [outDir, fixturesDir]) {
  if (dir === webRoot || dir.startsWith(webRoot + path.sep)) {
    console.error("refusing to touch xournal-web");
    process.exit(1);
  }
}

function sampleStroke(): StrokeModel {
  return {
    kind: "stroke",
    tool: "pen",
    color: { r: 255, g: 0, b: 0, a: 255 },
    width: 2,
    points: [
      { x: 0, y: 10, z: -1 },
      { x: 100, y: 10, z: -1 },
    ],
    fill: -1,
    cap: "round",
    dashes: [6, 3],
    ts: "9",
    fn: "a.mp3",
  };
}

function addedText(): TextModel {
  return {
    kind: "text",
    font: "Sans",
    size: 14,
    color: { r: 0, g: 0, b: 255, a: 255 },
    matrix: { xx: 1, yx: 0, xy: 0, yy: 1, x: 5, y: 6 },
    text: "added",
    align: "left",
    justify: false,
  };
}

const plain = `<?xml version="1.0" standalone="no"?>
<xournal creator="test" fileversion="4">
<title>T</title>
<page width="200" height="100">
<background type="solid" color="#ffffffff" style="plain"/>
<layer>
<text font="Sans" size="12" x="1" y="2">keep</text>
</layer>
</page>
</xournal>
`;

const between = `<?xml version="1.0" standalone="no"?>
<xournal creator="test" fileversion="4">
<title>T</title>
<page width="200" height="100">
<background type="solid" color="#ffffffff" style="plain"/>
<layer>
<text font="Sans" size="12" x="1" y="2">keep</text>
<timestamp ts="1"/>
<stroke tool="pen" color="#000000ff" width="1">0 0 10 10</stroke>
</layer>
</page>
</xournal>
`;

function fresh(source: string) {
  const xml = parseXml(source);
  return { xml, model: modelFromRoot(xml.root) };
}

const expectedDir = path.join(outDir, "expected");
const editsDir = path.join(outDir, "edits");
mkdirSync(expectedDir, { recursive: true });
mkdirSync(editsDir, { recursive: true });

const names = readdirSync(fixturesDir).sort();
let fixtures = 0;
for (const name of names) {
  const file = path.join(fixturesDir, name, "doc.xopp");
  try {
    if (!statSync(file).isFile()) continue;
  } catch {
    continue;
  }
  const xml = readXoppXml(new Uint8Array(readFileSync(file)));
  writeFileSync(path.join(expectedDir, `${name}.xml`), serializeXml(xml));
  fixtures += 1;
  console.log(`expected ${name}`);
}

const inserted = sampleStroke();
const betweenDoc = fresh(between);
applyEdit(betweenDoc.model, {
  pageIndex: 0,
  layerIndex: 0,
  index: 1,
  removed: [],
  inserted: [{ model: inserted, node: strokeToNode(inserted) }],
});
const betweenLayer = betweenDoc.model.pages[0]!.layers[0]!.node;
const childIndex = betweenLayer.children.findIndex(
  (node) => node.type === "element" && node.name === "stroke" && (node as XmlElement).attrs.some((attr) => attr.name === "ts" && attr.value === "9"),
);
writeFileSync(path.join(editsDir, "insert-between-before.xml"), serializeXml(parseXml(between)));
writeFileSync(path.join(editsDir, "insert-between-after.xml"), serializeXml(betweenDoc.xml));

const replaced = fresh(plain);
const current = replaced.model.pages[0]!.layers[0]!.elements[0]!;
if (current.kind !== "text") throw new Error("expected a text element");
const moved: TextModel = { ...current, matrix: { ...current.matrix, x: 30, y: 40 } };
const replaceEdit = replaceElement(replaced.model, 0, 0, 0, moved);
writeFileSync(path.join(editsDir, "replace-text-before.xml"), serializeXml(parseXml(plain)));
writeFileSync(path.join(editsDir, "replace-text-after.xml"), serializeXml(replaced.xml));
revertEdit(replaced.model, replaceEdit);
writeFileSync(path.join(editsDir, "replace-text-undo.xml"), serializeXml(replaced.xml));

const paired = fresh(plain);
insertElements(paired.model, 0, [sampleStroke(), addedText()]);
writeFileSync(path.join(editsDir, "insert-pair-before.xml"), serializeXml(parseXml(plain)));
writeFileSync(path.join(editsDir, "insert-pair-after.xml"), serializeXml(paired.xml));

const removed = fresh(plain);
const removeEdit = replaceElement(removed.model, 0, 0, 0, null);
writeFileSync(path.join(editsDir, "remove-text-before.xml"), serializeXml(parseXml(plain)));
writeFileSync(path.join(editsDir, "remove-text-after.xml"), serializeXml(removed.xml));
revertEdit(removed.model, removeEdit);
writeFileSync(path.join(editsDir, "remove-text-undo.xml"), serializeXml(removed.xml));

const movedNode = textToNode(moved);
writeFileSync(
  path.join(outDir, "m2b.json"),
  `${JSON.stringify(
    {
      fixtures,
      insertBetween: { contentIndex: 1, childIndex },
      replaceText: {
        elementIndex: 0,
        x: 30,
        y: 40,
        attributeOrder: movedNode.attrs.map((attr) => attr.name),
      },
      removeText: { elementIndex: 0 },
    },
    null,
    2,
  )}\n`,
);
console.log(`insert-between child index ${childIndex}; ${fixtures} fixtures`);
