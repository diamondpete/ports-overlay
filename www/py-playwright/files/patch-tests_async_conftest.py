The driver's node is a symlink to the system node, so resolving a path through
it leaves the driver. Find the trace viewer next to cli.js instead.

--- tests/async/conftest.py.orig	2026-12-06 00:00:00 UTC
+++ tests/async/conftest.py
@@ -244,7 +244,7 @@ def show_trace_viewer(browser: Browser) -> Callable[[
         trace_path: Path,
     ) -> AsyncGenerator[TraceViewerPage, None]:
         trace_viewer_path = (
-            Path(compute_driver_executable()[0]) / "../package/lib/vite/traceViewer"
+            Path(compute_driver_executable()[1]).parent / "lib/vite/traceViewer"
         ).resolve()

         server = HTTPServer()
