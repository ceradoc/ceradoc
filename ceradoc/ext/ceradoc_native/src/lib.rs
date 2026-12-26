//! Ruby native binding for the ceradoc-rs engine (#543).
//!
//! Exposes the Rust engine to Ruby through magnus/rb-sys: a stateless
//! parse/inflate/compile surface plus handle-backed `Engine` handles
//! (compiled artifacts kept in Rust, addressed by an integer handle from
//! Ruby). Engine calls release the GVL so Ruby threads can run while the
//! parse executes.

use std::collections::HashMap;
use std::ffi::c_void;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};

use magnus::{function, Error, Ruby};
use serde_json::Value;

type Engine = ceradoc::Engine;

extern "C" {
    fn rb_thread_call_without_gvl(
        func: *const c_void,
        data1: *mut c_void,
        ubf: *const c_void,
        data2: *mut c_void,
    ) -> *mut c_void;
    fn rb_ext_ractor_safe(flag: bool);
}

/// Run a closure with the Ruby GVL released (CRuby only; the extension
/// is only built for CRuby).
fn without_gvl<F, R>(func: F) -> R
where
    F: FnOnce() -> R,
{
    struct Job<F: FnOnce() -> R, R> {
        func: Option<F>,
        result: Option<R>,
    }

    extern "C" fn trampoline<F: FnOnce() -> R, R>(data: *mut c_void) -> *mut c_void {
        let job = unsafe { &mut *(data as *mut Job<F, R>) };
        if let Some(func) = job.func.take() {
            job.result = Some(func());
        }
        data
    }

    let mut job = Job {
        func: Some(func),
        result: None,
    };
    unsafe {
        rb_thread_call_without_gvl(
            trampoline::<F, R> as *const c_void,
            &mut job as *mut Job<F, R> as *mut c_void,
            std::ptr::null(),
            std::ptr::null_mut(),
        );
    }
    job.result.expect("without_gvl job did not run")
}

static ENGINES: OnceLock<Mutex<HashMap<u64, Arc<Engine>>>> = OnceLock::new();
static NEXT_HANDLE: AtomicU64 = AtomicU64::new(1);

fn engines() -> &'static Mutex<HashMap<u64, Arc<Engine>>> {
    ENGINES.get_or_init(|| Mutex::new(HashMap::new()))
}

fn runtime_error(message: impl Into<String>) -> Error {
    let ruby = Ruby::get().expect("Ruby is initialized");
    Error::new(ruby.exception_runtime_error(), message.into())
}

fn json_text(value: &Value) -> Result<String, String> {
    serde_json::to_string(value).map_err(|e| format!("json: {e}"))
}

fn lookup(handle: u64) -> Result<Arc<Engine>, String> {
    engines()
        .lock()
        .map_err(|_| "engine registry poisoned".to_string())?
        .get(&handle)
        .cloned()
        .ok_or_else(|| format!("unknown engine handle {handle}"))
}

fn with_engine<T>(
    handle: u64,
    func: impl FnOnce(&Engine) -> Result<T, String> + Send,
) -> Result<T, String>
where
    T: Send,
{
    let engine = lookup(handle)?;
    without_gvl(move || func(&engine))
}

fn register_engine(artifact_json: &str) -> Result<u64, String> {
    let text = artifact_json.to_string();
    let engine = without_gvl(move || Engine::new(&text))?;
    let handle = NEXT_HANDLE.fetch_add(1, Ordering::SeqCst);
    engines()
        .lock()
        .map_err(|_| "engine registry poisoned".to_string())?
        .insert(handle, Arc::new(engine));
    Ok(handle)
}

fn ruby_register_engine(artifact_json: String) -> Result<u64, Error> {
    register_engine(&artifact_json).map_err(runtime_error)
}

fn ruby_release_engine(handle: u64) -> Result<bool, Error> {
    let removed = engines()
        .lock()
        .map_err(|_| runtime_error("engine registry poisoned"))?
        .remove(&handle)
        .is_some();
    Ok(removed)
}

fn ruby_engine_count() -> Result<u64, Error> {
    let count = engines()
        .lock()
        .map_err(|_| runtime_error("engine registry poisoned"))?
        .len() as u64;
    Ok(count)
}

fn ruby_parse_document(artifact_json: String, input: String) -> Result<String, Error> {
    without_gvl(move || {
        let engine = Engine::new(&artifact_json)?;
        let value = engine.parse("document", &input)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_engine_parse_document(handle: u64, input: String) -> Result<String, Error> {
    with_engine(handle, move |engine| {
        let value = engine.parse("document", &input)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_engine_parse_to_core(handle: u64, input: String) -> Result<String, Error> {
    with_engine(handle, move |engine| {
        let value = engine.parse_to_core(&input)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_engine_parse_to_core_rich(handle: u64, input: String) -> Result<String, Error> {
    with_engine(handle, move |engine| {
        let value = engine.parse_to_core_rich(&input)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_parse_to_core(artifact_json: String, input: String) -> Result<String, Error> {
    without_gvl(move || {
        let engine = Engine::new(&artifact_json)?;
        let value = engine.parse_to_core(&input)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_engine_to_adoc(handle: u64, input: String) -> Result<String, Error> {
    with_engine(handle, move |engine| engine.to_adoc(&input)).map_err(runtime_error)
}

fn ruby_to_adoc(artifact_json: String, input: String) -> Result<String, Error> {
    without_gvl(move || {
        let engine = Engine::new(&artifact_json)?;
        engine.to_adoc(&input)
    })
    .map_err(runtime_error)
}

fn ruby_engine_serialize_core_to_adoc(
    handle: u64,
    core_json: String,
) -> Result<String, Error> {
    with_engine(handle, move |engine| {
        let core: Value =
            serde_json::from_str(&core_json).map_err(|e| format!("core json: {e}"))?;
        engine.serialize_core_to_adoc(&core)
    })
    .map_err(runtime_error)
}

fn ruby_serialize_core_to_adoc(artifact_json: String, core_json: String) -> Result<String, Error> {
    without_gvl(move || {
        let engine = Engine::new(&artifact_json)?;
        let core: Value =
            serde_json::from_str(&core_json).map_err(|e| format!("core json: {e}"))?;
        engine.serialize_core_to_adoc(&core)
    })
    .map_err(runtime_error)
}

fn ruby_engine_convert_asciidoc_to_markdown(
    handle: u64,
    input: String,
) -> Result<String, Error> {
    with_engine(handle, move |engine| {
        engine.convert_asciidoc_to_markdown(&input)
    })
    .map_err(runtime_error)
}

fn ruby_convert_asciidoc_to_markdown(artifact_json: String, input: String) -> Result<String, Error> {
    without_gvl(move || {
        let engine = Engine::new(&artifact_json)?;
        engine.convert_asciidoc_to_markdown(&input)
    })
    .map_err(runtime_error)
}

fn ruby_engine_parse_shape(handle: u64, entry: String, input: String) -> Result<String, Error> {
    with_engine(handle, move |engine| {
        let value = engine.parse_shape(&entry, &input)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_parse_shape(
    artifact_json: String,
    entry: String,
    input: String,
) -> Result<String, Error> {
    without_gvl(move || {
        let value = ceradoc::parse_shape(&artifact_json, &entry, &input)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_engine_inflate(handle: u64, raw_json: String) -> Result<String, Error> {
    with_engine(handle, move |engine| {
        let raw: Value = serde_json::from_str(&raw_json).map_err(|e| format!("raw json: {e}"))?;
        let value = engine.inflate(&raw)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_compile_artifact(source: String, bindings_json: Option<String>) -> Result<String, Error> {
    without_gvl(move || {
        let bindings = match bindings_json.as_deref() {
            Some(text) => Some(
                serde_json::from_str::<Value>(text)
                    .map_err(|e| format!("bindings json: {e}"))?,
            ),
            None => None,
        };
        ceradoc::compile_artifact(&source, bindings.as_ref())
    })
    .map_err(runtime_error)
}

fn ruby_parse_markdown(input: String) -> Result<String, Error> {
    without_gvl(move || {
        let value = ceradoc::parse_markdown(&input)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_serialize_markdown_model(format_model_json: String) -> Result<String, Error> {
    without_gvl(move || {
        let format_model: Value = serde_json::from_str(&format_model_json)
            .map_err(|e| format!("format model json: {e}"))?;
        ceradoc::serialize_md_model(&format_model)
    })
    .map_err(runtime_error)
}

fn ruby_md_to_core(format_model_json: String) -> Result<String, Error> {
    without_gvl(move || {
        let format_model: Value = serde_json::from_str(&format_model_json)
            .map_err(|e| format!("format model json: {e}"))?;
        let value = ceradoc::md_to_core(&format_model)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_md_from_core(core_json: String) -> Result<String, Error> {
    without_gvl(move || {
        let core: Value = serde_json::from_str(&core_json)
            .map_err(|e| format!("core json: {e}"))?;
        let value = ceradoc::md_from_core(&core)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_adoc_to_core(format_model_json: String) -> Result<String, Error> {
    without_gvl(move || {
        let format_model: Value = serde_json::from_str(&format_model_json)
            .map_err(|e| format!("format model json: {e}"))?;
        let value = ceradoc::adoc_core::adoc_element_to_core(&format_model)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_adoc_from_core(core_json: String) -> Result<String, Error> {
    without_gvl(move || {
        let core: Value = serde_json::from_str(&core_json)
            .map_err(|e| format!("core json: {e}"))?;
        let value = ceradoc::adoc_serialize::from_core_model(&core)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

/// The Selagraph lane's parse_to_core and serialize surfaces
/// (ceradoc/ceradoc-rs#31 milestone 2).
fn ruby_engine_parse_selagraph_to_core(handle: u64, input: String) -> Result<String, Error> {
    with_engine(handle, move |engine| {
        let value = engine.parse_selagraph_to_core(&input)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_engine_to_selagraph(handle: u64, input: String) -> Result<String, Error> {
    with_engine(handle, move |engine| engine.to_selagraph(&input)).map_err(runtime_error)
}

fn ruby_engine_serialize_core_to_selagraph(
    handle: u64,
    core_json: String,
) -> Result<String, Error> {
    with_engine(handle, move |engine| {
        let core: Value =
            serde_json::from_str(&core_json).map_err(|e| format!("core json: {e}"))?;
        engine.serialize_core_to_selagraph(&core)
    })
    .map_err(runtime_error)
}

fn ruby_selagraph_to_core(format_model_json: String) -> Result<String, Error> {
    without_gvl(move || {
        let format_model: Value = serde_json::from_str(&format_model_json)
            .map_err(|e| format!("format model json: {e}"))?;
        let value = ceradoc::selagraph_to_core(&format_model)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_selagraph_from_core(core_json: String) -> Result<String, Error> {
    without_gvl(move || {
        let core: Value = serde_json::from_str(&core_json)
            .map_err(|e| format!("core json: {e}"))?;
        let value = ceradoc::selagraph_from_core(&core)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_serialize_selagraph_model(format_model_json: String) -> Result<String, Error> {
    without_gvl(move || {
        let format_model: Value = serde_json::from_str(&format_model_json)
            .map_err(|e| format!("format model json: {e}"))?;
        ceradoc::serialize_selagraph_model(&format_model)
    })
    .map_err(runtime_error)
}

/// The LaTeX lane's parse_to_core and serialize surfaces.
fn ruby_engine_parse_latex_to_core(handle: u64, input: String) -> Result<String, Error> {
    with_engine(handle, move |engine| {
        let value = engine.parse_latex_to_core(&input)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_engine_to_latex(handle: u64, input: String) -> Result<String, Error> {
    with_engine(handle, move |engine| engine.to_latex(&input)).map_err(runtime_error)
}

fn ruby_engine_serialize_core_to_latex(
    handle: u64,
    core_json: String,
) -> Result<String, Error> {
    with_engine(handle, move |engine| {
        let core: Value =
            serde_json::from_str(&core_json).map_err(|e| format!("core json: {e}"))?;
        engine.serialize_core_to_latex(&core)
    })
    .map_err(runtime_error)
}

fn ruby_latex_to_core(format_model_json: String) -> Result<String, Error> {
    without_gvl(move || {
        let format_model: Value = serde_json::from_str(&format_model_json)
            .map_err(|e| format!("format model json: {e}"))?;
        let value = ceradoc::latex_to_core(&format_model)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_latex_from_core(core_json: String) -> Result<String, Error> {
    without_gvl(move || {
        let core: Value = serde_json::from_str(&core_json)
            .map_err(|e| format!("core json: {e}"))?;
        let value = ceradoc::latex_from_core(&core)?;
        json_text(&value)
    })
    .map_err(runtime_error)
}

fn ruby_serialize_latex_model(format_model_json: String) -> Result<String, Error> {
    without_gvl(move || {
        let format_model: Value = serde_json::from_str(&format_model_json)
            .map_err(|e| format!("format model json: {e}"))?;
        ceradoc::serialize_latex_model(&format_model)
    })
    .map_err(runtime_error)
}

fn ruby_needs_provides(core_json: String) -> Result<String, Error> {
    without_gvl(move || {
        let core: Value = serde_json::from_str(&core_json)
            .map_err(|e| format!("core json: {e}"))?;
        json_text(&ceradoc::needs_provides::needs_provides(&core))
    })
    .map_err(runtime_error)
}

fn ruby_node_needs_provides(node_json: String) -> Result<String, Error> {
    without_gvl(move || {
        let node: Value = serde_json::from_str(&node_json)
            .map_err(|e| format!("node json: {e}"))?;
        json_text(&ceradoc::needs_provides::node_needs_provides(&node))
    })
    .map_err(runtime_error)
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    unsafe { rb_ext_ractor_safe(true) };

    let module = ruby.define_module("CeradocNative")?;
    module.define_module_function("register_engine", function!(ruby_register_engine, 1))?;
    module.define_module_function("release_engine", function!(ruby_release_engine, 1))?;
    module.define_module_function("engine_count", function!(ruby_engine_count, 0))?;
    module.define_module_function("parse_document", function!(ruby_parse_document, 2))?;
    module.define_module_function("parse_shape", function!(ruby_parse_shape, 3))?;
    module.define_module_function(
        "engine_parse_document",
        function!(ruby_engine_parse_document, 2),
    )?;
    module.define_module_function(
        "engine_parse_to_core",
        function!(ruby_engine_parse_to_core, 2),
    )?;
    module.define_module_function(
        "engine_parse_to_core_rich",
        function!(ruby_engine_parse_to_core_rich, 2),
    )?;
    module.define_module_function("parse_to_core", function!(ruby_parse_to_core, 2))?;
    module.define_module_function(
        "engine_parse_shape",
        function!(ruby_engine_parse_shape, 3),
    )?;
    module.define_module_function("engine_inflate", function!(ruby_engine_inflate, 2))?;
    module.define_module_function("engine_to_adoc", function!(ruby_engine_to_adoc, 2))?;
    module.define_module_function("to_adoc", function!(ruby_to_adoc, 2))?;
    module.define_module_function(
        "engine_serialize_core_to_adoc",
        function!(ruby_engine_serialize_core_to_adoc, 2),
    )?;
    module.define_module_function(
        "serialize_core_to_adoc",
        function!(ruby_serialize_core_to_adoc, 2),
    )?;
    module.define_module_function(
        "engine_convert_asciidoc_to_markdown",
        function!(ruby_engine_convert_asciidoc_to_markdown, 2),
    )?;
    module.define_module_function(
        "convert_asciidoc_to_markdown",
        function!(ruby_convert_asciidoc_to_markdown, 2),
    )?;
    module.define_module_function("compile_artifact", function!(ruby_compile_artifact, 2))?;
    module.define_module_function("parse_markdown", function!(ruby_parse_markdown, 1))?;
    module.define_module_function(
        "serialize_markdown_model",
        function!(ruby_serialize_markdown_model, 1),
    )?;
    module.define_module_function("md_to_core", function!(ruby_md_to_core, 1))?;
    module.define_module_function("md_from_core", function!(ruby_md_from_core, 1))?;
    module.define_module_function("adoc_to_core", function!(ruby_adoc_to_core, 1))?;
    module.define_module_function("adoc_from_core", function!(ruby_adoc_from_core, 1))?;
    module.define_module_function(
        "engine_parse_selagraph_to_core",
        function!(ruby_engine_parse_selagraph_to_core, 2),
    )?;
    module.define_module_function(
        "engine_to_selagraph",
        function!(ruby_engine_to_selagraph, 2),
    )?;
    module.define_module_function(
        "engine_serialize_core_to_selagraph",
        function!(ruby_engine_serialize_core_to_selagraph, 2),
    )?;
    module.define_module_function(
        "selagraph_to_core",
        function!(ruby_selagraph_to_core, 1),
    )?;
    module.define_module_function(
        "selagraph_from_core",
        function!(ruby_selagraph_from_core, 1),
    )?;
    module.define_module_function(
        "serialize_selagraph_model",
        function!(ruby_serialize_selagraph_model, 1),
    )?;
    module.define_module_function(
        "engine_parse_latex_to_core",
        function!(ruby_engine_parse_latex_to_core, 2),
    )?;
    module.define_module_function("engine_to_latex", function!(ruby_engine_to_latex, 2))?;
    module.define_module_function(
        "engine_serialize_core_to_latex",
        function!(ruby_engine_serialize_core_to_latex, 2),
    )?;
    module.define_module_function("latex_to_core", function!(ruby_latex_to_core, 1))?;
    module.define_module_function("latex_from_core", function!(ruby_latex_from_core, 1))?;
    module.define_module_function(
        "serialize_latex_model",
        function!(ruby_serialize_latex_model, 1),
    )?;
    module.define_module_function("needs_provides", function!(ruby_needs_provides, 1))?;
    module.define_module_function(
        "node_needs_provides",
        function!(ruby_node_needs_provides, 1),
    )?;
    Ok(())
}
