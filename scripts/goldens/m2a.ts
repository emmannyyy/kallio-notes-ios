/**
 * Golden counts and model signatures for M2a. Imports xournal-web read-only.
 * Reads only the public fixtures copied into xournal-ios. Never writes into xournal-web.
 */
import { readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { readXoppXml } from "../../../xournal-web/src/format/io.ts";
import { modelFromRoot, modelSignature } from "../../../xournal-web/src/format/model.ts";

const here = path.dirname(fileURLToPath(import.meta.url));
const webRoot = path.resolve(here, "../../../xournal-web");
const fixturesDir = path.resolve(here, "../../Packages/XoppKit/Tests/Fixtures/public");
const outPath = path.resolve(process.argv[2] ?? "");

if (!outPath || outPath === path.resolve(".")) {
  console.error("usage: tsx scripts/goldens/m2a.ts <output.json>");
  process.exit(1);
}
if (outPath === webRoot || outPath.startsWith(webRoot + path.sep)) {
  console.error("refusing to write inside xournal-web");
  process.exit(1);
}
if (fixturesDir === webRoot || fixturesDir.startsWith(webRoot + path.sep)) {
  console.error("refusing to read xournal-web fixtures");
  process.exit(1);
}

const kinds = ["stroke", "text", "link", "image", "teximage", "unknown"];
const backgrounds = ["solid", "pdf", "pixmap"];

function counts(model) {
  const elements = Object.fromEntries(kinds.map((kind) => [kind, 0]));
  const background = Object.fromEntries(backgrounds.map((kind) => [kind, 0]));
  let layers = 0;
  for (const page of model.pages) {
    background[page.background.type] += 1;
    layers += page.layers.length;
    for (const layer of page.layers) {
      for (const element of layer.elements) {
        elements[element.kind] = (elements[element.kind] ?? 0) + 1;
      }
    }
  }
  return {
    pages: model.pages.length,
    layers,
    fileversion: model.fileversion,
    elements,
    backgrounds: background,
  };
}

const fixtures = [];
for (const name of readdirSync(fixturesDir).sort()) {
  const file = path.join(fixturesDir, name, "doc.xopp");
  try {
    if (!statSync(file).isFile()) continue;
  } catch {
    continue;
  }
  const bytes = new Uint8Array(readFileSync(file));
  const xml = readXoppXml(bytes);
  const model = modelFromRoot(xml.root);
  fixtures.push({
    id: name,
    ...counts(model),
    signature: modelSignature(model),
  });
  console.log(
    `${name}: pages=${model.pages.length} layers=${fixtures.at(-1).layers} version=${model.fileversion}`,
  );
}

writeFileSync(outPath, `${JSON.stringify({ fixtures }, null, 2)}\n`);
console.log(`wrote ${fixtures.length} fixtures to ${outPath}`);
