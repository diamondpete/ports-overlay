--- libs/core/examples/snapshot/tests/output.rs	2026-12-23 19:30:00 UTC
+++ libs/core/examples/snapshot/tests/output.rs
@@ -24,16 +24,5 @@ fn check_output() -> Result<(), Box<dyn
 /// However, we want to keep this example simple, so we're not going to create separate main.rs & lib.rs, or
 /// add injectable outputs. We'll just run the binary and then capture its output.
 fn capture_output() -> Result<Output, std::io::Error> {
-  Command::new("cargo")
-    .args([
-      "run",
-      "--release", // CI runs in --release mode, so re-use its cache.
-      "--quiet",   // only capture the command's output.
-      // deno_core's default enables no JS engine backend (the deno_v8 facade
-      // requires exactly one of `v8`/`quickjs`); this nested build is a fresh
-      // cargo invocation that wouldn't otherwise inherit one, so pick v8.
-      "--features",
-      "deno_core/v8",
-    ])
-    .output()
+  Command::new(env!("CARGO_BIN_EXE_build-your-own-js-snapshot")).output()
 }
