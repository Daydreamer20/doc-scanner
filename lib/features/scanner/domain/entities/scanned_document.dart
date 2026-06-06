import 'package:equatable/equatable.dart';

import 'document_page.dart';

/// A multi-page scan session — the unit shown in the gallery and exported to PDF.
class ScannedDocument extends Equatable {
  const ScannedDocument({
    required this.id,
    required this.title,
    required this.pages,
    required this.createdAt,
    required this.updatedAt,
    this.tags = const [],
  });

  final String id;
  final String title;
  final List<DocumentPage> pages;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<String> tags;

  int get pageCount => pages.length;

  /// Pages in their user-defined order — the reorder UI mutates `order`, this
  /// guarantees export/preview always respect it.
  List<DocumentPage> get orderedPages =>
      [...pages]..sort((a, b) => a.order.compareTo(b.order));

  ScannedDocument copyWith({
    String? title,
    List<DocumentPage>? pages,
    DateTime? updatedAt,
    List<String>? tags,
  }) {
    return ScannedDocument(
      id: id,
      title: title ?? this.title,
      pages: pages ?? this.pages,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      tags: tags ?? this.tags,
    );
  }

  @override
  List<Object?> get props => [id, title, pages, createdAt, updatedAt, tags];
}
