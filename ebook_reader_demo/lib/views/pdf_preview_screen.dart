import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';

import '../models/models.dart';
import '../services/api/bookhub_api.dart';
import '../viewmodels/reader_viewmodel.dart';
import '../widgets/common.dart';

/// Xem PDF gốc của sách trên máy chủ hoặc bản vừa chọn trong form.
class PdfPreviewScreen extends StatefulWidget {
  const PdfPreviewScreen({super.key, required Book book})
      : book = book,
        title = null,
        bytes = null;

  const PdfPreviewScreen.local({super.key, required String title, required Uint8List bytes})
      : book = null,
        title = title,
        bytes = bytes;

  final Book? book;
  final String? title;
  final Uint8List? bytes;

  @override
  State<PdfPreviewScreen> createState() => _PdfPreviewScreenState();
}

class _PdfPreviewScreenState extends State<PdfPreviewScreen> {
  late Future<Uint8List> _pdf;
  int _page = 1;
  int _totalPages = 0;

  Future<Uint8List> _load() {
    final bytes = widget.bytes;
    if (bytes != null) return Future<Uint8List>.value(bytes);
    return context.read<ReaderViewModel>().previewPdf(widget.book!);
  }

  @override
  void initState() {
    super.initState();
    _pdf = _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: buildAppBar(
        widget.title ?? widget.book!.title,
        actions: <Widget>[
          Center(
            child: Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Text(_totalPages > 0 ? 'Trang $_page / $_totalPages' : ''),
            ),
          ),
        ],
      ),
      body: FutureBuilder<Uint8List>(
        future: _pdf,
        builder: (BuildContext context, AsyncSnapshot<Uint8List> snap) {
          if (snap.hasError) {
            final Object? e = snap.error;
            return ErrorState(
              message: e is ApiException ? e.message : 'Không mở được file PDF: $e',
              onRetry: () => setState(() {
                _pdf = _load();
              }),
            );
          }
          final Uint8List? data = snap.data;
          if (data == null) {
            return const LoadingState();
          }
          return SfPdfViewer.memory(
            data,
            onDocumentLoaded: (details) {
              setState(() => _totalPages = details.document.pages.count);
            },
            onPageChanged: (PdfPageChangedDetails details) {
              setState(() {
                _page = details.newPageNumber;
              });
            },
          );
        },
      ),
    );
  }
}
