# Keep Flutter engine and plugin entrypoints
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep localsendup native classes (MethodChannel, QuickTile, OnlineAccount)
-keep class org.localsend.localsend_app.** { *; }

# Keep foreground task service referenced by AndroidManifest
-keep class com.pravera.flutter_foreground_task.** { *; }

# Preserve annotations and generic signatures for JSON/reflection
-keepattributes *Annotation*,Signature,EnclosingMethod,InnerClasses

# Flutter references Play Core deferred components optionally
-dontwarn com.google.android.play.core.**
