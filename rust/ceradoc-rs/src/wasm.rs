//! The WASM projection (#390 stage 3): the same crate compiled to
//! wasm32, exposing the parse surface to JS through wasm-bindgen. The
//! wire is JSON text — the typed TS wrapper parses it into the
//! CoreModel shape.

#[cfg(feature = "wasm")]
mod imp {
    use wasm_bindgen::prelude::*;

    /// Parse `input` from the artifact's named entry and inflate
    /// through the embedded model-bindings table; returns the inflated
    /// tree as JSON text.
    #[wasm_bindgen(js_name = parse)]
    pub fn parse(artifact_json: &str, entry: &str, input: &str) -> Result<String, String> {
        let value = crate::parse(artifact_json, entry, input)?;
        serde_json::to_string(&value).map_err(|e| e.to_string())
    }

    /// The raw capture tree as JSON text (the GrammarBackend surface).
    #[wasm_bindgen(js_name = parseShape)]
    pub fn parse_shape(artifact_json: &str, entry: &str, input: &str) -> Result<String, String> {
        let value = crate::parse_shape(artifact_json, entry, input)?;
        serde_json::to_string(&value).map_err(|e| e.to_string())
    }
}
