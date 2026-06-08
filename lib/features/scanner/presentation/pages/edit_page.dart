import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/entities/document_page.dart';
import '../../domain/entities/quadrilateral.dart';
import '../bloc/scanner_bloc.dart';
import '../widgets/corner_handles.dart';
import '../widgets/filter_preview.dart';

/// Frozen-capture editor: confirm/adjust the crop corners, pick a filter, then
/// commit. New capture → [CornersConfirmed] (append). Re-edit → [PageReEdited]
/// (replace in place). The bloc warps + enhances off-thread; we pop when ready.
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
  Size? _imageSize;
  bool _submitting = false;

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
    _resolve();
    // Kick off background generation of the four filter previews for this still.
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
        PageReEdited(pageId: page.id, corners: corners, filter: _filter),
      );
    } else {
      // New capture: append a page.
      bloc.add(
        CornersConfirmed(
          imagePath: _imagePath,
          corners: corners,
          filter: _filter,
        ),
      );
    }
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
      ),
      body: BlocListener<ScannerBloc, ScannerState>(
        // Pop when the warp+enhance finishes; surface failures inline.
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
        child: Stack(
          children: [
            Column(
              children: [
                Expanded(
                  child: (_imageSize == null || _corners == null)
                      ? const Center(child: CircularProgressIndicator())
                      : BlocBuilder<ScannerBloc, ScannerState>(
                          buildWhen: (a, b) =>
                              a.filterThumbnails != b.filterThumbnails,
                          builder: (context, state) {
                            // Live filter preview: the main image reflects the
                            // selected filter (raw still for Original, or while
                            // the processed preview is still generating).
                            final preview = _filter == FilterType.original
                                ? _imagePath
                                : (state.filterThumbnails[_filter] ?? _imagePath);
                            return CropEditor(
                              imagePath: preview,
                              imageSize: _imageSize!,
                              initialCorners: _corners!,
                              onChanged: (q) => _corners = q,
                            );
                          },
                        ),
                ),

                // ── Filter carousel (live processed previews) ──
                SizedBox(
                  height: 120,
                  child: BlocBuilder<ScannerBloc, ScannerState>(
                    buildWhen: (a, b) =>
                        a.filterThumbnails != b.filterThumbnails,
                    builder: (context, state) {
                      return ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        children: [
                          for (final f in FilterType.values)
                            FilterPreview(
                              filter: f,
                              // Real per-filter preview once generated; the raw
                              // still is the instant fallback while it's pending.
                              thumbnailPath:
                                  state.filterThumbnails[f] ?? _imagePath,
                              selected: _filter == f,
                              onTap: () => setState(() => _filter = f),
                            ),
                        ],
                      );
                    },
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
}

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
