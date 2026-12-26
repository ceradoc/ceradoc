//! Rust lane of the public performance ledger (#673).
//!
//! ```text
//! cargo run --release --manifest-path bench/perf/rust/Cargo.toml -- \
//!   --corpus tmp/perf-corpus --out tmp/perf-results/rust.json
//! ```
//!
//! Measures parse, parse->CoreModel, serialize, full convert (cross-format)
//! and convert->HTML with the `ceradoc` crate over the materialised corpus,
//! using the same timing protocol as bench/perf/ruby_harness.rb.

use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

use serde_json::{json, Value};
use sha2::{Digest, Sha256};

const FORMATS: [&str; 2] = ["asciidoc", "markdown"];
const CORPORA: [&str; 3] = ["fixtures", "vectors", "synthetic-1mb"];
const MIN_PASS_SECONDS: f64 = 0.5;
const MAX_PASSES: usize = 5;
const CALIBRATION_ROUNDS: usize = 20;

struct Doc {
    name: String,
    text: String,
    bytes: usize,
}

fn sha256_hex(data: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(data);
    let digest = hasher.finalize();
    digest.iter().map(|b| format!("{b:02x}")).collect()
}

fn digest_outputs(outputs: &[String]) -> String {
    let inner: Vec<String> = outputs.iter().map(|o| sha256_hex(o.as_bytes())).collect();
    sha256_hex(inner.join("\n").as_bytes())
}

fn load_docs(corpus_dir: &Path, format: &str, corpus: &str) -> Result<Vec<Doc>, String> {
    let dir = corpus_dir.join(format).join(corpus);
    let mut paths: Vec<PathBuf> = fs::read_dir(&dir)
        .map_err(|e| format!("{}: {e}", dir.display()))?
        .filter_map(|e| e.ok().map(|e| e.path()))
        .filter(|p| p.is_file())
        .collect();
    paths.sort();
    paths
        .into_iter()
        .map(|path| {
            let text = fs::read_to_string(&path)
                .map_err(|e| format!("{}: {e}", path.display()))?;
            let name = path
                .file_name()
                .and_then(|n| n.to_str())
                .unwrap_or_default()
                .to_string();
            let bytes = text.len();
            Ok(Doc { name, text, bytes })
        })
        .collect()
}

/// Runs one stage: an untimed warm-up/digest pass over every document, then
/// timed passes until MIN_PASS_SECONDS elapsed or MAX_PASSES run. The closure
/// returns `Some(text)` for text-output stages (hashed for cross-runtime
/// identity) and `None` for parse stages (output is a model value).
fn measure<F>(items: &[Doc], digest: bool, mut func: F) -> (Value, Vec<Value>)
where
    F: FnMut(&str) -> Result<Option<String>, String>,
{
    let mut accepted: Vec<&Doc> = Vec::new();
    let mut outputs: Vec<String> = Vec::new();
    let mut errors: Vec<Value> = Vec::new();
    for item in items {
        match func(&item.text) {
            Ok(out) => {
                accepted.push(item);
                if let Some(text) = out {
                    outputs.push(text);
                }
            }
            Err(err) => errors.push(json!({
                "document": item.name,
                "error": err.chars().take(200).collect::<String>()
            })),
        }
    }

    let mut passes: Vec<f64> = Vec::new();
    loop {
        let started = Instant::now();
        for item in &accepted {
            let _ = func(&item.text);
        }
        passes.push(started.elapsed().as_secs_f64());
        let total: f64 = passes.iter().sum();
        if total >= MIN_PASS_SECONDS || passes.len() >= MAX_PASSES {
            break;
        }
    }
    passes.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    let median = passes[passes.len() / 2];
    let bytes: usize = accepted.iter().map(|d| d.bytes).sum();
    let throughput = if median > 0.0 {
        (bytes as f64 / median * 10.0).round() / 10.0
    } else {
        0.0
    };
    let mut result = json!({
        "documents": accepted.len(),
        "bytes": bytes,
        "iterations": passes.len(),
        "seconds_per_iteration": (median * 1_000_000.0).round() / 1_000_000.0,
        "throughput_bps": throughput,
    });
    if digest {
        result["output_sha256"] = json!(digest_outputs(&outputs));
    }
    (result, errors)
}

fn calibrate() -> Value {
    let data = "0123456789abcdef".repeat(65_536);
    let mut best = f64::MAX;
    for _ in 0..3 {
        let started = Instant::now();
        for _ in 0..CALIBRATION_ROUNDS {
            let _ = Sha256::digest(data.as_bytes());
        }
        let elapsed = started.elapsed().as_secs_f64();
        if elapsed < best {
            best = elapsed;
        }
    }
    json!({
        "workload": "sha256_1mb_x20",
        "seconds": (best * 1_000_000.0).round() / 1_000_000.0,
    })
}

fn rustc_version() -> String {
    env::var("RUSTC_VERSION").unwrap_or_else(|_| {
        std::process::Command::new("rustc")
            .arg("--version")
            .output()
            .ok()
            .and_then(|o| String::from_utf8(o.stdout).ok())
            .map(|s| s.trim().to_string())
            .unwrap_or_else(|| "unknown".to_string())
    })
}

fn engine_rev() -> Value {
    let manifest = include_str!("../Cargo.toml");
    let marker = "rev = \"";
    manifest.find(marker).map(|start| {
        let rest = &manifest[start + marker.len()..];
        rest.chars().take(40).collect::<String>()
    }).map(Value::String).unwrap_or(Value::Null)
}

fn cpu_model() -> Value {
    if let Ok(text) = fs::read_to_string("/proc/cpuinfo") {
        for line in text.lines() {
            if let Some(rest) = line.strip_prefix("model name") {
                if let Some((_, value)) = rest.split_once(':') {
                    return json!(value.trim());
                }
            }
        }
    }
    Value::Null
}

fn parse_args() -> Result<(PathBuf, PathBuf), String> {
    let mut corpus: Option<PathBuf> = None;
    let mut out: Option<PathBuf> = None;
    let args: Vec<String> = env::args().skip(1).collect();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--corpus" => {
                corpus = args.get(i + 1).map(PathBuf::from);
                i += 1;
            }
            "--out" => {
                out = args.get(i + 1).map(PathBuf::from);
                i += 1;
            }
            other => return Err(format!("unknown argument: {other}")),
        }
        i += 1;
    }
    match (corpus, out) {
        (Some(c), Some(o)) => Ok((c, o)),
        _ => Err("usage: ceradoc-perf --corpus DIR --out FILE".to_string()),
    }
}

fn main() -> Result<(), String> {
    let (corpus_dir, out_path) = parse_args()?;
    let manifest_text = fs::read_to_string(corpus_dir.join("manifest.json"))
        .map_err(|e| format!("manifest.json: {e}"))?;
    let manifest: Value = serde_json::from_str(&manifest_text).map_err(|e| e.to_string())?;

    let engine = ceradoc::Engine::new(ceradoc::ADOC_ARTIFACT).map_err(|e| e.to_string())?;

    let mut results: Vec<Value> = Vec::new();
    let mut errors: Vec<Value> = Vec::new();

    for format in FORMATS {
        let docs_by_corpus: Vec<(&str, Vec<Doc>)> = CORPORA
            .iter()
            .map(|corpus| load_docs(&corpus_dir, format, corpus).map(|d| (*corpus, d)))
            .collect::<Result<_, _>>()?;

        for (corpus, docs) in &docs_by_corpus {
            // parse
            let (mut measured, mut errs) = measure(docs, false, |text| {
                let value = if format == "asciidoc" {
                    engine.parse("document", text)
                } else {
                    engine.parse_markdown(text)
                };
                value.map(|_| None).map_err(|e| e.to_string())
            });
            measured["format"] = json!(format);
            measured["corpus"] = json!(corpus);
            measured["stage"] = json!("parse");
            results.push(measured);
            errors.extend(errs.drain(..).map(|e| json!({"format": format, "corpus": corpus, "stage": "parse", "document": e["document"], "error": e["error"]})));

            // parse_to_core
            let (mut measured, mut errs) = measure(docs, false, |text| {
                let value = if format == "asciidoc" {
                    engine.parse_to_core(text)
                } else {
                    engine.parse_markdown_to_core(text)
                };
                value.map(|_| None).map_err(|e| e.to_string())
            });
            measured["format"] = json!(format);
            measured["corpus"] = json!(corpus);
            measured["stage"] = json!("parse_to_core");
            results.push(measured);
            errors.extend(errs.drain(..).map(|e| json!({"format": format, "corpus": corpus, "stage": "parse_to_core", "document": e["document"], "error": e["error"]})));

            // serialize: prepare the cores once, untimed. Pairs keep the
            // source document's name and byte count for the result.
            let mut cores: Vec<(usize, Value)> = Vec::new();
            for (index, doc) in docs.iter().enumerate() {
                let core = if format == "asciidoc" {
                    engine.parse_to_core(&doc.text)
                } else {
                    engine.parse_markdown_to_core(&doc.text)
                };
                match core {
                    Ok(value) => cores.push((index, value)),
                    Err(err) => errors.push(json!({
                        "format": format, "corpus": corpus, "stage": "serialize",
                        "document": doc.name, "error": err
                    })),
                }
            }

            let (mut measured, mut errs) = measure_serialize(&engine, format, docs, &cores);
            measured["format"] = json!(format);
            measured["corpus"] = json!(corpus);
            measured["stage"] = json!("serialize");
            results.push(measured);
            errors.extend(errs.drain(..).map(|e| json!({"format": format, "corpus": corpus, "stage": "serialize", "document": e["document"], "error": e["error"]})));

            // convert (cross-format)
            let (mut measured, mut errs) = measure(docs, true, |text| {
                let out = if format == "asciidoc" {
                    engine.convert_asciidoc_to_markdown(text)
                } else {
                    engine.convert_markdown_to_asciidoc(text)
                };
                out.map(Some).map_err(|e| e.to_string())
            });
            measured["format"] = json!(format);
            measured["corpus"] = json!(corpus);
            measured["stage"] = json!("convert");
            results.push(measured);
            errors.extend(errs.drain(..).map(|e| json!({"format": format, "corpus": corpus, "stage": "convert", "document": e["document"], "error": e["error"]})));

            // convert_html
            let (mut measured, mut errs) = measure(docs, true, |text| {
                let out = if format == "asciidoc" {
                    engine.convert_asciidoc_to_html(text)
                } else {
                    engine.convert_markdown_to_html(text)
                };
                out.map(Some).map_err(|e| e.to_string())
            });
            measured["format"] = json!(format);
            measured["corpus"] = json!(corpus);
            measured["stage"] = json!("convert_html");
            results.push(measured);
            errors.extend(errs.drain(..).map(|e| json!({"format": format, "corpus": corpus, "stage": "convert_html", "document": e["document"], "error": e["error"]})));
        }
    }

    let fragment = json!({
        "schema": 1,
        "kind": "runtime",
        "runtime": "rust",
        "runtime_version": rustc_version(),
        "platform": format!("{}-{}", env::consts::OS, env::consts::ARCH),
        "engine": { "rev": engine_rev(), "binding": "ceradoc crate (direct)" },
        "environment": {
            "runner": env::var("RUNNER_NAME").unwrap_or_else(|_| "local".to_string()),
            "os": format!("{} {}", env::consts::OS, env::consts::ARCH),
            "cpu": cpu_model(),
        },
        "corpus": {
            "manifest_sha256": manifest["manifest_sha256"],
            "commit": manifest["commit"],
        },
        "calibration": calibrate(),
        "notes": [
            "Rust core lane: the ceradoc crate pinned at the same ceradoc-rs revision as the Ruby native extension.",
            "convert->HTML uses the crate's moxml/leptris HTML serializer (not built for wasm32/windows)."
        ],
        "results": results,
        "errors": errors,
    });

    if let Some(parent) = out_path.parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        }
    }
    fs::write(&out_path, format!("{}\n", serde_json::to_string_pretty(&fragment).unwrap()))
        .map_err(|e| e.to_string())?;
    println!(
        "rust: {} measurements, {} document errors -> {}",
        fragment["results"].as_array().map(|a| a.len()).unwrap_or(0),
        fragment["errors"].as_array().map(|a| a.len()).unwrap_or(0),
        out_path.display()
    );
    Ok(())
}

/// Serialize stage: time `serialize_core_to_<format>` over the prepared cores.
/// Kept separate because the measurement unit is the CoreModel value, not the
/// source text.
fn measure_serialize(
    engine: &ceradoc::Engine,
    format: &str,
    docs: &[Doc],
    cores: &[(usize, Value)],
) -> (Value, Vec<Value>) {
    let mut accepted: Vec<usize> = Vec::new();
    let mut outputs: Vec<String> = Vec::new();
    let mut errors: Vec<Value> = Vec::new();
    for (index, core) in cores {
        let out = if format == "asciidoc" {
            engine.serialize_core_to_adoc(core)
        } else {
            engine.serialize_core_to_markdown(core)
        };
        match out {
            Ok(text) => {
                accepted.push(*index);
                outputs.push(text);
            }
            Err(err) => errors.push(json!({
                "document": docs.get(*index).map(|d| d.name.clone()),
                "error": err.chars().take(200).collect::<String>()
            })),
        }
    }
    let mut passes: Vec<f64> = Vec::new();
    let mut round = 0;
    loop {
        let started = Instant::now();
        for (index, core) in cores {
            if !accepted.contains(index) {
                continue;
            }
            let _ = if format == "asciidoc" {
                engine.serialize_core_to_adoc(core)
            } else {
                engine.serialize_core_to_markdown(core)
            };
        }
        passes.push(started.elapsed().as_secs_f64());
        round += 1;
        let total: f64 = passes.iter().sum();
        if total >= MIN_PASS_SECONDS || round >= MAX_PASSES {
            break;
        }
    }
    passes.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    let median = passes[passes.len() / 2];
    let bytes: usize = accepted.iter().map(|i| docs[*i].bytes).sum();
    let throughput = if median > 0.0 {
        (bytes as f64 / median * 10.0).round() / 10.0
    } else {
        0.0
    };
    let result = json!({
        "documents": accepted.len(),
        "bytes": bytes,
        "iterations": passes.len(),
        "seconds_per_iteration": (median * 1_000_000.0).round() / 1_000_000.0,
        "throughput_bps": throughput,
        "output_sha256": digest_outputs(&outputs),
    });
    (result, errors)
}
