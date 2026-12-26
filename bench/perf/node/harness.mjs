// Node / WASM lane of the public performance ledger (#673).
//
//   node bench/perf/node/harness.mjs --corpus tmp/perf-corpus \
//     --wasm tmp/ceradoc-ts/pkg --out tmp/perf-results/typescript-wasm.json
//
// Loads the wasm-pack build of ceradoc-ts (same exports the typed wrapper
// delegates to) and measures parse, parse->CoreModel, serialize and
// cross-format convert over the materialised corpus, using the same timing
// protocol as bench/perf/ruby_harness.rb. The WASM build exposes no HTML
// conversion, so convert->HTML is recorded unavailable.

import { createHash } from 'node:crypto';
import { mkdir, readFile, readdir, writeFile } from 'node:fs/promises';
import { cpus, platform, arch } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { performance } from 'node:perf_hooks';

const FORMATS = ['asciidoc', 'markdown'];
const CORPORA = ['fixtures', 'vectors', 'synthetic-1mb'];
const MIN_PASS_SECONDS = 0.5;
const MAX_PASSES = 5;
const CALIBRATION_ROUNDS = 20;
const CALIBRATION_DATA = Buffer.from('0123456789abcdef'.repeat(65_536), 'utf8');

function parseArgs(argv) {
  const opts = { runtime: 'typescript-wasm' };
  for (let i = 0; i < argv.length; i += 1) {
    switch (argv[i]) {
      case '--corpus': opts.corpus = argv[i + 1]; i += 1; break;
      case '--wasm': opts.wasm = argv[i + 1]; i += 1; break;
      case '--out': opts.out = argv[i + 1]; i += 1; break;
      case '--runtime': opts.runtime = argv[i + 1]; i += 1; break;
      default: throw new Error(`unknown argument: ${argv[i]}`);
    }
  }
  if (!opts.corpus || !opts.wasm || !opts.out) {
    throw new Error('usage: harness.mjs --corpus DIR --wasm PKGDIR --out FILE');
  }
  return opts;
}

function sha256Hex(data) {
  return createHash('sha256').update(data).digest('hex');
}

function digestOutputs(outputs) {
  const inner = outputs.map((output) => sha256Hex(String(output)));
  return sha256Hex(inner.join('\n'));
}

async function documents(corpusDir, format, corpus) {
  const dir = join(corpusDir, format, corpus);
  const names = (await readdir(dir)).sort();
  const docs = [];
  for (const name of names) {
    const text = await readFile(join(dir, name), 'utf8');
    docs.push({ name, text, bytes: Buffer.byteLength(text, 'utf8') });
  }
  return docs;
}

function measure(items, digest, func) {
  const accepted = [];
  const outputs = [];
  const errors = [];
  for (const item of items) {
    try {
      const out = func(item.text);
      accepted.push(item);
      if (digest && out !== undefined && out !== null) outputs.push(out);
    } catch (err) {
      errors.push({ document: item.name, error: `${err.name}: ${String(err.message).slice(0, 200)}` });
    }
  }

  const passes = [];
  for (;;) {
    const started = performance.now();
    for (const item of accepted) func(item.text);
    passes.push((performance.now() - started) / 1000);
    const total = passes.reduce((a, b) => a + b, 0);
    if (total >= MIN_PASS_SECONDS || passes.length >= MAX_PASSES) break;
  }

  const sorted = [...passes].sort((a, b) => a - b);
  const median = sorted[Math.floor(sorted.length / 2)];
  const bytes = accepted.reduce((sum, item) => sum + item.bytes, 0);
  const result = {
    documents: accepted.length,
    bytes,
    iterations: passes.length,
    seconds_per_iteration: Math.round(median * 1e6) / 1e6,
    throughput_bps: median > 0 ? Math.round((bytes / median) * 10) / 10 : 0.0,
  };
  if (digest) result.output_sha256 = digestOutputs(outputs);
  return [result, errors];
}

function calibrate() {
  const times = [];
  for (let round = 0; round < 3; round += 1) {
    const started = performance.now();
    for (let i = 0; i < CALIBRATION_ROUNDS; i += 1) {
      createHash('sha256').update(CALIBRATION_DATA).digest();
    }
    times.push((performance.now() - started) / 1000);
  }
  return { workload: 'sha256_1mb_x20', seconds: Math.round(Math.min(...times) * 1e6) / 1e6 };
}

async function main() {
  const opts = parseArgs(process.argv.slice(2));
  // ESM resolves an import specifier as a bare package name unless it is
  // absolute or './'-prefixed, so a relative --wasm path has to become a file
  // URL before it can be imported.
  const wasm = await import(pathToFileURL(resolve(opts.wasm, 'ceradoc.js')).href);
  await wasm.default({ module_or_path: await readFile(join(opts.wasm, 'ceradoc_bg.wasm')) });
  const artifact = wasm.defaultArtifact();

  let bindingVersion = null;
  try {
    const pkg = JSON.parse(await readFile(join(opts.wasm, 'package.json'), 'utf8'));
    bindingVersion = pkg.version ?? null;
  } catch {
    bindingVersion = null;
  }

  const manifest = JSON.parse(await readFile(join(opts.corpus, 'manifest.json'), 'utf8'));

  const stages = {
    asciidoc: {
      parse: (text) => wasm.parse(artifact, 'document', text),
      parseToCore: (text) => wasm.parseToCore(artifact, text),
      serialize: (coreJson) => wasm.serializeCoreToAdoc(artifact, coreJson),
      convert: (text) => wasm.convertAsciidocToMarkdown(artifact, text),
    },
    markdown: {
      parse: (text) => wasm.parseMarkdown(text),
      parseToCore: (text) => wasm.parseMarkdownToCore(text),
      serialize: (coreJson) => wasm.serializeCoreToMarkdown(coreJson),
      convert: (text) => wasm.convertMarkdownToAsciidoc(text),
    },
  };

  const results = [];
  const errors = [];

  for (const format of FORMATS) {
    const fns = stages[format];
    for (const corpus of CORPORA) {
      const docs = await documents(opts.corpus, format, corpus);

      let [measured, errs] = measure(docs, false, fns.parse);
      results.push({ format, corpus, stage: 'parse', ...measured });
      errors.push(...errs.map((e) => ({ ...e, format, corpus, stage: 'parse' })));

      [measured, errs] = measure(docs, false, fns.parseToCore);
      results.push({ format, corpus, stage: 'parse_to_core', ...measured });
      errors.push(...errs.map((e) => ({ ...e, format, corpus, stage: 'parse_to_core' })));

      // serialize: prepare cores untimed
      const cores = [];
      for (const doc of docs) {
        try {
          cores.push({ name: doc.name, text: fns.parseToCore(doc.text), bytes: doc.bytes });
        } catch (err) {
          errors.push({
            document: doc.name,
            error: `${err.name}: ${String(err.message).slice(0, 200)}`,
            format,
            corpus,
            stage: 'serialize',
          });
        }
      }
      [measured, errs] = measure(cores, true, fns.serialize);
      results.push({ format, corpus, stage: 'serialize', ...measured });
      errors.push(...errs.map((e) => ({ ...e, format, corpus, stage: 'serialize' })));

      [measured, errs] = measure(docs, true, fns.convert);
      results.push({ format, corpus, stage: 'convert', ...measured });
      errors.push(...errs.map((e) => ({ ...e, format, corpus, stage: 'convert' })));
    }
  }

  const fragment = {
    schema: 1,
    kind: 'runtime',
    runtime: opts.runtime,
    runtime_version: process.version,
    platform: `${platform()} ${arch()}`,
    gem_version: bindingVersion,
    engine: {
      rev: process.env.PERF_ENGINE_REV ?? null,
      binding: 'ceradoc-ts wasm-bindgen package',
    },
    environment: {
      runner: process.env.RUNNER_NAME ?? 'local',
      os: `${platform()} ${arch()}`,
      cpu: cpus()[0]?.model ?? null,
      node: process.version,
    },
    corpus: {
      manifest_sha256: manifest.manifest_sha256,
      commit: manifest.commit,
    },
    calibration: calibrate(),
    notes: [
      'TypeScript/WASM lane: wasm-pack build of ceradoc-ts under Node, calling the same wasm exports the typed wrapper delegates to.',
      'The AsciiDoc WASM API takes the sealed artifact string (308 KB) on each call; that boundary copy is part of the measured cost.',
      'No HTML conversion is exposed by the WASM build, so convert->HTML is unavailable in this lane.',
    ],
    results,
    errors,
    unavailable_stages: ['convert_html'],
  };

  await mkdir(dirname(opts.out), { recursive: true });
  await writeFile(opts.out, `${JSON.stringify(fragment, null, 2)}\n`);
  console.log(`${opts.runtime}: ${results.length} measurements, ${errors.length} document errors -> ${opts.out}`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
