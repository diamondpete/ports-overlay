One kqueue event for a directory may stand for several new files, but only
one of them was reported and the others were lost until the next change.
Report all of them.

--- cargo-crates/notify-8.2.2/src/kqueue.rs	2006-07-24 01:21:28 UTC
+++ cargo-crates/notify-8.2.2/src/kqueue.rs
@@ -173,16 +173,27 @@ impl EventLoop {
                         // a write to a directory means that a new file was created in it, let's
                         // figure out which file this was
                         kqueue::Vnode::Write if path.is_dir() => {
-                            // find which file is new in the directory by comparing it with our
-                            // list of known watches
+                            // find which files are new in the directory by comparing it with our
+                            // list of known watches: a single event may stand for several files.
+                            // Without a recursive watch, the files that were there before are not
+                            // known either, so only report one.
+                            let limit = match self.watches.get(&path) {
+                                Some(true) => usize::MAX,
+                                _ => 1,
+                            };
                             std::fs::read_dir(&path)
                                 .map(|dir| {
                                     dir.filter_map(std::result::Result::ok)
                                         .map(|f| f.path())
-                                        .find(|f| !self.watches.contains_key(f))
+                                        .filter(|f| {
+                                            !self.watches.contains_key(f)
+                                                && !add_watches.contains(f)
+                                        })
+                                        .take(limit)
+                                        .collect::<Vec<_>>()
                                 })
-                                .map(|file| {
-                                    if let Some(file) = file {
+                                .map(|files| {
+                                    let mut created = files.into_iter().map(|file| {
                                         // watch this new file
                                         add_watches.push(file.clone());
 
@@ -194,12 +205,17 @@ impl EventLoop {
                                             CreateKind::Other
                                         }))
                                         .add_path(file)
-                                    } else {
+                                    });
+                                    let last = created.next_back().unwrap_or_else(|| {
                                         Event::new(EventKind::Modify(ModifyKind::Data(
                                             DataChange::Any,
                                         )))
                                         .add_path(path)
+                                    });
+                                    for event in created {
+                                        self.event_handler.handle_event(Ok(event));
                                     }
+                                    last
                                 })
                                 .map_err(Into::into)
                         }
