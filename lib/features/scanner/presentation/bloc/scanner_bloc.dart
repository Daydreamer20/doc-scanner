import 'dart:async';
import 'dart:typed_data';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:stream_transform/stream_transform.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/utils/image_utils.dart';
import '../../domain/entities/document_page.dart';
import '../../domain/entities/export_options.dart';
import '../../domain/entities/quadrilateral.dart';
import '../../domain/entities/scanned_document.dart';
import '../../domain/repositories/scanner_repository.dart';
import '../../domain/usecases/detect_edges.dart';
import '../../domain/usecases/detect_edges_in_file.dart';
import '../../domain/usecases/enhance_image.dart';
import '../../domain/usecases/export_images.dart';
import '../../domain/usecases/export_pdf.dart';
import '../../domain/usecases/export_word.dart';
import '../../domain/usecases/generate_thumbnails.dart';
import '../../domain/usecases/warp_perspective.dart';

part 'scanner_event.dart';
part 'scanner_state.dart';

/// Throttle (cap the rate) THEN droppable (ignore new events while one is being
/// processed). The order matters:
///   • throttle  → at most one frame per [AppConstants.frameThrottle] window,
///                  so we target ~6 FPS instead of the camera's 30.
///   • droppable → if detection for the previous frame is still running, drop
///                  the incoming frame rather than queueing it; a backlog would
///                  make the overlay lag further and further behind reality.
EventTransformer<E> _throttleDroppable<E>(Duration duration) {
  return (events, mapper) =>
      droppable<E>().call(events.throttle(duration), mapper);
}

class ScannerBloc extends Bloc<ScannerEvent, ScannerState> {
  ScannerBloc({
    required DetectEdges detectEdges,
    required DetectEdgesInFile detectEdgesInFile,
    required WarpPerspective warpPerspective,
    required EnhanceImage enhanceImage,
    required ExportPdf exportPdf,
    required ExportImages exportImages,
    required ExportWord exportWord,
    required GenerateThumbnails generateThumbnails,
    required ScannerRepository repository,
    Uuid? uuid,
  })  : _detectEdges = detectEdges,
        _detectEdgesInFile = detectEdgesInFile,
        _warpPerspective = warpPerspective,
        _enhanceImage = enhanceImage,
        _exportPdf = exportPdf,
        _exportImages = exportImages,
        _exportWord = exportWord,
        _generateThumbnails = generateThumbnails,
        _repository = repository,
        _uuid = uuid ?? const Uuid(),
        super(const ScannerState()) {
    on<ScannerStarted>(_onStarted);
    on<CameraFrameReceived>(
      _onFrame,
      transformer: _throttleDroppable(AppConstants.frameThrottle),
    );
    on<AutoCaptureToggled>(_onAutoCaptureToggled);
    on<StillCaptured>(_onStillCaptured);
    on<ThumbnailsRequested>(_onThumbnailsRequested);
    on<CornersConfirmed>(_onCornersConfirmed);
    on<PageReEdited>(_onPageReEdited);
    on<IdScanCaptured>(_onIdScanCaptured);
    on<PagesReordered>(_onPagesReordered);
    on<ExportRequested>(_onExportRequested);
    on<ScannerReset>(_onReset);
  }

  final DetectEdges _detectEdges;
  final DetectEdgesInFile _detectEdgesInFile;
  final WarpPerspective _warpPerspective;
  final EnhanceImage _enhanceImage;
  final ExportPdf _exportPdf;
  final ExportImages _exportImages;
  final ExportWord _exportWord;
  final GenerateThumbnails _generateThumbnails;
  final ScannerRepository _repository;
  final Uuid _uuid;

  /// Consecutive stable frames — kept OUT of state so it doesn't trigger
  /// rebuilds; only the resulting [ScannerState.isStable] flag does.
  int _stableFrames = 0;

  /// The image path the in-flight thumbnail generation belongs to, so a newer
  /// request (a different page) invalidates a slow older one.
  String? _thumbnailSource;

  void _onStarted(ScannerStarted e, Emitter<ScannerState> emit) {
    emit(state.copyWith(status: ScannerStatus.cameraReady, clearFailure: true));
  }

  Future<void> _onFrame(
    CameraFrameReceived e,
    Emitter<ScannerState> emit,
  ) async {
    // Use case returns Either — we never see an exception here.
    final result = await _detectEdges(
      DetectEdgesParams(luma: e.luma, width: e.width, height: e.height),
    );

    result.fold(
      // No document found → clear the overlay and reset the stability streak.
      // `failure.message` carries the detector diagnostic (contour count, largest
      // area %, or an error) which we surface in the on-screen debug readout.
      (failure) {
        _stableFrames = 0;
        emit(
          state.copyWith(
            clearQuad: true,
            isStable: false,
            readiness: CaptureReadiness.noDocument,
            sharpness: 0,
            debugInfo: '${e.width}x${e.height} ${failure.message}',
          ),
        );
      },
      (quad) {
        // Stability: mean corner travel since last frame, normalised by frame
        // width so the threshold is resolution-independent.
        final prev = state.detectedQuad;
        if (prev != null) {
          final shift = quad.meanCornerShift(prev) / e.width;
          if (shift < AppConstants.autoCaptureStability) {
            _stableFrames++;
          } else {
            _stableFrames = 0;
          }
        } else {
          _stableFrames = 0;
        }
        final stable = _stableFrames >= AppConstants.autoCaptureStableFrames;

        // ── Auto-capture gates ──
        // 1) Page size: the document must fill enough of the frame.
        final areaRatio = quad.area / (e.width * e.height);
        final bigEnough = areaRatio >= AppConstants.autoCaptureMinAreaRatio;

        // 2) Text clarity: focus score over the page interior. Only computed once
        //    steady + big (it's the last gate), so we don't burn cycles while the
        //    user is still framing.
        var sharpness = 0.0;
        var sharp = false;
        if (stable && bigEnough) {
          sharpness = _documentSharpness(quad, e.luma, e.width, e.height);
          sharp = sharpness >= AppConstants.autoCaptureMinSharpness;
        }

        final readiness = !bigEnough
            ? CaptureReadiness.tooSmall
            : !stable
                ? CaptureReadiness.notSteady
                : !sharp
                    ? CaptureReadiness.blurry
                    : CaptureReadiness.ready;

        emit(
          state.copyWith(
            status: ScannerStatus.cameraReady,
            detectedQuad: quad,
            frameWidth: e.width,
            frameHeight: e.height,
            isStable: stable,
            readiness: readiness,
            sharpness: sharpness,
            debugInfo: '${e.width}x${e.height} OK '
                'a=${(areaRatio * 100).round()}% '
                's=${sharpness.round()} ${readiness.name}',
          ),
        );
      },
    );
  }

  /// Focus score (variance of Laplacian) over the document's INTERIOR — the
  /// bounding box inset by 10% so we measure the text, not the high-contrast
  /// page/desk border (which would read as "sharp" even when the text is blurry).
  double _documentSharpness(
    Quadrilateral q,
    Uint8List luma,
    int width,
    int height,
  ) {
    final xs = [q.topLeft.x, q.topRight.x, q.bottomRight.x, q.bottomLeft.x];
    final ys = [q.topLeft.y, q.topRight.y, q.bottomRight.y, q.bottomLeft.y];
    var minX = xs.first, maxX = xs.first, minY = ys.first, maxY = ys.first;
    for (final v in xs) {
      if (v < minX) minX = v;
      if (v > maxX) maxX = v;
    }
    for (final v in ys) {
      if (v < minY) minY = v;
      if (v > maxY) maxY = v;
    }
    final dx = (maxX - minX) * 0.1;
    final dy = (maxY - minY) * 0.1;
    return ImageUtils.laplacianVariance(
      luma,
      width,
      height,
      (minX + dx).round(),
      (minY + dy).round(),
      (maxX - dx).round(),
      (maxY - dy).round(),
    );
  }

  void _onAutoCaptureToggled(AutoCaptureToggled e, Emitter<ScannerState> emit) {
    emit(state.copyWith(autoCapture: e.enabled));
  }

  /// A still was taken. Re-detect on the FULL-RES image, then branch:
  ///  • hands-free (wasAuto) + confident crop → auto-warp + auto-enhance + add,
  ///    staying on the camera (genuinely automatic scanning);
  ///  • otherwise → hand off to the manual edit screen, seeded with whatever was
  ///    detected (EditPage falls back to a default inset quad if nothing was).
  Future<void> _onStillCaptured(
    StillCaptured e,
    Emitter<ScannerState> emit,
  ) async {
    _stableFrames = 0;
    emit(
      state.copyWith(
        status: ScannerStatus.processing,
        clearQuad: true,
        isStable: false,
        clearFailure: true,
      ),
    );

    final detection = await _detectEdgesInFile(e.imagePath);
    await detection.fold(
      (_) async => _emitManualEdit(emit, e.imagePath, null),
      (d) async {
        final ratio = d.corners.area / (d.width * d.height);
        final confident = ratio >= AppConstants.autoCropMinAreaRatio;
        if (e.wasAuto && confident) {
          await _autoProcess(emit, e.imagePath, d.corners);
        } else {
          _emitManualEdit(emit, e.imagePath, d.corners);
        }
      },
    );
  }

  /// Park the still for the edit screen, seeding the detected corners (or
  /// explicitly clearing the seed when detection failed).
  void _emitManualEdit(
    Emitter<ScannerState> emit,
    String path,
    Quadrilateral? quad,
  ) {
    emit(
      state.copyWith(
        status: ScannerStatus.capturing,
        capturedPath: path,
        initialQuad: quad,
        clearInitialQuad: quad == null,
        filterThumbnails: const {}, // drop the previous capture's previews
      ),
    );
  }

  /// Warp + enhance with the default look and append the page — no edit screen.
  Future<void> _autoProcess(
    Emitter<ScannerState> emit,
    String path,
    Quadrilateral corners,
  ) async {
    const filter = FilterType.auto; // sensible hands-free default
    final warped = await _warpPerspective(
      WarpPerspectiveParams(imagePath: path, corners: corners),
    );
    await warped.fold((f) async => emit(_fail(f)), (warpedPath) async {
      final enhanced = await _enhanceImage(
        EnhanceImageParams(imagePath: warpedPath, filter: filter),
      );
      enhanced.fold((f) => emit(_fail(f)), (processed) {
        final page = DocumentPage(
          id: _uuid.v4(),
          originalImagePath: path,
          processedImagePath: processed,
          corners: corners,
          filter: filter,
          order: state.pages.length,
        );
        emit(
          state.copyWith(
            status: ScannerStatus.documentReady,
            pages: [...state.pages, page],
            clearCaptured: true,
          ),
        );
      });
    });
  }

  /// Generate the carousel thumbnails off-thread; merge them into state when
  /// ready. Failures are silent — the carousel just falls back to the raw still.
  /// Works for BOTH a fresh capture and a re-edit (any source path), keyed on
  /// [_thumbnailSource] rather than [capturedPath].
  Future<void> _onThumbnailsRequested(
    ThumbnailsRequested e,
    Emitter<ScannerState> emit,
  ) async {
    _thumbnailSource = e.imagePath;
    // Drop any previous page's previews immediately so the carousel can't show
    // thumbnails of the wrong image while the new ones are generating.
    if (state.filterThumbnails.isNotEmpty) {
      emit(state.copyWith(filterThumbnails: const {}));
    }
    final result = await _generateThumbnails(e.imagePath);
    result.fold(
      (_) {
        /* keep raw-still fallback */
      },
      (thumbs) {
        // Apply only if no newer request has superseded this one.
        if (_thumbnailSource == e.imagePath) {
          emit(state.copyWith(filterThumbnails: thumbs));
        }
      },
    );
  }

  /// Warp → enhance → append finished page. Both heavy ops run off-thread
  /// (OpenCV native worker / Dart isolate) inside the data layer.
  Future<void> _onCornersConfirmed(
    CornersConfirmed e,
    Emitter<ScannerState> emit,
  ) async {
    emit(state.copyWith(status: ScannerStatus.processing, clearFailure: true));

    final warped = await _warpPerspective(
      WarpPerspectiveParams(
        imagePath: e.imagePath,
        corners: e.corners,
        quarterTurns: e.quarterTurns,
        paperSize: e.paperSize,
      ),
    );

    await warped.fold((f) async => emit(_fail(f)), (warpedPath) async {
      final enhanced = await _enhanceImage(
        EnhanceImageParams(imagePath: warpedPath, filter: e.filter),
      );
      enhanced.fold((f) => emit(_fail(f)), (processedPath) {
        final page = DocumentPage(
          id: _uuid.v4(),
          originalImagePath: e.imagePath,
          processedImagePath: processedPath,
          corners: e.corners,
          filter: e.filter,
          order: state.pages.length,
          quarterTurns: e.quarterTurns,
          paperSize: e.paperSize,
        );
        emit(
          state.copyWith(
            status: ScannerStatus.documentReady,
            pages: [...state.pages, page],
            clearCaptured: true,
          ),
        );
      });
    });
  }

  /// Re-edit an existing page: re-warp from its ORIGINAL capture with the new
  /// corners, re-enhance with the new filter, and replace it in place — id and
  /// order preserved so reorder/persistence stay intact.
  Future<void> _onPageReEdited(
    PageReEdited e,
    Emitter<ScannerState> emit,
  ) async {
    final idx = state.pages.indexWhere((p) => p.id == e.pageId);
    if (idx == -1) return;
    final page = state.pages[idx];

    emit(state.copyWith(status: ScannerStatus.processing, clearFailure: true));
    final warped = await _warpPerspective(
      WarpPerspectiveParams(
        imagePath: page.originalImagePath,
        corners: e.corners,
        quarterTurns: e.quarterTurns,
        paperSize: e.paperSize,
      ),
    );
    await warped.fold((f) async => emit(_fail(f)), (warpedPath) async {
      final enhanced = await _enhanceImage(
        EnhanceImageParams(imagePath: warpedPath, filter: e.filter),
      );
      enhanced.fold((f) => emit(_fail(f)), (processed) {
        final pages = [...state.pages];
        pages[idx] = page.copyWith(
          processedImagePath: processed,
          corners: e.corners,
          filter: e.filter,
          quarterTurns: e.quarterTurns,
          paperSize: e.paperSize,
        );
        emit(state.copyWith(status: ScannerStatus.documentReady, pages: pages));
      });
    });
  }

  /// ID mode: hand the two stills to the repo (auto-crop + compose), then append
  /// the single combined page.
  Future<void> _onIdScanCaptured(
    IdScanCaptured e,
    Emitter<ScannerState> emit,
  ) async {
    emit(state.copyWith(status: ScannerStatus.processing, clearFailure: true));
    // Safety net: never let the compose pipeline hang the screen forever — if it
    // overruns, surface a failure so the user can retry instead of staring at a
    // frozen "Composing…".
    Either<Failure, String> result;
    try {
      result = await _repository
          .composeIdScan(e.frontPath, e.backPath)
          .timeout(const Duration(seconds: 90));
    } on TimeoutException {
      result = const Left<Failure, String>(
        ProcessingFailure('ID compose timed out — try again in better light.'),
      );
    }
    result.fold(
      (f) => emit(_fail(f)),
      (composed) {
        final page = DocumentPage(
          id: _uuid.v4(),
          originalImagePath: e.frontPath,
          processedImagePath: composed,
          filter: FilterType.auto,
          order: state.pages.length,
        );
        emit(
          state.copyWith(
            status: ScannerStatus.documentReady,
            pages: [...state.pages, page],
          ),
        );
      },
    );
  }

  void _onPagesReordered(PagesReordered e, Emitter<ScannerState> emit) {
    final pages = [...state.pages];
    var newIndex = e.newIndex;
    if (newIndex > e.oldIndex) newIndex -= 1; // ReorderableListView convention
    final moved = pages.removeAt(e.oldIndex);
    pages.insert(newIndex, moved);
    // Rewrite the `order` field so persistence/export stay consistent.
    for (var i = 0; i < pages.length; i++) {
      pages[i] = pages[i].copyWith(order: i);
    }
    emit(state.copyWith(pages: pages));
  }

  Future<void> _onExportRequested(
    ExportRequested e,
    Emitter<ScannerState> emit,
  ) async {
    if (state.pages.isEmpty) return;
    emit(state.copyWith(status: ScannerStatus.exporting, clearFailure: true));

    final now = DateTime.now();
    final document = ScannedDocument(
      id: _uuid.v4(),
      title: e.title,
      pages: state.pages,
      createdAt: now,
      updatedAt: now,
    );

    // Persist metadata first (so the gallery has it even if sharing is cancelled).
    await _repository.saveDocument(document);

    switch (e.format) {
      case ExportFormat.pdf:
        final r = await _exportPdf(
          ExportPdfParams(document: document, searchable: e.searchable),
        );
        r.fold(
          (f) => emit(_fail(f)),
          (path) => emit(state.copyWith(
            status: ScannerStatus.documentReady,
            exportedFiles: [path],
            exportedFormat: ExportFormat.pdf,
          )),
        );
      case ExportFormat.image:
        final r = await _exportImages(
          ExportImagesParams(document: document, quality: e.quality),
        );
        r.fold(
          (f) => emit(_fail(f)),
          (paths) => emit(state.copyWith(
            status: ScannerStatus.documentReady,
            exportedFiles: paths,
            exportedFormat: ExportFormat.image,
          )),
        );
      case ExportFormat.word:
        final r = await _exportWord(
          ExportWordParams(document: document, quality: e.quality),
        );
        r.fold(
          (f) => emit(_fail(f)),
          (path) => emit(state.copyWith(
            status: ScannerStatus.documentReady,
            exportedFiles: [path],
            exportedFormat: ExportFormat.word,
          )),
        );
    }
  }

  void _onReset(ScannerReset e, Emitter<ScannerState> emit) {
    _stableFrames = 0;
    emit(const ScannerState(status: ScannerStatus.cameraReady));
  }

  ScannerState _fail(Failure f) =>
      state.copyWith(status: ScannerStatus.failure, failure: f);
}
