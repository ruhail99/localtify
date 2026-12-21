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

-keepattributes *Annotation*,EnclosingMethod,InnerClasses,Signature
