import 'package:flutter/material.dart';

/// Presentational camera chrome: flash toggle, auto-capture toggle, the capture
/// ring, a page-count chip, and the "hold steady" coach mark. All behaviour is
/// delegated up via callbacks so this widget stays trivially previewable.
class CameraOverlay extends StatelessWidget {
  const CameraOverlay({
    super.key,
    required this.ready,
    required this.coachText,
    required this.hasDocument,
    required this.autoCapture,
    required this.flashOn,
    required this.pageCount,
    required this.onCapture,
    required this.onToggleFlash,
    required this.onToggleAuto,
    required this.onOpenReview,
    required this.onIdScan,
  });

  /// True when every auto-capture precondition is met (big, steady, sharp) — the
  /// capture ring + coach mark go green.
  final bool ready;

  /// The guidance message to show (computed upstream from capture readiness).
  final String coachText;

  final bool hasDocument;
  final bool autoCapture;
  final bool flashOn;
  final int pageCount;
  final VoidCallback onCapture;
  final VoidCallback onToggleFlash;
  final VoidCallback onToggleAuto;
  final VoidCallback onOpenReview;
  final VoidCallback onIdScan;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        children: [
          // ── Top bar ──
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                _RoundIcon(
                  icon: flashOn ? Icons.flash_on : Icons.flash_off,
                  active: flashOn,
                  onTap: onToggleFlash,
                ),
                const Spacer(),
                _RoundIcon(
                  icon: Icons.badge_outlined,
                  label: 'ID',
                  onTap: onIdScan,
                ),
                const SizedBox(width: 8),
                _RoundIcon(
                  icon: Icons.crop_free,
                  active: autoCapture,
                  label: 'AUTO',
                  onTap: onToggleAuto,
                ),
              ],
            ),
          ),

          // ── Hold-steady coach mark ──
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: ready ? const Color(0xCC18A06F) : Colors.black54,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              coachText,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ),

          const Spacer(),

          // ── Bottom controls ──
          Padding(
            padding: const EdgeInsets.only(bottom: 28, left: 24, right: 24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Page-count → review.
                GestureDetector(
                  onTap: pageCount > 0 ? onOpenReview : null,
                  child: _Stack(pageCount: pageCount),
                ),

                // Capture ring — pulses green when stable.
                GestureDetector(
                  key: const ValueKey('captureButton'),
                  onTap: onCapture,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 78,
                    height: 78,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: ready ? const Color(0xFF2BFFB0) : Colors.white,
                        width: 5,
                      ),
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

                const SizedBox(width: 56), // visual balance for the stack
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Stack extends StatelessWidget {
  const _Stack({required this.pageCount});
  final int pageCount;
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56,
      height: 56,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.black45,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white30),
      ),
      child: pageCount == 0
          ? const Icon(Icons.photo_library_outlined, color: Colors.white70)
          : Text(
              '$pageCount',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({
    required this.icon,
    required this.onTap,
    this.active = false,
    this.label,
  });
  final IconData icon;
  final VoidCallback onTap;
  final bool active;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: active ? const Color(0xCC18A06F) : Colors.black45,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 20),
            if (label != null) ...[
              const SizedBox(width: 6),
              Text(
                label!,
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
