# ML Kit
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.** { *; }
# Keep Flutter plugin registrant
-keep class io.flutter.plugins.** { *; }

# google_mlkit_text_recognition references every script's options class, but
# only the Latin model is bundled. Tell R8 the others are intentionally absent.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# Update 2, U2-01: PdfBox-Android. Its fonts and glyph lists are loaded by
# name, and its optional JPEG 2000 / JBIG2 decoders aren't bundled.
-keep class com.tom_roush.pdfbox.** { *; }
-keep class com.tom_roush.fontbox.** { *; }
-keep class com.tom_roush.harmony.** { *; }
-dontwarn com.gemalto.jp2.**
-dontwarn com.tom_roush.pdfbox.filter.**
-dontwarn org.bouncycastle.**
