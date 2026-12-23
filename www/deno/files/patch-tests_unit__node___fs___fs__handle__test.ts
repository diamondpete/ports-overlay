--- tests/unit_node/_fs/_fs_handle_test.ts	2026-12-09 19:47:22 UTC
+++ tests/unit_node/_fs/_fs_handle_test.ts
@@ -315,17 +315,17 @@ Deno.test({
   async fn() {
     const fileHandle = await fs.open(testData);
 
-    const nobodyUid = 65534;
-    const nobodyGid = 65534;
+    const daemonUid = 1;
+    const daemonGid = 1;
 
     await assertRejects(
-      async () => await fileHandle.chown(nobodyUid, nobodyGid),
+      async () => await fileHandle.chown(daemonUid, daemonGid),
       Deno.errors.PermissionDenied,
       "Operation not permitted",
     );
 
-    const realUid = Deno.uid() || 1000;
-    const realGid = Deno.gid() || 1000;
+    const realUid = Deno.uid() ?? 1000;
+    const realGid = Deno.gid() ?? 1000;
 
     await fileHandle.chown(realUid, realGid);
 
