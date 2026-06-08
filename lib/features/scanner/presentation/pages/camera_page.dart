import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/constants/app_constants.dart';
import '../bloc/scanner_bloc.dart';
import '../widgets/camera_overlay.dart';
import '../widgets/edge_overlay_painter.dart';
import '../../data/datasources/camera_frame_converter.dart';
import 'edit_page.dart';
import 'id_scan_page.dart';
import 'review_page.dart';

/// Live scanning screen. Owns the [CameraController] + its lifecycle; the bloc
/// only ever receives plugin-free luma frames.
class CameraPage extends StatefulWidget {
  const CameraPage({super.key});
  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> with WidgetsBindingObserver {
  static const _converter = CameraFrameConverter();

  CameraController? _controller;
  bool _streaming = false;
  bool _isCapturing = false;
  bool _flashOn = false;
  bool _permissionDenied = false;

  /// Widget-space position of the last focus tap (drives the reticle); null when
  /// the reticle has faded. [_focusTick] re-keys the reticle so each tap
  /// restarts its animation and so a stale auto-hide can't clear a newer one.
  Offset? _focusPoint;
  int _focusTick = 0;

  /// True while exposure + focus are LOCKED (long-press). A short tap clears it.
  bool _aeAfLocked = false;

  /// Auto-capture re-arm guard: set true right after a hands-free capture so the
  /// SAME document (still stable in frame) can't fire a duplicate. Re-armed only
  /// when the document leaves the frame, giving natural one-shot-per-page scans.
  bool _autoDisarmed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _setup();
  }

  Future<void> _setup() async {
    // 1. Runtime permission (Android 6+/iOS).
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      setState(() => _permissionDenied = true);
      return;
    }
    await _initCamera();
  }

  Future<void> _initCamera() async {
    final cameras = await availableCameras();
    final back = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );

    final controller = CameraController(
      back,
      // veryHigh (≈2160p), NOT max: at max the device must juggle a huge
      // preview + YUV image-stream + capture surface simultaneously, which on
      // many phones exceeds the Camera2 surface budget — the preview blanks
      // while the stream still runs, and full-res stills (50–108 MP) make the
      // pure-Dart enhance/compose isolates thrash. veryHigh keeps text crisp.
      ResolutionPreset.veryHigh,
      enableAudio: false,
      // Pick the stream format we know how to convert per platform.
      imageFormatGroup: Platform.isAndroid
          ? ImageFormatGroup.yuv420
          : ImageFormatGroup.bgra8888,
    );

    await controller.initialize();
    // Lock orientation so the frame→preview rotation stays constant.
    await controller.lockCaptureOrientation(DeviceOrientation.portraitUp);
    // Continuous autofocus + auto-exposure so live framing AND captures stay
    // sharp (some devices don't default to continuous AF).
    try {
      await controller.setFocusMode(FocusMode.auto);
      await controller.setExposureMode(ExposureMode.auto);
    } catch (_) {
      // Unsupported on some cameras — safe to ignore.
    }

    if (!mounted) {
      await controller.dispose();
      return;
    }
    _controller = controller;
    await _startStream();
    if (mounted) {
      context.read<ScannerBloc>().add(const ScannerStarted());
      setState(() {});
    }
  }

  Future<void> _startStream() async {
    final c = _controller;
    if (c == null || _streaming) return;
    _streaming = true;
    await c.startImageStream((CameraImage image) {
      if (_isCapturing) return; // ignore frames mid-capture
      // Convert on the platform thread callback, then hand a plain buffer to
      // the bloc, which throttles + drops as needed.
      final frame = _converter.convert(image);
      if (!mounted) return;
      context.read<ScannerBloc>().add(
            CameraFrameReceived(
              luma: frame.bytes,
              width: frame.width,
              height: frame.height,
            ),
          );
    });
  }

  Future<void> _stopStream() async {
    final c = _controller;
    if (c == null || !_streaming) return;
    _streaming = false;
    await c.stopImageStream();
  }

  // ── Lifecycle: free the camera when backgrounded, restore on resume ──
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _stopStream();
      c.dispose();
      _controller = null;
    } else if (state == AppLifecycleState.resumed) {
      _initCamera();
    }
  }

  /// Normalize a widget-space tap into the camera's 0..1 point space. NOTE:
  /// under the cover-crop full-bleed preview this is a close approximation; for
  /// pixel-exact mapping you'd invert the cover scale + sensor rotation —
  /// overkill for AF/AE, which converge on a region anyway.
  Offset _normalizedPoint(Offset widgetPos) {
    final size = MediaQuery.of(context).size;
    return Offset(
      (widgetPos.dx / size.width).clamp(0.0, 1.0),
      (widgetPos.dy / size.height).clamp(0.0, 1.0),
    );
  }

  /// Short tap: focus + expose at the point in AUTO mode (and release any
  /// existing AE/AF lock). `onTapUp` (not `onTapDown`) so taps the on-screen
  /// controls win in the gesture arena never fire a stray focus.
  Future<void> _handleFocusTap(Offset widgetPos) async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final norm = _normalizedPoint(widgetPos);

    setState(() {
      _focusPoint = widgetPos;
      _focusTick++;
    });

    try {
      // Guard with the capability flags — many front cameras reject points.
      if (c.value.exposurePointSupported) {
        await c.setExposurePoint(norm);
        await c.setExposureMode(ExposureMode.auto);
      }
      if (c.value.focusPointSupported) {
        await c.setFocusPoint(norm);
        await c.setFocusMode(FocusMode.auto); // re-converge at the new point
      }
    } catch (_) {
      // Some devices throw on unsupported point AF/AE — keep the reticle, ignore.
    }

    if (_aeAfLocked && mounted) setState(() => _aeAfLocked = false);

    // Auto-hide the reticle unless a newer tap superseded it OR a lock is active.
    final tick = _focusTick;
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted && _focusTick == tick && !_aeAfLocked) {
        setState(() => _focusPoint = null);
      }
    });
  }

  /// Long-press: LOCK exposure + focus at the point (AE/AF lock, like a pro
  /// camera). The reticle stays put + turns solid; a later short tap unlocks.
  Future<void> _handleLockFocus(Offset widgetPos) async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final norm = _normalizedPoint(widgetPos);

    setState(() {
      _focusPoint = widgetPos;
      _focusTick++;
    });

    try {
      if (c.value.exposurePointSupported) {
        await c.setExposurePoint(norm);
        await c.setExposureMode(ExposureMode.locked);
      }
      if (c.value.focusPointSupported) {
        await c.setFocusPoint(norm);
        await c.setFocusMode(FocusMode.locked);
      }
      await HapticFeedback.selectionClick();
      if (mounted) setState(() => _aeAfLocked = true);
    } catch (_) {
      // Locking unsupported on this device — leave modes as-is.
    }
    // Deliberately NO auto-hide: the reticle persists to signal the lock.
  }

  Future<void> _toggleFlash() async {
    final c = _controller;
    if (c == null) return;
    _flashOn = !_flashOn;
    await c.setFlashMode(_flashOn ? FlashMode.torch : FlashMode.off);
    setState(() {});
  }

  Future<void> _capture() async {
    final c = _controller;
    if (c == null || _isCapturing) return;

    // Decide hands-free BEFORE the shot — readiness changes the moment we stop
    // streaming. AUTO + a fully-ready quad (big, steady, sharp) ⇒ let the bloc
    // attempt auto-crop.
    final bloc = context.read<ScannerBloc>();
    final wasAuto = bloc.state.autoCapture && bloc.state.readyToCapture;

    setState(() => _isCapturing = true);
    try {
      await _stopStream();
      await HapticFeedback.mediumImpact(); // tactile shutter
      final file = await c.takePicture();
      if (!mounted) return;

      bloc.add(StillCaptured(file.path, wasAuto: wasAuto));

      // Await the bloc's decision for THIS capture: a terminal state.
      // (`processing` is intermediate and skipped by the predicate.) The timeout
      // guards against a stuck pipeline so the stream always resumes.
      final outcome = await bloc.stream
          .firstWhere(
            (s) =>
                s.status == ScannerStatus.capturing ||
                s.status == ScannerStatus.documentReady ||
                s.status == ScannerStatus.failure,
          )
          .timeout(const Duration(seconds: 30), onTimeout: () => bloc.state);
      if (!mounted) return;

      if (outcome.status == ScannerStatus.capturing &&
          outcome.capturedPath != null) {
        // Low-confidence or manual capture → review/adjust on the edit screen.
        await Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const EditPage()));
      } else if (outcome.status == ScannerStatus.failure) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(outcome.failure?.message ?? 'Capture failed')),
        );
      } else {
        // Auto-cropped + added — confirm with a light haptic, stay on camera.
        await HapticFeedback.lightImpact();
      }
    } finally {
      // Resume live scanning (after returning from the edit screen, if shown).
      _isCapturing = false;
      if (mounted) {
        await _startStream();
        setState(() {});
      }
    }
  }

  /// Launch the dedicated ID-card flow. We fully release our camera first so the
  /// ID page can open its own controller (only one can be active), then restore
  /// the live scanner on return.
  Future<void> _openIdMode() async {
    if (_isCapturing) return;
    await _stopStream();
    await _controller?.dispose();
    _controller = null;
    if (mounted) setState(() {});
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const IdScanPage()),
    );
    if (mounted) await _initCamera();
  }

  /// The coach-mark message for the current auto-capture readiness — tells the
  /// user exactly what's holding capture back (size, steadiness, or focus).
  String _coachText(ScannerState s) => switch (s.readiness) {
        CaptureReadiness.noDocument => 'Point at a document',
        CaptureReadiness.tooSmall => 'Move closer to the page',
        CaptureReadiness.notSteady => 'Hold steady…',
        CaptureReadiness.blurry => 'Hold still — focusing',
        CaptureReadiness.ready => s.autoCapture ? 'Capturing…' : 'Ready ✓',
      };

  /// Clockwise quarter-turns to align the sensor frame with the portrait
  /// preview, + whether to mirror (front camera).
  ({int turns, bool mirror}) _orientation() {
    final d = _controller?.description;
    final turns = ((d?.sensorOrientation ?? 90) ~/ 90) & 3;
    final mirror = d?.lensDirection == CameraLensDirection.front;
    return (turns: turns, mirror: mirror);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_permissionDenied) return const _PermissionDenied();
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final o = _orientation();

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Full-bleed preview (BoxFit.cover via the standard scale trick) — the
          // overlay painter assumes this same cover mapping. Wrapped in a
          // translucent tap layer for tap-to-focus/expose.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTapUp: (d) => _handleFocusTap(d.localPosition),
              onLongPressStart: (d) => _handleLockFocus(d.localPosition),
              child: _FullBleedPreview(controller: c),
            ),
          ),

          // Live edge overlay — turns green only when the quad is fully ready.
          BlocBuilder<ScannerBloc, ScannerState>(
            buildWhen: (a, b) =>
                a.detectedQuad != b.detectedQuad ||
                a.readyToCapture != b.readyToCapture,
            builder: (context, state) {
              final quad = state.detectedQuad;
              if (quad == null) return const SizedBox.shrink();
              return CustomPaint(
                painter: EdgeOverlayPainter(
                  quad: quad,
                  imageSize: Size(
                    state.frameWidth.toDouble(),
                    state.frameHeight.toDouble(),
                  ),
                  quarterTurns: o.turns,
                  mirror: o.mirror,
                  isStable: state.readyToCapture,
                ),
              );
            },
          ),

          // Focus reticle (above the preview, below the controls).
          if (_focusPoint != null)
            _FocusReticle(
              key: ValueKey(_focusTick),
              position: _focusPoint!,
              locked: _aeAfLocked,
            ),

          // Controls + auto-capture trigger.
          BlocConsumer<ScannerBloc, ScannerState>(
            listenWhen: (a, b) =>
                a.readyToCapture != b.readyToCapture ||
                (a.detectedQuad == null) != (b.detectedQuad == null),
            listener: (context, state) {
              // Ignore the transient quad-clear emitted during capture/processing.
              if (_isCapturing) return;
              if (state.detectedQuad == null) {
                _autoDisarmed = false; // document left frame → re-arm
                return;
              }
              // Hands-free: fire ONCE the document is big, steady AND in focus;
              // stay disarmed until a new document appears so we never double-
              // capture the same page.
              if (state.autoCapture && state.readyToCapture && !_autoDisarmed) {
                _autoDisarmed = true;
                _capture();
              }
            },
            builder: (context, state) {
              return CameraOverlay(
                ready: state.readyToCapture,
                coachText: _coachText(state),
                hasDocument: state.hasDocumentInView,
                autoCapture: state.autoCapture,
                flashOn: _flashOn,
                pageCount: state.pages.length,
                onCapture: _capture,
                onToggleFlash: _toggleFlash,
                onToggleAuto: () => context.read<ScannerBloc>().add(
                      AutoCaptureToggled(!state.autoCapture),
                    ),
                onOpenReview: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const ReviewPage())),
                onIdScan: _openIdMode,
              );
            },
          ),

          // ── TEMPORARY on-screen detection debug readout ──
          // Confirms which build is installed (`build <tag>`) and shows the live
          // detector result every frame: "<WxH> c=<contours> big=<largest area %>
          // none|OK", or "ERR <msg>" if a cv call throws. Gated by a flag so it's
          // a one-line removal once detection is dialled in.
          if (AppConstants.showDetectionDebug)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: BlocBuilder<ScannerBloc, ScannerState>(
                    buildWhen: (a, b) => a.debugInfo != b.debugInfo,
                    builder: (context, state) => Container(
                      margin: const EdgeInsets.only(top: 92),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      color: Colors.black.withValues(alpha: 0.6),
                      child: Text(
                        'build ${AppConstants.buildTag}  '
                        '${state.debugInfo ?? "(no frames yet)"}',
                        style: const TextStyle(
                          color: Color(0xFF6FE0B0),
                          fontSize: 11,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The well-known full-screen camera trick: scale the aspect-correct preview up
/// until it covers the screen (center-crop), matching the painter's cover map.
class _FullBleedPreview extends StatelessWidget {
  const _FullBleedPreview({required this.controller});
  final CameraController controller;
  @override
  Widget build(BuildContext context) {
    final value = controller.value;
    final size = MediaQuery.of(context).size;
    final previewAspect = value.aspectRatio;
    // Guard against a degenerate aspect ratio mid-(re)initialisation, which
    // would otherwise scale the preview off-screen (a blank screen).
    if (!value.isInitialized ||
        previewAspect <= 0 ||
        previewAspect.isNaN ||
        size.shortestSide == 0) {
      return Center(child: CameraPreview(controller));
    }
    var scale = size.aspectRatio * previewAspect;
    if (scale < 1) scale = 1 / scale;
    return Transform.scale(
      scale: scale,
      child: Center(child: CameraPreview(controller)),
    );
  }
}

/// A focus reticle: a square that snaps in (scale 1.5→1.0) at the tap point.
/// Re-keyed by the parent on each tap so the animation restarts. When [locked],
/// it turns solid and carries an "AE/AF LOCK" badge, and the parent keeps it on
/// screen until the lock is released.
class _FocusReticle extends StatelessWidget {
  const _FocusReticle({super.key, required this.position, this.locked = false});
  final Offset position;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    const s = 76.0;
    final color = locked ? const Color(0xFFFFC107) : const Color(0xFFFFD54F);
    return Positioned(
      left: position.dx - s / 2,
      top: position.dy - s / 2,
      child: IgnorePointer(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 1.5, end: 1.0),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              builder: (_, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: Container(
                width: s,
                height: s,
                decoration: BoxDecoration(
                  border: Border.all(color: color, width: locked ? 3 : 2),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
            if (locked)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                color: color,
                child: const Text(
                  'AE/AF LOCK',
                  style: TextStyle(
                    color: Colors.black,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PermissionDenied extends StatelessWidget {
  const _PermissionDenied();
  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.no_photography, size: 48),
            SizedBox(height: 12),
            Text('Camera permission is required to scan.'),
            SizedBox(height: 12),
            FilledButton(
              onPressed: openAppSettings,
              child: Text('Open settings'),
            ),
          ],
        ),
      ),
    );
  }
}
