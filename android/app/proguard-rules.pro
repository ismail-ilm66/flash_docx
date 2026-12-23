# v1.4 B1-3: no blanket keeps for Google Play services, Firebase, Ads or
# ML Kit. Their AARs ship their own R8 rules; keeping all of them held the
# Play Console DEX scores under 20 %.

# Keep Flutter plugin registrant
-keep class io.flutter.plugins.** { *; }

# Our Kotlin, called from Dart by method channel.
-keep class com.swtnoa.flashdox.** { *; }

# google_mlkit_text_recognition references every script's options class, but
# only the Latin model is bundled. Tell R8 the others are intentionally absent.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# Update 2, U2-01: PdfBox-Android. Its encodings and CMaps are loaded by
# name; everything else may be shrunk. Its optional JPEG 2000 / JBIG2
# decoders aren't bundled.
-keep class com.tom_roush.pdfbox.pdmodel.font.encoding.** { *; }
-keep class com.tom_roush.fontbox.cmap.** { *; }
-keepclassmembers class com.tom_roush.** { <init>(...); }
-dontwarn com.gemalto.jp2.**
-dontwarn com.tom_roush.pdfbox.filter.**
-dontwarn org.bouncycastle.**

# Line numbers for crash reports (mapping.txt goes up with the bundle).
-keepattributes SourceFile,LineNumberTable,*Annotation*,Signature,InnerClasses,EnclosingMethod
-renamesourcefileattribute SourceFile
