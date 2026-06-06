import '../../domain/entities/quadrilateral.dart';

/// Serialisable mirror of [Quadrilateral]. Persisted as part of a page so a
/// document can be re-opened and re-cropped later.
class QuadrilateralModel extends Quadrilateral {
  const QuadrilateralModel({
    required super.topLeft,
    required super.topRight,
    required super.bottomRight,
    required super.bottomLeft,
  });

  factory QuadrilateralModel.fromEntity(Quadrilateral q) => QuadrilateralModel(
        topLeft: q.topLeft,
        topRight: q.topRight,
        bottomRight: q.bottomRight,
        bottomLeft: q.bottomLeft,
      );

  factory QuadrilateralModel.fromJson(Map<String, dynamic> j) {
    PointD pt(String k) =>
        PointD((j[k]['x'] as num).toDouble(), (j[k]['y'] as num).toDouble());
    return QuadrilateralModel(
      topLeft: pt('tl'),
      topRight: pt('tr'),
      bottomRight: pt('br'),
      bottomLeft: pt('bl'),
    );
  }

  Map<String, dynamic> toJson() {
    Map<String, double> pt(PointD p) => {'x': p.x, 'y': p.y};
    return {
      'tl': pt(topLeft),
      'tr': pt(topRight),
      'br': pt(bottomRight),
      'bl': pt(bottomLeft),
    };
  }
}
