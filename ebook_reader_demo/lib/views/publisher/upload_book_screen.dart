import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../app_theme.dart';
import '../../models/models.dart';
import '../../viewmodels/admin_viewmodel.dart';
import '../../viewmodels/publisher_viewmodel.dart';
import '../../widgets/book_cover.dart';
import '../../widgets/common.dart';
import '../pdf_preview_screen.dart';

/// Màn hình Đăng sách mới / Chỉnh sửa sách (khi truyền vào [book]).
///
/// - File PDF chọn bằng gói file_picker; số trang được đếm tự động từ file.
/// - Ảnh bìa chọn bằng gói image_picker (thư viện ảnh hoặc camera).
/// - Hai file được gửi lên máy chủ dạng multipart/form-data (Multer lưu vào uploads/).
class UploadBookScreen extends StatefulWidget {
  const UploadBookScreen({super.key, this.book}) : forReview = false;
  const UploadBookScreen.review({super.key, required Book book}) : book = book, forReview = true;

  final Book? book;
  final bool forReview;

  @override
  State<UploadBookScreen> createState() => _UploadBookScreenState();
}

class _UploadBookScreenState extends State<UploadBookScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleCtrl;
  late final TextEditingController _authorCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _pagesCtrl;
  String? _categoryId;
  String? _pdfName;
  UploadFile? _pdf;
  String? _coverName;
  Uint8List? _coverBytes;

  /// Sách đang sửa có ảnh bìa trên máy chủ (chưa bị bỏ / thay).
  bool _keepServerCover = false;
  bool _sending = false;
  bool _pickingPdf = false;
  String? _pdfError;
  static const int _maxPdfBytes = 100 * 1024 * 1024;
  static const String _pdfTooLarge = 'File PDF quá lớn (tối đa 100 MB). Hãy chọn file khác.';

  bool get _isEdit => widget.book != null;

  @override
  void initState() {
    super.initState();
    final Book? book = widget.book;
    _titleCtrl = TextEditingController(text: book == null ? '' : book.title);
    _authorCtrl = TextEditingController(text: book == null ? '' : book.author);
    _descCtrl = TextEditingController(text: book == null ? '' : book.description);
    _pagesCtrl = TextEditingController(text: book == null ? '' : book.totalPages.toString());
    if (book != null) {
      _categoryId = book.categoryId;
      _pdfName = 'File hiện tại (${book.totalPages} trang)';
      _keepServerCover = book.coverUrl != null;
      _coverName = _keepServerCover ? 'Ảnh bìa hiện tại' : null;
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _authorCtrl.dispose();
    _descCtrl.dispose();
    _pagesCtrl.dispose();
    super.dispose();
  }

  /// Chọn file PDF bằng file_picker và đếm số trang bằng syncfusion_flutter_pdf.
  Future<void> _pickPdf() async {
    if (_pickingPdf || _sending) return;
    setState(() => _pickingPdf = true);
    try {
      final PlatformFile? picked =
          await FilePicker.pickFile(type: FileType.custom, allowedExtensions: <String>['pdf']);
      if (picked == null || !mounted) return;
      final int length = await picked.xFile.length();
      if (!mounted) return;
      if (length > _maxPdfBytes) {
        setState(() => _pdfError = _pdfTooLarge);
        return;
      }
      final Uint8List bytes = await picked.xFile.readAsBytes();
      if (!mounted) return;
      if (bytes.length > _maxPdfBytes) {
        setState(() => _pdfError = _pdfTooLarge);
        return;
      }
      final int? pages = _previewPageCount(bytes);
      setState(() {
        _pdf = UploadFile(name: picked.name, bytes: bytes);
        _pdfName = picked.name;
        _pagesCtrl.text = pages == null ? '' : pages.toString();
        _pdfError = null;
      });
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() => _pdfError = 'Không đọc được tệp: ${e.message ?? e.code}. Hãy thử chọn từ Download.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _pdfError = 'Không đọc được PDF. Hãy tải tệp đầy đủ về máy rồi chọn lại từ Download.');
      }
    } finally {
      if (mounted) setState(() => _pickingPdf = false);
    }
  }

  int? _previewPageCount(Uint8List bytes) {
    PdfDocument? doc;
    try {
      doc = PdfDocument(inputBytes: bytes);
      final int pages = doc.pages.count;
      return pages > 0 ? pages : null;
    } catch (_) {
      // Máy chủ thử đọc lại PDF và quyết định số trang trước khi lưu.
      return null;
    } finally {
      doc?.dispose();
    }
  }

  /// Camera chỉ có trên điện thoại; trên web/máy tính chỉ chọn từ thư viện ảnh.
  bool get _canUseCamera =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> _pickCover() async {
    ImageSource? source = ImageSource.gallery;
    final bool hasCover = _coverBytes != null || _keepServerCover;
    if (_canUseCamera || hasCover) {
      source = await showModalBottomSheet<ImageSource>(
        context: context,
        builder: (BuildContext sheetContext) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Chọn từ thư viện ảnh'),
                onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
              ),
              if (_canUseCamera)
                ListTile(
                  leading: const Icon(Icons.photo_camera_outlined),
                  title: const Text('Chụp ảnh mới'),
                  onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
                ),
              if (hasCover)
                ListTile(
                  leading: const Icon(Icons.delete_outline, color: AppColors.danger),
                  title: const Text('Bỏ ảnh bìa (dùng bìa mặc định)'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    setState(() {
                      _coverBytes = null;
                      _coverName = null;
                      _keepServerCover = false;
                    });
                  },
                ),
            ],
          ),
        ),
      );
    }
    if (source == null) {
      return;
    }

    try {
      // Thu nhỏ ảnh để tiết kiệm bộ nhớ (bìa sách không cần ảnh quá lớn).
      final XFile? file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 900,
        maxHeight: 1350,
        imageQuality: 85,
      );
      if (file == null) {
        return; // Người dùng bấm Hủy.
      }
      final Uint8List bytes = await file.readAsBytes();
      if (!mounted) {
        return;
      }
      setState(() {
        _coverBytes = bytes;
        _coverName = file.name;
        _keepServerCover = false;
      });
    } on PlatformException catch (e) {
      if (mounted) {
        showSnack(context, 'Không mở được ảnh: ${e.message ?? e.code}');
      }
    }
  }

  Future<void> _submit() async {
    if (_sending || _pickingPdf || _pdfError != null) {
      return;
    }
    final FormState? form = _formKey.currentState;
    if (form == null || !form.validate()) {
      return;
    }
    final String? categoryId = _categoryId;
    if (categoryId == null) {
      showSnack(context, 'Vui lòng chọn thể loại');
      return;
    }
    final Book? book = widget.book;
    if (book == null && _pdf == null) {
      showSnack(context, 'Vui lòng chọn file PDF của sách');
      return;
    }
    final Uint8List? coverBytes = _coverBytes;
    final BookDraft draft = BookDraft(
      title: _titleCtrl.text.trim(),
      author: _authorCtrl.text.trim(),
      description: _descCtrl.text.trim(),
      categoryId: categoryId,
      totalPages: int.tryParse(_pagesCtrl.text) ?? 0,
      pdf: _pdf,
      cover: coverBytes == null ? null : UploadFile(name: _coverName ?? 'cover.jpg', bytes: coverBytes),
      removeCover: book != null && book.coverUrl != null && !_keepServerCover && coverBytes == null,
    );

    setState(() {
      _sending = true;
    });
    final NavigatorState nav = Navigator.of(context);
    // Lỗi mạng hoặc lỗi dữ liệu: giữ nguyên form để người dùng gửi lại.
    final bool ok = await runAction(
      context,
      () {
        if (widget.forReview) return context.read<AdminViewModel>().updateBook(book!.id, draft);
        final publisher = context.read<PublisherViewModel>();
        return book == null ? publisher.addBook(draft) : publisher.updateBook(book.id, draft);
      },
      success: book == null ? 'Đã gửi sách, vui lòng chờ Admin duyệt' : 'Đã cập nhật, sách được gửi duyệt lại',
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _sending = false;
    });
    if (ok) {
      nav.pop();
    }
  }

  String? _required(String? value) {
    if ((value ?? '').trim().isEmpty) {
      return 'Không được để trống';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final categories = widget.forReview
        ? context.watch<AdminViewModel>().categories
        : context.watch<PublisherViewModel>().categories;
    return Scaffold(
      appBar: buildAppBar(_isEdit ? 'Chỉnh sửa sách' : 'Đăng sách mới'),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: <Widget>[
            const SectionTitle('Tệp đính kèm'),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: _FilePickerBox(
                    icon: Icons.picture_as_pdf_outlined,
                    label: _pickingPdf ? 'Đang đọc PDF…' : 'File PDF',
                    fileName: _pdfName,
                    onTap: _pickPdf,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _FilePickerBox(
                    icon: Icons.image_outlined,
                    label: 'Ảnh bìa',
                    fileName: _coverName,
                    previewBytes: _coverBytes,
                    preview: _keepServerCover && widget.book != null
                        ? SizedBox(width: 43, child: BookCover(book: widget.book!, radius: 6))
                        : null,
                    onTap: _pickCover,
                  ),
                ),
              ],
            ),
            if (_pdfError case final String error)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error, style: const TextStyle(color: AppColors.danger)),
              ),
            if (_pdf != null || widget.book != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _pickingPdf || _sending || _pdfError != null
                      ? null
                      : () {
                          final pdf = _pdf;
                          Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) => pdf == null
                                  ? PdfPreviewScreen(book: widget.book!)
                                  : PdfPreviewScreen.local(title: pdf.name, bytes: pdf.bytes),
                            ),
                          );
                        },
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: Text(_pdf == null ? 'Xem PDF hiện tại' : 'Xem PDF vừa chọn'),
                ),
              ),
            const SizedBox(height: 24),
            const SectionTitle('Thông tin sách'),
            const SizedBox(height: 10),
            TextFormField(
              controller: _titleCtrl,
              textInputAction: TextInputAction.next,
              decoration: fieldDecoration('Tên sách', icon: Icons.menu_book_outlined),
              validator: _required,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _authorCtrl,
              textInputAction: TextInputAction.next,
              decoration: fieldDecoration('Tác giả', icon: Icons.person_outline),
              validator: _required,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _pagesCtrl,
              readOnly: true,
              decoration: fieldDecoration(
                'Số trang (đếm tự động từ PDF)',
                icon: Icons.description_outlined,
              ).copyWith(
                helperText: _pdf != null && _pagesCtrl.text.isEmpty ? 'Máy chủ sẽ đếm số trang khi gửi duyệt.' : null,
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _descCtrl,
              minLines: 3,
              maxLines: 6,
              decoration: fieldDecoration('Mô tả ngắn'),
              validator: _required,
            ),
            const SizedBox(height: 24),
            const SectionTitle('Thể loại'),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: <Widget>[
                for (final BookCategory c in categories)
                  ChoiceChip(
                    label: Text(c.name),
                    selected: _categoryId == c.id,
                    onSelected: (bool _) {
                      setState(() {
                        _categoryId = c.id;
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 28),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                onPressed: _sending || _pickingPdf || _pdfError != null ? null : _submit,
                icon: _sending
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                      )
                    : Icon(_isEdit ? Icons.save_outlined : Icons.send_outlined),
                label: Text(
                  _sending ? 'Đang tải lên...' : (_isEdit ? 'Lưu và gửi duyệt lại' : 'Gửi duyệt'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Sách sau khi gửi sẽ ở trạng thái “Chờ duyệt” cho đến khi Admin kiểm duyệt.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ô chọn file (PDF hoặc ảnh bìa).
class _FilePickerBox extends StatelessWidget {
  const _FilePickerBox({
    required this.icon,
    required this.label,
    required this.fileName,
    required this.onTap,
    this.previewBytes,
    this.preview,
  });

  final IconData icon;
  final String label;
  final String? fileName;
  final VoidCallback onTap;

  /// Ảnh xem trước (chỉ có ở ô Ảnh bìa sau khi chọn ảnh).
  final Uint8List? previewBytes;

  /// Ảnh xem trước dạng widget (ảnh bìa hiện tại trên máy chủ).
  final Widget? preview;

  @override
  Widget build(BuildContext context) {
    final bool picked = fileName != null;

    return AppCard(
      onTap: onTap,
      color: picked ? AppColors.primarySoft : AppColors.card,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
      child: Column(
        children: <Widget>[
          if (preview != null)
            SizedBox(height: 64, child: preview)
          else if (previewBytes != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.memory(previewBytes!, height: 64, width: 43, fit: BoxFit.cover),
            )
          else
            Icon(
              picked ? Icons.check_circle : icon,
              size: 32,
              color: picked ? AppColors.success : AppColors.primary,
            ),
          const SizedBox(height: 8),
          Text(label, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
          const SizedBox(height: 2),
          Text(
            fileName ?? 'Chạm để chọn',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}
