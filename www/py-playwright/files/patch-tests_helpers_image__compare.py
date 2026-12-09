pixelmatch 0.4.0 dropped pixelmatch.contrib.PIL.from_PIL_to_raw_data. The
images are already RGBA, so their bytes are the flat [R, G, B, A, ...] list
it returned.

--- tests/helpers/image_compare.py.orig	2026-12-06 00:00:00 UTC
+++ tests/helpers/image_compare.py
@@ -37,7 +37,6 @@ from typing import List, Optional, Sequence, Tuple, cast

 from PIL import Image
 from pixelmatch import pixelmatch
-from pixelmatch.contrib.PIL import from_PIL_to_raw_data

 _tests_dir = Path(__file__).parent.parent

@@ -528,8 +527,8 @@ def assert_to_match_golden(
     )
     width, height = golden_image.size
     count = pixelmatch(
-        from_PIL_to_raw_data(golden_image),
-        from_PIL_to_raw_data(actual_image),
+        list(golden_image.tobytes()),
+        list(actual_image.tobytes()),
         width,
         height,
         threshold=0.2,
