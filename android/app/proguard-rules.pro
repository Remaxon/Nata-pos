# =============================================================================
# ProGuard / R8 Rules — NATA POS (Android Release Minify & Shrink)
# =============================================================================

# Flutter Wrapper & Engine
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# SQLite3 / Drift JNI
-keep class org.sqlite.** { *; }
-dontwarn org.sqlite.**

# MLKit Barcode Scanning & CameraX (mobile_scanner)
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_barcode.** { *; }
-keep class androidx.camera.** { *; }
-dontwarn com.google.mlkit.**
-dontwarn com.google.android.gms.**

# Bluetooth Thermal Printer plugin
-keep class app.mylekha.client.print_bluetooth_thermal.** { *; }
-keep class com.example.print_bluetooth_thermal.** { *; }
-dontwarn android.bluetooth.**

# File Picker & Share Plus & Path Provider
-keep class com.mr.flutter.plugin.filepicker.** { *; }
-keep class dev.fluttercommunity.plus.share.** { *; }
-keep class io.flutter.plugins.pathprovider.** { *; }

# Keep Kotlin Metadata & Annotations
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod
-keep class kotlin.Metadata { *; }
-dontwarn java.lang.invoke.**
