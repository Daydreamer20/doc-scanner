/// The file type an export produces.
enum ExportFormat { pdf, image, word }

/// Output quality preset. Maps to a longest-edge pixel cap + JPEG quality, so
/// "Small" makes lighter files for sharing and "Regular" keeps print fidelity.
enum ExportQuality { small, medium, regular }

extension ExportQualitySpec on ExportQuality {
  /// Longest-edge pixel cap applied to each page image before encoding.
  int get maxDimension => switch (this) {
        ExportQuality.small => 1240, //  ~150 DPI on A4
        ExportQuality.medium => 1754, // ~210 DPI on A4
        ExportQuality.regular => 2480, // ~300 DPI on A4
      };

  /// JPEG encode quality (0–100).
  int get jpegQuality => switch (this) {
        ExportQuality.small => 70,
        ExportQuality.medium => 82,
        ExportQuality.regular => 92,
      };

  String get label => switch (this) {
        ExportQuality.small => 'Small',
        ExportQuality.medium => 'Medium',
        ExportQuality.regular => 'Regular',
      };
}

extension ExportFormatLabel on ExportFormat {
  String get label => switch (this) {
        ExportFormat.pdf => 'PDF',
        ExportFormat.image => 'Image',
        ExportFormat.word => 'Word',
      };

  String get fileExtension => switch (this) {
        ExportFormat.pdf => 'pdf',
        ExportFormat.image => 'jpg',
        ExportFormat.word => 'docx',
      };
}
