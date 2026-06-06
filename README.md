# Doc Scanner — professional Flutter document scanner

CamScanner/Adobe-Scan-class scanner: real-time edge detection, perspective
correction, scan filters (B&W / grayscale / magic colour), multi-page PDF
export. Clean architecture · Bloc · OpenCV (with a turnkey ML Kit alternative).

## Run it

```bash
# 1. Generate native host projects (adds android/ ios/, leaves lib/ alone).
flutter create --org com.yourcompany --project-name doc_scanner .

# 2. Install deps.
flutter pub get

# 3. Apply platform config (permissions, minSdk, Podfile).
#    → see docs/PLATFORM_SETUP.md

# 4. Run on a physical device (camera streaming needs real hardware).
flutter run
```

> No `build_runner` step required — the Hive store uses JSON-as-string, not
> generated TypeAdapters.

## Quality gates

Run these as **separate** commands (Windows PowerShell 5.1 does **not** support
`&&` chaining — that's a parser error, not a code problem):

```text
dart format .          # run FIRST — normalizes formatting (CI checks this)
flutter pub get        # resolve dependencies (creates pubspec.lock)
flutter analyze        # static analysis (analysis_options.yaml = flutter_lints +)
flutter test --coverage
```

PowerShell stop-on-failure one-liner (optional):

```powershell
dart format .; if ($?) { flutter pub get }; if ($?) { flutter analyze }; if ($?) { flutter test }
```

CI ([.github/workflows/ci.yml](.github/workflows/ci.yml)) runs format → analyze →
test on every push/PR. The test suite covers the pure logic (corner ordering,
integral-image thresholding, model JSON round-trips), the `ScannerBloc` state
machine (auto-crop, capture, export, reorder) via `bloc_test` + `mocktail`, and a
`CameraOverlay` widget test.

> Heads-up: this codebase was authored without a local Flutter toolchain, so the
> first `flutter analyze` may surface lints to clean up and `dart format .` will
> reflow files. Both are expected one-time normalizations.

## Where things are

- **Full technical write-up (all 7 sections + the math):** [docs/SPEC.md](docs/SPEC.md)
- **Android/iOS config:** [docs/PLATFORM_SETUP.md](docs/PLATFORM_SETUP.md)
- **The hard parts:**
  - Live edge overlay painter → [edge_overlay_painter.dart](lib/features/scanner/presentation/widgets/edge_overlay_painter.dart)
  - Warp + isolate enhancement pipeline → [image_processing_datasource.dart](lib/features/scanner/data/datasources/image_processing_datasource.dart)
  - OpenCV detection → [edge_detection_datasource.dart](lib/features/scanner/data/datasources/edge_detection_datasource.dart)
  - Throttled frame-stream Bloc → [scanner_bloc.dart](lib/features/scanner/presentation/bloc/scanner_bloc.dart)

## Architecture in one breath
`presentation` (Bloc + pages + widgets) → `domain` (pure entities + use cases +
abstract repo) ← `data` (OpenCV / `image` / `pdf` / Hive datasources + repo impl).
Dependencies point inward; `domain` knows nothing about Flutter or any plugin.
Errors travel as `Either<Failure, T>`, converted from exceptions at the single
repository boundary.

## Swapping the detector (build vs buy)
`google_mlkit_document_scanner` (turnkey, Android, fastest to ship) and the
custom OpenCV pipeline (full control, cross-platform, white-label) both sit
behind `EdgeDetectionDataSource` — change one line in
[injection_container.dart](lib/injection_container.dart) to switch.
```
