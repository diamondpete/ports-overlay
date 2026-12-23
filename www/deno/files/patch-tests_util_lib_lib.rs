--- tests/util/lib/lib.rs	2026-12-23 19:30:00 UTC
+++ tests/util/lib/lib.rs
@@ -261,7 +261,13 @@ pub fn std_file_url() -> String {
 
 pub fn target_dir() -> PathRef {
   let current_exe = std::env::current_exe().unwrap();
-  let target_dir = current_exe.parent().unwrap().parent().unwrap();
+  let exe_dir = current_exe.parent().unwrap();
+  let target_dir = exe_dir
+    .ancestors()
+    .find(|dir| dir.ends_with("deps") || dir.ends_with("build"))
+    .unwrap_or(exe_dir)
+    .parent()
+    .unwrap();
   PathRef::new(target_dir)
 }
 
@@ -299,6 +305,8 @@ pub fn platform_dir_name() -> &'static s
     "mac"
   } else if cfg!(target_os = "windows") {
     "win"
+  } else if cfg!(target_os = "freebsd") {
+    "freebsd64"
   } else {
     unreachable!()
   }
@@ -783,4 +791,5 @@ pub fn collect_and_filter_tests(
   if let Some(filter) = file_test_runner::collection::parse_cli_arg_filter() {
     main_category.filter_children(&filter);
   }
+  main_category.skip_children_from_env();
 }
