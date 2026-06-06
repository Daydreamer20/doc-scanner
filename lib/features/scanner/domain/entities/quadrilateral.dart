import 'dart:math' as math;

import 'package:equatable/equatable.dart';

/// A 2-D point in **image pixel space** (origin top-left). Deliberately NOT
/// `dart:ui.Offset` so the domain layer stays free of Flutter.
class PointD extends Equatable {
  const PointD(this.x, this.y);
  final double x;
  final double y;

  double distanceTo(PointD o) => math.sqrt(_sq(x - o.x) + _sq(y - o.y));
  static double _sq(double v) => v * v;

  PointD scale(double sx, double sy) => PointD(x * sx, y * sy);

  @override
  List<Object?> get props => [x, y];
}

/// The four corners of a detected document, **canonically ordered**
/// TL → TR → BR → BL. Construct via [fromUnordered] so ordering is guaranteed;
/// every downstream consumer (warp, corner handles) relies on that invariant.
class Quadrilateral extends Equatable {
  const Quadrilateral({
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
  });

  final PointD topLeft;
  final PointD topRight;
  final PointD bottomRight;
  final PointD bottomLeft;

  List<PointD> get corners => [topLeft, topRight, bottomRight, bottomLeft];

  /// Order four arbitrary contour points into TL/TR/BR/BL using the classic
  /// sum/difference trick — robust to any input winding or rotation:
  ///
  /// * **sum = x + y**  → top-left has the SMALLEST sum, bottom-right the LARGEST.
  /// * **diff = y − x** → top-right has the SMALLEST diff (small y, large x),
  ///                       bottom-left the LARGEST diff (large y, small x).
  factory Quadrilateral.fromUnordered(List<PointD> pts) {
    assert(pts.length == 4, 'Need exactly 4 points, got ${pts.length}');

    PointD byMin(double Function(PointD) key) =>
        pts.reduce((a, b) => key(a) <= key(b) ? a : b);
    PointD byMax(double Function(PointD) key) =>
        pts.reduce((a, b) => key(a) >= key(b) ? a : b);

    double sum(PointD p) => p.x + p.y;
    double diff(PointD p) => p.y - p.x;

    return Quadrilateral(
      topLeft: byMin(sum),
      bottomRight: byMax(sum),
      topRight: byMin(diff),
      bottomLeft: byMax(diff),
    );
  }

  /// Shoelace area — used to reject tiny/spurious contours.
  double get area {
    final c = corners;
    var s = 0.0;
    for (var i = 0; i < 4; i++) {
      final a = c[i];
      final b = c[(i + 1) % 4];
      s += a.x * b.y - b.x * a.y;
    }
    return s.abs() / 2.0;
  }

  /// Destination rectangle size for the perspective warp.
  ///
  /// Width  = max(‖BR−BL‖, ‖TR−TL‖)  — the longer of the two horizontal edges.
  /// Height = max(‖TR−BR‖, ‖TL−BL‖)  — the longer of the two vertical edges.
  ///
  /// Taking the MAX of opposing edges preserves the largest real-world extent,
  /// so foreshortening from the camera angle never shrinks the output.
  ({double width, double height}) destinationSize() {
    final widthBottom = bottomRight.distanceTo(bottomLeft);
    final widthTop = topRight.distanceTo(topLeft);
    final heightRight = topRight.distanceTo(bottomRight);
    final heightLeft = topLeft.distanceTo(bottomLeft);
    return (
      width: math.max(widthBottom, widthTop),
      height: math.max(heightRight, heightLeft),
    );
  }

  /// Scale all corners (e.g. from preview space to full-resolution capture).
  Quadrilateral scaled(double sx, double sy) => Quadrilateral(
        topLeft: topLeft.scale(sx, sy),
        topRight: topRight.scale(sx, sy),
        bottomRight: bottomRight.scale(sx, sy),
        bottomLeft: bottomLeft.scale(sx, sy),
      );

  /// Mean per-corner displacement vs another quad, used by the auto-capture
  /// stability check. Both quads must be in the same coordinate space.
  double meanCornerShift(Quadrilateral o) {
    final a = corners, b = o.corners;
    var total = 0.0;
    for (var i = 0; i < 4; i++) {
      total += a[i].distanceTo(b[i]);
    }
    return total / 4.0;
  }

  @override
  List<Object?> get props => [topLeft, topRight, bottomRight, bottomLeft];
}
