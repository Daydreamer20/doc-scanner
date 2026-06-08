import 'package:gal/gal.dart';

import '../../../../core/errors/exceptions.dart';

/// Saves processed page images to the device's photo gallery (Pictures), so the
/// scan persists in user-accessible storage — not just the app sandbox.
///
/// On Android 10+ this uses scoped MediaStore (no runtime permission); on
/// Android ≤ 9 it needs WRITE_EXTERNAL_STORAGE (declared in the manifest with
/// `maxSdkVersion="28"`). On iOS it needs NSPhotoLibraryAddUsageDescription.
abstract class GalleryDataSource {
  /// Persist [path] (a JPEG/PNG file) into the gallery, optionally in [album].
  Future<void> saveImage(String path, {String album});
}

class GalGalleryDataSource implements GalleryDataSource {
  const GalGalleryDataSource();

  @override
  Future<void> saveImage(String path, {String album = 'Doc Scanner'}) async {
    try {
      if (!await Gal.hasAccess()) {
        final granted = await Gal.requestAccess();
        if (!granted) {
          throw const StorageException('Photo gallery permission denied.');
        }
      }
      await Gal.putImage(path, album: album);
    } on GalException catch (e) {
      throw StorageException('Save to gallery failed: ${e.type.name}');
    } on StorageException {
      rethrow;
    } catch (e) {
      throw StorageException('Save to gallery failed: $e');
    }
  }
}
