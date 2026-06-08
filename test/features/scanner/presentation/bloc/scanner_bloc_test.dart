import 'package:bloc_test/bloc_test.dart';
import 'package:dartz/dartz.dart';
import 'package:doc_scanner/core/errors/failures.dart';
import 'package:doc_scanner/features/scanner/domain/entities/document_page.dart';
import 'package:doc_scanner/features/scanner/domain/entities/export_options.dart';
import 'package:doc_scanner/features/scanner/domain/entities/quadrilateral.dart';
import 'package:doc_scanner/features/scanner/domain/entities/scanned_document.dart';
import 'package:doc_scanner/features/scanner/domain/repositories/scanner_repository.dart';
import 'package:doc_scanner/features/scanner/domain/usecases/detect_edges.dart';
import 'package:doc_scanner/features/scanner/domain/usecases/detect_edges_in_file.dart';
import 'package:doc_scanner/features/scanner/domain/usecases/enhance_image.dart';
import 'package:doc_scanner/features/scanner/domain/usecases/export_images.dart';
import 'package:doc_scanner/features/scanner/domain/usecases/export_pdf.dart';
import 'package:doc_scanner/features/scanner/domain/usecases/export_word.dart';
import 'package:doc_scanner/features/scanner/domain/usecases/generate_thumbnails.dart';
import 'package:doc_scanner/features/scanner/domain/usecases/warp_perspective.dart';
import 'package:doc_scanner/features/scanner/presentation/bloc/scanner_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockScannerRepository extends Mock implements ScannerRepository {}

// A quad covering 90×90 of a 100×100 image → area ratio 0.81 (> 0.30 threshold).
final _bigQuad = Quadrilateral.fromUnordered(const [
  PointD(5, 5),
  PointD(95, 5),
  PointD(95, 95),
  PointD(5, 95),
]);

final _fallbackDoc = ScannedDocument(
  id: 'x',
  title: 't',
  pages: const [],
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  late MockScannerRepository repo;

  setUpAll(() {
    registerFallbackValue(_bigQuad);
    registerFallbackValue(_fallbackDoc);
    registerFallbackValue(FilterType.original);
    registerFallbackValue(PaperSize.auto);
    registerFallbackValue(ExportQuality.regular);
  });

  setUp(() => repo = MockScannerRepository());

  // Real (thin) use cases over the mock repo → tests the real delegation too.
  ScannerBloc buildBloc() => ScannerBloc(
        detectEdges: DetectEdges(repo),
        detectEdgesInFile: DetectEdgesInFile(repo),
        warpPerspective: WarpPerspective(repo),
        enhanceImage: EnhanceImage(repo),
        exportPdf: ExportPdf(repo),
        exportImages: ExportImages(repo),
        exportWord: ExportWord(repo),
        generateThumbnails: GenerateThumbnails(repo),
        repository: repo,
      );

  void stubWarpEnhance() {
    when(
      () => repo.warpPerspective(
        imagePath: any(named: 'imagePath'),
        corners: any(named: 'corners'),
        quarterTurns: any(named: 'quarterTurns'),
        paperSize: any(named: 'paperSize'),
      ),
    ).thenAnswer((_) async => const Right('/warped.jpg'));
    when(
      () => repo.enhanceImage(
        imagePath: any(named: 'imagePath'),
        filter: any(named: 'filter'),
      ),
    ).thenAnswer((_) async => const Right('/processed.jpg'));
  }

  blocTest<ScannerBloc, ScannerState>(
    'ScannerStarted → cameraReady',
    build: buildBloc,
    act: (b) => b.add(const ScannerStarted()),
    expect: () => [
      isA<ScannerState>().having(
        (s) => s.status,
        'status',
        ScannerStatus.cameraReady,
      ),
    ],
  );

  blocTest<ScannerBloc, ScannerState>(
    'AutoCaptureToggled(true) flips the flag',
    build: buildBloc,
    act: (b) => b.add(const AutoCaptureToggled(true)),
    expect: () => [
      isA<ScannerState>().having((s) => s.autoCapture, 'autoCapture', true),
    ],
  );

  blocTest<ScannerBloc, ScannerState>(
    'StillCaptured(wasAuto:true) + confident → auto-crops and appends a page',
    setUp: () {
      when(() => repo.detectEdgesInFile(any())).thenAnswer(
        (_) async => Right((corners: _bigQuad, width: 100, height: 100)),
      );
      stubWarpEnhance();
    },
    build: buildBloc,
    act: (b) => b.add(const StillCaptured('/still.jpg', wasAuto: true)),
    expect: () => [
      isA<ScannerState>().having(
        (s) => s.status,
        'status',
        ScannerStatus.processing,
      ),
      isA<ScannerState>()
          .having((s) => s.status, 'status', ScannerStatus.documentReady)
          .having((s) => s.pages.length, 'page count', 1)
          .having(
            (s) => s.pages.first.processedImagePath,
            'processed',
            '/processed.jpg',
          ),
    ],
  );

  blocTest<ScannerBloc, ScannerState>(
    'StillCaptured(wasAuto:false) opens manual edit even when confident',
    setUp: () {
      when(() => repo.detectEdgesInFile(any())).thenAnswer(
        (_) async => Right((corners: _bigQuad, width: 100, height: 100)),
      );
    },
    build: buildBloc,
    act: (b) => b.add(const StillCaptured('/still.jpg', wasAuto: false)),
    expect: () => [
      isA<ScannerState>().having(
        (s) => s.status,
        'status',
        ScannerStatus.processing,
      ),
      isA<ScannerState>()
          .having((s) => s.status, 'status', ScannerStatus.capturing)
          .having((s) => s.capturedPath, 'capturedPath', '/still.jpg')
          .having((s) => s.initialQuad, 'seeded quad', isNotNull),
    ],
  );

  blocTest<ScannerBloc, ScannerState>(
    'CornersConfirmed → processing then documentReady with the page appended',
    setUp: stubWarpEnhance,
    build: buildBloc,
    act: (b) => b.add(
      CornersConfirmed(
        imagePath: '/s.jpg',
        corners: _bigQuad,
        filter: FilterType.magicColor,
      ),
    ),
    expect: () => [
      isA<ScannerState>().having(
        (s) => s.status,
        'status',
        ScannerStatus.processing,
      ),
      isA<ScannerState>()
          .having((s) => s.status, 'status', ScannerStatus.documentReady)
          .having((s) => s.pages.length, 'page count', 1)
          .having((s) => s.pages.first.filter, 'filter', FilterType.magicColor),
    ],
  );

  blocTest<ScannerBloc, ScannerState>(
    'ExportRequested(searchable) → exporting then exportedPdfPath set',
    setUp: () {
      when(
        () => repo.saveDocument(any()),
      ).thenAnswer((_) async => const Right<Failure, Unit>(unit));
      when(
        () => repo.exportPdf(any(), searchable: any(named: 'searchable')),
      ).thenAnswer((_) async => const Right('/out.pdf'));
    },
    build: buildBloc,
    seed: () => const ScannerState(
      status: ScannerStatus.documentReady,
      pages: [DocumentPage(id: 'p1', originalImagePath: '/a.jpg', order: 0)],
    ),
    act: (b) => b.add(const ExportRequested('Doc', searchable: true)),
    expect: () => [
      isA<ScannerState>().having(
        (s) => s.status,
        'status',
        ScannerStatus.exporting,
      ),
      isA<ScannerState>()
          .having((s) => s.status, 'status', ScannerStatus.documentReady)
          .having((s) => s.exportedFiles, 'files', ['/out.pdf']),
    ],
    verify: (_) {
      verify(() => repo.exportPdf(any(), searchable: true)).called(1);
    },
  );

  blocTest<ScannerBloc, ScannerState>(
    'ExportRequested(image) → exporting then exportedFiles + image format',
    setUp: () {
      when(
        () => repo.saveDocument(any()),
      ).thenAnswer((_) async => const Right<Failure, Unit>(unit));
      when(
        () => repo.exportImages(any(), quality: any(named: 'quality')),
      ).thenAnswer((_) async => const Right(['/p1.jpg', '/p2.jpg']));
    },
    build: buildBloc,
    seed: () => const ScannerState(
      status: ScannerStatus.documentReady,
      pages: [DocumentPage(id: 'p1', originalImagePath: '/a.jpg', order: 0)],
    ),
    act: (b) => b.add(const ExportRequested('Doc', format: ExportFormat.image)),
    expect: () => [
      isA<ScannerState>().having(
        (s) => s.status,
        'status',
        ScannerStatus.exporting,
      ),
      isA<ScannerState>()
          .having((s) => s.exportedFiles, 'files', ['/p1.jpg', '/p2.jpg'])
          .having((s) => s.exportedFormat, 'format', ExportFormat.image),
    ],
  );

  blocTest<ScannerBloc, ScannerState>(
    'IdScanCaptured → processing then documentReady with a composed page',
    setUp: () {
      when(
        () => repo.composeIdScan(any(), any()),
      ).thenAnswer((_) async => const Right('/id.jpg'));
    },
    build: buildBloc,
    act: (b) => b.add(const IdScanCaptured('/front.jpg', '/back.jpg')),
    expect: () => [
      isA<ScannerState>().having(
        (s) => s.status,
        'status',
        ScannerStatus.processing,
      ),
      isA<ScannerState>()
          .having((s) => s.status, 'status', ScannerStatus.documentReady)
          .having((s) => s.pages.length, 'page count', 1)
          .having(
            (s) => s.pages.first.processedImagePath,
            'composed',
            '/id.jpg',
          ),
    ],
  );

  blocTest<ScannerBloc, ScannerState>(
    'PagesReordered moves a page and rewrites order',
    build: buildBloc,
    seed: () => const ScannerState(
      status: ScannerStatus.documentReady,
      pages: [
        DocumentPage(id: 'a', originalImagePath: '/a.jpg', order: 0),
        DocumentPage(id: 'b', originalImagePath: '/b.jpg', order: 1),
      ],
    ),
    act: (b) => b.add(const PagesReordered(0, 2)),
    expect: () => [
      isA<ScannerState>().having(
          (s) => s.pages.map((p) => p.id).toList(), 'order', [
        'b',
        'a'
      ]).having((s) => s.pages.map((p) => p.order).toList(), 'reindexed', [
        0,
        1,
      ]),
    ],
  );
}
