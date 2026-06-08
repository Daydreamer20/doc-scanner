import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/scanner_bloc.dart';

/// Dedicated ID-card flow: capture the FRONT, then the BACK of a card, and the
/// bloc composes both (auto-cropped) onto one page. Owns its own short-lived
/// [CameraController]; the caller (CameraPage) releases its controller first so
/// only one is ever active.
class IdScanPage extends StatefulWidget {
  const IdScanPage({super.key});

  @override
  State<IdScanPage> createState() => _IdScanPageState();
}

class _IdScanPageState extends State<IdScanPage> {
  CameraController? _controller;
  String? _frontPath;
  bool _busy = false; // a takePicture() is in flight
  bool _processing = false; // bloc is composing the two cards
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final cameras = await availableCameras();
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final c = CameraController(
        back,
        // veryHigh, not max: bounds the still size so the pure-Dart auto-crop +
        // compose can't OOM-hang, and keeps the preview reliable.
        ResolutionPreset.veryHigh,
        enableAudio: false,
      );
      await c.initialize();
      await c.lockCaptureOrientation(DeviceOrientation.portraitUp);
      try {
        await c.setFocusMode(FocusMode.auto);
        await c.setExposureMode(ExposureMode.auto);
      } catch (_) {
        // Unsupported on some cameras — ignore.
      }
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _controller = c);
    } catch (e) {
      if (mounted) setState(() => _error = 'Camera error: $e');
    }
  }

  Future<void> _shutter() async {
    final c = _controller;
    if (c == null || _busy || _processing) return;
    setState(() => _busy = true);
    try {
      final bloc = context.read<ScannerBloc>();
      final file = await c.takePicture();
      if (!mounted) return;
      await HapticFeedback.mediumImpact();
      if (!mounted) return;
      if (_frontPath == null) {
        // Front captured → advance to the back.
        setState(() {
          _frontPath = file.path;
          _busy = false;
        });
      } else {
        // Back captured → compose. Pop happens on documentReady.
        setState(() => _processing = true);
        bloc.add(IdScanCaptured(_frontPath!, file.path));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Capture failed: $e';
        });
      }
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: const Text('Scan ID card'),
      ),
      body: BlocListener<ScannerBloc, ScannerState>(
        listenWhen: (a, b) => a.status != b.status,
        listener: (context, state) {
          if (!_processing) return;
          if (state.status == ScannerStatus.documentReady) {
            Navigator.of(context).pop();
          } else if (state.status == ScannerStatus.failure) {
            setState(() {
              _processing = false;
              _frontPath = null; // restart the flow
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(state.failure?.message ?? 'ID scan failed')),
            );
          }
        },
        child: _content(),
      ),
    );
  }

  Widget _content() {
    final c = _controller;
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
        ),
      );
    }
    if (c == null || !c.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }

    final step = _frontPath == null ? 'FRONT' : 'BACK';
    return Stack(
      fit: StackFit.expand,
      children: [
        _FullBleedPreview(controller: c),

        // ID-1 card guide frame (85.6 × 54 mm ≈ 1.585:1).
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: AspectRatio(
              aspectRatio: 1.585,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFF35E0A1), width: 3),
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ),

        // Instruction chip.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    _processing
                        ? 'Composing…'
                        : 'Align the $step of the ID, then tap',
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ),
              ),
            ),
          ),
        ),

        // Captured-front confirmation badge.
        if (_frontPath != null && !_processing)
          const Positioned(
            bottom: 120,
            left: 0,
            right: 0,
            child: Center(
              child: Chip(
                backgroundColor: Color(0xCC18A06F),
                label: Text(
                  'Front captured ✓',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ),
          ),

        // Shutter / progress.
        Positioned(
          bottom: 28,
          left: 0,
          right: 0,
          child: Center(
            child: _processing
                ? const CircularProgressIndicator()
                : GestureDetector(
                    onTap: _shutter,
                    child: Container(
                      width: 78,
                      height: 78,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 5),
                      ),
                      child: Center(
                        child: Container(
                          width: 58,
                          height: 58,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),

        if (_busy && !_processing)
          const Positioned.fill(child: ColoredBox(color: Colors.black26)),
      ],
    );
  }
}

/// Center-cropped full-screen preview (same cover trick as the main camera).
class _FullBleedPreview extends StatelessWidget {
  const _FullBleedPreview({required this.controller});
  final CameraController controller;
  @override
  Widget build(BuildContext context) {
    final value = controller.value;
    final size = MediaQuery.of(context).size;
    final previewAspect = value.aspectRatio;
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
