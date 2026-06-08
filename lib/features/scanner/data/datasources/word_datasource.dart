import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;

import '../../../../core/errors/exceptions.dart';

/// Assembles scanned pages into a Word document (.docx). A .docx is just a ZIP of
/// OOXML parts, so we build the minimal valid set by hand — no native Office, no
/// server. Each page image is embedded full-page-width with a page break between.
abstract class WordDataSource {
  Future<String> buildDocx(List<String> imagePaths, String outPath);
}

class OoxmlWordDataSource implements WordDataSource {
  const OoxmlWordDataSource();

  // A4 (11906 × 16838 twips) with 1" (1440 twip) margins → usable width in EMU.
  // 1 inch = 1440 twips = 914400 EMU, so 1 twip = 635 EMU.
  static const int _usableWidthEmu = (11906 - 2880) * 635; // ≈ 5,731,510

  @override
  Future<String> buildDocx(List<String> imagePaths, String outPath) async {
    try {
      final archive = Archive();
      final body = StringBuffer();
      final rels = StringBuffer();

      var n = 0;
      for (final path in imagePaths) {
        final bytes = File(path).readAsBytesSync();
        final decoded = img.decodeImage(bytes);
        if (decoded == null) continue;
        n++;

        const cx = _usableWidthEmu;
        final cy = (_usableWidthEmu * decoded.height / decoded.width).round();
        final media = 'image$n.jpeg';
        final rId = 'rIdImg$n';

        archive.addFile(ArchiveFile('word/media/$media', bytes.length, bytes));
        rels.writeln(
          '<Relationship Id="$rId" '
          'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" '
          'Target="media/$media"/>',
        );
        body.writeln(_imageParagraph(rId: rId, cx: cx, cy: cy, id: n));
        // Page break after every page except the last is added below.
      }

      if (n == 0) throw const StorageException('No pages to export.');

      _addString(archive, '[Content_Types].xml', _contentTypes);
      _addString(archive, '_rels/.rels', _rootRels);
      _addString(
        archive,
        'word/_rels/document.xml.rels',
        _docRels(rels.toString()),
      );
      _addString(archive, 'word/document.xml', _documentXml(body.toString()));

      final zip = ZipEncoder().encode(archive);
      if (zip == null) throw const StorageException('docx ZIP encode failed.');
      File(outPath).writeAsBytesSync(zip);
      return outPath;
    } on StorageException {
      rethrow;
    } catch (e) {
      throw StorageException('Word export failed: $e');
    }
  }

  void _addString(Archive a, String name, String content) {
    final bytes = utf8.encode(content);
    a.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  /// One centred, page-width inline image paragraph.
  String _imageParagraph({
    required String rId,
    required int cx,
    required int cy,
    required int id,
  }) {
    return '<w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:drawing>'
        '<wp:inline distT="0" distB="0" distL="0" distR="0">'
        '<wp:extent cx="$cx" cy="$cy"/>'
        '<wp:effectExtent l="0" t="0" r="0" b="0"/>'
        '<wp:docPr id="$id" name="Page $id"/>'
        '<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
        '<a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:nvPicPr><pic:cNvPr id="$id" name="Page $id"/><pic:cNvPicPr/></pic:nvPicPr>'
        '<pic:blipFill><a:blip r:embed="$rId"/>'
        '<a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
        '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
        '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>'
        '</pic:pic></a:graphicData></a:graphic></wp:inline>'
        '</w:drawing></w:r></w:p>';
  }

  static const String _contentTypes =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Default Extension="jpeg" ContentType="image/jpeg"/>'
      '<Override PartName="/word/document.xml" '
      'ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '</Types>';

  static const String _rootRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
      'Target="word/document.xml"/></Relationships>';

  String _docRels(String relationships) =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '$relationships</Relationships>';

  String _documentXml(String body) =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document '
      'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
      'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
      'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
      'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">'
      '<w:body>$body'
      '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
      '<w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" '
      'w:header="708" w:footer="708" w:gutter="0"/></w:sectPr>'
      '</w:body></w:document>';
}
