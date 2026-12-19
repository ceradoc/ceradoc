//! YAML 1.2 parsing/emission through yeptris-rs (#542). The shared
//! engine's YAML lane (frontmatter and YAML wire serialization) goes
//! through `yeptris`'s serde face instead of any ad-hoc YAML handling.
//!
//! Native targets only: `yeptris`'s vendored engine is built for the
//! host; the wasm projection leaves YAML out of its feature surface.

use serde_json::Value;

/// Parse a YAML 1.2 document into the shared JSON `Value` model.
pub fn parse_yaml(text: &str) -> Result<Value, String> {
    yeptris::from_str::<Value>(text).map_err(|e| format!("yaml parse: {e}"))
}

/// Emit a JSON `Value` as YAML 1.2 text.
pub fn to_yaml(value: &Value) -> Result<String, String> {
    let yaml_value =
        yeptris::to_value(value).map_err(|e| format!("yaml value: {e}"))?;
    yeptris::to_string(&yaml_value).map_err(|e| format!("yaml emit: {e}"))
}

/// Parse a YAML frontmatter body (the text between the `---`
/// delimiters) into JSON. `None` when the body is empty/blank.
pub fn parse_frontmatter(frontmatter: &str) -> Result<Option<Value>, String> {
    if frontmatter.trim().is_empty() {
        return Ok(None);
    }
    parse_yaml(frontmatter).map(Some)
}
