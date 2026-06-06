import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../../../../injection_container.dart';
import '../../domain/entities/scanned_document.dart';
import '../../domain/repositories/scanner_repository.dart';

/// Gallery of previously-saved documents (read straight from the Hive metadata
/// store via the repository — no bloc needed for this read-only list).
class GalleryPage extends StatefulWidget {
  const GalleryPage({super.key});
  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  final _repo = sl<ScannerRepository>();
  late Future<List<ScannedDocument>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<ScannedDocument>> _load() async {
    final result = await _repo.getDocuments();
    return result.getOrElse(() => const []);
  }

  void _refresh() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My documents')),
      body: FutureBuilder<List<ScannedDocument>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final docs = snapshot.data ?? const [];
          if (docs.isEmpty) {
            return const Center(child: Text('No saved documents yet.'));
          }
          return ListView.separated(
            itemCount: docs.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final doc = docs[i];
              return Dismissible(
                key: ValueKey(doc.id),
                direction: DismissDirection.endToStart,
                background: Container(
                  color: Colors.red,
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20),
                  child: const Icon(Icons.delete, color: Colors.white),
                ),
                onDismissed: (_) async {
                  await _repo.deleteDocument(doc.id);
                  _refresh();
                },
                child: ListTile(
                  leading: doc.pages.isEmpty
                      ? const Icon(Icons.description)
                      : SizedBox(
                          width: 44,
                          height: 58,
                          child: Image.file(
                            File(doc.orderedPages.first.displayPath),
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const Icon(Icons.broken_image),
                          ),
                        ),
                  title: Text(doc.title),
                  subtitle: Text(
                    '${doc.pageCount} pages · '
                    '${DateFormat.yMMMd().add_jm().format(doc.updatedAt)}',
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.ios_share),
                    tooltip: 'Share as PDF',
                    onPressed: () => _share(doc),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  /// Re-assemble + share an existing document's PDF.
  Future<void> _share(ScannedDocument doc) async {
    final result = await _repo.exportPdf(doc);
    await result.fold(
      (failure) async {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(failure.message)));
        }
      },
      (path) async => Printing.sharePdf(
        bytes: await File(path).readAsBytes(),
        filename: '${doc.title}.pdf',
      ),
    );
  }
}
