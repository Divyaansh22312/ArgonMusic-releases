# Flutter and plugins
-keep class io.flutter.** { *; }
-dontwarn io.flutter.**
-keep class io.flutter.plugins.** { *; }

# ArgonMusic application classes
-keep class com.argonmusic.** { *; }

# Flutter plugins used in GeneratedPluginRegistrant
-keep class com.mr.flutter.plugin.filepicker.** { *; }
-keep class com.mediadevkit.fvp.** { *; }
-keep class eu.simonbinder.sqlite3_flutter_libs.** { *; }
-dontwarn com.mr.flutter.plugin.filepicker.**
-dontwarn com.mediadevkit.fvp.**
-dontwarn eu.simonbinder.sqlite3_flutter_libs.**

# JNI native methods (flutter_rust_bridge and rust_core)
-keepclasseswithmembernames class * {
    native <methods>;
}

# SQLite and native drivers
-keep class org.sqlite.** { *; }
-dontwarn org.sqlite.**

# Keep ServiceLoader metadata implementations for Kotlin Coroutines
-keepnames class kotlinx.coroutines.internal.MainDispatcherFactory
-keepnames class kotlinx.coroutines.CoroutineExceptionHandler
-keepclassmembers class * implements kotlinx.coroutines.internal.MainDispatcherFactory { *; }
-keepclassmembers class * implements kotlinx.coroutines.CoroutineExceptionHandler { *; }

# Official Discord Social SDK (JNI + Android RPC service bindings)
-keep class com.discord.** { *; }
-dontwarn com.discord.**
-keep class org.webrtc.** { *; }
-dontwarn org.webrtc.**

# Suppress warnings
-dontwarn com.google.android.play.core.**
-dontwarn javax.annotation.**
-dontwarn org.codehaus.mojo.animal_sniffer.**
