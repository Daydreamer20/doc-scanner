import 'package:doc_scanner/features/scanner/presentation/widgets/camera_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget harness({
    required bool isStable,
    required bool hasDocument,
    required int pageCount,
    VoidCallback? onCapture,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: CameraOverlay(
          isStable: isStable,
          hasDocument: hasDocument,
          autoCapture: false,
          flashOn: false,
          pageCount: pageCount,
          onCapture: onCapture ?? () {},
          onToggleFlash: () {},
          onToggleAuto: () {},
          onOpenReview: () {},
        ),
      ),
    );
  }

  testWidgets('shows the page count and the locked-on coach mark', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(isStable: true, hasDocument: true, pageCount: 3),
    );

    expect(find.text('3'), findsOneWidget);
    expect(find.text('Hold steady ✓'), findsOneWidget);
  });

  testWidgets('prompts to point at a document when none is detected', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(isStable: false, hasDocument: false, pageCount: 0),
    );

    expect(find.text('Point at a document'), findsOneWidget);
  });

  testWidgets('tapping the capture ring fires onCapture', (tester) async {
    var captured = false;
    await tester.pumpWidget(
      harness(
        isStable: true,
        hasDocument: true,
        pageCount: 0,
        onCapture: () => captured = true,
      ),
    );

    await tester.tap(find.byKey(const ValueKey('captureButton')));
    expect(captured, isTrue);
  });
}
