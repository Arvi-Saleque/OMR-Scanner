import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    // Firebase (Analytics + Crashlytics). Only applied when google-services.json
    // is present (CI writes it from the GOOGLE_SERVICES_JSON secret), so builds
    // without Firebase still work.
    id("com.google.gms.google-services") apply false
    id("com.google.firebase.crashlytics") apply false
}

// Secrets never live in this repo. CI passes them as environment variables
// (GitHub Actions secrets, see .github/workflows/build-apk.yml); on a
// developer's own computer they can go in android/key.properties, which is
// git-ignored:
//
//   storeFile=C:/keys/omr-upload.jks
//   storePassword=...
//   keyAlias=upload
//   keyPassword=...
//   metaAppId=...
//   metaClientToken=...
val localSecrets = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

fun secret(env: String, prop: String): String =
    System.getenv(env)?.trim()?.takeIf { it.isNotEmpty() } ?: localSecrets.getProperty(prop)?.trim().orEmpty()

val uploadStoreFile = secret("UPLOAD_KEYSTORE_PATH", "storeFile")
val hasUploadKey = uploadStoreFile.isNotEmpty() && file(uploadStoreFile).exists()

// Meta (Facebook) SDK for app events and install attribution. Off when the
// app ID or client token is missing: the SDK then stays asleep and the Dart
// side sends nothing (it is told by --dart-define=META_ENABLED).
val metaAppId = secret("META_APP_ID", "metaAppId")
val metaClientToken = secret("META_CLIENT_TOKEN", "metaClientToken")
val metaEnabled = metaAppId.isNotEmpty() && metaClientToken.isNotEmpty()

val hasFirebase = file("google-services.json").exists()
if (hasFirebase) {
    apply(plugin = "com.google.gms.google-services")
    apply(plugin = "com.google.firebase.crashlytics")
}

android {
    namespace = "com.omrscanner.omr_scanner"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        resValues = true
    }

    defaultConfig {
        // Play Store package name. It can never change once the app is on Play.
        applicationId = "com.omrscanner.omr_scanner"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // CI sets both from the GitHub Actions run number (--build-number /
        // --build-name), so every build has a higher versionCode than the last.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        resValue("string", "facebook_app_id", metaAppId)
        resValue("string", "facebook_client_token", metaClientToken)
        manifestPlaceholders["metaEnabled"] = metaEnabled.toString()
    }

    // Release builds (APK and the Play AAB) are signed with the upload key.
    // Google Play then re-signs the app with its own app signing key (Play
    // App Signing), so the upload key can be reset if it is ever lost.
    signingConfigs {
        if (hasUploadKey) {
            create("upload") {
                storeFile = file(uploadStoreFile)
                storePassword = secret("UPLOAD_KEYSTORE_PASSWORD", "storePassword")
                keyAlias = secret("UPLOAD_KEY_ALIAS", "keyAlias")
                keyPassword = secret("UPLOAD_KEY_PASSWORD", "keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Without the upload key (a fork's pull request, a computer with
            // no key.properties) release builds fall back to the debug key so
            // they still build; CI refuses to make the Play AAB that way.
            signingConfig = signingConfigs.getByName(if (hasUploadKey) "upload" else "debug")
            // Native debug symbols inside the AAB, so Play Console can show
            // readable native crash stacks.
            ndk {
                debugSymbolLevel = "SYMBOL_TABLE"
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
