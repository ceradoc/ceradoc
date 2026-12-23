//! Vendored cdylib twin of ceradoc-rs's C ABI (the FFI fallback tier).
//! Lives in the gem's ext workspace so the cross-gem build matrix can
//! compile it per platform triple: linking the rlib publishes the
//! `#[no_mangle] ceradoc_*` exports; no wrappers.

// Force the dependency into the link even under aggressive stripping.
#[allow(unused_imports)]
use ceradoc::capi::{
    ceradoc_adoc_from_core, ceradoc_adoc_to_core, ceradoc_adoc_transform_value,
    ceradoc_compile_artifact, ceradoc_engine_convert_asciidoc_to_markdown,
    ceradoc_engine_count, ceradoc_engine_free, ceradoc_engine_inflate,
    ceradoc_engine_new, ceradoc_engine_parse_document, ceradoc_engine_parse_shape,
    ceradoc_engine_parse_to_core, ceradoc_engine_parse_to_core_rich,
    ceradoc_engine_serialize_core_to_adoc,
    ceradoc_engine_to_adoc, ceradoc_last_error, ceradoc_md_from_core, ceradoc_md_to_core,
    ceradoc_needs_provides, ceradoc_node_needs_provides, ceradoc_parse_markdown,
    ceradoc_serialize_markdown_model, ceradoc_string_free,
};
