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
const yellow = { r: 255, g: 255, b: 0, a: 255 };

function runStroke(spec) {
  const color = spec.color ?? blue;
  const first = spec.samples[0];
  const draft = beginStroke(spec.tool, color, spec.width, point(first), {
    pressure: spec.pressureEnabled ? undefined : false,
  });
  for (const sample of spec.samples.slice(1)) extendStroke(draft, point(sample));
  const stroke = finishStroke(draft, spec.release ? point(spec.release) : null);
  const node = strokeToNode(stroke);
  const pointText = node.children
    .filter((child) => child.type === "text")
    .map((child) => child.text)
    .join("");
  return {
    name: spec.name,
    tool: spec.tool,
    width: spec.width,
    pressureEnabled: spec.pressureEnabled,
    color,
    samples: spec.samples,
    release: spec.release,
    points: stroke.points.map((p) => ({ x: p.x, y: p.y, z: p.z })),
    widthAttribute: formatStrokeWidth(stroke),
    attributeOrder: node.attrs.map((a) => a.name),
    pointText,
    colorAttribute: node.attrs.find((attr) => attr.name === "color")?.value ?? "",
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
  {
    name: "highlighter",
    tool: "highlighter",
    width: 8.5,
    pressureEnabled: true,
    color: yellow,
    samples: [
      { x: 4, y: 12, pressure: 0.9 },
      { x: 40, y: 18, pressure: 0.2 },
      { x: 70, y: 11, pressure: 0.4 },
    ],
    release: null,
  },
  {
    name: "ball-pen",
    tool: "pen",
    width: 1.41,
    pressureEnabled: false,
    samples: [
      { x: 1, y: 2, pressure: 0.2 },
      { x: 15, y: 6, pressure: 0.95 },
      { x: 28, y: 3, pressure: 0 },
    ],
    release: { x: 28, y: 3, pressure: 0 },
  },
  {
    name: "no-pressure",
    tool: "pen",
    width: 2.26,
    pressureEnabled: true,
    samples: [
      { x: 8, y: 9, pressure: null },
      { x: 22, y: 14, pressure: null },
      { x: 36, y: 9, pressure: null },
    ],
    release: null,
  },
];

function line(count, stepMs, pointerType, withTimes) {
  const samples = [];
  for (let i = 0; i < count; i++) {
    const sample = {
      x: 10 + i * 1.75,
      y: 40 + (i % 2 === 0 ? 0.35 : -0.35) + Math.sin(i / 6) * 4,
      pressure: i % 11 === 7 ? 0 : 0.35 + (i % 5) * 0.12,
    };
    if (withTimes) sample.time = 5000 + i * stepMs;
    samples.push(sample);
  }
  return {
    pointerType,
    width: 1.41,
    samples,
    release: { x: samples[samples.length - 1].x + 3.2, y: 42.5, pressure: 0 },
  };
}

/** Exact halfway cases and 99999999.6: C `%.8g` wins, so they stay unit tests, not web goldens. */
function isExactTie(n) {
  if (!Number.isFinite(n) || n === 0) return false;
  const abs = Math.abs(n);
  const exp = Math.floor(Math.log10(abs));
  const scaled = abs / 10 ** (exp - 7);
  const frac = scaled - Math.floor(scaled);
  return Math.abs(frac - 0.5) < 1e-8;
}

const named = [
  { name: "0", input: 0, output: formatXoppNumber(0) },
  { name: "-0", input: 0, output: formatXoppNumber(-0) },
  { name: "1e-5", input: 1e-5, output: formatXoppNumber(1e-5) },
  { name: "12345678.9", input: 12345678.9, output: formatXoppNumber(12345678.9) },
  { name: "0.1+0.2", input: 0.1 + 0.2, output: formatXoppNumber(0.1 + 0.2) },
  { name: "595.275591", input: 595.275591, output: formatXoppNumber(595.275591) },
];

const extra = [];
function pushExtra(n) {
  if (!Number.isFinite(n) || Object.is(n, -0) || n === 0) return;
  if (Math.abs(n - 99999999.6) < 1e-3) return;
  if (isExactTie(n)) return;
  extra.push(n);
}
for (let i = -40; i <= 120; i++) pushExtra(i);
for (let i = 1; i <= 60; i++) {
  pushExtra(i / 7);
  pushExtra(i / 3);
  pushExtra(i * 0.15);
  pushExtra(i * 0.001);
  pushExtra(Math.PI * i);
  pushExtra(i * 1e-6);
  pushExtra(i * 1e6);
  pushExtra(i * 12.5);
  pushExtra(i * 0.425);
  pushExtra((i * 17) / 13);
}
for (const n of [
  595.275591, 841.889764, 0.1 + 0.2, 1.41, 2.26, 8.5, 19.84, 0.425, -1, 1e-4, 1e-6, 1e7, 2.5e-5, 9.9e7,
  0.000123456789, -595.275591, 1e8, 1e-7, -1e-5, 1234567.89, 0.000012345, 42.000001, 7.5, 0.35, 1.35,
]) {
  pushExtra(n);
}

const seen = new Set();
const numbers = [...named];
for (const n of extra) {
  if (numbers.length >= 206) break;
  const key = String(n);
  if (seen.has(key)) continue;
  seen.add(key);
  numbers.push({ name: `n${numbers.length}`, input: n, output: formatXoppNumber(n) });
}

const light = line(48, 4.17, "pen", true);
const strong = line(48, 8, "pen", true);
const lightFinger = line(48, 4.17, "finger", true);
const strongFinger = line(48, 8, "finger", true);
const untimed = line(48, 4.17, "pen", false);

const payload = {
  numbers,
  strokes: strokeSpecs.map(runStroke),
  stabilizer: [
    runStabilizer({ name: "light-pen-timestamps", level: "light", ...light }),
    runStabilizer({ name: "strong-pen-timestamps", level: "strong", ...strong }),
    runStabilizer({ name: "light-finger-timestamps", level: "light", ...lightFinger }),
    runStabilizer({ name: "strong-finger-timestamps", level: "strong", ...strongFinger }),
    runStabilizer({ name: "light-pen-no-times", level: "light", ...untimed }),
  ],
};

writeFileSync(outPath, `${JSON.stringify(payload, null, 2)}\n`);
console.log(`wrote ${outPath}`);
