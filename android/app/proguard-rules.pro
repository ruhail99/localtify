# Keep youtubedl-android, ffmpeg wrapper, and Jackson reflection models used for yt-dlp JSON output.
-keep class com.yausername.** { *; }
-dontwarn com.yausername.**

-keep class com.fasterxml.jackson.** { *; }
-dontwarn com.fasterxml.jackson.**

# Keep Apache Commons Compress & IO: ExtraFieldUtils.register() instantiates ZipExtraField
# implementations (AsiExtraField, X5455_ExtendedTimestamp, X7875_NewUnix, Zip64*, etc.)
# via reflection; R8 otherwise strips their constructors and throws ExceptionInInitializerError.
-keep class org.apache.commons.compress.** { *; }
-dontwarn org.apache.commons.compress.**

-keep class org.apache.commons.io.** { *; }
-dontwarn org.apache.commons.io.**

# Keep audio_service, just_audio, Media3, and legacy MediaSession/MediaCompat classes & enums
# so R8 full mode cannot strip or disrupt notification controls, callbacks, or bindings.
-keep class com.ryanheise.audioservice.** { *; }
-dontwarn com.ryanheise.audioservice.**

-keep class com.ryanheise.just_audio.** { *; }
-dontwarn com.ryanheise.just_audio.**

-keep class androidx.media.** { *; }
-keep interface androidx.media.** { *; }
-dontwarn androidx.media.**

-keep class androidx.media3.** { *; }
-keep interface androidx.media3.** { *; }
-dontwarn androidx.media3.**

-keep class android.support.v4.media.** { *; }
-dontwarn android.support.v4.media.**

-keepclassmembers enum * {
    public static **[] values();
    public static ** valueOf(java.lang.String);
}

-keepattributes *Annotation*,EnclosingMethod,InnerClasses,Signature
