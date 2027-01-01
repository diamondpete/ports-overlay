--- sipbuild/project.py.orig	2026-12-18 13:53:42 UTC
+++ sipbuild/project.py
@@ -6,7 +6,8 @@
 import collections
 import locale
 import os
-import packaging
+import packaging.specifiers
+import packaging.version
 import shutil
 import subprocess
 import sys
@@ -452,8 +453,9 @@ class Project(AbstractProject, Configurable):
         """ Return a sequence of command line arguments to invoke sip-distinfo.
         """
 
+        flavor = '{}-{}.{}'.format(sip_distinfo, self.py_major_version, self.py_minor_version)
         args = [
-            sip_distinfo,
+            flavor,
 
             '--inventory',
             inventory,
