import 'package:equatable/equatable.dart';

/// One recognized word and its bounding box, in the SOURCE IMAGE's pixel space
/// (origin top-left). Pure Dart — deliberately NOT `dart:ui.Rect` — so the OCR
/// result can live in the domain without dragging Flutter in.
class OcrElement extends Equatable {
  const OcrElement({
    required this.text,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final String text;
  final double left;
  final double top;
  final double width;
  final double height;

  @override
  List<Object?> get props => [text, left, top, width, height];
}
