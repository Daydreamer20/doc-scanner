plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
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

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")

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
