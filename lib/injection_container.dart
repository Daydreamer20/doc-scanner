import 'package:get_it/get_it.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';

import 'core/constants/app_constants.dart';
import 'core/utils/file_path_resolver.dart';
import 'features/scanner/data/datasources/edge_detection_datasource.dart';
import 'features/scanner/data/datasources/gallery_datasource.dart';
import 'features/scanner/data/datasources/image_processing_datasource.dart';
import 'features/scanner/data/datasources/local_storage_datasource.dart';
import 'features/scanner/data/datasources/ocr_datasource.dart';
import 'features/scanner/data/datasources/pdf_datasource.dart';
import 'features/scanner/data/datasources/word_datasource.dart';
import 'features/scanner/data/repositories/scanner_repository_impl.dart';
import 'features/scanner/domain/repositories/scanner_repository.dart';
import 'features/scanner/domain/usecases/detect_edges.dart';
import 'features/scanner/domain/usecases/detect_edges_in_file.dart';
import 'features/scanner/domain/usecases/enhance_image.dart';
import 'features/scanner/domain/usecases/export_images.dart';
import 'features/scanner/domain/usecases/export_pdf.dart';
import 'features/scanner/domain/usecases/export_word.dart';
import 'features/scanner/domain/usecases/generate_thumbnails.dart';
import 'features/scanner/domain/usecases/save_to_gallery.dart';
import 'features/scanner/domain/usecases/warp_perspective.dart';
import 'features/scanner/presentation/bloc/scanner_bloc.dart';

/// Service locator. Wiring lives here so widgets/blocs never `new` their
/// dependencies — they ask `sl()`, which is what makes every layer swappable
/// (e.g. drop in the ML Kit data source) and unit-testable with fakes.
final sl = GetIt.instance;

Future<void> init() async {
  // ── External ──────────────────────────────────────────────────────
  await Hive.initFlutter();
  final box = await Hive.openBox<String>(AppConstants.metadataBox);
  sl.registerSingleton<Box<String>>(box);

  sl.registerLazySingleton<Uuid>(() => const Uuid());
  sl.registerLazySingleton<FilePathResolver>(
    () => FilePathResolver(uuid: sl()),
  );

  // ── Data sources ──────────────────────────────────────────────────
  sl.registerLazySingleton<EdgeDetectionDataSource>(
    () => const OpenCvEdgeDetectionDataSource(),
  );
  sl.registerLazySingleton<ImageProcessingDataSource>(
    () => const ImageProcessingDataSourceImpl(),
  );
  sl.registerLazySingleton<PdfDataSource>(() => const PdfDataSourceImpl());
  sl.registerLazySingleton<OcrDataSource>(() => MlKitOcrDataSource());
  sl.registerLazySingleton<LocalStorageDataSource>(
    () => LocalStorageDataSourceImpl(sl()),
  );
  sl.registerLazySingleton<GalleryDataSource>(
    () => const GalGalleryDataSource(),
  );
  sl.registerLazySingleton<WordDataSource>(() => const OoxmlWordDataSource());

  // ── Repository (the only thing that knows about all data sources) ──
  sl.registerLazySingleton<ScannerRepository>(
    () => ScannerRepositoryImpl(
      edgeDetection: sl(),
      imageProcessing: sl(),
      pdf: sl(),
      ocr: sl(),
      storage: sl(),
      gallery: sl(),
      word: sl(),
      paths: sl(),
    ),
  );

  // ── Use cases ─────────────────────────────────────────────────────
  sl.registerLazySingleton(() => DetectEdges(sl()));
  sl.registerLazySingleton(() => DetectEdgesInFile(sl()));
  sl.registerLazySingleton(() => WarpPerspective(sl()));
  sl.registerLazySingleton(() => EnhanceImage(sl()));
  sl.registerLazySingleton(() => ExportPdf(sl()));
  sl.registerLazySingleton(() => ExportImages(sl()));
  sl.registerLazySingleton(() => ExportWord(sl()));
  sl.registerLazySingleton(() => GenerateThumbnails(sl()));
  sl.registerLazySingleton(() => SaveToGallery(sl()));

  // ── Bloc (factory — a fresh instance per scan session) ────────────
  sl.registerFactory(
    () => ScannerBloc(
      detectEdges: sl(),
      detectEdgesInFile: sl(),
      warpPerspective: sl(),
      enhanceImage: sl(),
      exportPdf: sl(),
      exportImages: sl(),
      exportWord: sl(),
      generateThumbnails: sl(),
      repository: sl(),
      uuid: sl(),
    ),
  );
}
