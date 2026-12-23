--- runtime/ops/worker_host.rs	2026-12-10 23:44:26 UTC
+++ runtime/ops/worker_host.rs
@@ -977,12 +977,104 @@ fn get_thread_cpu_usage_by_handle(handle: u64) -> (f64
   (user_us, system_us)
 }
 
-#[cfg(not(any(target_os = "macos", target_os = "linux", windows)))]
+#[cfg(target_os = "freebsd")]
 fn capture_current_thread_handle() -> u64 {
+  let mut tid: libc::c_long = 0;
+  // SAFETY: thr_self stores the id of the calling thread.
+  unsafe { libc::thr_self(&mut tid) };
+  tid as u64
+}
+
+// The times of every thread of the process are in the kinfo_proc entries
+// that sysctl(kern.proc.pid) returns with KERN_PROC_INC_THREAD. libc has no
+// definition of the structure, only the fields used are read, at the offsets
+// of <sys/user.h> (sizeof is checked against ki_structsize).
+#[cfg(target_os = "freebsd")]
+fn get_thread_cpu_usage_by_handle(handle: u64) -> (f64, f64) {
+  const KINFO_PROC_SIZE: usize = 1088;
+  const KI_TID: usize = 600;
+  const KI_RUSAGE: usize = 608;
+  // struct rusage starts with ru_utime and ru_stime, both struct timeval
+  const RU_STIME: usize = 16;
+
+  let mut mib = [
+    libc::CTL_KERN,
+    libc::KERN_PROC,
+    libc::KERN_PROC_PID | libc::KERN_PROC_INC_THREAD,
+    // SAFETY: getpid has no preconditions.
+    unsafe { libc::getpid() },
+  ];
+  let mut len = 0usize;
+  // SAFETY: asks for the size of the data only.
+  if unsafe {
+    libc::sysctl(
+      mib.as_mut_ptr(),
+      mib.len() as _,
+      std::ptr::null_mut(),
+      &mut len,
+      std::ptr::null_mut(),
+      0,
+    )
+  } != 0
+  {
+    return (0.0, 0.0);
+  }
+  // threads may be created in between
+  len += len / 4 + KINFO_PROC_SIZE * 4;
+  let mut buf = vec![0u8; len];
+  // SAFETY: buf has len bytes.
+  if unsafe {
+    libc::sysctl(
+      mib.as_mut_ptr(),
+      mib.len() as _,
+      buf.as_mut_ptr().cast(),
+      &mut len,
+      std::ptr::null_mut(),
+      0,
+    )
+  } != 0
+  {
+    return (0.0, 0.0);
+  }
+
+  let read_i64 = |entry: &[u8], offset: usize| {
+    i64::from_ne_bytes(entry[offset..offset + 8].try_into().unwrap())
+  };
+  let micros = |entry: &[u8], offset: usize| {
+    read_i64(entry, offset) as f64 * 1e6 + read_i64(entry, offset + 8) as f64
+  };
+  for entry in buf[..len].chunks_exact(KINFO_PROC_SIZE) {
+    let structsize = i32::from_ne_bytes(entry[0..4].try_into().unwrap());
+    if structsize as usize != KINFO_PROC_SIZE {
+      break;
+    }
+    let tid = i32::from_ne_bytes(entry[KI_TID..KI_TID + 4].try_into().unwrap());
+    if tid as u64 == handle {
+      return (
+        micros(entry, KI_RUSAGE),
+        micros(entry, KI_RUSAGE + RU_STIME),
+      );
+    }
+  }
+  (0.0, 0.0)
+}
+
+#[cfg(not(any(
+  target_os = "freebsd",
+  target_os = "macos",
+  target_os = "linux",
+  windows
+)))]
+fn capture_current_thread_handle() -> u64 {
   0
 }
 
-#[cfg(not(any(target_os = "macos", target_os = "linux", windows)))]
+#[cfg(not(any(
+  target_os = "freebsd",
+  target_os = "macos",
+  target_os = "linux",
+  windows
+)))]
 fn get_thread_cpu_usage_by_handle(_handle: u64) -> (f64, f64) {
   (0.0, 0.0)
 }
