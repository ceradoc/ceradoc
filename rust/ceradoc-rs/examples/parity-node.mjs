// Full-vector WASM cross-runtime parity (#390 deliverable 4):
// executes the sealed ceradoc-adoc artifact through the wasm32 build
// against every Ruby-generated fixture under tests/fixtures/ and
// asserts identical raw capture trees under the slice-to-string contract.
//
// Run after `wasm-pack build --target web --features wasm`:
//   node rust/ceradoc-rs/examples/parity-node.mjs
import { readdir, readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import assert from 'node:assert/strict';

const here = dirname(fileURLToPath(import.meta.url));
const crateRoot = join(here, '..');
const pkg = join(crateRoot, 'pkg');
const fixturesDir = join(crateRoot, 'tests', 'fixtures');

const wasm = await import(join(pkg, 'ceradoc_rs.js'));
await wasm.default({ module_or_path: await readFile(join(pkg, 'ceradoc_rs_bg.wasm')) });

const artifact = await readFile(
  join(crateRoot, '..', '..', 'ceradoc-adoc', 'grammar', 'ceradoc-adoc.artifact.json'),
  'utf8'
);

function isTerminal(obj) {
  if (obj === null || typeof obj !== 'object' || Array.isArray(obj)) return false;
  const keys = Object.keys(obj);
  return (
    keys.length === 5 &&
    Object.hasOwn(obj, 'value') &&
    Object.hasOwn(obj, 'line') &&
    Object.hasOwn(obj, 'column') &&
    Object.hasOwn(obj, 'offset') &&
    Object.hasOwn(obj, 'length')
  );
}

function normalizeTerminals(value) {
  if (Array.isArray(value)) return value.map(normalizeTerminals);
  if (isTerminal(value)) return value.value ?? null;
  if (value !== null && typeof value === 'object') {
    const out = {};
    for (const [k, v] of Object.entries(value)) {
      out[k] = normalizeTerminals(v);
    }
    return out;
  }
  return value;
}

const files = (await readdir(fixturesDir)).filter((f) => f.endsWith('.input.adoc')).sort();
assert(files.length > 100, `expected > 100 fixtures, found ${files.length}`);

const failures = [];
for (const file of files) {
  const name = file.slice(0, -'.input.adoc'.length);
  const input = await readFile(join(fixturesDir, file), 'utf8');
  const expected = JSON.parse(await readFile(join(fixturesDir, `${name}.raw.json`), 'utf8'));
  try {
    const actual = normalizeTerminals(JSON.parse(wasm.parseShape(artifact, 'document', input)));
    assert.deepStrictEqual(actual, expected);
  } catch (err) {
    failures.push(`${name}: ${err.message}`);
  }
}

assert.equal(failures.length, 0, `${failures.length} divergent fixtures:\n${failures.join('\n')}`);
console.log(`WASM parity OK: ${files.length}/${files.length} sealed vectors match Ruby`);
