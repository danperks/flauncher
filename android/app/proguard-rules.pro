## Flutter wrapper
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.**  { *; }
-keep class io.flutter.util.**  { *; }
-keep class io.flutter.view.**  { *; }
-keep class io.flutter.**  { *; }
-keep class io.flutter.plugins.**  { *; }
-dontwarn io.flutter.embedding.**
-dontwarn com.google.android.play.core.splitcompat.SplitCompatApplication

## FLauncher native classes (receivers, MediaSession, RTSP player, MethodChannels)
-keep class me.efesser.flauncher.** { *; }

## AndroidX Media3 / ExoPlayer RTSP
-keep class androidx.media3.** { *; }