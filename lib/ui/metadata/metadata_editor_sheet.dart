import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../models/book.dart';
import '../../providers/library_providers.dart';
import 'cover_image_search_dialog.dart';

class MetadataEditorDialog extends ConsumerStatefulWidget {
  const MetadataEditorDialog({super.key, required this.book});

  final Book book;

  @override
  ConsumerState<MetadataEditorDialog> createState() =>
      _MetadataEditorDialogState();
}

class _MetadataEditorDialogState extends ConsumerState<MetadataEditorDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _authorCtrl;
  late final TextEditingController _publisherCtrl;
  late final TextEditingController _yearCtrl;
  late final TextEditingController _isbnCtrl;
  late final TextEditingController _genresCtrl;
  late final TextEditingController _synopsisCtrl;
  late final TextEditingController _coverUrlCtrl;

  late ReadingDirection _direction;
  late Set<String> _lockedFields;
  String? _coverPath;
  Uint8List? _pendingCoverBytes;
  String _pendingCoverExt = 'jpg';
  late bool _isCustomCover;
  bool _saving = false;
  bool _fetchingUrlCover = false;

  @override
  void initState() {
    super.initState();
    final b = widget.book;
    _titleCtrl = TextEditingController(text: b.title);
    _authorCtrl = TextEditingController(text: b.author ?? '');
    _publisherCtrl = TextEditingController(text: b.publisher ?? '');
    _yearCtrl = TextEditingController(text: b.releaseYear?.toString() ?? '');
    _isbnCtrl = TextEditingController(text: b.isbn ?? '');
    _genresCtrl = TextEditingController(text: b.genres.join(', '));
    _synopsisCtrl = TextEditingController(text: b.synopsis ?? '');
    _coverUrlCtrl = TextEditingController();

    _direction = b.readingDirection;
    _lockedFields = Set<String>.from(b.lockedFields);
    _coverPath = b.coverImagePath;
    _isCustomCover = b.isCustomCover;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _authorCtrl.dispose();
    _publisherCtrl.dispose();
    _yearCtrl.dispose();
    _isbnCtrl.dispose();
    _genresCtrl.dispose();
    _synopsisCtrl.dispose();
    _coverUrlCtrl.dispose();
    super.dispose();
  }

  void _toggleLock(String field) {
    setState(() {
      if (_lockedFields.contains(field)) {
        _lockedFields.remove(field);
      } else {
        _lockedFields.add(field);
      }
    });
  }

  Future<void> _pickCustomCoverFile() async {
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.image,
      );
      if (picked == null) return;

      Uint8List bytes;
      try {
        bytes = await picked.readAsBytes();
      } catch (_) {
        final pickedPath = picked.path;
        if (pickedPath == null) rethrow;
        bytes = await File(pickedPath).readAsBytes();
      }
      if (bytes.isEmpty) {
        throw Exception('File gambar kosong');
      }

      final nameOrPath = picked.path ?? picked.name;
      final ext = p.extension(nameOrPath).replaceAll('.', '').toLowerCase();
      if (!mounted) return;
      setState(() {
        _pendingCoverBytes = bytes;
        _pendingCoverExt = ext.isEmpty ? 'jpg' : ext;
        _isCustomCover = true;
        _lockedFields.add('cover');
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memuat file cover: $e')),
      );
    }
  }

  Future<void> _downloadCoverFromUrl() async {
    final url = _coverUrlCtrl.text.trim();
    if (url.isEmpty) return;
    setState(() => _fetchingUrlCover = true);
    final bytes = await ref.read(metadataScraperProvider).downloadCover(url);
    if (!mounted) return;
    if (bytes != null && bytes.isNotEmpty) {
      setState(() {
        _pendingCoverBytes = bytes;
        _pendingCoverExt = 'jpg';
        _isCustomCover = true;
        _lockedFields.add('cover');
        _fetchingUrlCover = false;
      });
      _coverUrlCtrl.clear();
    } else {
      setState(() => _fetchingUrlCover = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Gagal mengunduh gambar dari URL')),
      );
    }
  }

  Future<void> _searchCoverOnline() async {
    final query = '${_titleCtrl.text} ${_authorCtrl.text}'.trim();
    final result = await CoverImageSearchDialog.pickCover(
      context,
      initialQuery: query.isNotEmpty ? query : widget.book.title,
    );
    if (!mounted || result == null) return;

    setState(() {
      _pendingCoverBytes = result.bytes;
      _pendingCoverExt = result.ext;
      _isCustomCover = true;
      _lockedFields.add('cover');
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Sampul baru berhasil dipilih!')),
    );
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) return;
    setState(() => _saving = true);

    String? finalCoverPath = _coverPath;
    if (_pendingCoverBytes != null) {
      finalCoverPath = await ref.read(bookRepositoryProvider).saveCoverBytes(
            widget.book.id,
            _pendingCoverBytes!,
            ext: _pendingCoverExt,
          );
    }

    final genres = _genresCtrl.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final updated = widget.book.copyWith(
      title: title,
      author: _authorCtrl.text.trim().isEmpty ? null : _authorCtrl.text.trim(),
      clearAuthor: _authorCtrl.text.trim().isEmpty,
      publisher: _publisherCtrl.text.trim().isEmpty
          ? null
          : _publisherCtrl.text.trim(),
      clearPublisher: _publisherCtrl.text.trim().isEmpty,
      releaseYear: int.tryParse(_yearCtrl.text.trim()),
      clearReleaseYear: int.tryParse(_yearCtrl.text.trim()) == null,
      isbn: _isbnCtrl.text.trim().isEmpty ? null : _isbnCtrl.text.trim(),
      clearIsbn: _isbnCtrl.text.trim().isEmpty,
      genres: genres,
      synopsis: _synopsisCtrl.text.trim().isEmpty
          ? null
          : _synopsisCtrl.text.trim(),
      clearSynopsis: _synopsisCtrl.text.trim().isEmpty,
      readingDirection: _direction,
      lockedFields: _lockedFields,
      coverImagePath: finalCoverPath,
      clearCoverImagePath: finalCoverPath == null,
      isCustomCover: _isCustomCover,
    );

    await ref.read(libraryBooksProvider.notifier).saveBook(updated);
    if (!mounted) return;
    Navigator.of(context).pop(updated);
  }

  @override
  Widget build(BuildContext context) {
    final hasCover = _coverPath != null && File(_coverPath!).existsSync();

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780, maxHeight: 680),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 16, 14, 12),
              child: Row(
                children: [
                  const Icon(Icons.edit_note_rounded),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Edit Metadata & Custom Cover',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Left column: Cover Preview & Custom Cover Picker
                    SizedBox(
                      width: 190,
                      child: Column(
                        children: [
                          AspectRatio(
                            aspectRatio: 2 / 3,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurface
                                    .withValues(alpha: 0.08),
                                child: _pendingCoverBytes != null
                                    ? Image.memory(
                                        _pendingCoverBytes!,
                                        fit: BoxFit.cover,
                                      )
                                    : hasCover
                                        ? Image.file(
                                            File(_coverPath!),
                                            key: ValueKey(_coverPath),
                                            fit: BoxFit.cover,
                                          )
                                        : const Center(
                                            child: Icon(Icons.image_outlined,
                                                size: 42),
                                          ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.tonalIcon(
                              onPressed: _searchCoverOnline,
                              icon: const Icon(Icons.image_search_rounded,
                                  size: 18),
                              label: const Text('Cari Sampul Online'),
                            ),
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: _pickCustomCoverFile,
                              icon: const Icon(Icons.photo_library_outlined,
                                  size: 18),
                              label: const Text('Pilih File dari Tablet'),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _coverUrlCtrl,
                            decoration: InputDecoration(
                              labelText: 'Atau URL Cover',
                              isDense: true,
                              border: const OutlineInputBorder(),
                              suffixIcon: _fetchingUrlCover
                                  ? const Padding(
                                      padding: EdgeInsets.all(10),
                                      child: SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      ),
                                    )
                                  : IconButton(
                                      tooltip: 'Ambil dari URL',
                                      icon: const Icon(Icons.download, size: 18),
                                      onPressed: _downloadCoverFromUrl,
                                    ),
                            ),
                            onSubmitted: (_) => _downloadCoverFromUrl(),
                          ),
                          const SizedBox(height: 8),
                          CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: _lockedFields.contains('cover') ||
                                _isCustomCover,
                            onChanged: (val) {
                              setState(() {
                                if (val == true) {
                                  _lockedFields.add('cover');
                                } else {
                                  _lockedFields.remove('cover');
                                  _isCustomCover = false;
                                }
                              });
                            },
                            title: const Text(
                              'Kunci Cover',
                              style: TextStyle(fontSize: 12.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 22),
                    // Right column: Metadata Fields with field locks
                    Expanded(
                      child: Column(
                        children: [
                          _LockableField(
                            controller: _titleCtrl,
                            label: 'Judul',
                            locked: _lockedFields.contains('title'),
                            onToggleLock: () => _toggleLock('title'),
                          ),
                          const SizedBox(height: 12),
                          _LockableField(
                            controller: _authorCtrl,
                            label: 'Penulis / Author',
                            locked: _lockedFields.contains('author'),
                            onToggleLock: () => _toggleLock('author'),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: _LockableField(
                                  controller: _publisherCtrl,
                                  label: 'Penerbit',
                                  locked: _lockedFields.contains('publisher'),
                                  onToggleLock: () => _toggleLock('publisher'),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _LockableField(
                                  controller: _yearCtrl,
                                  label: 'Tahun Rilis',
                                  keyboardType: TextInputType.number,
                                  locked: _lockedFields.contains('releaseYear'),
                                  onToggleLock: () =>
                                      _toggleLock('releaseYear'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _LockableField(
                                  controller: _isbnCtrl,
                                  label: 'ISBN',
                                  locked: _lockedFields.contains('isbn'),
                                  onToggleLock: () => _toggleLock('isbn'),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: DropdownButtonFormField<ReadingDirection>(
                                  initialValue: _direction,
                                  decoration: const InputDecoration(
                                    labelText: 'Arah Baca',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: ReadingDirection.ltr,
                                      child: Text('LTR (Buku / Barat)'),
                                    ),
                                    DropdownMenuItem(
                                      value: ReadingDirection.rtl,
                                      child: Text('RTL (Manga)'),
                                    ),
                                  ],
                                  onChanged: (val) {
                                    if (val != null) {
                                      setState(() => _direction = val);
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _LockableField(
                            controller: _genresCtrl,
                            label: 'Genre (pisahkan dengan koma)',
                            locked: _lockedFields.contains('genres'),
                            onToggleLock: () => _toggleLock('genres'),
                          ),
                          const SizedBox(height: 12),
                          _LockableField(
                            controller: _synopsisCtrl,
                            label: 'Sinopsis',
                            maxLines: 5,
                            locked: _lockedFields.contains('synopsis'),
                            onToggleLock: () => _toggleLock('synopsis'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                children: [
                  Text(
                    'Ikon gembok mengunci field agar tidak tertimpa saat scan/auto-download.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.58),
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    child: const Text('Batal'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: const Text('Simpan'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LockableField extends StatelessWidget {
  const _LockableField({
    required this.controller,
    required this.label,
    required this.locked,
    required this.onToggleLock,
    this.maxLines = 1,
    this.keyboardType,
  });

  final TextEditingController controller;
  final String label;
  final bool locked;
  final VoidCallback onToggleLock;
  final int maxLines;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
        suffixIcon: IconButton(
          tooltip: locked ? 'Field terkunci' : 'Kunci field',
          onPressed: onToggleLock,
          icon: Icon(
            locked ? Icons.lock : Icons.lock_open_outlined,
            size: 18,
            color: locked
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.45),
          ),
        ),
      ),
    );
  }
}
