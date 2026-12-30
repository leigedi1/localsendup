# Keep Flutter engine and plugin entrypoints
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep component and JNI entry points; allow R8 to optimize internal account code.
-keep class !org.localsend.localsend_app.OnlineAccount*,!org.localsend.localsend_app.OnlineHttpException,!org.localsend.localsend_app.BuildConfig,org.localsend.localsend_app.** { *; }

# Keep foreground task service referenced by AndroidManifest
-keep class com.pravera.flutter_foreground_task.** { *; }

# Keep FileProvider for in-app APK updates
-keep class androidx.core.content.FileProvider { *; }

# Preserve annotations and generic signatures for JSON/reflection
-keepattributes *Annotation*,Signature,EnclosingMethod,InnerClasses

# Flutter references Play Core deferred components optionally
-dontwarn com.google.android.play.core.**
