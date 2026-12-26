//! Link the Ruby C API symbols for the extension cdylib. On macOS the
//! symbols resolve from the host interpreter at load time; the flag must
//! apply whenever cargo builds this crate (cross-gem, extconf, CI), so it
//! lives here rather than in a directory-local `.cargo/config.toml`.
//!
//! rb-sys 0.9.130 has no Rust implementation of the Ruby 4.1 stable API
//! (`src/stable_api/ruby_4_1.rs`), so its build compiles the C shim
//! `src/stable_api/compiled.c` into a static archive that defines the
//! `impl_*` helpers (`impl_rstring_len`, `impl_rstring_ptr`, ...) and links
//! it with `-l static=compiled-<hash>`, which rustc bundles into the rb-sys
//! rlib. On macOS the link runs under `-Wl,-undefined,dynamic_lookup`, so
//! any shim symbol the link does not pull from that rlib is left undefined,
//! and released Ruby 4.1.0 exports none of them: the bundle then aborts
//! the VM at the first Ruby String read (`dyld: missing symbol called`).
//!
//! The local macOS build pulls the rlib member and works. The
//! rake-compiler-dock darwin cross build did not: the dock image exposes
//! its osxcross C compiler only as shebang-less driver scripts
//! (`CC_aarch64_apple_darwin=aarch64-apple-darwin-cc`), and rb-sys-build's
//! compiler probe falls back to the host `cc` when it cannot run them,
//! compiling `compiled.c` into an x86_64 ELF object that ld64 ignores
//! ("ignoring file ... unsupported file format"). The shim was therefore
//! absent from the cross-built bundle (#679): the 3.0.36 gem's
//! `lib/ceradoc/4.1/ceradoc_native.bundle` listed `impl_*` as undefined
//! and failed `dlopen` with "re-export ordinal -2 ... out of range for
//! _impl_rstring_len" (the #677 `-u`/`-exported_symbol` flags made ld64
//! record malformed indirect exports for the still-undefined symbols).
//!
//! To make the bundle independent of which compiler rb-sys-build's probe
//! settled on, this script compiles rb-sys's own `compiled.c` into a static
//! archive in `OUT_DIR` with the target Ruby's C compiler and links it as
//! `-l static=ceradoc_stable_api_shim`. Static-archive semantics keep it
//! duplicate-safe: when rb-sys's bundled member is a usable Mach-O object
//! (local macOS) the member already defines `impl_*` and this archive is
//! never loaded; when it is not (the dock cross build) the archive member
//! is pulled in and the `impl_*` symbols are defined.
//!
//! The compiler and archiver run through `#!/bin/sh` wrappers so a
//! shebang-less driver script (`aarch64-apple-darwin-clang`) executes via
//! the shell's `ENOEXEC` fallback, which Rust's `Command` does not do.

use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

/// Whether rb-sys uses the compiled stable-API C shim for the Ruby being
/// built: it ships Rust implementations up to 4.0, and 4.1 falls back.
fn uses_compiled_stable_api() -> bool {
    let Some(major) = env::var("DEP_RB_MAJOR")
        .ok()
        .and_then(|v| v.parse::<u32>().ok())
    else {
        return false;
    };
    let Some(minor) = env::var("DEP_RB_MINOR")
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
    if env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos") {
        println!("cargo:rustc-link-arg=-Wl,-undefined,dynamic_lookup");
        if uses_compiled_stable_api() {
            link_compiled_stable_api_shim();
        }
    }
    println!("cargo:rerun-if-changed=build.rs");
}

/// Compile rb-sys's `src/stable_api/compiled.c` into
/// `libceradoc_stable_api_shim.a` and link it. See the module docs.
fn link_compiled_stable_api_shim() {
    let out_dir = PathBuf::from(env::var("OUT_DIR").expect("OUT_DIR is set by cargo"));
    let Some(source) = find_compiled_c(&out_dir) else {
        println!(
            "cargo:warning=ceradoc: rb-sys stable-API shim source (stable_api/compiled.c) \
             not found; relying on the archive rb-sys linked"
        );
        return;
    };
    println!("cargo:rerun-if-changed={}", source.display());

    let includes = ruby_header_dirs();
    let cc = ruby_tool("CC").unwrap_or_else(|| "cc".to_string());
    let ar = ruby_tool("AR").unwrap_or_else(|| "ar".to_string());
    let cc = shell_wrapper(&out_dir, "ceradoc-shim-cc.sh", &cc);
    let ar = shell_wrapper(&out_dir, "ceradoc-shim-ar.sh", &ar);

    let object = out_dir.join("ceradoc_stable_api_shim.o");
    let archive = out_dir.join("libceradoc_stable_api_shim.a");

    let mut cmd = Command::new(&cc);
    cmd.arg("-c").arg(&source).arg("-o").arg(&object);
    for dir in &includes {
        cmd.arg(format!("-I{}", dir.display()));
    }
    cmd.args([
        "-fPIC",
        "-O2",
        "-fms-extensions",
        "-ffunction-sections",
        "-fdata-sections",
    ]);
    run(cmd);

    let mut cmd = Command::new(&ar);
    cmd.env("ZERO_AR_DATE", "1")
        .arg("crs")
        .arg(&archive)
        .arg(&object);
    run(cmd);

    println!("cargo:rustc-link-search=native={}", out_dir.display());
    println!("cargo:rustc-link-lib=static=ceradoc_stable_api_shim");
}

/// Run a build tool, failing the build with its output when it does not
/// exit cleanly.
fn run(mut cmd: Command) {
    let out = match cmd.output() {
        Ok(out) => out,
        Err(err) => panic!("ceradoc: could not run {cmd:?}: {err}"),
    };
    if out.status.success() {
        return;
    }
    panic!(
        "ceradoc: {cmd:?} failed ({})\n--- stdout ---\n{}\n--- stderr ---\n{}",
        out.status,
        String::from_utf8_lossy(&out.stdout),
        String::from_utf8_lossy(&out.stderr)
    );
}

/// Write a `#!/bin/sh` wrapper that execs `tool` with the given arguments.
/// A shebang-less driver script (the osxcross wrappers in the
/// rake-compiler-dock images) then runs through the shell's `ENOEXEC`
/// fallback, which Rust's `Command` cannot do itself.
fn shell_wrapper(out_dir: &Path, name: &str, tool: &str) -> PathBuf {
    let path = out_dir.join(name);
    let script = format!("#!/bin/sh\nexec {tool} \"$@\"\n");
    fs::write(&path, script).unwrap_or_else(|e| panic!("ceradoc: write {}: {e}", path.display()));
    // Only ever called for a macOS target (the wrapper runs on the build
    // host, which is Windows when cross-gem builds the mingw gems: there is
    // no unix mode there, and the function is not reached).
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;

        fs::set_permissions(&path, fs::Permissions::from_mode(0o755))
            .unwrap_or_else(|e| panic!("ceradoc: chmod {}: {e}", path.display()));
    }
    path
}

/// The target Ruby's C compiler / archiver. The generated Makefile exports
/// the cross Ruby's rbconfig as `RBCONFIG_*` (expanded); rb-sys metadata
/// carries them (`DEP_RB_RBCONFIG_*`) for a plain cargo build of the host
/// Ruby; `CC`/`AR` are the last resort.
fn ruby_tool(kind: &str) -> Option<String> {
    let keys = [
        format!("RBCONFIG_{kind}"),
        format!("DEP_RB_RBCONFIG_{kind}"),
        kind.to_string(),
    ];
    keys.iter()
        .filter_map(|key| env::var(key).ok())
        .map(|value| value.trim().to_string())
        .find(|value| !value.is_empty())
}

/// Include directories for the target Ruby's headers: the Ruby header dir,
/// the arch header dir, and the internal/impl dirs rb-sys-build also adds.
fn ruby_header_dirs() -> Vec<PathBuf> {
    let mut dirs: Vec<PathBuf> = Vec::new();

    let mut hdr = env_path(&["RBCONFIG_rubyhdrdir", "DEP_RB_RBCONFIG_RUBYHDRDIR"]);
    if hdr.is_none() {
        hdr = derive_headers_from_include();
    }
    let Some(hdr) = hdr else {
        return dirs;
    };

    let mut arch = env_path(&["RBCONFIG_rubyarchhdrdir", "DEP_RB_RBCONFIG_RUBYARCHHDRDIR"]);
    if arch.is_none() {
        arch = env_path(&["DEP_RB_ARCHINCLUDE"])
            .and_then(|p| p.file_name().map(|n| hdr.join(n)))
            .filter(|p| p.is_dir());
    }

    dirs.push(hdr.clone());
    if let Some(arch) = arch {
        dirs.push(arch);
    }
    for extra in ["include/internal", "include/impl"] {
        let dir = hdr.join(extra);
        if dir.is_dir() {
            dirs.push(dir);
        }
    }
    dirs
}

fn env_path(keys: &[&str]) -> Option<PathBuf> {
    keys.iter()
        .filter_map(|key| env::var_os(key))
        .map(PathBuf::from)
        .find(|path| !path.as_os_str().is_empty() && path.is_dir())
}

/// `DEP_RB_INCLUDE` is `<prefix>/include`; the Ruby header dir is the
/// `ruby-*` directory beside it (e.g. `ruby-4.1.0+5`).
fn derive_headers_from_include() -> Option<PathBuf> {
    let include = env_path(&["DEP_RB_INCLUDE"])?;
    let mut headers: Vec<PathBuf> = fs::read_dir(&include)
        .ok()?
        .flatten()
        .map(|entry| entry.path())
        .filter(|dir| {
            dir.is_dir()
                && dir
                    .file_name()
                    .and_then(|n| n.to_str())
                    .is_some_and(|n| n.starts_with("ruby-"))
                && dir.join("ruby.h").is_file()
        })
        .collect();
    if headers.len() == 1 {
        headers.pop()
    } else {
        None
    }
}

/// Locate rb-sys's `src/stable_api/compiled.c` for the crate being built.
///
/// rb-sys's build script prints `cargo:rerun-if-changed=<path>` for every
/// file its `cc::Build` compiles, so its recorded output names the exact
/// source file of the rb-sys version in this build. The output file sits
/// in the rb-sys build-script directory beside this crate's `OUT_DIR`
/// (`build/rb-sys-<hash>/output` in the classic layout,
/// `build/rb-sys/<hash>/run/stdout` in cargo's per-unit build dir). A
/// unique registry hit is the fallback for a layout change.
fn find_compiled_c(out_dir: &Path) -> Option<PathBuf> {
    if let Some(build_root) = build_root(out_dir) {
        let mut outputs = Vec::new();
        if let Ok(entries) = fs::read_dir(&build_root) {
            for entry in entries.flatten() {
                let name = entry.file_name();
                let Some(name) = name.to_str() else { continue };
                let is_rb_sys = name == "rb-sys"
                    || (name.starts_with("rb-sys-") && !name.starts_with("rb-sys-env"));
                if is_rb_sys && entry.path().is_dir() {
                    collect_build_outputs(&entry.path(), 3, &mut outputs);
                }
            }
        }
        for output in outputs {
            let Ok(text) = fs::read_to_string(&output) else {
                continue;
            };
            for line in text.lines() {
                let Some(path) = line.strip_prefix("cargo:rerun-if-changed=") else {
                    continue;
                };
                let path = Path::new(path);
                let is_stable_api_shim = path.file_name().is_some_and(|n| n == "compiled.c")
                    && path
                        .parent()
                        .and_then(|dir| dir.file_name())
                        .is_some_and(|n| n == "stable_api");
                if is_stable_api_shim && path.is_file() {
                    return Some(path.to_path_buf());
                }
            }
        }
    }
    registry_compiled_c()
}

/// Walk up from `OUT_DIR` (`<target>/<profile>/build/.../out`) to the
/// `build` directory that holds every build-script output dir.
fn build_root(out_dir: &Path) -> Option<PathBuf> {
    let mut cur = out_dir;
    for _ in 0..5 {
        cur = cur.parent()?;
        if cur.file_name().and_then(|n| n.to_str()) == Some("build") {
            return Some(cur.to_path_buf());
        }
    }
    None
}

fn collect_build_outputs(dir: &Path, depth: usize, acc: &mut Vec<PathBuf>) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_file() {
            let name = entry.file_name();
            if matches!(name.to_str(), Some("output" | "stdout" | "stderr")) {
                acc.push(path);
            }
        } else if depth > 0 && path.is_dir() {
            collect_build_outputs(&path, depth - 1, acc);
        }
    }
}

fn registry_compiled_c() -> Option<PathBuf> {
    let cargo_home = env::var_os("CARGO_HOME")
        .map(PathBuf::from)
        .or_else(|| env::var_os("HOME").map(|home| PathBuf::from(home).join(".cargo")))?;
    let mut found: Vec<PathBuf> = Vec::new();
    let registry_src = cargo_home.join("registry").join("src");
    for registry in fs::read_dir(&registry_src).ok()?.flatten() {
        let Ok(entries) = fs::read_dir(registry.path()) else {
            continue;
        };
        for entry in entries.flatten() {
            let name = entry.file_name();
            let Some(name) = name.to_str() else { continue };
            if !name.starts_with("rb-sys-") {
                continue;
            }
            let candidate = entry.path().join("src/stable_api/compiled.c");
            if candidate.is_file() {
                found.push(candidate);
            }
        }
    }
    if found.len() == 1 {
        found.pop()
    } else {
        None
    }
}
