import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../injection_container.dart';
import '../../domain/entities/export_options.dart';
import '../../domain/usecases/save_to_gallery.dart';
import '../bloc/scanner_bloc.dart';
import 'edit_page.dart';

/// Multi-page review: TAP a page to re-edit it (re-crop + re-filter via
/// [PageReEdited]), drag the handle to reorder, then export to a shareable PDF.
class ReviewPage extends StatelessWidget {
  const ReviewPage({super.key});

  Future<void> _export(BuildContext context) async {
    final result = await showDialog<
        ({
          String title,
          ExportFormat format,
          ExportQuality quality,
          bool searchable,
        })>(
      context: context,
      builder: (_) => const _ExportDialog(),
    );
    if (result == null || !context.mounted) return;
    context.read<ScannerBloc>().add(
          ExportRequested(
            result.title,
            format: result.format,
            quality: result.quality,
            searchable: result.searchable,
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Review')),
      body: BlocConsumer<ScannerBloc, ScannerState>(
        // When an export is ready, open the OS share sheet (scoped-storage safe —
        // we never write to public Downloads ourselves). PDF uses Printing's
        // preview; Image/Word go through the generic file share sheet.
        listenWhen: (a, b) => a.exportedFiles != b.exportedFiles,
        listener: (context, state) async {
          final files = state.exportedFiles;
          if (files.isEmpty) return;
          if (state.exportedFormat == ExportFormat.pdf) {
            await Printing.sharePdf(
              bytes: await File(files.first).readAsBytes(),
              filename: files.first.split(Platform.pathSeparator).last,
            );
          } else {
            await Share.shareXFiles(
              [for (final f in files) XFile(f)],
              subject: 'Scanned document',
            );
          }
        },
        builder: (context, state) {
          final pages = state.pages;
          if (pages.isEmpty) {
            return const Center(child: Text('No pages yet.'));
          }
          return Column(
            children: [
              Expanded(
                child: ReorderableListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: pages.length,
                  // Explicit handles so a TAP re-edits while a drag on the handle
                  // reorders — the default whole-tile drag would swallow taps.
                  buildDefaultDragHandles: false,
                  // TODO(reorder): migrate to onReorderItem (3.41+) — it adjusts
                  // newIndex itself, so the bloc's index fix-up would be removed.
                  // ignore: deprecated_member_use
                  onReorder: (oldI, newI) => context.read<ScannerBloc>().add(
                        PagesReordered(oldI, newI),
                      ),
                  itemBuilder: (context, i) {
                    final page = pages[i];
                    return Card(
                      key: ValueKey(page.id),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        leading: SizedBox(
                          width: 48,
                          height: 64,
                          child: Image.file(
                            File(page.displayPath),
                            fit: BoxFit.cover,
                          ),
                        ),
                        title: Text('Page ${i + 1}'),
                        subtitle: Text('${page.filter.name} · tap to re-edit'),
                        // Tap → re-open the editor seeded from this page.
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => EditPage(pageToEdit: page),
                          ),
                        ),
                        trailing: ReorderableDragStartListener(
                          index: i,
                          child: const Icon(Icons.drag_handle),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Save the processed page images straight to the device
                    // photo gallery (separate from PDF export).
                    SizedBox(
                      width: double.infinity,
                      child: _SaveToDeviceButton(
                        imagePaths: [for (final p in pages) p.displayPath],
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: state.status == ScannerStatus.exporting
                            ? null
                            : () => _export(context),
                        icon: state.status == ScannerStatus.exporting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.ios_share),
                        label: Text(
                          state.status == ScannerStatus.exporting
                              ? 'Exporting…'
                              : 'Export / Share (${pages.length} pages)',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog();
  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  final _controller = TextEditingController(text: 'Scan');
  ExportFormat _format = ExportFormat.pdf;
  ExportQuality _quality = ExportQuality.regular;
  bool _searchable =
      true; // on by default — searchable PDFs are the better default

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Export / Share'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Title',
                hintText: 'e.g. Invoice March',
              ),
            ),
            const SizedBox(height: 16),
            const Align(alignment: Alignment.centerLeft, child: Text('Format')),
            const SizedBox(height: 6),
            SegmentedButton<ExportFormat>(
              segments: [
                for (final f in ExportFormat.values)
                  ButtonSegment(value: f, label: Text(f.label)),
              ],
              selected: {_format},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _format = s.first),
            ),
            const SizedBox(height: 12),
            // PDF → searchable toggle; Image/Word → output-quality presets.
            if (_format == ExportFormat.pdf)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Searchable (OCR)'),
                subtitle: const Text('Recognize text so the PDF is searchable'),
                value: _searchable,
                onChanged: (v) => setState(() => _searchable = v),
              )
            else ...[
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Quality'),
              ),
              const SizedBox(height: 6),
              SegmentedButton<ExportQuality>(
                segments: [
                  for (final q in ExportQuality.values)
                    ButtonSegment(value: q, label: Text(q.label)),
                ],
                selected: {_quality},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _quality = s.first),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (
            title: _controller.text.trim(),
            format: _format,
            quality: _quality,
            searchable: _searchable,
          )),
          child: const Text('Export'),
        ),
      ],
    );
  }
}

/// "Save to device" — writes each processed page image into the photo gallery
/// via the [SaveToGallery] use case. Self-contained (its own busy state +
/// snackbar feedback) so it doesn't add a stage to the scanner pipeline state.
class _SaveToDeviceButton extends StatefulWidget {
  const _SaveToDeviceButton({required this.imagePaths});

  final List<String> imagePaths;

  @override
  State<_SaveToDeviceButton> createState() => _SaveToDeviceButtonState();
}

class _SaveToDeviceButtonState extends State<_SaveToDeviceButton> {
  bool _saving = false;

  Future<void> _save() async {
    if (_saving || widget.imagePaths.isEmpty) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final result =
        await sl<SaveToGallery>()(SaveToGalleryParams(widget.imagePaths));
    if (!mounted) return;
    setState(() => _saving = false);
    result.fold(
      (failure) => messenger.showSnackBar(
        SnackBar(content: Text(failure.message)),
      ),
      (count) => messenger.showSnackBar(
        SnackBar(
          content: Text(
            count == 1 ? 'Saved 1 page to device' : 'Saved $count pages to device',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: _saving ? null : _save,
      icon: _saving
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.save_alt),
      label: Text(_saving ? 'Saving…' : 'Save to device'),
    );
  }
}
