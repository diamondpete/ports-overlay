--- setup/commands.py.orig	2026-12-04 03:49:29 UTC
+++ setup/commands.py
@@ -36,7 +36,6 @@
     'manual',
     'mathjax',
     'osx',
-    'piper_voices',
     'pot',
     'publish',
     'publish_betas',
@@ -96,10 +95,6 @@
 
 hyphenation = Hyphenation()
 
-from setup.piper import PiperVoices
-
-piper_voices = PiperVoices()
-
 from setup.kokoro import KokoroVoices
 
 kokoro_voices = KokoroVoices()
