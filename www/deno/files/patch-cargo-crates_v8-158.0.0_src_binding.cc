--- cargo-crates/v8-158.0.0/src/binding.cc.orig	2026-12-23 15:16:48 UTC
+++ cargo-crates/v8-158.0.0/src/binding.cc
@@ -1745,13 +1745,13 @@
 }
 
 void v8__ObjectTemplate__SetIndexedPropertyHandler(
-    const v8::ObjectTemplate& self, v8::IndexedPropertyGetterCallbackV2 getter,
+    const v8::ObjectTemplate& self, v8::IndexedPropertyGetterCallback getter,
     v8::IndexedPropertySetterCallback setter,
-    v8::IndexedPropertyQueryCallbackV2 query,
-    v8::IndexedPropertyDeleterCallbackV2 deleter,
+    v8::IndexedPropertyQueryCallback query,
+    v8::IndexedPropertyDeleterCallback deleter,
     v8::IndexedPropertyEnumeratorCallback enumerator,
     v8::IndexedPropertyDefinerCallback definer,
-    v8::IndexedPropertyDescriptorCallbackV2 descriptor,
+    v8::IndexedPropertyDescriptorCallback descriptor,
     const v8::Value* data_or_null, v8::PropertyHandlerFlags flags) {
   ptr_to_local(&self)->SetHandler(v8::IndexedPropertyHandlerConfiguration(
       getter, setter, query, deleter, enumerator, definer, descriptor,
@@ -2966,14 +2966,14 @@
   return {
       self.GetIsolate(),
       *reinterpret_cast<void**>(&rv),
-      local_to_ptr(self.Data()),
+      local_to_ptr(self.DataV2().As<v8::Value>()),
       self.Length(),
   };
 }
 
 const v8::Value* v8__FunctionCallbackInfo__Data(
     const v8::FunctionCallbackInfo<v8::Value>& self) {
-  return local_to_ptr(self.Data());
+  return local_to_ptr(self.DataV2().As<v8::Value>());
 }
 
 const v8::Value* v8__FunctionCallbackInfo__NewTarget(
@@ -3014,7 +3014,7 @@
 
 const v8::Value* v8__PropertyCallbackInfo__Data(
     const v8::PropertyCallbackInfo<v8::Value>& self) {
-  return local_to_ptr(self.Data());
+  return local_to_ptr(self.DataV2().As<v8::Value>());
 }
 
 const v8::Object* v8__PropertyCallbackInfo__Holder(
