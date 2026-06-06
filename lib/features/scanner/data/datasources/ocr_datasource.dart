import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../../../../core/errors/exceptions.dart';
import '../../domain/entities/ocr_element.dart';

/// On-device OCR via ML Kit text recognition. Produces word-level boxes used to
/// build the invisible, searchable text layer of an exported PDF.
abstract class OcrDataSource {
  /// Recognize words in [imagePath]. Boxes are in the image's pixel space.
  Future<List<OcrElement>> recognize(String imagePath);
}

class MlKitOcrDataSource implements OcrDataSource {
  MlKitOcrDataSource()
      : _recognizer = TextRecognizer(script: TextRecognitionScript.latin);

  /// Reused across pages — it's relatively expensive to spin up, so we keep one
  /// instance (registered as a singleton) and never close it for the app's life.
  final TextRecognizer _recognizer;

  @override
  Future<List<OcrElement>> recognize(String imagePath) async {
    try {
      final input = InputImage.fromFilePath(imagePath);
      final result = await _recognizer.processImage(input);

      // ML Kit nests block → line → element (≈word). Element-level boxes give the
      // tightest selectable regions for find-on-page.
      final out = <OcrElement>[];
      for (final block in result.blocks) {
        for (final line in block.lines) {
          for (final element in line.elements) {
            final box = element.boundingBox; // dart:ui.Rect, image-pixel space
            out.add(
              OcrElement(
                text: element.text,
                left: box.left,
                top: box.top,
                width: box.width,
                height: box.height,
              ),
            );
          }
        }
      }
      return out;
    } catch (e) {
      throw ProcessingException('OCR failed: $e');
    }
  }

  /// Free native resources. Call from app teardown if you ever dispose the graph.
  Future<void> dispose() => _recognizer.close();
}
