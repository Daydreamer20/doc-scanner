import 'dart:io';

import 'package:flutter/material.dart';

import '../../domain/entities/document_page.dart';

/// One tappable thumbnail in the horizontal filter carousel.
///
/// [thumbnailPath] is the actual per-filter preview generated once per capture
/// by `ImageProcessingDataSource.generateThumbnails` (downscaled + cached in the
/// temp dir, produced in an isolate). The edit screen passes the raw still as an
/// instant fallback until that map arrives.
class FilterPreview extends StatelessWidget {
  const FilterPreview({
    super.key,
    required this.filter,
    required this.thumbnailPath,
    required this.selected,
    required this.onTap,
  });

  final FilterType filter;
  final String thumbnailPath;
  final bool selected;
  final VoidCallback onTap;

  String get _label => switch (filter) {
        FilterType.original => 'Original',
        FilterType.auto => 'Auto',
        FilterType.grayscale => 'Gray',
        FilterType.blackAndWhite => 'B&W',
        FilterType.magicColor => 'Magic',
      };

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 64,
              height: 84,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: selected ? const Color(0xFF35E0A1) : Colors.white24,
                  width: selected ? 3 : 1,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              // In production, pass a per-filter PROCESSED thumbnail here
              // (generated once, downscaled, cached) so the carousel previews
              // the actual look. We show the raw still as a stand-in.
              child: Image.file(
                File(thumbnailPath),
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    const ColoredBox(color: Colors.white12),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _label,
              style: TextStyle(
                fontSize: 11,
                color: selected ? const Color(0xFF35E0A1) : Colors.white70,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
