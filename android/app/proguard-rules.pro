## Flutter wrapper
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.**  { *; }
-keep class io.flutter.util.**  { *; }
-keep class io.flutter.view.**  { *; }
-keep class io.flutter.**  { *; }
-keep class io.flutter.plugins.**  { *; }

## Audio Service
-keep class com.ryanheise.audioservice.** { *; }
-keep class com.google.android.exoplayer2.** { *; }

## Just Audio
-keep class com.ryanheise.just_audio.** { *; }

## Prevent obfuscation of native methods
-keepclasseswithmembernames class * {
    native <methods>;
}
