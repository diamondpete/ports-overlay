--- tests/util/lib/lib.rs	2026-12-09 19:50:41 UTC
+++ tests/util/lib/lib.rs
@@ -774,4 +774,5 @@ pub fn collect_and_filter_tests(
   if let Some(filter) = file_test_runner::collection::parse_cli_arg_filter() {
     main_category.filter_children(&filter);
   }
+  main_category.skip_children_from_env();
 }
