//! The sealed PARG artifact envelope: the grammar plus the embedded
//! model-bindings table a format ships (`rake grammar:compile` seals
//! both into one JSON document).

use serde_json::Value;

pub type ArtifactError = String;

/// The `model_bindings` section: rule name -> rule mapping.
#[derive(Debug, Clone)]
pub struct ModelBindings {
    pub version: Option<String>,
    pub rules: Vec<(String, Value)>,
    pub hooks: Value,
}

impl ModelBindings {
    pub fn from_artifact(artifact: &Value) -> Result<Self, ArtifactError> {
        let table = artifact
            .get("model_bindings")
            .ok_or("artifact carries no model_bindings table")?;
        let version = table
            .get("version")
            .and_then(Value::as_str)
            .map(str::to_string);
        let hooks = table.get("hooks").cloned().unwrap_or(Value::Null);
        let rules = table
            .get("rules")
            .and_then(Value::as_object)
            .ok_or("model_bindings: missing rules mapping")?
            .iter()
            .map(|(name, rule)| (name.clone(), rule.clone()))
            .collect();
        Ok(Self { version, rules, hooks })
    }
}

/// Load a sealed artifact from its JSON text.
pub fn load_artifact(text: &str) -> Result<Value, ArtifactError> {
    serde_json::from_str(text).map_err(|e| format!("artifact json: {e}"))
}
