# Professional Flutter Document Scanner — Technical Specification

A CamScanner/Adobe-Scan-class scanner built on Flutter 3.x (stable, null-safe),
clean architecture, Bloc, and an OpenCV pipeline (with a turnkey ML Kit
alternative). This document is the guide; the code referenced in each section
already exists under `lib/`.

---

## 1. Project Architecture

Three layers + core utilities. **Every source file already exists** — paths
below are clickable in the repo.

```
lib/
├── core/
│   ├── constants/   app_constants.dart · app_theme.dart
│   ├── errors/      failures.dart · exceptions.dart
│   ├── usecases/    usecase.dart            (UseCase<Type,Params>, NoParams)
│   └── utils/       image_utils.dart (integral image) · file_path_resolver.dart
├── features/scanner/
│   ├── data/
│   │   ├── datasources/  camera_frame_converter · edge_detection (OpenCV) ·
│   │   │                 image_processing (warp + enhance) · pdf · local_storage ·
│   │   │                 mlkit_scanner (turnkey)
│   │   ├── models/       quadrilateral_model · document_page_model · scanned_document_model
│   │   └── repositories/ scanner_repository_impl.dart   (the boundary)
│   ├── domain/
│   │   ├── entities/     quadrilateral · document_page · scanned_document
│   │   ├── repositories/ scanner_repository.dart  (abstract)
│   │   └── usecases/     detect_edges · warp_perspective · enhance_image · export_pdf
│   └── presentation/
│       ├── bloc/         scanner_bloc · scanner_event · scanner_state
│       ├── pages/        camera_page · edit_page · review_page · gallery_page
│       └── widgets/      edge_overlay_painter · corner_handles · camera_overlay · filter_preview
├── injection_container.dart   (get_it)
└── main.dart
```

### The dependency rule

Dependencies point **inward**. `domain/` is the centre and imports nothing from
Flutter, `camera`, `opencv_dart`, `pdf`, or Hive — its corner type is a custom
`PointD`, **not** `dart:ui.Offset`, precisely so the rule holds (see
[quadrilateral.dart](lib/features/scanner/domain/entities/quadrilateral.dart)).
`data/` and `presentation/` depend on `domain/`; `domain/` depends on neither.
You could delete Flutter and the domain layer would still compile.

### How `Either<Failure, T>` propagates errors

`dartz`'s `Either` makes an error a **value**, not a thrown control-flow jump:

- **Data sources** throw low-level `Exception`s (`EdgeDetectionException`, …).
- **`ScannerRepositoryImpl` is the one boundary** that `try/catch`es those and
  returns `Left(Failure)` / `Right(value)`
  ([scanner_repository_impl.dart](lib/features/scanner/data/repositories/scanner_repository_impl.dart)).
  Above this line nothing throws.
- **Use cases** pass the `Either` straight through.
- **The Bloc** `fold`s it: `Left` → `ScannerStatus.failure` + a `Failure`
  message; `Right` → the next pipeline state. The UI pattern-matches on the
  status, never on a raw exception.

This is what keeps a corrupt JPEG or a degenerate homography from ever crashing
the app — it becomes a red snackbar instead.

---

## 2. Core Feature Set

### Camera integration — [camera_page.dart](lib/features/scanner/presentation/pages/camera_page.dart)
- `CameraController(camera, ResolutionPreset.max, enableAudio:false,
  imageFormatGroup: Android ? yuv420 : bgra8888)`.
- `lockCaptureOrientation(portraitUp)` so the frame→preview rotation is constant.
- `WidgetsBindingObserver`: on `inactive`/`paused` we stop the stream and dispose
  the controller; on `resumed` we re-init — the canonical leak-free lifecycle.
- Focus/exposure: **implemented** — tap anywhere on the preview to set
  `setExposurePoint` + `setFocusPoint` (normalized 0..1, capability-guarded) with
  an animated reticle; `onTapUp` so control taps never trigger a stray focus.
  **Long-press = AE/AF lock** (`ExposureMode.locked` + `FocusMode.locked`, solid
  reticle + "AE/AF LOCK" badge, haptic); a later short tap releases it back to
  auto. Flash via `setFlashMode(torch/off)`.

### Real-time edge detection
Two approaches, both behind the same `EdgeDetectionDataSource` interface so the
repository doesn't care which is installed:

**(a) OpenCV** — [edge_detection_datasource.dart](lib/features/scanner/data/datasources/edge_detection_datasource.dart):
1. Stream frames (`startImageStream`), convert `CameraImage`→luma
   ([camera_frame_converter.dart](lib/features/scanner/data/datasources/camera_frame_converter.dart)).
   On Android the **Y-plane of YUV420 _is_ the grayscale image**, so we skip a
   full colour conversion every frame; on iOS we collapse BGRA→Rec.601 luma.
2. Down-scale to ~480 px (keeps sync OpenCV at a few ms).
3. `GaussianBlur` → `Canny(50,150)` → `dilate` (reconnects glare-broken borders).
4. `findContours(RETR_EXTERNAL)` → for each, `approxPolyDP(ε=0.02·perimeter)`;
   keep the **largest convex 4-point** polygon above
   `minQuadAreaRatio`.
5. Scale corners back to full-frame space, then order them.

**(b) Turnkey native** — [mlkit_scanner_datasource.dart](lib/features/scanner/data/datasources/mlkit_scanner_datasource.dart):
`google_mlkit_document_scanner` runs the entire capture→crop→enhance flow
natively and returns JPEG paths. Fastest to ship; Android-only; not white-label.

**Corner ordering** — [quadrilateral.dart](lib/features/scanner/domain/entities/quadrilateral.dart),
`Quadrilateral.fromUnordered`:
- `sum = x + y` → **top-left = min(sum)**, **bottom-right = max(sum)**.
- `diff = y − x` → **top-right = min(diff)** (small y, large x),
  **bottom-left = max(diff)** (large y, small x).

Robust to any winding/rotation, no trig.

### Perspective correction (the homography) — [image_processing_datasource.dart](lib/features/scanner/data/datasources/image_processing_datasource.dart) `warp()`
Solve the 3×3 homography **H** with `getPerspectiveTransform(src, dst)`, then
`warpPerspective`. Destination size (`Quadrilateral.destinationSize`):

```
maxWidth  = max( ‖BR − BL‖ , ‖TR − TL‖ )   // longer horizontal edge
maxHeight = max( ‖TR − BR‖ , ‖TL − BL‖ )   // longer vertical edge
dst = (0,0) , (maxW-1, 0) , (maxW-1, maxH-1) , (0, maxH-1)
```

Taking the **max of opposing edges** preserves the largest real-world extent, so
the camera's foreshortening never shrinks the output. We run OpenCV's *async*
warp (native worker thread) — the `Mat` handles never cross a Dart isolate
boundary, which is exactly why a Dart isolate would be the *wrong* tool here.

### Image cropping (manual override) — [corner_handles.dart](lib/features/scanner/presentation/widgets/corner_handles.dart)
Frozen still + four draggable pucks in fixed TL/TR/BR/BL slots (we deliberately
do **not** re-order mid-drag, so a handle keeps its identity). A `RawMagnifier`
loupe floats above the finger. On confirm the warp recomputes from the edited
corners.

### Automatic enhancement — [image_processing_datasource.dart](lib/features/scanner/data/datasources/image_processing_datasource.dart) `_enhanceWorker()`
Filter pipeline, all pure-Dart `image` package so it runs in an isolate:
- **original** — passthrough.
- **grayscale** — `img.grayscale`.
- **black & white** — adaptive threshold (below).
- **magic colour** — `adjustColor(contrast 1.30, brightness 1.05, saturation
  1.12)` + a 3×3 sharpen convolution. (True CLAHE lives in OpenCV's
  `createCLAHE` if you want the stronger local-contrast version.)

**Adaptive threshold vs global Otsu** (`_adaptiveThreshold`):
Otsu picks **one** threshold from the whole-image histogram — fast, perfect under
flat even lighting. But a phone photo almost always has a brightness gradient (a
hand shadow, a side lamp); one global cut then crushes the dark corner to black
or blows the bright corner to white. **Adaptive** thresholding compares each
pixel to the mean of its **own neighbourhood**, so the gradient cancels and text
stays crisp edge-to-edge. We make the per-pixel local mean free with an
**integral image** (summed-area table) — O(N) regardless of window size
([image_utils.dart](lib/core/utils/image_utils.dart)).
Rule of thumb: **Otsu** for controlled scans/flatbeds; **adaptive** for the wild.

---

## 3. Dependency Management
See [pubspec.yaml](pubspec.yaml) — every line carries a one-line justification.
Highlights: `camera`, `image`, `opencv_dart` (CV), `google_mlkit_document_scanner`
(turnkey), `pdf`+`printing` (export/share), `path_provider`+`hive` (storage),
`flutter_bloc`+`bloc_concurrency`+`stream_transform` (state + frame throttling),
`dartz` (Either), `get_it` (DI), `google_mlkit_text_recognition` (OCR for
searchable PDFs).

**Build vs buy:** ship `google_mlkit_document_scanner` for the fastest
production result; keep the OpenCV path for full UI/filter/brand control
(white-label). They're interchangeable behind `EdgeDetectionDataSource`.

**Platform constraints** (full details in
[PLATFORM_SETUP.md](docs/PLATFORM_SETUP.md)): Android `minSdkVersion 21+`
(ML Kit doc scanner needs **21**, and Play-delivered models); iOS `Podfile`
`platform :ios, '13.0'` + `NSCameraUsageDescription`. `opencv_dart` was renamed
to `dartcv4`/`opencv_core` in later releases — same `cv.*` API if you need to
swap.

---

## 4. State Management
**Bloc** ([scanner_bloc.dart](lib/features/scanner/presentation/bloc/scanner_bloc.dart)),
because the workflow is a chain of discrete async stages and Bloc's explicit
event→state log makes that pipeline observable and testable.

States (a `ScannerStatus` enum on one immutable `copyWith` state — the named
states from the brief map onto it):
`initial → cameraReady (EdgesDetected = cameraReady + non-null quad) → capturing
→ processing → documentReady → exporting → failure`.

Two performance rules, both enforced in code:
- **CV off the UI thread.** Pure-Dart enhancement runs in `Isolate.run`
  (`_enhanceWorker`); native OpenCV runs on its own worker thread. The Bloc
  `await`s a `Future`; it never blocks.
- **Throttle + drop the camera stream.** `_throttleDroppable` =
  `stream_transform`'s `throttle` (cap to ~6 FPS) **then** `bloc_concurrency`'s
  `droppable` (discard frames arriving while a detection is in flight, so the
  overlay can't lag behind reality). Stability for auto-capture is tracked in a
  bloc field, not state, so it doesn't spam rebuilds.

---

## 5. Data Persistence
- **Page images** → high-res JPEG (q=92) in the app documents dir
  ([local_storage_datasource.dart](lib/features/scanner/data/datasources/local_storage_datasource.dart),
  paths from [file_path_resolver.dart](lib/core/utils/file_path_resolver.dart)).
- **Multi-page PDF** → `pdf` package, one A4 page per image, BoxFit.contain
  ([pdf_datasource.dart](lib/features/scanner/data/datasources/pdf_datasource.dart)).
- **Searchable PDF (OCR)** → opt-in toggle on export. Each page is run through
  ML Kit text recognition ([ocr_datasource.dart](lib/features/scanner/data/datasources/ocr_datasource.dart)),
  and `buildSearchablePdf` lays an **invisible, selectable text layer** under the
  page image: each recognized word becomes a transparent `pw.Text` in a
  `FittedBox` sized to its OCR box (image-px → PDF-pt via the same contain-fit),
  placed *beneath* the opaque image so it's searchable/copyable without relying
  on colour-alpha. Resilient: a page that fails OCR just loses its text layer,
  and a font/overlay error falls back to a plain PDF so export never fails.
  Non-Latin glyphs are filtered (built-in Helvetica) — swap in a Unicode TTF
  (`PdfGoogleFonts.notoSansRegular`) for full coverage.
- **Gallery metadata** → Hive box of `<id, json>` (title, page paths, timestamps,
  tags) — JSON-as-string so there's **no `build_runner` codegen** for this small
  schema. Swap to Isar if you need queries/full-text.
- **Scoped storage (Android 11+)**: we only ever write app-private dirs (no
  `WRITE_EXTERNAL_STORAGE`/`MANAGE_EXTERNAL_STORAGE`). User-facing export goes
  through the **share sheet** (`Printing.sharePdf`) — never a public directory.

---

## 6. UI/UX Design
- **Live overlay** — animated quad via
  [edge_overlay_painter.dart](lib/features/scanner/presentation/widgets/edge_overlay_painter.dart):
  translucent fill + bright border + corner pucks, turning green when locked.
- **Camera chrome** —
  [camera_overlay.dart](lib/features/scanner/presentation/widgets/camera_overlay.dart):
  capture ring, flash, AUTO toggle, page-count chip, and a "Point / Align / Hold
  steady ✓" coach mark. Capture fires `HapticFeedback.mediumImpact`.
- **Edit screen** — draggable corners + magnifier loupe + horizontal filter
  carousel showing **real per-filter previews**: on entry the bloc fires
  `ThumbnailsRequested`, which generates all four looks once from a single 220px
  downscale in an isolate (`generateThumbnails`), caches them in the temp dir,
  and streams them into the carousel (raw still shown as the instant fallback)
  ([edit_page.dart](lib/features/scanner/presentation/pages/edit_page.dart)).
- **Multi-page review** —
  [review_page.dart](lib/features/scanner/presentation/pages/review_page.dart):
  `ReorderableListView` with **explicit drag handles** (`buildDefaultDragHandles:
  false` + `ReorderableDragStartListener`) so **tapping a page re-opens the
  editor** seeded from it (`EditPage(pageToEdit:)` → `PageReEdited`: re-warp from
  the original capture, re-filter, replace in place preserving id/order) while
  the handle still reorders. One-tap PDF export → share sheet.
- Auto-capture (hands-free, end-to-end): when AUTO is on and the quad holds
  still for `autoCaptureStableFrames`, the shutter fires; the bloc then
  **re-detects on the full-res still** (`detectEdgesInFile`, OpenCV
  `imread`→contours) and, if the crop is confident (area ≥ `autoCropMinAreaRatio`),
  **skips the edit screen entirely** — warps, enhances (magic colour) and appends
  the page, staying live. It **re-arms only when the document leaves the frame**,
  so a stack scans one-shot-per-page with zero taps. Low-confidence crops (or any
  manual capture) still open the editor, seeded with the detected corners.
  The capture coroutine awaits the bloc's decision via `bloc.stream.firstWhere`
  (terminal status), so there's no dual-listener race.
- Edit screen also offers a **Retake** button (discard the still, reshoot).

---

## 7. Code Snippets (where the hard parts live)
All five are real files, not excerpts:

| Hard part | File |
|---|---|
| Live quad `CustomPainter` (image→preview coords, rotation, mirror, cover-fit) | [edge_overlay_painter.dart](lib/features/scanner/presentation/widgets/edge_overlay_painter.dart) |
| Enhancement pipeline (grayscale + adaptive threshold + contrast) in an isolate | [image_processing_datasource.dart](lib/features/scanner/data/datasources/image_processing_datasource.dart) |
| Perspective-warp use case wrapping OpenCV | same file, `warp()` + [warp_perspective.dart](lib/features/scanner/domain/usecases/warp_perspective.dart) |
| Multi-page PDF assembly | [pdf_datasource.dart](lib/features/scanner/data/datasources/pdf_datasource.dart) |
| Frame-stream throttle + edge-detection bloc event | [scanner_bloc.dart](lib/features/scanner/presentation/bloc/scanner_bloc.dart) + [scanner_event.dart](lib/features/scanner/presentation/bloc/scanner_event.dart) |

Each carries inline comments explaining the non-obvious bits: the per-corner
coordinate transform, the isolate boundary (only sendable primitives cross it),
the YUV/BGRA format split, and the throttle-then-drop ordering.
