# Platform Setup (Android & iOS)

This repo ships the Dart source (`lib/`) + `pubspec.yaml`. Generate the native
host projects once, then apply the platform config below.

```bash
# From the project root — adds android/ ios/ without touching lib/.
flutter create --org com.yourcompany --project-name doc_scanner .
flutter pub get
```

---

## Android

### `android/app/build.gradle`
```gradle
android {
    compileSdkVersion 34
    defaultConfig {
        minSdkVersion 21      // REQUIRED: camera streaming + ML Kit doc scanner
        targetSdkVersion 34
    }
}
```

### `android/app/src/main/AndroidManifest.xml`
```xml
<uses-permission android:name="android.permission.CAMERA" />
<!-- No WRITE_EXTERNAL_STORAGE: we stay in scoped storage and share via the sheet. -->

<application ...>
    <!-- Lets Play deliver the ML Kit models on demand (comma-separated):
         docscanner = native scanner, ocr = text recognition for searchable PDFs. -->
    <meta-data
        android:name="com.google.mlkit.vision.DEPENDENCIES"
        android:value="docscanner,ocr" />
</application>
```

### Notes
- `opencv_dart`/`dartcv4` ships prebuilt native libs — first build is slow and
  the APK grows ~20–40 MB per ABI. Enable ABI splits or `abiFilters` to trim.
- If you use **only** the ML Kit path, you can drop `opencv_dart` entirely.

---

## iOS

### `ios/Podfile`
```ruby
platform :ios, '15.5'   # recent ML Kit (text recognition) requires 15.5+;
#                          camera + opencv_dart are happy at 13.0, so this is the
#                          binding constraint. Pin lower only if you drop OCR.
```

### `ios/Runner/Info.plist`
```xml
<key>NSCameraUsageDescription</key>
<string>We use the camera to scan your documents.</string>
<key>NSPhotoLibraryUsageDescription</key>
<string>Import existing photos to scan.</string>
<key>NSPhotoLibraryAddUsageDescription</key>
<string>Save exported PDFs and images.</string>
```

### Notes
- ML Kit's **document scanner is Android-only**. On iOS wire the same repository
  method to Apple's VisionKit `VNDocumentCameraViewController` via a platform
  channel for an equivalent turnkey flow — or just use the OpenCV path, which is
  cross-platform.
- ML Kit **text recognition** (searchable-PDF OCR) works on **both** platforms;
  it's what forces the iOS 15.5 minimum above and adds some app size.
- Run `cd ios && pod install` after `flutter pub get` if pods don't auto-resolve.

---

## Permissions at runtime
Handled in-app by `permission_handler`
([camera_page.dart](../lib/features/scanner/presentation/pages/camera_page.dart)):
`Permission.camera.request()` before initializing the controller, with an
`openAppSettings()` fallback if permanently denied.
