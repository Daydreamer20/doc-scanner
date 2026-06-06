import 'package:flutter/material.dart';

import '../../domain/entities/quadrilateral.dart';

/// Draws the live detected-document outline on top of the camera preview.
///
/// THE HARD PART is the coordinate transform. Detection runs on the raw camera
/// FRAME, whose buffer is in *sensor* orientation — almost always landscape
/// (e.g. 1280×720) even when the phone is held in portrait. The `CameraPreview`
/// widget rotates that image to match the device before display. So a quad in
/// frame coordinates must be put through the SAME rotation (and, for the front
/// camera, the same horizontal mirror) and then scaled to the on-screen preview
/// box before it lines up with what the user sees.
///
/// Pipeline per corner:  frame px → rotate(quarterTurns) → [mirror] → scale(cover) → center
class EdgeOverlayPainter extends CustomPainter {
  EdgeOverlayPainter({
    required this.quad,
    required this.imageSize,
    required this.quarterTurns,
    required this.mirror,
    required this.isStable,
  });

  /// Corners in raw frame (sensor) pixel space.
  final Quadrilateral quad;

  /// Raw frame dimensions, sensor orientation (width, height).
  final Size imageSize;

  /// Clockwise 90° turns to apply so the frame matches the on-screen preview.
  /// Derive as `(sensorOrientation - deviceRotationDegrees + 360) ~/ 90 % 4`;
  /// for a back camera with a portrait phone this is almost always 1.
  final int quarterTurns;

  /// Front camera previews are mirrored — flip X after rotating to match.
  final bool mirror;

  /// Drives the colour: dim accent while searching, solid green when locked.
  final bool isStable;

  @override
  void paint(Canvas canvas, Size size) {
    final pts =
        quad.corners.map((p) => _mapPoint(p, size)).toList(growable: false);

    final path = Path()..addPolygon(pts, true);

    // 1. Translucent fill so the user sees exactly what will be cropped.
    final fill = Paint()
      ..style = PaintingStyle.fill
      ..color = (isStable ? const Color(0xFF35E0A1) : const Color(0xFF35E0A1))
          .withValues(alpha: isStable ? 0.22 : 0.12);
    canvas.drawPath(path, fill);

    // 2. Bright border.
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeJoin = StrokeJoin.round
      ..color = isStable ? const Color(0xFF2BFFB0) : Colors.white;
    canvas.drawPath(path, stroke);

    // 3. Corner pucks — a quality cue and a hint that corners are the anchors.
    final dot = Paint()
      ..color = isStable ? const Color(0xFF2BFFB0) : Colors.white;
    for (final p in pts) {
      canvas.drawCircle(p, 7, dot);
    }
  }

  /// Maps a single point from frame pixel space to canvas (preview) space.
  Offset _mapPoint(PointD p, Size canvas) {
    final iw = imageSize.width;
    final ih = imageSize.height;

    // ── rotate clockwise by quarterTurns ──
    double rx, ry, rw, rh;
    switch (quarterTurns & 3) {
      case 1: // 90° CW
        rx = ih - p.y;
        ry = p.x;
        rw = ih;
        rh = iw;
        break;
      case 2: // 180°
        rx = iw - p.x;
        ry = ih - p.y;
        rw = iw;
        rh = ih;
        break;
      case 3: // 270° CW
        rx = p.y;
        ry = iw - p.x;
        rw = ih;
        rh = iw;
        break;
      default: // 0°
        rx = p.x;
        ry = p.y;
        rw = iw;
        rh = ih;
    }

    // ── mirror horizontally for the front camera ──
    if (mirror) rx = rw - rx;

    // ── scale with BoxFit.cover (full-bleed preview) + center the overflow ──
    // If your preview uses `contain`/AspectRatio WITHOUT cropping, swap `max`
    // for `min` here so the overlay matches the letter-boxed image.
    final scale = (canvas.width / rw) > (canvas.height / rh)
        ? canvas.width / rw
        : canvas.height / rh;
    final dx = (canvas.width - rw * scale) / 2;
    final dy = (canvas.height - rh * scale) / 2;

    return Offset(rx * scale + dx, ry * scale + dy);
  }

  @override
  bool shouldRepaint(covariant EdgeOverlayPainter old) =>
      old.quad != quad ||
      old.isStable != isStable ||
      old.imageSize != imageSize ||
      old.quarterTurns != quarterTurns ||
      old.mirror != mirror;
}
