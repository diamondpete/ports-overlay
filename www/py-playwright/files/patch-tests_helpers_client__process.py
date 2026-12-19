The client process runs with -I and an environment of its own, which drop
PYTHONPATH, so it imports the installed playwright instead of the staged
one. Pass PYTHONPATH through and use -P, which still keeps tests/helpers off
sys.path.

--- tests/helpers/client_process.py.orig	2026-12-18 00:00:00 UTC
+++ tests/helpers/client_process.py
@@ -85,10 +85,14 @@ class ClientProcess:
             "exitOnFile": str(exit_on_file) if exit_on_file else None,
             "startStopAndRunHttp": start_stop_and_run_http,
         }
-        # -I: the script's directory (tests/helpers) must not shadow any module.
+        # -P: the script's directory (tests/helpers) must not shadow any module.
         self._process = ChildProcess(
-            [sys.executable, "-I", str(_IMPL_SCRIPT), json.dumps(options)],
-            env={"DEBUG": "pw:browser", "TMPDIR": str(temp_dir)},
+            [sys.executable, "-P", "-s", str(_IMPL_SCRIPT), json.dumps(options)],
+            env={
+                "DEBUG": "pw:browser",
+                "TMPDIR": str(temp_dir),
+                "PYTHONPATH": os.environ.get("PYTHONPATH", ""),
+            },
         )
         if not start_stop_and_run_http:
             # Upstream waits until the page of `url` is open in the browser.
