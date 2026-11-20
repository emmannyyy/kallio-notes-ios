/**
 * Golden vectors for the tools milestones (eraser, recogniser, transform, structure).
 * Imports xournal-web read-only. Writes under xournal-ios. Never writes into xournal-web.
 */
import { mkdirSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { eraseAt, insertStroke } from "../../../xournal-web/src/edit/document.ts";
import { strokeBox } from "../../../xournal-web/src/edit/geometry.ts";
import { moveSelection } from "../../../xournal-web/src/edit/selection.ts";
import { addLayer, insertBlankPage, renameLayer } from "../../../xournal-web/src/edit/structure.ts";
import { rotateElement, scaleElement } from "../../../xournal-web/src/edit/transform.ts";
import { createText } from "../../../xournal-web/src/edit/objects.ts";
import { modelFromRoot, type StrokeModel } from "../../../xournal-web/src/format/model.ts";
import { parseXml, serializeXml } from "../../../xournal-web/src/format/xml.ts";
import { splitStroke } from "../../../xournal-web/src/ink/erase.ts";
import { recognizeShape, type Pt } from "../../../xournal-web/src/ink/recognize.ts";

const here = path.dirname(fileURLToPath(import.meta.url));
const webRoot = path.resolve(here, "../../../xournal-web");
const outDir = path.resolve(process.argv[2] ?? "");

if (!outDir || outDir === path.resolve(".")) {
  console.error("usage: tsx scripts/goldens/m4.ts <goldens-dir>");
  process.exit(1);
}
if (outDir === webRoot || outDir.startsWith(webRoot + path.sep)) {
  console.error("refusing to write inside xournal-web");
  process.exit(1);
}

const historyDoc = `<?xml version="1.0" standalone="no"?>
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

const solidDoc = `<?xml version="1.0" standalone="no"?>
<xournal creator="test" fileversion="4">
<title>T</title>
<page width="200.5" height="100">
<background type="solid" color="#ffff00ff" style="plain"/>
<layer name="Ink">
<text font="Sans" size="12" x="1" y="2">keep</text>
</layer>
</page>
</xournal>
`;

const graphDoc = `<?xml version="1.0" standalone="no"?>
<xournal creator="test" fileversion="4">
<title>T</title>
<page width="200.5" height="100">
<background type="solid" color="#ffff00ff" style="graph" config="r1=14"/>
<layer name="Ink">
<text font="Sans" size="12" x="1" y="2">keep</text>
</layer>
</page>
</xournal>
`;

const imageDoc = `<?xml version="1.0" standalone="no"?>
<xournal fileversion="4"><page width="200" height="200"><layer>
<image left="10" top="20" right="40" bottom="50"><attachment path="pic.png"/></image>
</layer></page></xournal>
`;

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

function run(source: string, apply: (model: ReturnType<typeof modelFromRoot>, xml: ReturnType<typeof parseXml>) => void) {
  const xml = parseXml(source);
  const model = modelFromRoot(xml.root);
  apply(model, xml);
  return serializeXml(xml);
}

const documents = [
  {
    name: "erase-standard",
    source: historyDoc,
    stripAttachment: false,
    result: run(historyDoc, (model) => {
      insertStroke(model, 0, sampleStroke());
      eraseAt(model, 0, 50, 10, 5, "standard");
    }),
  },
  {
    name: "add-layer",
    source: solidDoc,
    stripAttachment: false,
    result: run(solidDoc, (model) => {
      addLayer(model, 0, "above");
      renameLayer(model, 0, 1, "Marks");
    }),
  },
  {
    name: "insert-page",
    source: graphDoc,
    stripAttachment: false,
    result: run(graphDoc, (model) => {
      insertBlankPage(model, 1, 0);
    }),
  },
  {
    name: "move-image",
    source: imageDoc,
    stripAttachment: true,
    result: run(imageDoc, (model) => {
      moveSelection(model, { pageIndex: 0, layerIndex: 0, indexes: [0] }, 5, -2);
    }),
  },
];

function piece(stroke: StrokeModel) {
  return stroke.points.map((p) => ({ x: p.x, y: p.y, z: p.z }));
}

const pressured: StrokeModel = {
  kind: "stroke",
  tool: "pen",
  color: { r: 255, g: 0, b: 0, a: 255 },
  width: 2,
  points: [
    { x: 0, y: 0, z: 1.2 },
    { x: 50, y: 0, z: 1.8 },
    { x: 100, y: 0, z: -1 },
  ],
  fill: -1,
  cap: "round",
  dashes: [],
};
const horizontal: StrokeModel = {
  ...pressured,
  points: [
    { x: 0, y: 0, z: -1 },
    { x: 100, y: 0, z: -1 },
  ],
};

const eraser = [
  { name: "pressured", pieces: splitStroke(pressured, 50, 0, 5)!.map(piece) },
  { name: "horizontal", pieces: splitStroke(horizontal, 50, 0, 5)!.map(piece) },
];

function wobble(pts: Pt[], amount: number): Pt[] {
  return pts.map((p, i) => ({ x: p.x + Math.sin(i * 1.7) * amount, y: p.y + Math.cos(i * 2.3) * amount }));
}

function polyline(corners: Pt[], perSide = 20): Pt[] {
  const out: Pt[] = [];
  for (let i = 0; i < corners.length - 1; i++) {
    const a = corners[i]!;
    const b = corners[i + 1]!;
    for (let s = 0; s < perSide; s++) out.push({ x: a.x + ((b.x - a.x) * s) / perSide, y: a.y + ((b.y - a.y) * s) / perSide });
  }
  out.push(corners[corners.length - 1]!);
  return out;
}

function ellipse(cx: number, cy: number, rx: number, ry: number, turns = 1, n = 80): Pt[] {
  return Array.from({ length: n + 1 }, (_, i) => {
    const t = (i / n) * Math.PI * 2 * turns;
    return { x: cx + rx * Math.cos(t), y: cy + ry * Math.sin(t) };
  });
}

function sCurve(): Pt[] {
  const pts: Pt[] = [];
  for (let i = 0; i <= 48; i++) {
    const t = i / 48;
    pts.push({ x: 80 + Math.sin(t * Math.PI * 2) * 36, y: 20 + t * 140 });
  }
  return pts;
}

const rough = [
  { name: "line", input: wobble(polyline([{ x: 10, y: 100 }, { x: 210, y: 104 }]), 1.5) },
  { name: "circle", input: wobble(ellipse(100, 100, 60, 57), 2) },
  { name: "ellipse", input: wobble(ellipse(100, 100, 90, 40), 1.5) },
  {
    name: "rectangle",
    input: wobble(polyline([{ x: 20, y: 20 }, { x: 200, y: 24 }, { x: 198, y: 120 }, { x: 22, y: 118 }, { x: 21, y: 22 }]), 1.5),
  },
  {
    name: "triangle",
    input: wobble(polyline([{ x: 100, y: 20 }, { x: 190, y: 170 }, { x: 10, y: 170 }, { x: 100, y: 22 }]), 1.5),
  },
  { name: "s", input: sCurve() },
];

const recognize = rough.map((row) => {
  const shape = recognizeShape(row.input, 10);
  if (row.name === "s" && shape) {
    console.error(`S was recognised as ${shape.kind}`);
    process.exit(1);
  }
  if (row.name !== "s" && !shape) {
    console.error(`${row.name} was not recognised`);
    process.exit(1);
  }
  return { name: row.name, kind: shape?.kind ?? null, input: row.input, path: shape?.path ?? null };
});

const turned = rotateElement(
  {
    kind: "stroke",
    tool: "pen",
    color: { r: 0, g: 0, b: 0, a: 255 },
    width: 1,
    points: [
      { x: 10, y: 0, z: -1 },
      { x: 20, y: 0, z: -1 },
    ],
    fill: -1,
    cap: "round",
    dashes: [],
  },
  0,
  0,
  Math.PI / 2,
) as StrokeModel;

const scaledSource: StrokeModel = {
  kind: "stroke",
  tool: "pen",
  color: { r: 0, g: 0, b: 0, a: 255 },
  width: 2,
  points: [
    { x: 10, y: 10, z: 1 },
    { x: 30, y: 20, z: 3 },
  ],
  fill: -1,
  cap: "round",
  dashes: [],
};
const before = strokeBox(scaledSource)!;
const scaled = scaleElement(scaledSource, 2, 2, before.minX, before.minY) as StrokeModel;
const after = strokeBox(scaled)!;
const hello = createText(20, 30, "Hello", "Sans", 12, { r: 0, g: 0, b: 0, a: 255 });
const even = scaleElement(hello, 2, 2, 10, 10);
if (!even || even.kind !== "text") {
  console.error("text scale failed");
  process.exit(1);
}

function mulberry32(seed: number) {
  let s = seed >>> 0;
  return () => {
    s = (s + 0x6d2b79f5) >>> 0;
    let t = Math.imul(s ^ (s >>> 15), 1 | s);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function inkStroke(cap: "round" | "butt" | "square", points: { x: number; y: number; z: number }[], width = 2): StrokeModel {
  return {
    kind: "stroke",
    tool: "pen",
    color: { r: 0, g: 0, b: 0, a: 255 },
    width,
    points,
    fill: -1,
    cap,
    dashes: [],
  };
}

const closedLoop = inkStroke("round", [
  { x: 0, y: 0, z: -1 },
  { x: 100, y: 0, z: -1 },
  { x: 100, y: 80, z: -1 },
  { x: 0, y: 80, z: -1 },
  { x: 0.1, y: 0.05, z: -1 },
]);
const buttLine = inkStroke("butt", [
  { x: 0, y: 10, z: -1 },
  { x: 80, y: 10, z: -1 },
]);
const squareLine = inkStroke("square", [
  { x: 0, y: 20, z: -1 },
  { x: 80, y: 20, z: -1 },
]);
const onePoint = inkStroke("round", [{ x: 12, y: 14, z: -1 }]);

function namedErase(name: string, stroke: StrokeModel, x: number, y: number, half: number) {
  const parts = splitStroke(stroke, x, y, half);
  return {
    name,
    cap: stroke.cap,
    width: stroke.width,
    points: piece(stroke),
    x,
    y,
    half,
    pieces: parts ? parts.map(piece) : null,
  };
}

const rand = mulberry32(0x4d34);
const stressCaps = ["round", "butt", "square"] as const;
const stressStrokes = Array.from({ length: 30 }, (_, i) => {
  const n = i % 7 === 0 ? 1 : 4 + (i % 5);
  const x0 = rand() * 180;
  const y0 = rand() * 80;
  const points = [];
  for (let k = 0; k < n; k++) {
    points.push({ x: x0 + rand() * 40, y: y0 + rand() * 30, z: k === n - 1 ? -1 : rand() * 2 });
  }
  if (i % 4 === 0 && points.length >= 3) {
    const first = points[0]!;
    points.push({ x: first.x + 0.05, y: first.y - 0.04, z: -1 });
  }
  return inkStroke(stressCaps[i % 3]!, points, 0.5 + (i % 5) * 0.4);
});
const stressTrials = [];
for (let t = 0; t < 200; t++) {
  const index = Math.floor(rand() * stressStrokes.length);
  const stroke = stressStrokes[index]!;
  const x = rand() * 220 - 10;
  const y = rand() * 140 - 10;
  const half = 1 + rand() * 8;
  const parts = splitStroke(stroke, x, y, half);
  stressTrials.push({ index, x, y, half, pieces: parts ? parts.map(piece) : null });
}

const eraserCases = [
  namedErase("closed-loop", closedLoop, 0, 40, 6),
  namedErase("butt", buttLine, 40, 10, 4),
  namedErase("square", squareLine, 40, 20, 4),
  namedErase("one-point", onePoint, 12, 14, 3),
];

const golden = {
  documents,
  eraser,
  eraserCases,
  eraserStress: {
    strokes: stressStrokes.map((stroke) => ({ cap: stroke.cap, width: stroke.width, points: piece(stroke) })),
    trials: stressTrials,
  },
  recognize,
  rotateStroke: piece(turned),
  scaleStroke: {
    width: scaled.width,
    minX: after.minX,
    minY: after.minY,
    maxX: after.maxX,
    maxY: after.maxY,
    points: piece(scaled),
  },
  scaleText: { size: even.size, x: even.matrix.x, y: even.matrix.y },
};

mkdirSync(outDir, { recursive: true });
writeFileSync(path.join(outDir, "m4.json"), JSON.stringify(golden));
console.log(`wrote ${path.join(outDir, "m4.json")}`);
