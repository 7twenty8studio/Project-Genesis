# kotlinx.serialization: keep the generated serializers of every @Serializable
# type (bibleBooks.json, the server's rows, saved settings, shared fixtures).
-keepclassmembers class com.genesis.** {
    *** Companion;
    kotlinx.serialization.KSerializer serializer(...);
}
-keep,includedescriptorclasses class com.genesis.**$$serializer { *; }
-keepattributes *Annotation*, InnerClasses, Signature
# Annotations Play libraries name but never ship (R8's missing_rules.txt).
-dontwarn com.google.android.gms.common.annotation.NoNullnessRewrite
# WorkManager (pulled in by Glance) opens its Room database by reflection
# ("<name>_Impl" with a no-argument constructor) and builds workers from their
# class names; R8 removed both in release builds, so the app crashed at launch.
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
# Glance starts a widget's ActionCallback from its class name.
-keep class * implements androidx.glance.appwidget.action.ActionCallback { <init>(); }
