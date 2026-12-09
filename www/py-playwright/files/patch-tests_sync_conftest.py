The driver's node is a symlink to the system node, so resolving a path through
it leaves the driver. Find the trace viewer next to cli.js instead.

--- tests/sync/conftest.py.orig	2026-12-06 00:00:00 UTC
+++ tests/sync/conftest.py
@@ -276,7 +276,7 @@ def show_trace_viewer(browser: Browser) -> Generator[C
         trace_path: Path,
     ) -> Generator[TraceViewerPage, None, None]:
         trace_viewer_path = (
-            Path(compute_driver_executable()[0]) / "../package/lib/vite/traceViewer"
+            Path(compute_driver_executable()[1]).parent / "lib/vite/traceViewer"
         ).resolve()

         server = HTTPServer()
