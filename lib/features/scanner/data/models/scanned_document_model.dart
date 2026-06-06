import 'dart:convert';

import '../../domain/entities/scanned_document.dart';
import 'document_page_model.dart';

/// Serialisable mirror of [ScannedDocument]. Stored as a single JSON string in
/// the Hive box keyed by [id] — no generated TypeAdapter required, which keeps
/// the build free of `build_runner` codegen for this small schema.
class ScannedDocumentModel extends ScannedDocument {
  const ScannedDocumentModel({
    required super.id,
    required super.title,
    required super.pages,
    required super.createdAt,
    required super.updatedAt,
    super.tags,
  });

  factory ScannedDocumentModel.fromEntity(ScannedDocument d) =>
      ScannedDocumentModel(
        id: d.id,
        title: d.title,
        pages: d.pages,
        createdAt: d.createdAt,
        updatedAt: d.updatedAt,
        tags: d.tags,
      );

  factory ScannedDocumentModel.fromJson(Map<String, dynamic> j) =>
      ScannedDocumentModel(
        id: j['id'] as String,
        title: j['title'] as String,
        createdAt: DateTime.parse(j['createdAt'] as String),
        updatedAt: DateTime.parse(j['updatedAt'] as String),
        tags: (j['tags'] as List<dynamic>? ?? []).cast<String>(),
        pages: (j['pages'] as List<dynamic>)
            .map(
              (e) => DocumentPageModel.fromJson(
                Map<String, dynamic>.from(e as Map),
              ),
            )
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'tags': tags,
        'pages':
            pages.map((p) => DocumentPageModel.fromEntity(p).toJson()).toList(),
      };

  /// Convenience codecs for the Hive `<String,String>` box.
  String encode() => jsonEncode(toJson());
  static ScannedDocumentModel decode(String s) =>
      ScannedDocumentModel.fromJson(jsonDecode(s) as Map<String, dynamic>);
}
