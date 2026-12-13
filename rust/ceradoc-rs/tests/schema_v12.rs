//! Schema v1.2 evaluator completeness (#390 stage 5): unit tests over
//! synthetic model-bindings tables exercising every table feature the
//! Ruby `BindingInflater` interprets — the `children` feed, `then:`
//! hook composition, defaults merged under flatten/promote results,
//! model stamping on via results, group filtering, optional-key
//! expansion and the promote spec shorthand. Rule shapes mirror the
//! real tables (captures reference the node's own keys).

use ceradoc_rs::bindings::{compile, Inflater};
use ceradoc_rs::{inflate_with_groups, ModelBindings};
use serde_json::{json, Value};

fn table(rules: serde_json::Value) -> ModelBindings {
    let artifact = json!({
        "model_bindings": {
            "version": "1.2",
            "hooks": {},
            "rules": rules
        }
    });
    ModelBindings::from_artifact(&artifact).expect("table loads")
}

fn inflate_with(table: &ModelBindings, raw: &Value) -> Value {
    Inflater::new(table).expect("compiles").inflate(raw).expect("inflates")
}

fn terminal(value: &str) -> Value {
    json!({"value": value, "line": 1, "column": 1, "offset": 0, "length": value.len()})
}

#[test]
fn children_feed_assigns_nested_node_captures() {
    let bindings = table(json!({
        "paragraph": {
            "keys": ["paragraph"],
            "model": "Paragraph",
            "children": {"paragraph": "paragraph"},
            "via": "paragraph"
        }
    }));
    let out = inflate_with(&bindings, &json!({
        "paragraph": {"text": [terminal("hi")]}
    }));
    // The hook rides the wire; the child capture is assigned and
    // inflated (its terminal normalizes to the text).
    assert_eq!(out["model"], "Paragraph");
    assert_eq!(out["_hook"], "paragraph");
    assert_eq!(out["paragraph"], json!({"text": ["hi"]}));
}

#[test]
fn flatten_with_sole_capture_merges_defaults_and_carries_then() {
    let bindings = table(json!({
        "header": {
            "keys": ["header"],
            "model": "Header",
            "children": {"header": "header"},
            "via": {"verb": "flatten", "then": "header_id"}
        }
    }));
    let out = inflate_with(&bindings, &json!({
        "header": {"title": "T", "lang": "de"}
    }));
    assert_eq!(out["model"], "Header");
    assert_eq!(out["title"], "T");
    assert_eq!(out["_then"], "header_id");
}

#[test]
fn flatten_with_explicit_key_merges_defaults_under_the_result() {
    let bindings = table(json!({
        "header": {
            "keys": ["header"],
            "model": "Header",
            "children": {"header": "header"},
            "defaults": {"lang": "en"},
            "via": {"verb": "flatten", "key": "header"}
        }
    }));
    let out = inflate_with(&bindings, &json!({
        "header": {"title": "T", "lang": "de"}
    }));
    // The verb result wins over the merged-in defaults.
    assert_eq!(out["model"], "Header");
    assert_eq!(out["lang"], "de");
    assert_eq!(out["title"], "T");
}

#[test]
fn promote_result_carries_defaults_and_the_model_stamp() {
    let bindings = table(json!({
        "link": {
            "keys": ["link"],
            "model": "Inline::Link",
            "children": {"link": "link"},
            "defaults": {"right_constrain": true},
            "via": {"verb": "promote", "source": "link",
                    "attrs": {"path": {"as": "string"}}}
        }
    }));
    let out = inflate_with(&bindings, &json!({
        "link": {"path": terminal("a.png")}
    }));
    assert_eq!(out["model"], "Inline::Link");
    assert_eq!(out["path"], "a.png");
    assert_eq!(out["right_constrain"], true);
}

#[test]
fn then_wraps_scalar_verb_results() {
    let bindings = table(json!({
        "unparsed": {
            "keys": ["unparsed"],
            "captures": {"text": "unparsed"},
            "via": {"verb": "string", "capture": "text", "then": "scrub"}
        }
    }));
    let out = inflate_with(&bindings, &json!({"unparsed": terminal("raw")}));
    assert_eq!(out, json!({"_then": "scrub", "value": "raw"}));
}

#[test]
fn group_filter_excludes_tagged_rules_and_keeps_untagged() {
    let artifact = json!({
        "model_bindings": {
            "version": "1.2",
            "hooks": {},
            "rules": {
                "tagged": {"keys": ["tagged"], "model": "Tagged", "group": "block"},
                "untagged": {"keys": ["untagged"], "model": "Untagged"}
            }
        }
    });
    let groups = vec!["inline".to_string()];
    let filtered = ModelBindings::from_artifact_with_groups(&artifact, Some(&groups))
        .expect("table loads");
    let names: Vec<&str> = filtered.rules.iter().map(|(n, _)| n.as_str()).collect();
    assert_eq!(names, ["untagged"]);

    let kept = ModelBindings::from_artifact_with_groups(&artifact, Some(&["block".to_string()]))
        .expect("table loads");
    assert_eq!(kept.rules.len(), 2);

    let unfiltered = ModelBindings::from_artifact(&artifact).expect("table loads");
    assert_eq!(unfiltered.rules.len(), 2);
}

#[test]
fn optional_expansion_keeps_only_present_captures() {
    let bindings = table(json!({
        "heading": {
            "keys": ["heading", "text", "ial"],
            "model": "Heading",
            "captures": {"text": "text"},
            "raw": {"ial": "ial"},
            "optional": ["text", "ial"],
            "via": "heading"
        }
    }));
    let compiled = compile(&bindings).expect("compiles");
    assert_eq!(compiled.len(), 4, "one binding per present/absent set");
    let bare = compiled.iter().find(|b| b.keys == vec!["heading"]).expect("bare set");
    assert!(bare.captures.is_empty() && bare.raw.is_empty());

    let out = inflate_with(&bindings, &json!({"heading": {"heading": "##"}}));
    assert_eq!(out["model"], "Heading");
    assert_eq!(out["_hook"], "heading");
}

#[test]
fn inflate_with_groups_runs_the_filtered_table_end_to_end() {
    let artifact = json!({
        "model_bindings": {
            "version": "1.2",
            "hooks": {},
            "rules": {
                "tagged": {"keys": ["tagged"], "model": "Tagged", "group": "block"},
                "keep": {"keys": ["keep"], "model": "Keep"}
            }
        }
    });
    let text = serde_json::to_string(&artifact).expect("serializes");
    let out = inflate_with_groups(&text, &json!({"keep": {}}), &["inline".to_string()])
        .expect("inflates");
    assert_eq!(out["model"], "Keep");
}

#[test]
fn promote_shorthand_and_default_key_specs_agree() {
    let bindings = table(json!({
        "span": {
            "keys": ["span"],
            "model": "Span",
            "children": {"body": "span"},
            "via": {"verb": "promote", "source": "body",
                    "attrs": {"text": "text", "attributes": {"as": "string"}}}
        }
    }));
    let out = inflate_with(&bindings, &json!({
        "span": {"text": "body", "attributes": ".note"}
    }));
    assert_eq!(out["text"], "body");
    assert_eq!(out["attributes"], ".note");
}

#[test]
fn joined_converter_splices_terminal_arrays() {
    let bindings = table(json!({
        "attribute": {
            "keys": ["key", "value"],
            "model": "Attribute",
            "captures": {"key": "key", "value": "value"},
            "via": {"verb": "promote", "attrs": {"key": {"as": "string"}, "value": {"as": "joined"}}}
        }
    }));
    let out = inflate_with(&bindings, &json!({
        "key": terminal("name"),
        "value": [terminal("a"), terminal("b")]
    }));
    assert_eq!(out["model"], "Attribute");
    assert_eq!(out["key"], "name");
    assert_eq!(out["value"], "ab");
}

#[test]
fn wrap_mirrors_the_field_truthiness_with_its_default() {
    let bindings = table(json!({
        "cross_reference": {
            "keys": ["xref"],
            "model": "Inline::CrossReference",
            "children": {"xref": "xref"},
            "via": {"verb": "promote", "source": "xref",
                    "attrs": {"args": {"key": "text", "as": "string", "wrap": true, "default": []}}}
        }
    }));
    let with_text = inflate_with(&bindings, &json!({"xref": {"text": terminal("Label")}}));
    assert_eq!(with_text["args"], json!(["Label"]));

    let without = inflate_with(&bindings, &json!({"xref": {}}));
    assert_eq!(without["args"], json!([]));
}

#[test]
fn unbound_nodes_pass_through_untouched() {
    let bindings = table(json!({
        "bound": {"keys": ["bound"], "model": "Bound"}
    }));
    let out = inflate_with(&bindings, &json!({"other": {"free": "form"}}));
    assert_eq!(out, json!({"other": {"free": "form"}}));
}

#[test]
fn unknown_verbs_are_rejected_at_compile_time() {
    let bindings = table(json!({
        "bad": {"keys": ["bad"], "via": {"verb": "explode"}}
    }));
    assert!(Inflater::new(&bindings).is_err(), "unknown verb rejected");
}
