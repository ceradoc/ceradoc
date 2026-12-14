//! ceradoc-rs — the Rust core for Ceradoc (#390).
//!
//! Stage 1 (this crate): execute a sealed PARG artifact's grammar
//! through the parsanol engine and apply the embedded `model_bindings`
//! table in Rust — parse + inflate with no Ruby in the loop.
//!
//! ```no_run
//! use std::fs;
//! let text = fs::read_to_string("ceradoc-adoc/grammar/ceradoc-adoc.artifact.json").unwrap();
//! let inflated = ceradoc_rs::parse(&text, "document", "= T\n\ntext\n").unwrap();
//! ```

pub mod artifact;
pub mod bindings;
pub mod models_gen;
#[cfg(feature = "wasm")]
pub mod wasm;
#[cfg(feature = "python")]
pub mod python;

pub use artifact::{load_artifact, ModelBindings};
pub use bindings::{Binding, Inflater, Via};

use serde_json::Value;

pub type Error = String;

/// Parse `input` from the artifact's named entry and inflate the raw
/// capture tree through the embedded model-bindings table.
///
/// The artifact must be its original sealed text: the engine verifies
/// the byte checksum before executing.
pub fn parse(artifact_json: &str, entry: &str, input: &str) -> Result<Value, Error> {
    let raw = parse_shape(artifact_json, entry, input)?;
    inflate(artifact_json, &raw)
}


/// Parse + inflate with a rule-group filter: a rule tagged `group:` is
/// included only when its tag is listed; untagged rules always run.
pub fn parse_with_groups(
    artifact_json: &str,
    entry: &str,
    input: &str,
    groups: &[String],
) -> Result<Value, Error> {
    let raw = parse_shape(artifact_json, entry, input)?;
    inflate_with_groups(artifact_json, &raw, groups)
}

/// The raw capture tree (the Ruby `GrammarBackend.parse` surface).
pub fn parse_shape(artifact_json: &str, entry: &str, input: &str) -> Result<Value, Error> {
    let parg =
        parsanol::parg::PargArtifact::from_json(artifact_json).map_err(|e| e.to_string())?;
    parg.parse_shape(entry, input).map_err(|e| e.to_string())
}

/// Apply the embedded model-bindings table to a raw capture tree.
pub fn inflate(artifact_json: &str, raw: &Value) -> Result<Value, Error> {
    inflate_with_groups(artifact_json, raw, &[])
}

/// Apply the table with a rule-group filter (empty slice = every rule).
pub fn inflate_with_groups(
    artifact_json: &str,
    raw: &Value,
    groups: &[String],
) -> Result<Value, Error> {
    let artifact = load_artifact(artifact_json)?;
    let filter = if groups.is_empty() { None } else { Some(groups) };
    let table = ModelBindings::from_artifact_with_groups(&artifact, filter)?;
    let inflater = Inflater::new(&table)?;
    inflater.inflate(raw)
}
