import 'dart:io';

import 'package:flutter/material.dart';

import '../../domain/entities/quadrilateral.dart';

/// Frozen-capture crop editor: shows the still with four draggable corner pucks
/// and a magnifier loupe so the user can place corners pixel-precisely. Emits an
/// updated [Quadrilateral] (in IMAGE-pixel space) on every drag.
///
/// The captured still is already upright (takePicture bakes in orientation), so
/// — unlike the live overlay — there is no rotation here, only a `BoxFit.contain`
/// map between displayed pixels and image pixels.
class CropEditor extends StatefulWidget {
  const CropEditor({
    super.key,
    required this.imagePath,
    required this.imageSize,
    required this.initialCorners,
    required this.onChanged,
  });

  final String imagePath;

  /// Pixel dimensions of the image on disk.
  final Size imageSize;
  final Quadrilateral initialCorners;
  final ValueChanged<Quadrilateral> onChanged;

  @override
  State<CropEditor> createState() => _CropEditorState();
}

class _CropEditorState extends State<CropEditor> {
  // Corners kept in IMAGE-pixel space, in fixed TL,TR,BR,BL slots so a handle
  // keeps its identity while dragging (we deliberately do NOT re-order here).
  late List<Offset> _img;
  int? _active;
  Offset? _loupeAt; // widget-space position to magnify

  @override
  void initState() {
    super.initState();
    final c = widget.initialCorners.corners;
    _img = c.map((p) => Offset(p.x, p.y)).toList();
  }

  Quadrilateral get _quad => Quadrilateral(
        topLeft: PointD(_img[0].dx, _img[0].dy),
        topRight: PointD(_img[1].dx, _img[1].dy),
        bottomRight: PointD(_img[2].dx, _img[2].dy),
        bottomLeft: PointD(_img[3].dx, _img[3].dy),
      );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final box = constraints.biggest;
        final fit = _containRect(widget.imageSize, box);

        Offset toWidget(Offset imgPx) => Offset(
              fit.left + imgPx.dx * fit.scale,
              fit.top + imgPx.dy * fit.scale,
            );
        Offset toImage(Offset w) => Offset(
              ((w.dx - fit.left) / fit.scale)
                  .clamp(0.0, widget.imageSize.width),
              ((w.dy - fit.top) / fit.scale)
                  .clamp(0.0, widget.imageSize.height),
            );

        final widgetPts = _img.map(toWidget).toList();

        return Stack(
          children: [
            Positioned.fill(
              child: Image.file(File(widget.imagePath), fit: BoxFit.contain),
            ),

            // Connecting polygon + shaded outside-crop region.
            Positioned.fill(
              child: CustomPaint(painter: _CropPainter(widgetPts)),
            ),

            // Draggable pucks.
            for (var i = 0; i < 4; i++)
              Positioned(
                left: widgetPts[i].dx - 22,
                top: widgetPts[i].dy - 22,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onPanStart: (_) => setState(() {
                    _active = i;
                    _loupeAt = widgetPts[i];
                  }),
                  onPanUpdate: (d) => setState(() {
                    final next = widgetPts[i] + d.delta;
                    _img[i] = toImage(next);
                    _loupeAt = next;
                    widget.onChanged(_quad);
                  }),
                  onPanEnd: (_) => setState(() {
                    _active = null;
                    _loupeAt = null;
                  }),
                  child: _Puck(active: _active == i),
                ),
              ),

            // Magnifier loupe, offset above the finger so it isn't occluded.
            if (_loupeAt != null)
              Positioned(
                left: _loupeAt!.dx - 50,
                top: _loupeAt!.dy - 130,
                child: const IgnorePointer(
                  child: RawMagnifier(
                    size: Size(100, 100),
                    magnificationScale: 2.0,
                    decoration: MagnifierDecoration(
                      shape: CircleBorder(
                        side: BorderSide(color: Colors.white, width: 2),
                      ),
                    ),
                    // The loupe floats 80px above the finger (it sits at
                    // dy-130 with a 100px height → its centre is at dy-80). A
                    // +80 focal offset pulls the magnified region back DOWN onto
                    // the actual fingertip/corner.
                    focalPointOffset: Offset(0, 80),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// BoxFit.contain geometry: the scale + top-left offset of the image inside
  /// the available box.
  _Fit _containRect(Size img, Size box) {
    final scale = (box.width / img.width) < (box.height / img.height)
        ? box.width / img.width
        : box.height / img.height;
    final dispW = img.width * scale;
    final dispH = img.height * scale;
    return _Fit(
      scale: scale,
      left: (box.width - dispW) / 2,
      top: (box.height - dispH) / 2,
    );
  }
}

class _Fit {
  const _Fit({required this.scale, required this.left, required this.top});
  final double scale;
  final double left;
  final double top;
}

class _Puck extends StatelessWidget {
  const _Puck({required this.active});
  final bool active;
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      child: Container(
        width: active ? 20 : 16,
        height: active ? 20 : 16,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFF35E0A1), width: 3),
        ),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  _CropPainter(this.pts);
  final List<Offset> pts;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addPolygon(pts, true);

    // Dim everything outside the crop quad (even-odd fill of full-rect minus quad).
    final outside = Path()
      ..addRect(Offset.zero & size)
      ..addPolygon(pts, true)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(outside, Paint()..color = Colors.black54);

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xFF35E0A1),
    );
  }

  @override
  bool shouldRepaint(covariant _CropPainter old) => old.pts != pts;
}
