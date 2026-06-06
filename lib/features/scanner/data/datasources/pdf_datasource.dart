import 'dart:io';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../core/errors/exceptions.dart';
import '../../domain/entities/ocr_element.dart';
import '../../domain/entities/scanned_document.dart';

/// Assembles processed page images into a multi-page PDF.
abstract class PdfDataSource {
  Future<String> buildPdf(ScannedDocument document, String outPath);

  /// Like [buildPdf] but lays an invisible, selectable text layer under each
  /// page image (mapped from per-page OCR boxes) — i.e. a searchable PDF.
  Future<String> buildSearchablePdf(
    ScannedDocument document,
    Map<String, List<OcrElement>> ocrByPage,
    String outPath,
  );
}

class PdfDataSourceImpl implements PdfDataSource {
  const PdfDataSourceImpl();

  @override
  Future<String> buildPdf(ScannedDocument document, String outPath) async {
    try {
      final pdf = pw.Document(title: document.title);

      // Respect the user-defined page order from the reorder UI.
      for (final page in document.orderedPages) {
        final file = File(page.displayPath);
        if (!await file.exists()) continue; // skip a missing page, don't abort

        final image = pw.MemoryImage(await file.readAsBytes());

        pdf.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.a4,
            margin: const pw.EdgeInsets.all(8),
            build: (context) => pw.Center(
              // BoxFit.contain keeps the document's aspect ratio — a warped
              // page is already rectangular, so it nearly fills the sheet.
              child: pw.Image(image, fit: pw.BoxFit.contain),
            ),
          ),
        );
      }

      if (document.orderedPages.isEmpty) {
        throw const StorageException('Cannot export an empty document.');
      }

      final bytes = await pdf.save();
      await File(outPath).writeAsBytes(bytes, flush: true);
      return outPath;
    } on StorageException {
      rethrow;
    } catch (e) {
      throw StorageException('PDF assembly failed: $e');
    }
  }

  @override
  Future<String> buildSearchablePdf(
    ScannedDocument document,
    Map<String, List<OcrElement>> ocrByPage,
    String outPath,
  ) async {
    try {
      final pdf = pw.Document(title: document.title);
      const margin = 8.0;
      const format = PdfPageFormat.a4;
      final contentW = format.width - margin * 2;
      final contentH = format.height - margin * 2;

      for (final page in document.orderedPages) {
        final file = File(page.displayPath);
        if (!await file.exists()) continue;

        final image = pw.MemoryImage(await file.readAsBytes());
        // MemoryImage exposes the decoded pixel size — the exact space the OCR
        // boxes are in (our processed JPEGs carry no EXIF rotation), so the two
        // line up without a second decode.
        final iw = (image.width ?? 0).toDouble();
        final ih = (image.height ?? 0).toDouble();

        // Pre-sanitize words once (drop glyphs the built-in font can't draw).
        final words = <({String text, OcrElement box})>[];
        for (final e in ocrByPage[page.id] ?? const <OcrElement>[]) {
          final t = _sanitize(e.text);
          if (t.isNotEmpty) words.add((text: t, box: e));
        }

        pdf.addPage(
          pw.Page(
            pageFormat: format,
            margin: const pw.EdgeInsets.all(margin),
            build: (context) {
              // Degenerate size → just the image, no text layer.
              if (iw <= 0 || ih <= 0) {
                return pw.Center(
                  child: pw.Image(image, fit: pw.BoxFit.contain),
                );
              }

              // Contain-fit the image into the content area (inside the margin).
              final scale = (contentW / iw) < (contentH / ih)
                  ? contentW / iw
                  : contentH / ih;
              final dispW = iw * scale;
              final dispH = ih * scale;
              final offX = (contentW - dispW) / 2;
              final offY = (contentH - dispH) / 2;

              return pw.Stack(
                children: [
                  // 1. Invisible OCR layer FIRST so the opaque image paints over
                  //    it — text stays present in the content stream (searchable
                  //    + copyable) without depending on colour-alpha support.
                  for (final w in words)
                    pw.Positioned(
                      left: offX + w.box.left * scale,
                      top: offY + w.box.top * scale,
                      child: pw.SizedBox(
                        width: w.box.width * scale,
                        height: w.box.height * scale,
                        // FittedBox.fill stretches the word to its image box, so
                        // the selectable region matches the printed word exactly,
                        // independent of the font's natural metrics.
                        child: pw.FittedBox(
                          fit: pw.BoxFit.fill,
                          child: pw.Text(
                            w.text,
                            style: const pw.TextStyle(
                              color: PdfColor(
                                0,
                                0,
                                0,
                                0,
                              ), // belt-and-suspenders
                            ),
                          ),
                        ),
                      ),
                    ),
                  // 2. The page image on top, covering the text.
                  pw.Positioned(
                    left: offX,
                    top: offY,
                    child: pw.SizedBox(
                      width: dispW,
                      height: dispH,
                      child: pw.Image(image, fit: pw.BoxFit.fill),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      }

      if (document.orderedPages.isEmpty) {
        throw const StorageException('Cannot export an empty document.');
      }

      final bytes = await pdf.save();
      await File(outPath).writeAsBytes(bytes, flush: true);
      return outPath;
    } on StorageException {
      rethrow;
    } catch (e) {
      throw StorageException('Searchable PDF assembly failed: $e');
    }
  }

  /// Keep only glyphs the built-in Helvetica (WinAnsi) can render, so a stray
  /// non-Latin character can't abort `pdf.save()`. For full-Unicode search, load
  /// a TTF (e.g. printing's `PdfGoogleFonts.notoSansRegular()`) as the document
  /// theme font and drop this filter.
  String _sanitize(String s) {
    final buf = StringBuffer();
    for (final r in s.runes) {
      if (r >= 0x20 && r < 0x7F) buf.writeCharCode(r);
    }
    return buf.toString().trim();
  }
}
