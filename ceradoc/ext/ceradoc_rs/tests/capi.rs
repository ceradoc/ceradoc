//! C ABI contract tests (#543): the FFI fallback tier's exported
//! functions parse, inflate, compile, and report errors over pointer +
//! length pairs without leaking or panicking.

use std::ffi::CStr;
use std::fs;
use std::path::PathBuf;

use ceradoc_rs::capi::{
    ceradoc_rs_compile_artifact, ceradoc_rs_engine_count, ceradoc_rs_engine_free,
    ceradoc_rs_engine_new, ceradoc_rs_engine_parse_document, ceradoc_rs_engine_parse_shape,
    ceradoc_rs_last_error, ceradoc_rs_string_free,
};

fn repo_root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..")
}

unsafe fn take_buffer(ptr: *mut u8, len: usize) -> String {
    let bytes = std::slice::from_raw_parts(ptr, len).to_vec();
    ceradoc_rs_string_free(ptr, len);
    String::from_utf8(bytes).expect("utf-8 output")
}

fn last_error() -> String {
    unsafe { CStr::from_ptr(ceradoc_rs_last_error()) }
        .to_string_lossy()
        .into_owned()
}

#[test]
fn c_abi_engine_parse_and_error_paths() {
    let artifact =
        fs::read_to_string(repo_root().join("ceradoc/grammar/ceradoc-adoc.artifact.json"))
            .expect("artifact");
    let handle = ceradoc_rs_engine_new(artifact.as_ptr(), artifact.len());
    assert_ne!(handle, 0, "engine load: {}", last_error());
    assert!(ceradoc_rs_engine_count() >= 1);

    let input = "= Title\n\nhello *world*\n";
    let mut out_len = 0usize;
    let ptr = ceradoc_rs_engine_parse_document(handle, input.as_ptr(), input.len(), &mut out_len);
    assert!(!ptr.is_null(), "parse: {}", last_error());
    let text = unsafe { take_buffer(ptr, out_len) };
    assert!(text.contains("\"model\":\"Document\""), "{text}");
    assert!(text.contains("\"model\":\"Inline::Bold\""), "{text}");

    let mut raw_len = 0usize;
    let raw = ceradoc_rs_engine_parse_shape(
        handle,
        b"document".as_ptr(),
        8,
        input.as_ptr(),
        input.len(),
        &mut raw_len,
    );
    assert!(!raw.is_null(), "raw parse: {}", last_error());
    let raw_text = unsafe { take_buffer(raw, raw_len) };
    assert!(raw_text.contains("\"document\""));

    assert_eq!(ceradoc_rs_engine_free(handle), 1);
    assert_eq!(ceradoc_rs_engine_free(handle), 0);

    let bad = b"{}";
    let bad_handle = ceradoc_rs_engine_new(bad.as_ptr(), bad.len());
    assert_eq!(bad_handle, 0);
    assert!(!last_error().is_empty());
}

#[test]
fn c_abi_compile_artifact() {
    let source = fs::read_to_string(repo_root().join("ceradoc/grammar/ceradoc-adoc.parg"))
        .expect("parg source");
    let mut out_len = 0usize;
    let ptr = ceradoc_rs_compile_artifact(
        source.as_ptr(),
        source.len(),
        std::ptr::null(),
        0,
        &mut out_len,
    );
    assert!(!ptr.is_null(), "compile: {}", last_error());
    let text = unsafe { take_buffer(ptr, out_len) };
    assert!(text.contains("\"checksum\""));
    assert!(text.contains("\"semantics_hash\""));
    assert!(text.contains("\"byte_checksum\""));
}
