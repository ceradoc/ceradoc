//! The ceradoc model-bindings evaluator (#390 stage 1): the Rust twin
//! of the Ruby `Ceradoc::BindingInflater`. A sealed PARG artifact embeds
//! a `model_bindings` table (rules keyed by capture-name set); this
//! module matches a parsed node's exact key set to a rule, assigns the
//! declared captures, and applies the rule's verb (`unwrap`, `flatten`,
//! `promote`, `string` — the same shapes the Ruby `BindingVerbs`
//! interprets) or its declared hook name. Models are emitted as
//! `{"model": <name>, ...attrs}` maps: the LML-generated model structs
//! replace the maps in a later stage.

use serde_json::{json, Map, Value};
use std::collections::BTreeMap;

use crate::artifact::ModelBindings;

pub type BindError = String;

/// The verb catalog (schema 1.2): the shapes the evaluator interprets,
/// mirroring `Ceradoc::BindingVerbs::VERBS`.
pub const VERBS: [&str; 4] = ["unwrap", "flatten", "promote", "string"];

/// One compiled rule: the node's exact capture-key set and its parts.
#[derive(Debug, Clone)]
pub struct Binding {
    pub keys: Vec<String>,
    pub model: Option<String>,
    pub captures: BTreeMap<String, String>,
    pub defaults: Map<String, Value>,
    pub raw: BTreeMap<String, String>,
    pub via: Option<Via>,
    pub optional: Vec<String>,
}

#[derive(Debug, Clone)]
pub enum Via {
    Hook(String),
    Verb { verb: String, config: Map<String, Value>, then: Option<String> },
}

/// Compile the artifact's `model_bindings.rules` section.
///
/// A rule keyed by `optional:` expands to one binding per
/// present/absent combination, mirroring the Ruby inflater.
pub fn compile(table: &ModelBindings) -> Result<Vec<Binding>, BindError> {
    let mut out = Vec::new();
    for (name, rule) in &table.rules {
        let rule = rule
            .as_object()
            .ok_or_else(|| format!("rule {name}: not a mapping"))?;
        let base_keys: Vec<String> = rule
            .get("keys")
            .and_then(Value::as_array)
            .ok_or_else(|| format!("rule {name}: missing keys"))?
            .iter()
            .filter_map(|k| k.as_str().map(str::to_string))
            .collect();
        let optional: Vec<String> = rule
            .get("optional")
            .and_then(Value::as_array)
            .map(|a| a.iter().filter_map(|k| k.as_str().map(str::to_string)).collect())
            .unwrap_or_default();

        let via = match rule.get("via") {
            None => None,
            Some(Value::String(hook)) => Some(Via::Hook(hook.clone())),
            Some(Value::Object(map)) => {
                let verb = map
                    .get("verb")
                    .and_then(Value::as_str)
                    .ok_or_else(|| format!("rule {name}: via mapping without verb"))?
                    .to_string();
                if !VERBS.contains(&verb.as_str()) {
                    return Err(format!("rule {name}: unknown verb {verb}"));
                }
                let mut config = map.clone();
                config.remove("verb");
                let then = config.remove("then").and_then(|v| v.as_str().map(str::to_string));
                Some(Via::Verb { verb, config, then })
            }
            Some(other) => {
                return Err(format!("rule {name}: unsupported via shape {other}"));
            }
        };

        // `captures` and `children` feed the same recursive inflation:
        // scalar captures and nested-node captures alike assign their
        // attribute from the named capture key.
        let mut feed = capture_map(rule.get("captures"))?;
        for (attr, capture) in capture_map(rule.get("children"))? {
            feed.insert(attr, capture);
        }

        let binding = Binding {
            keys: base_keys,
            model: rule.get("model").and_then(Value::as_str).map(str::to_string),
            captures: feed,
            defaults: rule
                .get("defaults")
                .and_then(Value::as_object)
                .cloned()
                .unwrap_or_default(),
            raw: capture_map(rule.get("raw"))?,
            via,
            optional: optional.clone(),
        };

        // Expand `optional:` into one binding per present/absent set.
        // When `optional` is empty, `1 << 0 == 1` emits the single base rule.
        for mask in 0..(1usize << optional.len()) {
            let mut b = binding.clone();
            for (i, key) in optional.iter().enumerate() {
                if mask & (1 << i) == 0 {
                    b.keys.retain(|k| k != key);
                }
            }
            b.keys.sort();
            b.captures.retain(|_, capture| b.keys.contains(capture));
            b.raw.retain(|_, capture| b.keys.contains(capture));
            out.push(b);
        }
    }
    Ok(out)
}

fn capture_map(value: Option<&Value>) -> Result<BTreeMap<String, String>, BindError> {
    let mut map = BTreeMap::new();
    if let Some(Value::Object(obj)) = value {
        for (attr, capture) in obj {
            match capture {
                Value::String(capture) => {
                    map.insert(attr.clone(), capture.clone());
                }
                other => return Err(format!("capture {attr}: unsupported shape {other}")),
            }
        }
    }
    Ok(map)
}

/// The compiled table + interpreter.
pub struct Inflater {
    pub bindings: Vec<Binding>,
}

impl Inflater {
    pub fn new(table: &ModelBindings) -> Result<Self, BindError> {
        Ok(Self { bindings: compile(table)? })
    }

    fn find(&self, node: &Map<String, Value>) -> Option<&Binding> {
        let mut keys: Vec<&String> = node.keys().collect();
        keys.sort();
        self.bindings.iter().find(|b| b.keys.iter().eq(keys.iter().copied()))
    }

    /// Inflate one parsed node (a capture-keyed mapping). Unbound nodes
    /// pass through untouched — the format's residual lane, exactly the
    /// Ruby inflater's contract.
    pub fn inflate(&self, node: &Value) -> Result<Value, BindError> {
        match node {
            Value::Array(items) => {
                let mut out = Vec::with_capacity(items.len());
                for item in items {
                    out.push(self.inflate(item)?);
                }
                Ok(Value::Array(out))
            }
            Value::Object(map) if is_terminal(map) => {
                Ok(map.get("value").cloned().unwrap_or(Value::Null))
            }
            Value::Object(map) => match self.find(map) {
                None => {
                    let mut out = Map::new();
                    for (key, value) in map {
                        out.insert(key.clone(), self.inflate(value)?);
                    }
                    Ok(Value::Object(out))
                }
                Some(binding) => self.apply(binding, map),
            },
            leaf => Ok(leaf.clone()),
        }
    }

    fn apply(&self, binding: &Binding, node: &Map<String, Value>) -> Result<Value, BindError> {
        // Assign the declared captures (inflated recursively); raw
        // captures are assigned as captured.
        let mut attrs: Map<String, Value> = Map::new();
        for (attr, capture) in &binding.captures {
            if let Some(value) = node.get(capture) {
                attrs.insert(attr.clone(), self.inflate(value)?);
            }
        }
        for (attr, capture) in &binding.raw {
            if let Some(value) = node.get(capture) {
                attrs.insert(attr.clone(), value.clone());
            }
        }
        for (key, value) in &binding.defaults {
            attrs.entry(key.clone()).or_insert_with(|| value.clone());
        }

        // The step between the assigned attributes and the model build.
        // A named hook rides the wire as `_hook` (format-owned
        // semantics, run per-format); a verb runs here and, when the
        // rule declares `then:`, carries the hook name as `_then` —
        // merged into object results, wrapped around scalar ones.
        match &binding.via {
            Some(Via::Hook(hook)) => {
                attrs.insert("_hook".into(), json!(hook));
                Ok(stamp_model(binding, Value::Object(attrs)))
            }
            Some(Via::Verb { verb, config, then }) => {
                let result = apply_verb(verb, config, attrs, node)?;
                let result = match (&result, binding.defaults.is_empty()) {
                    (Value::Object(_), false) if verb == "flatten" || verb == "promote" => {
                        // flatten/promote produce attribute mappings;
                        // the rule's defaults sit under them (the Ruby
                        // `defaults.merge(result)` contract).
                        let mut merged = binding.defaults.clone();
                        if let Value::Object(result) = &result {
                            for (key, value) in result {
                                merged.insert(key.clone(), value.clone());
                            }
                        }
                        Value::Object(merged)
                    }
                    _ => result,
                };
                let result = match (then, result) {
                    (Some(hook), Value::Object(mut map)) => {
                        map.insert("_then".into(), json!(hook));
                        Value::Object(map)
                    }
                    (Some(hook), other) => json!({ "_then": hook, "value": other }),
                    (None, other) => other,
                };
                Ok(stamp_model(binding, result))
            }
            None => Ok(stamp_model(binding, Value::Object(attrs))),
        }
    }
}

/// Stamp the rule's model discriminator on a mapping result — the Ruby
/// inflater builds `model_class.new(**result)` for a declared model,
/// and the wire carries the class as the `model` key.
fn stamp_model(binding: &Binding, value: Value) -> Value {
    match (binding.model.as_ref(), value) {
        (Some(model), Value::Object(mut map)) => {
            map.insert("model".into(), json!(model));
            Value::Object(map)
        }
        (_, other) => other,
    }
}

fn apply_verb(
    verb: &str,
    config: &Map<String, Value>,
    mut attrs: Map<String, Value>,
    _node: &Map<String, Value>,
) -> Result<Value, BindError> {
    match verb {
        "unwrap" => {
            let key = config
                .get("key")
                .and_then(Value::as_str)
                .map(str::to_string)
                .or_else(|| sole_capture(&attrs, "unwrap"))
                .ok_or("verb unwrap: no key")?;
            attrs
                .remove(&key)
                .ok_or_else(|| format!("verb unwrap: capture {key} missing"))
        }
        "flatten" => {
            let key = config
                .get("key")
                .and_then(Value::as_str)
                .map(str::to_string)
                .or_else(|| sole_capture(&attrs, "flatten"))
                .ok_or("verb flatten: no key")?;
            match attrs.remove(&key) {
                Some(Value::Object(child)) => Ok(Value::Object(child)),
                Some(other) => Err(format!("verb flatten: capture {key} is not a mapping: {other}")),
                None => Err(format!("verb flatten: capture {key} missing")),
            }
        }
        "string" => {
            let capture = config
                .get("capture")
                .and_then(Value::as_str)
                .ok_or("verb string: no capture")?;
            match attrs.get(capture) {
                Some(value) => Ok(Value::String(value_to_string(value))),
                None => Err(format!("verb string: capture {capture} missing")),
            }
        }
        // `promote`: build the result by copying fields out of a source
        // (a child capture's mapping, or the node's own attrs when no
        // source is named), each through a declared converter — the
        // Ruby BindingVerbs.promote contract.
        "promote" => {
            let source = match config.get("source").and_then(Value::as_str) {
                Some(source) => attrs
                    .get(source)
                    .and_then(Value::as_object)
                    .ok_or_else(|| format!("verb promote: source {source} missing"))?
                    .clone(),
                None => attrs.clone(),
            };
            let specs = config
                .get("attrs")
                .and_then(Value::as_object)
                .ok_or("verb promote: no attrs spec")?;
            let mut out = Map::new();
            for (attr, spec) in specs {
                // Shorthand string spec (`text: text`) names the key with
                // `copy`; a mapping without `key` defaults to `attr` —
                // matching Ruby `BindingInflater.promote_spec`.
                let empty_map = Map::new();
                let (key, spec_map): (&str, &Map<String, Value>) = match spec {
                    Value::String(k) => (k.as_str(), &empty_map),
                    Value::Object(map) => (
                        map.get("key").and_then(Value::as_str).unwrap_or(attr.as_str()),
                        map,
                    ),
                    other => {
                        return Err(format!("verb promote: spec {attr} invalid shape {other}"));
                    }
                };
                let raw = source.get(key);
                let mut converted = match spec_map.get("as").and_then(Value::as_str) {
                    None | Some("copy") => raw.cloned().unwrap_or(Value::Null),
                    Some("string") => Value::String(
                        raw.map(value_to_string).unwrap_or_default(),
                    ),
                    Some("string_or_nil") => match raw {
                        Some(value) if !value.is_null() => Value::String(value_to_string(value)),
                        _ => Value::Null,
                    },
                    Some("joined") => Value::String(match raw {
                        Some(Value::Array(items)) => {
                            items.iter().map(value_to_string).collect::<Vec<_>>().join("")
                        }
                        Some(value) => value_to_string(value),
                        None => String::new(),
                    }),
                    Some(other) => {
                        return Err(format!("verb promote: spec {attr}: unknown converter {other}"));
                    }
                };
                if spec_map
                    .get("strip")
                    .and_then(Value::as_bool)
                    .unwrap_or(false)
                {
                    if let Value::String(text) = &mut converted {
                        *text = text.trim().to_string();
                    }
                }
                // `wrap` mirrors the truthiness of the field itself: an
                // absent field falls back, an empty string still wraps.
                if let Some(wrap) = spec_map.get("wrap").and_then(Value::as_bool) {
                    if wrap {
                        converted = match raw {
                            Some(value) if !value.is_null() => Value::Array(vec![converted]),
                            _ => spec_map
                                .get("default")
                                .cloned()
                                .unwrap_or_else(|| Value::Array(Vec::new())),
                        };
                    }
                }
                out.insert(attr.clone(), converted);
            }
            Ok(Value::Object(out))
        }
        other => Err(format!("verb {other}: not implemented")),
    }
}

fn sole_capture(attrs: &Map<String, Value>, verb: &str) -> Option<String> {
    let mut keys = attrs.keys();
    let first = keys.next()?;
    if keys.next().is_none() {
        let _ = verb;
        Some(first.clone())
    } else {
        None
    }
}

fn value_to_string(value: &Value) -> String {
    match value {
        Value::String(s) => s.clone(),
        Value::Null => String::new(),
        Value::Object(map) if is_terminal(map) => map
            .get("value")
            .and_then(Value::as_str)
            .unwrap_or("")
            .to_string(),
        other => other.to_string(),
    }
}

fn is_terminal(map: &Map<String, Value>) -> bool {
    map.len() == 5
        && map.contains_key("value")
        && map.contains_key("line")
        && map.contains_key("column")
        && map.contains_key("offset")
        && map.contains_key("length")
}
