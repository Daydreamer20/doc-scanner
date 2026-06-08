import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Load the committed DEV signing config (android/key.properties). Keeping ONE
// fixed key means every CI build is signed identically, so a new APK installs as
// an update over the previous one instead of failing with a signature mismatch.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.docscanner.doc_scanner"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.docscanner.doc_scanner"
        // Pinned to 24: opencv_dart's prebuilt native libraries require API 24,
        // and ML Kit + camera need >= 21. If a future plugin demands higher, the
        // Gradle manifest-merger error will name the exact minimum.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String?
                keyPassword = keystoreProperties["keyPassword"] as String?
                storeFile = (keystoreProperties["storeFile"] as String?)?.let { file(it) }
                storePassword = keystoreProperties["storePassword"] as String?
            }
        }
    }

    buildTypes {
        release {
            // Sign release with the committed DEV key (above) when present, so
            // every build shares one signature and installs as an update. Falls
            // back to the debug key if key.properties is missing.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }

            // R8 disabled: google_mlkit_text_recognition references optional
            // Chinese/Devanagari/Japanese/Korean recognizer classes we don't
            // bundle (Latin only), so R8 fails with "missing class". Disabling
            // minify yields a larger but fully-working APK. For a production,
            // size-optimized build, set isMinifyEnabled = true and add to
            // android/app/proguard-rules.pro:
            //   -dontwarn com.google.mlkit.vision.text.**
            //   -keep class com.google.mlkit.** { *; }
            isMinifyEnabled = false
            isShrinkResources = false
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
