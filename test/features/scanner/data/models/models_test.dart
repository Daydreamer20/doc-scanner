import 'package:doc_scanner/features/scanner/data/models/document_page_model.dart';
import 'package:doc_scanner/features/scanner/data/models/quadrilateral_model.dart';
import 'package:doc_scanner/features/scanner/data/models/scanned_document_model.dart';
import 'package:doc_scanner/features/scanner/domain/entities/document_page.dart';
import 'package:doc_scanner/features/scanner/domain/entities/quadrilateral.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('QuadrilateralModel JSON', () {
    test('round-trips', () {
      const q = QuadrilateralModel(
        topLeft: PointD(1, 2),
        topRight: PointD(3, 4),
        bottomRight: PointD(5, 6),
        bottomLeft: PointD(7, 8),
      );
      expect(QuadrilateralModel.fromJson(q.toJson()), q);
    });
  });

  group('DocumentPageModel JSON', () {
    test('round-trips with corners + filter', () {
      const page = DocumentPageModel(
        id: 'p1',
        originalImagePath: '/o.jpg',
        processedImagePath: '/p.jpg',
        corners: Quadrilateral(
          topLeft: PointD(0, 0),
          topRight: PointD(10, 0),
          bottomRight: PointD(10, 10),
          bottomLeft: PointD(0, 10),
        ),
        filter: FilterType.blackAndWhite,
        order: 2,
        quarterTurns: 3,
        paperSize: PaperSize.letter,
      );
      final back = DocumentPageModel.fromJson(page.toJson());
      expect(back.id, 'p1');
      expect(back.processedImagePath, '/p.jpg');
      expect(back.filter, FilterType.blackAndWhite);
      expect(back.order, 2);
      expect(back.quarterTurns, 3);
      expect(back.paperSize, PaperSize.letter);
      // Compare corner values (not object identity): the deserialized corners
      // are a QuadrilateralModel, and Equatable's runtimeType check makes that
      // != a base Quadrilateral even with identical points.
      expect(back.corners?.topLeft, const PointD(0, 0));
      expect(back.corners?.topRight, const PointD(10, 0));
      expect(back.corners?.bottomRight, const PointD(10, 10));
      expect(back.corners?.bottomLeft, const PointD(0, 10));
    });

    test('tolerates null processed path + unknown filter name', () {
      final back = DocumentPageModel.fromJson(const {
        'id': 'p2',
        'originalImagePath': '/o.jpg',
        'processedImagePath': null,
        'corners': null,
        'filter': 'someRemovedFilter',
        'order': 0,
      });
      expect(back.processedImagePath, isNull);
      expect(back.corners, isNull);
      expect(back.filter, FilterType.original); // defaulted, not a crash
      // Fields absent from old documents default safely.
      expect(back.quarterTurns, 0);
      expect(back.paperSize, PaperSize.auto);
    });
  });

  group('ScannedDocumentModel encode/decode', () {
    test('round-trips a multi-page document', () {
      final doc = ScannedDocumentModel(
        id: 'd1',
        title: 'Invoice',
        createdAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
        updatedAt: DateTime.utc(2026, 1, 2, 3, 4, 6),
        tags: const ['work', 'tax'],
        pages: const [
          DocumentPageModel(id: 'p1', originalImagePath: '/a.jpg', order: 0),
          DocumentPageModel(id: 'p2', originalImagePath: '/b.jpg', order: 1),
        ],
      );

      final back = ScannedDocumentModel.decode(doc.encode());
      expect(back.id, 'd1');
      expect(back.title, 'Invoice');
      expect(back.tags, ['work', 'tax']);
      expect(back.pageCount, 2);
      expect(back.createdAt, DateTime.utc(2026, 1, 2, 3, 4, 5));
      expect(back.orderedPages.first.id, 'p1');
    });
  });
}
