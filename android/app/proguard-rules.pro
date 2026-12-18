# Release shrinking. Flutter's own rules are added by the Flutter Gradle
# plugin. These extra lines keep the pieces a shrinker must not remove.

# Flutter embedding and plugins (method channels, engine hooks).
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class io.flutter.embedding.engine.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# This app's Android platform channels (called from Dart by name).
-keep class com.isujaykumar.isekaidrop.** { *; }

# TLS stacks some plugins pull in. Dart's own TLS lives in the engine.
-keep class org.conscrypt.** { *; }
-keep class org.bouncycastle.** { *; }
-keep class javax.net.ssl.** { *; }
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn javax.net.ssl.**
-dontwarn com.google.android.play.core.**
