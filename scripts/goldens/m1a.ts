/**
 * Golden vectors for M1a. Imports xournal-web read-only and writes JSON
 * under xournal-ios. Run by scripts/gen-goldens.sh. Never writes into xournal-web.
 */
import { writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { beginStroke, extendStroke, finishStroke } from "../../../xournal-web/src/ink/strokeInput.ts";
import { makeStabilizer, stabilizeEnd } from "../../../xournal-web/src/ink/stabilizer.ts";
import { formatXoppNumber } from "../../../xournal-web/src/format/numberFormat.ts";
import { formatStrokeWidth, strokeToNode } from "../../../xournal-web/src/format/strokeXml.ts";

const here = path.dirname(fileURLToPath(import.meta.url));
const webRoot = path.resolve(here, "../../../xournal-web");
const outPath = path.resolve(process.argv[2] ?? "");

if (!outPath || outPath === path.resolve(".")) {
  console.error("usage: tsx scripts/goldens/m1a.ts <output.json>");
  process.exit(1);
}
if (outPath === webRoot || outPath.startsWith(webRoot + path.sep)) {
  console.error("refusing to write inside xournal-web");
  process.exit(1);
}

const blue = { r: 51, g: 51, b: 204, a: 255 };

function runStroke(spec) {
  const first = spec.samples[0];
  const draft = beginStroke(spec.tool, blue, spec.width, point(first), {
    pressure: spec.pressureEnabled ? undefined : false,
  });
  for (const sample of spec.samples.slice(1)) extendStroke(draft, point(sample));
  const stroke = finishStroke(draft, spec.release ? point(spec.release) : null);
  const node = strokeToNode(stroke);
  return {
    ...spec,
    points: stroke.points.map((p) => ({ x: p.x, y: p.y, z: p.z })),
    widthAttribute: formatStrokeWidth(stroke),
    attributeOrder: node.attrs.map((a) => a.name),
  };
}

function point(sample) {
  return { x: sample.x, y: sample.y, pressure: sample.pressure ?? null };
}

function runStabilizer(spec) {
  const first = spec.samples[0];
  const draft = beginStroke("pen", blue, spec.width, point(first));
  const stab = makeStabilizer(spec.level, spec.pointerType, point(first), first.time);
  if (!stab) throw new Error(`no stabiliser for ${spec.name}`);
  for (const sample of spec.samples.slice(1)) {
    const smoothed = stab.push(point(sample), sample.time);
    if (smoothed) extendStroke(draft, smoothed);
  }
  const release = spec.release ? point(spec.release) : null;
  stabilizeEnd(draft, stab, release);
  const stroke = finishStroke(draft, release);
  return {
    name: spec.name,
    level: spec.level,
    pointerType: spec.pointerType,
    width: spec.width,
    samples: spec.samples,
    release: spec.release,
    points: stroke.points.map((p) => ({ x: p.x, y: p.y, z: p.z })),
    widthAttribute: formatStrokeWidth(stroke),
  };
}

const strokeSpecs = [
  {
    name: "width-jumps",
    tool: "pen",
    width: 10,
    pressureEnabled: true,
    samples: [
      { x: 0, y: 0, pressure: 0.2 },
      { x: 12, y: 1.5, pressure: 0.85 },
      { x: 24, y: 0.25, pressure: 0.3 },
    ],
    release: null,
  },
  {
    name: "dot",
    tool: "pen",
    width: 2,
    pressureEnabled: true,
    samples: [{ x: 5, y: 6, pressure: 0.25 }],
    release: { x: 5, y: 6, pressure: 0.25 },
  },
  {
    name: "zero-pressure-tail",
    tool: "pen",
    width: 2,
    pressureEnabled: true,
    samples: [
      { x: 0, y: 0, pressure: 0.6 },
      { x: 8, y: 1, pressure: 0.6 },
      { x: 16, y: 2, pressure: 0 },
      { x: 24, y: 3, pressure: 0 },
      { x: 30, y: 4, pressure: 0.2 },
    ],
    release: { x: 40, y: 5, pressure: 0 },
  },
];

function line(count, stepMs, pointerType) {
  const samples = [];
  for (let i = 0; i < count; i++) {
    samples.push({
      x: 10 + i * 1.75,
      y: 40 + (i % 2 === 0 ? 0.35 : -0.35) + Math.sin(i / 6) * 4,
      pressure: i % 11 === 7 ? 0 : 0.35 + (i % 5) * 0.12,
      time: 5000 + i * stepMs,
    });
  }
  return {
    pointerType,
    width: 1.41,
    samples,
    release: { x: samples[samples.length - 1].x + 3.2, y: 42.5, pressure: 0 },
  };
}

const numbers = [
  ["0", formatXoppNumber(0)],
  ["-0", formatXoppNumber(-0)],
  ["1e-5", formatXoppNumber(1e-5)],
  ["12345678.9", formatXoppNumber(12345678.9)],
  ["0.1+0.2", formatXoppNumber(0.1 + 0.2)],
  ["595.275591", formatXoppNumber(595.275591)],
].map(([name, output]) => ({ name, output }));

const light = line(48, 4.17, "pen");
const strong = line(48, 8, "pen");

const payload = {
  numbers,
  strokes: strokeSpecs.map(runStroke),
  stabilizer: [
    runStabilizer({ name: "light-pen-timestamps", level: "light", ...light }),
    runStabilizer({ name: "strong-pen-timestamps", level: "strong", ...strong }),
  ],
};

writeFileSync(outPath, `${JSON.stringify(payload, null, 2)}\n`);
console.log(`wrote ${outPath}`);
