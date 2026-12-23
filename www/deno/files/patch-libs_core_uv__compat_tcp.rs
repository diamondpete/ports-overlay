--- libs/core/uv_compat/tcp.rs	2026-07-05 06:35:36 UTC
+++ libs/core/uv_compat/tcp.rs
@@ -530,6 +530,7 @@ pub unsafe fn uv_tcp_open_listener(tcp:
   }
 }
 
+const UV_TCP_IPV6ONLY: u32 = 1;
 const UV_TCP_REUSEPORT: u32 = 4;
 
 /// ### Safety
@@ -603,6 +604,22 @@ pub unsafe fn uv_tcp_bind(
       }
     };
 
+    #[cfg(unix)]
+    if sa.is_ipv6() {
+      use std::os::unix::io::AsRawFd;
+      let on = c_int::from(flags & UV_TCP_IPV6ONLY != 0);
+      if libc::setsockopt(
+        socket.as_raw_fd(),
+        libc::IPPROTO_IPV6,
+        libc::IPV6_V6ONLY,
+        &on as *const c_int as *const c_void,
+        std::mem::size_of::<c_int>() as libc::socklen_t,
+      ) != 0
+      {
+        return io_error_to_uv(&std::io::Error::last_os_error());
+      }
+    }
+
     // Match libuv: on Unix, set SO_REUSEADDR before bind so TIME_WAIT
     // sockets don't block rebinding.
     #[cfg(unix)]
@@ -922,26 +939,26 @@ unsafe fn apply_keepalive_fd(
     // Linux/Android use TCP_KEEPIDLE; the BSDs/macOS use TCP_KEEPALIVE.
     // Both take the idle time in seconds. On any other platform we leave
     // SO_KEEPALIVE on with the system default idle time (still correct).
-    #[cfg(any(target_os = "linux", target_os = "android"))]
-    let idle_opt: Option<c_int> = Some(libc::TCP_KEEPIDLE);
     #[cfg(any(
-      target_os = "macos",
-      target_os = "ios",
+      target_os = "linux",
+      target_os = "android",
       target_os = "freebsd",
       target_os = "netbsd",
       target_os = "openbsd",
       target_os = "dragonfly"
     ))]
+    let idle_opt: Option<c_int> = Some(libc::TCP_KEEPIDLE);
+    #[cfg(any(target_os = "macos", target_os = "ios"))]
     let idle_opt: Option<c_int> = Some(libc::TCP_KEEPALIVE);
     #[cfg(not(any(
       target_os = "linux",
       target_os = "android",
-      target_os = "macos",
-      target_os = "ios",
       target_os = "freebsd",
       target_os = "netbsd",
       target_os = "openbsd",
-      target_os = "dragonfly"
+      target_os = "dragonfly",
+      target_os = "macos",
+      target_os = "ios"
     )))]
     let idle_opt: Option<c_int> = None;
 
