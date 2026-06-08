import 'package:doc_scanner/features/scanner/presentation/widgets/camera_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget harness({
    required bool ready,
    required String coachText,
    required bool hasDocument,
    required int pageCount,
    VoidCallback? onCapture,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: CameraOverlay(
          ready: ready,
          coachText: coachText,
          hasDocument: hasDocument,
          autoCapture: false,
          flashOn: false,
          pageCount: pageCount,
          onCapture: onCapture ?? () {},
          onToggleFlash: () {},
          onToggleAuto: () {},
          onOpenReview: () {},
          onIdScan: () {},
        ),
      ),
    );
  }

  testWidgets('shows the page count and the coach mark text', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(ready: true, coachText: 'Ready ✓', hasDocument: true, pageCount: 3),
    );

    expect(find.text('3'), findsOneWidget);
    expect(find.text('Ready ✓'), findsOneWidget);
  });

  testWidgets('renders the provided coach text', (tester) async {
    await tester.pumpWidget(
      harness(
        ready: false,
        coachText: 'Point at a document',
        hasDocument: false,
        pageCount: 0,
      ),
    );

    expect(find.text('Point at a document'), findsOneWidget);
  });

  testWidgets('tapping the capture ring fires onCapture', (tester) async {
    var captured = false;
    await tester.pumpWidget(
      harness(
        ready: true,
        coachText: 'Ready ✓',
        hasDocument: true,
        pageCount: 0,
        onCapture: () => captured = true,
      ),
    );

    await tester.tap(find.byKey(const ValueKey('captureButton')));
    expect(captured, isTrue);
  });
}
