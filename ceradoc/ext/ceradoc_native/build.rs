//! Link the Ruby C API symbols for the extension cdylib. On macOS the
//! symbols resolve from the host interpreter at load time; the flag must
//! apply whenever cargo builds this crate (cross-gem, extconf, CI), so it
//! lives here rather than in a directory-local `.cargo/config.toml`.

fn main() {
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos") {
        println!("cargo:rustc-link-arg=-Wl,-undefined,dynamic_lookup");
    }
    println!("cargo:rerun-if-changed=build.rs");
}
