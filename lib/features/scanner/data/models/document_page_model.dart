import '../../domain/entities/document_page.dart';
import 'quadrilateral_model.dart';

/// Serialisable mirror of [DocumentPage].
class DocumentPageModel extends DocumentPage {
  const DocumentPageModel({
    required super.id,
    required super.originalImagePath,
    super.processedImagePath,
    super.corners,
    super.filter,
    super.order,
  });

  factory DocumentPageModel.fromEntity(DocumentPage p) => DocumentPageModel(
        id: p.id,
        originalImagePath: p.originalImagePath,
        processedImagePath: p.processedImagePath,
        corners: p.corners,
        filter: p.filter,
        order: p.order,
      );

  factory DocumentPageModel.fromJson(Map<String, dynamic> j) =>
      DocumentPageModel(
        id: j['id'] as String,
        originalImagePath: j['originalImagePath'] as String,
        processedImagePath: j['processedImagePath'] as String?,
        corners: j['corners'] == null
            ? null
            : QuadrilateralModel.fromJson(
                Map<String, dynamic>.from(j['corners'] as Map),
              ),
        // Defensive enum decode: tolerate an unknown/renamed value.
        filter: FilterType.values.firstWhere(
          (f) => f.name == j['filter'],
          orElse: () => FilterType.original,
        ),
        order: (j['order'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'originalImagePath': originalImagePath,
        'processedImagePath': processedImagePath,
        'corners': corners == null
            ? null
            : QuadrilateralModel.fromEntity(corners!).toJson(),
        'filter': filter.name,
        'order': order,
      };
}
