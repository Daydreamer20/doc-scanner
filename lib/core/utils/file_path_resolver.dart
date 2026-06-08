import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../constants/app_constants.dart';

/// Resolves the **app-private** directories we write into. On Android 11+ this
/// keeps us fully inside scoped storage (no `MANAGE_EXTERNAL_STORAGE`, no
/// `WRITE_EXTERNAL_STORAGE`); user-facing export happens later via the share
/// sheet, never by writing to public folders.
class FilePathResolver {
  FilePathResolver({Uuid? uuid}) : _uuid = uuid ?? const Uuid();
  final Uuid _uuid;

  Future<Directory> _ensure(String sub) async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, sub));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// A fresh, collision-free path for a processed page image.
  Future<String> newPagePath({String extension = 'jpg'}) async {
    final dir = await _ensure(AppConstants.pagesSubDir);
    return p.join(dir.path, 'page_${_uuid.v4()}.$extension');
  }

  /// A path for an assembled PDF, named from the (sanitised) document title.
  Future<String> newPdfPath(String title) async {
    final dir = await _ensure(AppConstants.pdfSubDir);
    final safe = title
        .replaceAll(RegExp(r'[^\w\s-]'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    final name = safe.isEmpty ? 'scan_${_uuid.v4()}' : safe;
    return p.join(dir.path, '$name.pdf');
  }

  /// A path for an exported, user-facing file (image / Word / etc.) in the same
  /// exports dir as PDFs, named from the (sanitised) [title]. [suffix] keeps the
  /// per-page images of one export distinct (e.g. `Invoice_p1.jpg`).
  Future<String> newExportPath(
    String title,
    String extension, {
    String? suffix,
  }) async {
    final dir = await _ensure(AppConstants.pdfSubDir);
    final safe = title
        .replaceAll(RegExp(r'[^\w\s-]'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    final base = safe.isEmpty ? 'scan_${_uuid.v4()}' : safe;
    final suf = suffix == null ? '' : '_$suffix';
    return p.join(dir.path, '$base$suf.$extension');
  }

  /// A fresh path in the cache dir for an intermediate file (e.g. a downscaled
  /// image embedded into a Word doc).
  Future<String> newTempPath(String extension) async {
    final dir = await getTemporaryDirectory();
    return p.join(dir.path, 'exp_${_uuid.v4()}.$extension');
  }

  /// The cache directory itself — used as the destination for the (transient)
  /// filter-carousel thumbnails.
  Future<String> tempDirPath() async => (await getTemporaryDirectory()).path;
}
