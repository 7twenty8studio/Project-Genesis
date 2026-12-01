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
