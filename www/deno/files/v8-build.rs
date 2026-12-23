// Build script of the v8 crate for FreeBSD ports: instead of building V8 and
// its dependencies with GN, compile the bindings against lang/v8@uncapped,
// which provides V8, crdtp and the internal headers the bindings use.
//
// Environment (all optional): CXX, AR, PKG_CONFIG, PYTHON, LIBCLANG_PATH,
// V8_PC_SUFFIX (suffix of the pkg-config files of lang/v8, "_uncapped").

use std::env;
use std::fs;
use std::path::Path;
use std::path::PathBuf;
use std::process::Command;

fn var(name: &str, default: &str) -> String {
  env::var(name).unwrap_or_else(|_| default.to_string())
}

fn run(command: &mut Command) {
  let status = command
    .status()
    .unwrap_or_else(|e| panic!("could not run {command:?}: {e}"));
  assert!(status.success(), "{command:?} failed: {status}");
}

/// Output of `pkg-config <what> <modules>`, split into words.
fn pkg_config(what: &str, modules: &[&str]) -> Vec<String> {
  let suffix = var("V8_PC_SUFFIX", "_uncapped");
  let output = Command::new(var("PKG_CONFIG", "pkg-config"))
    .arg(what)
    .args(modules.iter().map(|m| format!("{m}{suffix}")))
    .output()
    .expect("could not run pkg-config");
  assert!(
    output.status.success(),
    "pkg-config {what} {modules:?} failed: {}",
    String::from_utf8_lossy(&output.stderr)
  );
  String::from_utf8(output.stdout)
    .unwrap()
    .split_whitespace()
    .map(str::to_string)
    .collect()
}

fn main() {
  println!("cargo:rerun-if-changed=build.rs");
  println!("cargo:rerun-if-changed=src");
  for env in ["CXX", "AR", "PKG_CONFIG", "PYTHON", "V8_PC_SUFFIX"] {
    println!("cargo:rerun-if-env-changed={env}");
  }

  // lang/v8@uncapped has neither pointer compression nor the sandbox
  for feature in [
    "V8_ENABLE_POINTER_COMPRESSION",
    "V8_ENABLE_SANDBOX",
    "V8_ENABLE_MULTI_CAGE",
    "V8_ENABLE_V8_CHECKS",
  ] {
    assert!(
      env::var_os(format!("CARGO_FEATURE_{feature}")).is_none(),
      "lang/v8@uncapped does not have {}",
      feature.to_lowercase()
    );
  }

  let root = env::current_dir().unwrap();
  let out = PathBuf::from(env::var_os("OUT_DIR").unwrap());
  let simdutf = env::var_os("CARGO_FEATURE_SIMDUTF").is_some();

  let cflags = pkg_config(
    "--cflags",
    &["v8_internal", "v8_crdtp", "v8", "v8_libplatform"],
  );
  let mut args = vec![
    "-std=c++20".to_string(),
    "-fPIC".to_string(),
    "-O2".to_string(),
    "-fno-rtti".to_string(),
    "-Wno-invalid-offsetof".to_string(),
    format!("-I{}", root.display()),
    format!("-I{}", out.display()),
  ];
  args.extend(cflags.iter().cloned());
  if simdutf {
    // binding.cc includes "third_party/simdutf/simdutf.h"
    let shim = out.join("third_party/simdutf");
    fs::create_dir_all(&shim).unwrap();
    fs::write(shim.join("simdutf.h"), "#include <simdutf.h>\n").unwrap();
    args.push("-DRUSTY_V8_ENABLE_SIMDUTF".to_string());
  }

  let protocol = generate_protocol(&out);

  let mut sources = vec![
    root.join("src/binding.cc"),
    root.join("src/crdtp_binding.cc"),
    root.join("src/deno_inspector/string_util.cc"),
  ];
  sources.extend(protocol);
  let objects = compile(&sources, &args, &out);

  let library = out.join("librusty_v8.a");
  let _ = fs::remove_file(&library);
  run(Command::new(var("AR", "ar")).arg("crs").arg(&library).args(&objects));
  println!("cargo:rustc-link-search=native={}", out.display());
  println!("cargo:rustc-link-lib=static=rusty_v8");

  for flag in pkg_config(
    "--libs",
    &["v8_crdtp", "v8", "v8_libbase", "v8_libplatform"],
  ) {
    if let Some(dir) = flag.strip_prefix("-L") {
      println!("cargo:rustc-link-search=native={dir}");
    } else if let Some(lib) = flag.strip_prefix("-l") {
      println!("cargo:rustc-link-lib=dylib={lib}");
    } else {
      println!("cargo:rustc-link-arg={flag}");
    }
  }
  println!("cargo:rustc-link-lib=dylib=c++");
  if simdutf {
    println!("cargo:rustc-link-lib=dylib=simdutf");
  }

  build_binding(&root, &out, &cflags);
}

/// Generates the sources of the protocol of src/deno_inspector with the
/// generator that lang/v8 installs, like V8's own build does.
fn generate_protocol(out: &Path) -> Vec<PathBuf> {
  let generator = var(
    "V8_INSPECTOR_PROTOCOL",
    &format!(
      "{}/share/v8/inspector_protocol",
      pkg_config_variable("v8_internal", "prefix")
    ),
  );
  let generator = Path::new(&generator);
  let source = Path::new("src/deno_inspector");
  let base = out.join("src/deno_inspector");
  fs::create_dir_all(&base).unwrap();
  let python = var("PYTHON", "python3");

  let json = base.join("node_protocol.json");
  run(
    Command::new(&python)
      .arg(generator.join("convert_protocol_to_json.py"))
      .arg(source.join("node_protocol.pdl"))
      .arg(&json),
  );

  // The protocol of V8 is imported from the one that lang/v8 installs
  let config = fs::read_to_string(source.join("inspector_protocol_config.json"))
    .unwrap()
    .replace(
      "../../v8/include/js_protocol.pdl",
      &format!("{}/js_protocol.pdl", pkg_config_variable("v8_internal", "includedir")),
    );
  let config_path = base.join("inspector_protocol_config.json");
  fs::write(&config_path, config).unwrap();

  run(
    Command::new(&python)
      .arg(generator.join("code_generator.py"))
      .arg("--jinja_dir")
      .arg(out)
      .arg("--output_base")
      .arg(&base)
      .arg("--config")
      .arg(&config_path)
      .arg("--config_value")
      .arg(format!("protocol.path={}", json.display()))
      // as included by V8's own sources, from lang/v8's internal headers
      .arg("--config_value")
      .arg("crdtp.dir=v8/third_party/inspector_protocol/crdtp")
      .arg("--inspector_protocol_dir")
      .arg(generator),
  );

  ["Protocol", "IO", "Network", "NodeRuntime", "NodeTracing", "NodeWorker", "Target"]
    .iter()
    .map(|name| base.join(format!("protocol/{name}.cpp")))
    .collect()
}

fn pkg_config_variable(module: &str, name: &str) -> String {
  let suffix = var("V8_PC_SUFFIX", "_uncapped");
  let output = Command::new(var("PKG_CONFIG", "pkg-config"))
    .arg(format!("--variable={name}"))
    .arg(format!("{module}{suffix}"))
    .output()
    .expect("could not run pkg-config");
  assert!(output.status.success(), "pkg-config {module}: no {name}");
  String::from_utf8(output.stdout).unwrap().trim().to_string()
}

/// Compiles the sources, NUM_JOBS at a time, and returns the object files.
fn compile(sources: &[PathBuf], args: &[String], out: &Path) -> Vec<PathBuf> {
  let jobs: usize = var("NUM_JOBS", "1").parse().unwrap_or(1).max(1);
  let objects = sources
    .iter()
    .enumerate()
    .map(|(i, s)| {
      out.join(format!("{i}-{}.o", s.file_stem().unwrap().to_string_lossy()))
    })
    .collect::<Vec<_>>();
  let mut children = Vec::new();
  for (source, object) in sources.iter().zip(&objects) {
    if children.len() >= jobs {
      wait(children.remove(0));
    }
    let mut command = Command::new(var("CXX", "c++"));
    command.args(args).arg("-c").arg(source).arg("-o").arg(object);
    children.push((
      format!("{command:?}"),
      command.spawn().expect("could not run the C++ compiler"),
    ));
  }
  children.into_iter().for_each(wait);
  objects
}

fn wait((command, mut child): (String, std::process::Child)) {
  let status = child.wait().unwrap();
  assert!(status.success(), "{command} failed: {status}");
}

fn build_binding(root: &Path, out: &Path, cflags: &[String]) {
  let mut clang_args = vec![
    "-x".to_string(),
    "c++".to_string(),
    "-std=c++20".to_string(),
    format!("-I{}", root.display()),
    // libc++ now defines std::aligned_union with a recursive variadic union
    // that bindgen can't lay out ("Not an item" panic). Nothing we bind uses
    // it, so skip that header by defining its include guard.
    "-D_LIBCPP___TYPE_TRAITS_ALIGNED_UNION_H".to_string(),
  ];
  // Only the public API: V8's defines and include directories
  clang_args.extend(cflags.iter().filter(|f| !f.contains("v8-internal")).cloned());
  if let Ok(libclang) = env::var("LIBCLANG_PATH") {
    // builtin headers (stddef.h, etc) of the same Clang
    let clang = Path::new(&libclang).parent().unwrap().join("bin/clang");
    if let Ok(output) = Command::new(clang).arg("-print-resource-dir").output()
    {
      let dir = String::from_utf8(output.stdout).unwrap();
      clang_args.push(format!("-isystem{}/include", dir.trim()));
    }
  }

  let bindings = bindgen::Builder::default()
    .header("src/binding.hpp")
    .parse_callbacks(Box::new(bindgen::CargoCallbacks::new()))
    .clang_args(clang_args)
    .generate_cstr(true)
    .rustified_enum(".*UseCounterFeature")
    .rustified_enum(".*ModuleImportPhase")
    .rustified_enum(".*Intercepted")
    .bitfield_enum(".*GCType")
    .bitfield_enum(".*GCCallbackFlags")
    .allowlist_item("v8__.*")
    .allowlist_item("cppgc__.*")
    .allowlist_item("RustObj")
    .allowlist_item("memory_span_t")
    .allowlist_item("const_memory_span_t")
    .allowlist_item("ExternalConstOneByteStringResource")
    .blocklist_item("cppgc.*Visitor")
    .blocklist_item("RustObj.*Trace")
    .generate()
    .expect("Unable to generate bindings");

  let path = out.join("src_binding.rs");
  bindings.write_to_file(&path).expect("Couldn't write bindings!");
  println!("cargo:rustc-env=RUSTY_V8_SRC_BINDING_PATH={}", path.display());
}
