# Flutter Engine & Plugins
-keep class io.flutter.** { *; }
-dontwarn io.flutter.**

# ConNotes App & Native Wakelock / Channels
-keep class com.connotes.** { *; }

# JNI / NDK / Dart FFI Native Methods
-keepclasseswithmembernames class * {
    native <methods>;
}

# Kotlin Coroutines & Metadata
-keep class kotlin.Metadata { *; }
-dontwarn kotlinx.coroutines.**

# PDF / Native Libraries (pdfrx)
-keep class jp.espresso3389.pdfrx.** { *; }
-dontwarn jp.espresso3389.pdfrx.**
