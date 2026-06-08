import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/entities/document_page.dart';
import '../../domain/entities/quadrilateral.dart';
import '../bloc/scanner_bloc.dart';
import '../widgets/corner_handles.dart';
import '../widgets/filter_preview.dart';

/// Frozen-capture editor: confirm/adjust the crop corners, pick a filter, rotate,
/// choose an output page size, then commit. New capture → [CornersConfirmed]
/// (append). Re-edit → [PageReEdited] (replace in place). The bloc warps +
/// enhances off-thread; we pop when ready.
class EditPage extends StatefulWidget {
  const EditPage({super.key, this.pageToEdit});

  /// Non-null when RE-editing an existing page from the review screen: seed from
  /// it and replace it on confirm. Null when confirming a freshly captured still.
  final DocumentPage? pageToEdit;

  bool get isReEdit => pageToEdit != null;

  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
  Quadrilateral? _corners;
  late FilterType _filter;
  late PaperSize _paperSize;
  int _quarterTurns = 0;
  Size? _imageSize;
  bool _submitting = false;

  /// Per-filter preview paths, mirrored from the bloc into local state via a
  /// [BlocListener] so a plain `setState` (filter tap) AND thumbnail arrival both
  /// drive the live preview — no reliance on nested BlocBuilder rebuild timing.
  Map<FilterType, String> _thumbs = const {};

  /// Source still: the page's ORIGINAL capture when re-editing, else the freshly
  /// captured still parked in the bloc.
  String get _imagePath =>
      widget.pageToEdit?.originalImagePath ??
      context.read<ScannerBloc>().state.capturedPath ??
      '';

  @override
  void initState() {
    super.initState();
    _filter = widget.pageToEdit?.filter ?? FilterType.auto;
    _paperSize = widget.pageToEdit?.paperSize ?? PaperSize.auto;
    _quarterTurns = widget.pageToEdit?.quarterTurns ?? 0;
    _thumbs = context.read<ScannerBloc>().state.filterThumbnails;
    _resolve();
    // Kick off background generation of the filter previews for this still.
    final path = _imagePath;
    if (path.isNotEmpty) {
      context.read<ScannerBloc>().add(ThumbnailsRequested(path));
    }
  }

  /// Load the still's pixel dimensions, then seed corners: the page's saved
  /// corners (re-edit), else the bloc's re-detected quad, else an inset default.
  Future<void> _resolve() async {
    // Read the bloc BEFORE the await so we never touch BuildContext across the
    // async gap.
    final seedFromBloc = context.read<ScannerBloc>().state.initialQuad;
    final size = await _imageDimensions(_imagePath);
    if (!mounted) return;
    final seed = widget.pageToEdit?.corners ?? seedFromBloc;
    setState(() {
      _imageSize = size;
      _corners = seed ?? _defaultQuad(size);
    });
  }

  Quadrilateral _defaultQuad(Size s) {
    final ix = s.width * 0.08, iy = s.height * 0.08;
    return Quadrilateral(
      topLeft: PointD(ix, iy),
      topRight: PointD(s.width - ix, iy),
      bottomRight: PointD(s.width - ix, s.height - iy),
      bottomLeft: PointD(ix, s.height - iy),
    );
  }

  void _confirm() {
    final corners = _corners;
    if (corners == null || _submitting) return;
    setState(() => _submitting = true);
    final bloc = context.read<ScannerBloc>();
    final page = widget.pageToEdit;
    if (page != null) {
      // Re-edit: replace the existing page in place.
      bloc.add(
        PageReEdited(
          pageId: page.id,
          corners: corners,
          filter: _filter,
          quarterTurns: _quarterTurns,
          paperSize: _paperSize,
        ),
      );
    } else {
      // New capture: append a page.
      bloc.add(
        CornersConfirmed(
          imagePath: _imagePath,
          corners: corners,
          filter: _filter,
          quarterTurns: _quarterTurns,
          paperSize: _paperSize,
        ),
      );
    }
  }

  void _rotateRight() {
    if (_submitting) return;
    setState(() => _quarterTurns = (_quarterTurns + 1) % 4);
  }

  void _rotateLeft() {
    if (_submitting) return;
    setState(() => _quarterTurns = (_quarterTurns + 3) % 4); // −90° ≡ +270°
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text(widget.isReEdit ? 'Re-edit page' : 'Adjust & enhance'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Cancel',
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.rotate_left),
            tooltip: 'Rotate left',
            onPressed: _submitting ? null : _rotateLeft,
          ),
          IconButton(
            icon: const Icon(Icons.rotate_right),
            tooltip: 'Rotate right',
            onPressed: _submitting ? null : _rotateRight,
          ),
          PopupMenuButton<PaperSize>(
            icon: const Icon(Icons.aspect_ratio),
            tooltip: 'Page size: ${_paperSizeLabel(_paperSize)}',
            initialValue: _paperSize,
            onSelected: _submitting
                ? null
                : (s) => setState(() => _paperSize = s),
            itemBuilder: (context) => [
              for (final s in PaperSize.values)
                PopupMenuItem<PaperSize>(
                  value: s,
                  child: Row(
                    children: [
                      Icon(
                        s == _paperSize
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Text(_paperSizeLabel(s)),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
      body: MultiBlocListener(
        listeners: [
          // Pop when the warp+enhance finishes; surface failures inline.
          BlocListener<ScannerBloc, ScannerState>(
            listenWhen: (a, b) => a.status != b.status,
            listener: (context, state) {
              if (state.status == ScannerStatus.documentReady && _submitting) {
                Navigator.of(context).pop();
              } else if (state.status == ScannerStatus.failure) {
                setState(() => _submitting = false);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(state.failure?.message ?? 'Failed')),
                );
              }
            },
          ),
          // Mirror generated filter previews into local state for the live view.
          BlocListener<ScannerBloc, ScannerState>(
            listenWhen: (a, b) => a.filterThumbnails != b.filterThumbnails,
            listener: (context, state) =>
                setState(() => _thumbs = state.filterThumbnails),
          ),
        ],
        child: Stack(
          children: [
            Column(
              children: [
                Expanded(
                  child: (_imageSize == null || _corners == null)
                      ? const Center(child: CircularProgressIndicator())
                      : _buildPreview(),
                ),

                // ── Filter carousel (live processed previews) ──
                SizedBox(
                  height: 120,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      for (final f in FilterType.values)
                        FilterPreview(
                          filter: f,
                          // Real per-filter preview once generated; the raw
                          // still is the instant fallback while it's pending.
                          thumbnailPath: _thumbs[f] ?? _imagePath,
                          selected: _filter == f,
                          onTap: () => setState(() => _filter = f),
                        ),
                    ],
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  child: Row(
                    children: [
                      // Retake only makes sense for a fresh capture — pop back to
                      // the camera and discard this still.
                      if (!widget.isReEdit) ...[
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _submitting
                                ? null
                                : () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.replay),
                            label: const Text('Retake'),
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _submitting ? null : _confirm,
                          icon: const Icon(Icons.check),
                          label: Text(
                            widget.isReEdit ? 'Save changes' : 'Add page',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_submitting)
              const Positioned.fill(
                child: ColoredBox(
                  color: Colors.black54,
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The live crop+filter preview. The whole editor is wrapped in a [RotatedBox]
  /// so the document appears in its chosen orientation; the crop corners stay in
  /// the ORIGINAL image's pixel space (RotatedBox transforms pointer events), so
  /// the rotation is applied to the OUTPUT only, at warp time.
  Widget _buildPreview() {
    final preview = _filter == FilterType.original
        ? _imagePath
        : (_thumbs[_filter] ?? _imagePath);
    return RotatedBox(
      quarterTurns: _quarterTurns,
      child: CropEditor(
        // Key on the preview path so switching filters reliably swaps the image.
        key: ValueKey(preview),
        imagePath: preview,
        imageSize: _imageSize!,
        initialCorners: _corners!,
        onChanged: (q) => _corners = q,
      ),
    );
  }
}

String _paperSizeLabel(PaperSize s) => switch (s) {
      PaperSize.auto => 'Auto',
      PaperSize.original => 'Original',
      PaperSize.a4 => 'A4',
      PaperSize.letter => 'Letter',
      PaperSize.legal => 'Legal',
    };

/// Resolve a file image's intrinsic pixel size without decoding it ourselves.
Future<Size> _imageDimensions(String path) async {
  final completer = Completer<Size>();
  final stream = FileImage(File(path)).resolve(const ImageConfiguration());
  late final ImageStreamListener listener;
  listener = ImageStreamListener((info, _) {
    completer.complete(
      Size(info.image.width.toDouble(), info.image.height.toDouble()),
    );
    stream.removeListener(listener);
  }, onError: (e, _) => completer.completeError(e));
  stream.addListener(listener);
  return completer.future;
}
