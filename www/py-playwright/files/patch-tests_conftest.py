FreeBSD runs the browsers as Linux does: give it the platform of Linux, so the
tests that only run on Linux run on FreeBSD too.

--- tests/conftest.py.orig	2026-12-06 00:00:00 UTC
+++ tests/conftest.py
@@ -336,7 +336,7 @@
 @pytest.fixture(scope="session")
 def platform() -> str:
     """Like Node.js process.platform: "linux", "darwin" or "win32"."""
-    return "linux" if sys.platform.startswith("linux") else sys.platform
+    return "linux" if sys.platform.startswith(("linux", "freebsd")) else sys.platform
 
 
 @pytest.fixture(scope="session")
