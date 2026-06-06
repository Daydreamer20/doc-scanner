import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:printing/printing.dart';

import '../bloc/scanner_bloc.dart';
import 'edit_page.dart';

/// Multi-page review: TAP a page to re-edit it (re-crop + re-filter via
/// [PageReEdited]), drag the handle to reorder, then export to a shareable PDF.
class ReviewPage extends StatelessWidget {
  const ReviewPage({super.key});

  Future<void> _export(BuildContext context) async {
    final result = await showDialog<({String title, bool searchable})>(
      context: context,
      builder: (_) => const _ExportDialog(),
    );
    if (result == null || !context.mounted) return;
    context.read<ScannerBloc>().add(
          ExportRequested(result.title, searchable: result.searchable),
        );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Review')),
      body: BlocConsumer<ScannerBloc, ScannerState>(
        // When the PDF is ready, open the OS share sheet (scoped-storage safe —
        // we never write to public Downloads ourselves).
        listenWhen: (a, b) => a.exportedPdfPath != b.exportedPdfPath,
        listener: (context, state) async {
          final path = state.exportedPdfPath;
          if (path == null) return;
          await Printing.sharePdf(
            bytes: await File(path).readAsBytes(),
            filename: path.split(Platform.pathSeparator).last,
          );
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
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: state.status == ScannerStatus.exporting
                        ? null
                        : () => _export(context),
                    icon: state.status == ScannerStatus.exporting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.picture_as_pdf),
                    label: Text(
                      state.status == ScannerStatus.exporting
                          ? 'Building PDF…'
                          : 'Export PDF (${pages.length} pages)',
                    ),
                  ),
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
      title: const Text('Export PDF'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Title',
              hintText: 'e.g. Invoice March',
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Searchable (OCR)'),
            subtitle: const Text('Recognize text so the PDF is searchable'),
            value: _searchable,
            onChanged: (v) => setState(() => _searchable = v),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (
            title: _controller.text.trim(),
            searchable: _searchable,
          )),
          child: const Text('Export'),
        ),
      ],
    );
  }
}
