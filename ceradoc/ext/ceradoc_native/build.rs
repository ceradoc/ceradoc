//! Link the Ruby C API symbols for the extension cdylib. On macOS the
//! symbols resolve from the host interpreter at load time; the flag must
//! apply whenever cargo builds this crate (cross-gem, extconf, CI), so it
//! lives here rather than in a directory-local `.cargo/config.toml`.
//!
//! rb-sys 0.9.130 has no Rust implementation of the Ruby 4.1 stable API
//! (`src/stable_api/ruby_4_1.rs`), so its build compiles the C shim
//! `src/stable_api/compiled.c` into a static archive that defines these
//! `impl_*` symbols. On macOS the cross linker sees the Rust references
//! under `-undefined dynamic_lookup` and leaves them unresolved rather
//! than pulling the archive member in, so the bundle loads and then
//! aborts the VM at the first Ruby String read (`dyld: missing symbol
//! called`). Naming each shim symbol with `-u` makes the link resolve it
//! from the archive; `-exported_symbol` keeps it in the bundle's global
//! symbol table (Rust's export list would otherwise localize it).

/// Ruby C API shim symbols defined by rb-sys's
/// `src/stable_api/compiled.c` (rb-sys 0.9.130).
const STABLE_API_SHIM: &[&str] = &[
    "impl_bignum_negative_p",
    "impl_bignum_positive_p",
    "impl_builtin_type",
    "impl_dbl2num",
    "impl_dynamic_sym_p",
    "impl_encoding_get",
    "impl_fix2long",
    "impl_fix2ulong",
    "impl_fixable",
    "impl_fixnum_p",
    "impl_fl_able",
    "impl_float_type_p",
    "impl_flonum_p",
    "impl_frozen_p",
    "impl_id2sym",
    "impl_immediate_p",
    "impl_integer_type_p",
    "impl_long2fix",
    "impl_long2num",
    "impl_nil_p",
    "impl_num2dbl",
    "impl_num2long",
    "impl_num2ulong",
    "impl_posfixable",
    "impl_rarray_aref",
    "impl_rarray_aset",
    "impl_rarray_const_ptr",
    "impl_rarray_len",
    "impl_rb_obj_freeze",
    "impl_rb_obj_promoted",
    "impl_rb_obj_promoted_raw",
    "impl_rb_obj_write",
    "impl_rb_obj_written",
    "impl_rb_test",
    "impl_rb_type",
    "impl_rbasic_class",
    "impl_rdata_ptr",
    "impl_rhash_empty_p",
    "impl_rhash_size",
    "impl_rstring_end",
    "impl_rstring_interned_p",
    "impl_rstring_len",
    "impl_rstring_ptr",
    "impl_rtypeddata_get_data",
    "impl_rtypeddata_p",
    "impl_rtypeddata_type",
    "impl_special_const_p",
    "impl_static_sym_p",
    "impl_sym2id",
    "impl_symbol_p",
    "impl_thread_sleep",
    "impl_type_p",
    "impl_ulong2num",
];

/// Whether rb-sys uses the compiled stable-API C shim for the Ruby being
/// built: it ships Rust implementations up to 4.0, and 4.1 falls back.
fn uses_compiled_stable_api() -> bool {
    let Some(major) = std::env::var("DEP_RB_MAJOR")
        .ok()
        .and_then(|v| v.parse::<u32>().ok())
    else {
        return false;
    };
    let Some(minor) = std::env::var("DEP_RB_MINOR")
        .ok()
        .and_then(|v| v.parse::<u32>().ok())
    else {
        return false;
    };
    major > 4 || (major == 4 && minor >= 1)
}

fn main() {
    println!("cargo:rerun-if-env-changed=DEP_RB_MAJOR");
    println!("cargo:rerun-if-env-changed=DEP_RB_MINOR");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos") {
        println!("cargo:rustc-link-arg=-Wl,-undefined,dynamic_lookup");
        if uses_compiled_stable_api() {
            for symbol in STABLE_API_SHIM {
                println!("cargo:rustc-link-arg=-Wl,-u,_{symbol}");
                println!("cargo:rustc-link-arg=-Wl,-exported_symbol,_{symbol}");
            }
        }
    }
    println!("cargo:rerun-if-changed=build.rs");
}
