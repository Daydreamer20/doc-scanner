import 'dart:io';
import 'dart:typed_data';

import 'package:hive/hive.dart';

import '../../../../core/errors/exceptions.dart';
import '../models/scanned_document_model.dart';

/// File persistence for page images + a Hive metadata store for the gallery.
///
/// Everything lands in app-private storage (path resolved by [FilePathResolver]),
/// which is scoped-storage-compliant on Android 11+ — we never touch public
/// MediaStore/Downloads. User export happens through the share sheet instead.
abstract class LocalStorageDataSource {
  Future<String> saveBytes(Uint8List bytes, String path);
  Future<void> putDocument(ScannedDocumentModel document);
  Future<List<ScannedDocumentModel>> getDocuments();
  Future<void> deleteDocument(String id);
}

class LocalStorageDataSourceImpl implements LocalStorageDataSource {
  LocalStorageDataSourceImpl(this._box);

  /// A `<documentId, jsonString>` box. JSON-as-string keeps the schema flexible
  /// and dodges generated TypeAdapters.
  final Box<String> _box;

  @override
  Future<String> saveBytes(Uint8List bytes, String path) async {
    try {
      await File(path).writeAsBytes(bytes, flush: true);
      return path;
    } catch (e) {
      throw StorageException('Failed to write $path: $e');
    }
  }

  @override
  Future<void> putDocument(ScannedDocumentModel document) async {
    try {
      await _box.put(document.id, document.encode());
    } catch (e) {
      throw StorageException('Failed to persist document: $e');
    }
  }

  @override
  Future<List<ScannedDocumentModel>> getDocuments() async {
    try {
      final docs = _box.values.map(ScannedDocumentModel.decode).toList();
      // Newest first.
      docs.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return docs;
    } catch (e) {
      throw StorageException('Failed to read documents: $e');
    }
  }

  @override
  Future<void> deleteDocument(String id) async {
    try {
      final raw = _box.get(id);
      if (raw != null) {
        // Best-effort cleanup of the page image files this document owns.
        final doc = ScannedDocumentModel.decode(raw);
        for (final page in doc.pages) {
          await _tryDelete(page.originalImagePath);
          await _tryDelete(page.processedImagePath);
        }
      }
      await _box.delete(id);
    } catch (e) {
      throw StorageException('Failed to delete document: $e');
    }
  }

  Future<void> _tryDelete(String? path) async {
    if (path == null) return;
    final f = File(path);
    if (await f.exists()) {
      try {
        await f.delete();
      } catch (_) {
        /* orphaned file is harmless; don't fail the delete */
      }
    }
  }
}
