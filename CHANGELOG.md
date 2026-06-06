# Changelog

All notable changes are documented here. Format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow
[SemVer](https://semver.org/).

## [Unreleased]

### Added
- Real-time OpenCV edge detection, perspective warp, and the filter pipeline
  (grayscale, B&W adaptive-threshold, magic colour) — heavy work in isolates.
- Tap-to-focus / tap-to-expose with an animated reticle; **long-press AE/AF lock**.
- **Auto-capture** that re-detects on the full-res still and skips the edit
  screen when the crop is confident (hands-free scanning), with a re-arm guard
  against duplicate captures of the same page.
- Per-filter carousel thumbnails (isolate-generated once per capture, cached).
- Tap-to-**re-edit** a page from the review screen; **Retake** on the edit screen.
- Multi-page PDF export with an optional **searchable (OCR)** invisible text
  layer via ML Kit text recognition.
- Hive-backed document gallery; scoped-storage-safe share-sheet export.
- **Test suite** (unit + bloc + widget), `analysis_options.yaml`, **GitHub
  Actions CI**, and an `AppLogger` logging seam.

### Changed
- `pubspec.lock` is now committed (reproducible application builds).

### Removed
- Dead code: `PageFilterChanged` (superseded by `PageReEdited`), `SyncUseCase`,
  `ImageUtils.luminance`, `FilePathResolver.newTempPath`.

### Verified
- Builds clean on **Flutter 3.44.1 / Dart 3.12.1**: `flutter analyze` → no issues,
  `flutter test` → 24/24 passing, `dart format` gate clean. The OpenCV, ML Kit,
  and pdf bindings all compile (API signatures confirmed correct).

### Known limitations
- **Runtime** behaviour of the camera, OpenCV pipeline, ML Kit, and searchable-PDF
  coordinate alignment still needs **on-device QA** (static analysis ≠ runtime).
- `opencv_dart` `cv.*` symbols are version-sensitive (newer releases:
  `dartcv4` / `opencv_core`).
- OCR text is filtered to Helvetica-safe glyphs — bundle a Unicode TTF for full
  non-Latin search coverage.
- Not yet implemented: settings screen, localization (l10n), full accessibility
  pass on the gesture-based camera controls; `onReorder` migration to
  `onReorderItem` (TODO in review_page).
