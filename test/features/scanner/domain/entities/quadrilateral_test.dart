import 'package:doc_scanner/features/scanner/domain/entities/quadrilateral.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Quadrilateral.fromUnordered', () {
    test('orders shuffled corners into TL, TR, BR, BL', () {
      // Rectangle TL(10,20) TR(110,20) BR(110,220) BL(10,220), shuffled input.
      final q = Quadrilateral.fromUnordered(const [
        PointD(110, 220), // BR
        PointD(10, 20), // TL
        PointD(10, 220), // BL
        PointD(110, 20), // TR
      ]);
      expect(q.topLeft, const PointD(10, 20));
      expect(q.topRight, const PointD(110, 20));
      expect(q.bottomRight, const PointD(110, 220));
      expect(q.bottomLeft, const PointD(10, 220));
    });
  });

  group('geometry', () {
    final rect = Quadrilateral.fromUnordered(const [
      PointD(10, 20),
      PointD(110, 20),
      PointD(110, 220),
      PointD(10, 220),
    ]);

    test('area uses the shoelace formula (100 × 200 = 20000)', () {
      expect(rect.area, closeTo(20000, 1e-6));
    });

    test('destinationSize takes the max of opposing edges', () {
      final size = rect.destinationSize();
      expect(size.width, closeTo(100, 1e-6));
      expect(size.height, closeTo(200, 1e-6));
    });

    test('scaled multiplies every corner', () {
      final s = rect.scaled(2, 3);
      expect(s.topLeft, const PointD(20, 60));
      expect(s.bottomRight, const PointD(220, 660));
    });

    test('meanCornerShift averages per-corner displacement', () {
      const shifted = Quadrilateral(
        topLeft: PointD(11, 20),
        topRight: PointD(111, 20),
        bottomRight: PointD(111, 220),
        bottomLeft: PointD(11, 220),
      );
      // Every corner moved +1 in x → mean displacement 1.0.
      expect(rect.meanCornerShift(shifted), closeTo(1.0, 1e-6));
    });
  });

  test('PointD.distanceTo is Euclidean', () {
    expect(const PointD(0, 0).distanceTo(const PointD(3, 4)), closeTo(5, 1e-6));
  });
}
