import java.util.Properties

/**
 * Supabase's address and public (anon) key: the same git-ignored
 * Config/Secrets.xcconfig the iPhone app reads, or versely.supabaseUrl /
 * versely.supabaseAnonKey in android/local.properties. Without them the build
 * still runs, and the Account screen says sync isn't set up.
 */
fun cloudSetting(xcconfigKey: String, propertyKey: String): String {
    val local = Properties().apply {
        rootProject.file("local.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
    }
    // A value pasted from the xcconfig keeps its $(SLASH) and quotes: undo both.
    local.getProperty(propertyKey)?.trim()?.replace("\$(SLASH)", "/")?.trim('"')?.takeIf { it.isNotEmpty() }?.let { return it }
    val secrets = rootProject.file("../Config/Secrets.xcconfig").takeIf { it.exists() } ?: return ""
    val line = secrets.readLines().map { it.trim() }.firstOrNull { it.startsWith("$xcconfigKey ") || it.startsWith("$xcconfigKey=") }
        ?: return ""
    val value = line.substringAfter('=').trim().replace("\$(SLASH)", "/")
    return if (value.startsWith("YOUR-") || value.contains("YOUR-PROJECT")) "" else value
}

/** A setting from android/local.properties (git-ignored), or "". */
fun localSetting(key: String): String {
    val local = Properties().apply {
        rootProject.file("local.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
    }
    return local.getProperty(key)?.trim().orEmpty()
}

/**
 * The version people see: the iPhone app's MARKETING_VERSION (project.yml),
 * so both stores show the same number, unless versely.versionName says otherwise.
 */
fun marketingVersion(): String {
    localSetting("versely.versionName").takeIf { it.isNotEmpty() }?.let { return it }
    val line = rootProject.file("../project.yml").takeIf { it.exists() }?.readLines()
        ?.firstOrNull { it.trim().startsWith("MARKETING_VERSION:") } ?: return "1.0"
    return line.substringAfter(':').trim().trim('"')
}

/**
 * The build number Play counts: the date and hour (yyMMddHH, 26120114), so
 * every upload is higher than the last, like the iPhone's date/time builds.
 * VERSELY_VERSION_CODE (Scripts/android_release.sh) or versely.versionCode
 * sets it; debug builds keep 1.
 */
fun buildNumber(): Int {
    System.getenv("VERSELY_VERSION_CODE")?.toIntOrNull()?.let { return it }
    localSetting("versely.versionCode").toIntOrNull()?.let { return it }
    return 1
}

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

android {
    namespace = "com.genesis.app"
    compileSdk = libs.versions.compileSdk.get().toInt()
    compileSdkMinor = libs.versions.compileSdkMinor.get().toInt()

    defaultConfig {
        // Proposed in the plan, waiting for the owner's yes: Android ids
        // can't start a part with a digit, so the iOS id can't be reused.
        // It can never change after the first Play upload.
        applicationId = "com.seventwenty8studio.versely"
        minSdk = libs.versions.minSdk.get().toInt()
        targetSdk = libs.versions.targetSdk.get().toInt()
        versionCode = buildNumber()
        versionName = marketingVersion()
        buildConfigField("String", "SUPABASE_URL", "\"${cloudSetting("SUPABASE_URL", "versely.supabaseUrl")}\"")
        buildConfigField("String", "SUPABASE_ANON_KEY", "\"${cloudSetting("SUPABASE_ANON_KEY", "versely.supabaseAnonKey")}\"")
        // Crash reports go to the same Sentry project as the iPhone app's (none without a DSN).
        buildConfigField("String", "SENTRY_DSN", "\"${cloudSetting("SENTRY_DSN", "versely.sentryDsn")}\"")
        // Push (Firebase Cloud Messaging): off until the Firebase project exists (android/PLAY_SETUP.md).
        buildConfigField("String", "FIREBASE_APP_ID", "\"${cloudSetting("FIREBASE_APP_ID", "versely.firebaseAppId")}\"")
        buildConfigField("String", "FIREBASE_API_KEY", "\"${cloudSetting("FIREBASE_API_KEY", "versely.firebaseApiKey")}\"")
        buildConfigField("String", "FIREBASE_PROJECT_ID", "\"${cloudSetting("FIREBASE_PROJECT_ID", "versely.firebaseProjectId")}\"")
        // Explore's Map (Google Maps SDK): versely.mapsApiKey in local.properties
        // (android/PLAY_SETUP.md › Maps). Without it the Map shows the journeys as a list.
        val mapsKey = localSetting("versely.mapsApiKey")
        manifestPlaceholders["mapsApiKey"] = mapsKey
        buildConfigField("Boolean", "HAS_MAPS_KEY", mapsKey.isNotEmpty().toString())
        buildConfigField("String", "FIREBASE_SENDER_ID", "\"${cloudSetting("FIREBASE_SENDER_ID", "versely.firebaseSenderId")}\"")
    }

    // The Play upload key (android/PLAY_SETUP.md › Upload key), from local.properties:
    // versely.uploadKeystore (path), versely.uploadKeystorePassword,
    // versely.uploadKeyAlias, versely.uploadKeyPassword. Without them the
    // release build is unsigned (fine for checking it builds).
    val uploadKeystore = localSetting("versely.uploadKeystore")
    if (uploadKeystore.isNotEmpty()) {
        signingConfigs {
            create("upload") {
                storeFile = file(uploadKeystore)
                storePassword = localSetting("versely.uploadKeystorePassword")
                keyAlias = localSetting("versely.uploadKeyAlias")
                keyPassword = localSetting("versely.uploadKeyPassword")
            }
        }
    }

    buildTypes {
        release {
            if (uploadKeystore.isNotEmpty()) signingConfig = signingConfigs.getByName("upload")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
    sourceSets {
        // Ambient sounds: the same loops as iOS (Genesis/Resources/Ambient), never copied.
        getByName("main").assets.directories.add("../../Genesis/Resources/Ambient")
        // The page-turn sound's five levels (page-turn-1…5.caf), shared with iOS.
        getByName("main").assets.directories.add("../../Genesis/Resources/Sounds")
    }
    androidResources {
        // Screens in English, Spanish and Brazilian Portuguese, as on iOS.
        localeFilters += listOf("en", "es", "pt-rBR")
    }
}

dependencies {
    implementation(project(":core:domain"))
    implementation(project(":core:bible"))
    implementation(project(":core:design"))
    implementation(project(":core:data"))
    implementation(project(":core:cloud"))
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.play.review.ktx)
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.glance.appwidget)
    implementation(libs.media3.session)
    implementation(libs.media3.exoplayer)
    implementation(libs.sentry.android)
    implementation(libs.play.services.auth)
    implementation(libs.firebase.messaging)
    implementation(libs.play.billing)
    implementation(libs.maps.compose)
    implementation(libs.kotlinx.coroutines.play.services)
    testImplementation(libs.kotlin.test)
    testImplementation(libs.junit)
}
