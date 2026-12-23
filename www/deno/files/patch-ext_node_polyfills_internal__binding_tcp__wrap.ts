--- ext/node/polyfills/internal_binding/tcp_wrap.ts	2026-12-22 11:51:15 UTC
+++ ext/node/polyfills/internal_binding/tcp_wrap.ts
@@ -70,7 +70,7 @@ class TCPConnectWrap extends AsyncWrap {
 enum constants {
   SOCKET = socketType.SOCKET,
   SERVER = socketType.SERVER,
-  UV_TCP_IPV6ONLY,
+  UV_TCP_IPV6ONLY = 1,
   UV_TCP_REUSEPORT = 4,
 }
 
