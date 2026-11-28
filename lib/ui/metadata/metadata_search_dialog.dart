import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/book.dart';
import '../../providers/library_providers.dart';
import '../../services/scanner/filename_cleaner.dart';
import 'cover_image_search_dialog.dart';

class MetadataSearchDialog extends ConsumerStatefulWidget {
  const MetadataSearchDialog({super.key, required this.book});

  final Book book;

  @override
  ConsumerState<MetadataSearchDialog> createState() =>
      _MetadataSearchDialogState();
}

class _MetadataSearchDialogState extends ConsumerState<MetadataSearchDialog> {
  late final TextEditingController _queryController;
  late final String _cleanedTitle;
  bool _includeAllSources = false;
  bool _loading = true;
  bool _applying = false;
  List<MetadataCandidate> _candidates = const [];
  List<String> _warnings = const [];
  String? _error;

  int _selectedCandidateIndex = 0;
  Set<String> _selectedFields = <String>{};
  Uint8List? _customCoverBytes;
  String _customCoverExt = 'jpg';

  @override
  void initState() {
    super.initState();
    _cleanedTitle = FilenameCleaner.cleanTitle(widget.book.title);
    _queryController = TextEditingController(text: _cleanedTitle);
    _runSearch();
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    setState(() {
      _loading = true;
      _error = null;
      _warnings = const [];
    });
    try {
      final repo = ref.read(bookRepositoryProvider);
      final cvKey = await repo.getSetting('comicvine_api_key');
      final gbKey = await repo.getSetting('google_books_api_key');
      final outcome =
          await ref.read(metadataScraperProvider).searchWithDiagnostics(
                widget.book,
                customQuery: _queryController.text,
                googleBooksApiKey: gbKey,
                comicVineApiKey: cvKey,
                includeAllSources: _includeAllSources,
              );
      if (!mounted) return;
      setState(() {
        _candidates = outcome.candidates;
        _warnings = outcome.warnings;
        _loading = false;
        _selectedCandidateIndex = 0;
        _customCoverBytes = null;
        if (_candidates.isNotEmpty) {
          _applySmartDefaults(_candidates[0]);
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Gagal mencari metadata: $e';
        _loading = false;
      });
    }
  }

  void _onCandidateSelected(int index) {
    setState(() {
      _selectedCandidateIndex = index;
      _customCoverBytes = null;
      _customCoverExt = 'jpg';
      _applySmartDefaults(_candidates[index]);
    });
  }

  void _applySmartDefaults(MetadataCandidate candidate) {
    final fields = <String>{};
    final book = widget.book;

    if (candidate.title.trim().isNotEmpty && !book.isLocked('title')) {
      fields.add('title');
    }
    if (candidate.author != null &&
        candidate.author!.trim().isNotEmpty &&
        !book.isLocked('author')) {
      fields.add('author');
    }
    if (candidate.publisher != null &&
        candidate.publisher!.trim().isNotEmpty &&
        !book.isLocked('publisher')) {
      fields.add('publisher');
    }
    if (candidate.releaseYear != null && !book.isLocked('releaseYear')) {
      fields.add('releaseYear');
    }
    if (candidate.isbn != null &&
        candidate.isbn!.trim().isNotEmpty &&
        !book.isLocked('isbn')) {
      fields.add('isbn');
    }
    if (candidate.genres.isNotEmpty && !book.isLocked('genres')) {
      fields.add('genres');
    }
    if (candidate.synopsis != null &&
        candidate.synopsis!.trim().isNotEmpty &&
        !book.isLocked('synopsis')) {
      fields.add('synopsis');
    }
    if (candidate.pageCount != null &&
        candidate.pageCount! > 0 &&
        !book.isLocked('pageCount')) {
      if (book.pageCount == 0) {
        fields.add('pageCount');
      }
    }
    if ((candidate.coverUrl != null || _customCoverBytes != null) &&
        !book.isLocked('cover') &&
        !book.isCustomCover) {
      fields.add('cover');
    }

    _selectedFields = fields;
  }

  Future<void> _pickDifferentCover() async {
    if (_candidates.isEmpty) return;
    final candidate = _candidates[_selectedCandidateIndex];
    final result = await CoverImageSearchDialog.pickCover(
      context,
      book: widget.book,
      initialQuery:
          candidate.title.isNotEmpty ? candidate.title : widget.book.title,
    );
    if (result != null && mounted) {
      setState(() {
        _customCoverBytes = result.bytes;
        _customCoverExt = result.ext;
        _selectedFields.add('cover');
      });
    }
  }

  Future<void> _applySelectedMetadata() async {
    if (_candidates.isEmpty || _selectedFields.isEmpty) return;
    final candidate = _candidates[_selectedCandidateIndex];

    setState(() => _applying = true);
    try {
      final updated = await ref
          .read(libraryBooksProvider.notifier)
          .applyMetadataCandidate(
            widget.book,
            candidate,
            selectedFields: _selectedFields,
            customCoverBytes: _customCoverBytes,
            customCoverExt: _customCoverExt,
          );
      if (!mounted) return;
      Navigator.of(context).pop(updated);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _error = 'Gagal menerapkan metadata: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final queryIsIsbn =
        FilenameCleaner.extractIsbn(_queryController.text) != null;

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  const Icon(Icons.auto_awesome, size: 22),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Download & Review Metadata',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _applying ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Search bar
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _queryController,
                      decoration: const InputDecoration(
                        labelText: 'Kata kunci judul / ISBN',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onSubmitted: (_) => _runSearch(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilterChip(
                    label: const Text('Semua Sumber'),
                    selected: _includeAllSources,
                    onSelected: (val) {
                      setState(() => _includeAllSources = val);
                      _runSearch();
                    },
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _loading ? null : _runSearch,
                    icon: const Icon(Icons.search, size: 18),
                    label: const Text('Cari'),
                  ),
                ],
              ),

              if (widget.book.isbn != null ||
                  (queryIsIsbn && _cleanedTitle.isNotEmpty)) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (widget.book.isbn != null)
                      Text(
                        'ISBN file: ${widget.book.isbn}',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    if (queryIsIsbn && _cleanedTitle.isNotEmpty)
                      ActionChip(
                        avatar: const Icon(Icons.title, size: 15),
                        label: Text('Cari via judul: $_cleanedTitle'),
                        onPressed: _loading
                            ? null
                            : () {
                                _queryController.text = _cleanedTitle;
                                _runSearch();
                              },
                      ),
                  ],
                ),
              ],

              if (widget.book.isCustomCover ||
                  widget.book.isLocked('cover')) ...[
                const SizedBox(height: 6),
                Text(
                  'Catatan: Cover buku ini sedang dikunci / custom. Centang checkbox cover jika ingin menimpanya.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Theme.of(context).brightness == Brightness.light
                        ? Colors.amber.shade900
                        : Colors.amber.shade200,
                  ),
                ),
              ],

              if (_warnings.isNotEmpty) ...[
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: Colors.amber.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    _warnings.join('\n'),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Theme.of(context).brightness == Brightness.light
                          ? Colors.amber.shade900
                          : Colors.amber,
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 10),

              // Content Area
              Expanded(
                child: _applying
                    ? const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 12),
                            Text('Menyimpan metadata & memperbarui buku...'),
                          ],
                        ),
                      )
                    : _loading
                        ? const Center(child: CircularProgressIndicator())
                        : _error != null
                            ? Center(child: Text(_error!))
                            : _candidates.isEmpty
                                ? Center(
                                    child: Text(
                                      queryIsIsbn
                                          ? 'ISBN tidak ditemukan di sumber aktif. Coba klik "Cari via judul" di atas.'
                                          : 'Tidak ada hasil ditemukan. Coba ubah kata kunci pencarian.',
                                      textAlign: TextAlign.center,
                                    ),
                                  )
                                : Column(
                                    children: [
                                      // Candidate Selector row
                                      Row(
                                        children: [
                                          Expanded(
                                            child: InputDecorator(
                                              decoration: InputDecoration(
                                                labelText:
                                                    'Pilih Sumber Kandidat (${_candidates.length} hasil)',
                                                contentPadding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 4,
                                                ),
                                                border:
                                                    const OutlineInputBorder(),
                                              ),
                                              child: DropdownButtonHideUnderline(
                                                child: DropdownButton<int>(
                                                  value: _selectedCandidateIndex,
                                                  isDense: true,
                                                  isExpanded: true,
                                                  items: [
                                                    for (int i = 0;
                                                        i < _candidates.length;
                                                        i++)
                                                      DropdownMenuItem(
                                                        value: i,
                                                        child: Text(
                                                          '${_candidates[i].source}: ${_candidates[i].title}${_candidates[i].author != null ? ' - ${_candidates[i].author}' : ''}',
                                                          maxLines: 1,
                                                          overflow:
                                                              TextOverflow.ellipsis,
                                                          style: const TextStyle(
                                                            fontSize: 12.5,
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                  onChanged: (idx) {
                                                    if (idx != null) {
                                                      _onCandidateSelected(idx);
                                                    }
                                                  },
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          TextButton(
                                            style: TextButton.styleFrom(
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            onPressed: () {
                                              setState(() {
                                                final c = _candidates[
                                                    _selectedCandidateIndex];
                                                _selectedFields = {
                                                  if (c.title.isNotEmpty &&
                                                      !widget.book
                                                          .isLocked('title'))
                                                    'title',
                                                  if (c.author != null &&
                                                      !widget.book
                                                          .isLocked('author'))
                                                    'author',
                                                  if (c.publisher != null &&
                                                      !widget.book.isLocked(
                                                          'publisher'))
                                                    'publisher',
                                                  if (c.releaseYear != null &&
                                                      !widget.book.isLocked(
                                                          'releaseYear'))
                                                    'releaseYear',
                                                  if (c.isbn != null &&
                                                      !widget.book
                                                          .isLocked('isbn'))
                                                    'isbn',
                                                  if (c.genres.isNotEmpty &&
                                                      !widget.book
                                                          .isLocked('genres'))
                                                    'genres',
                                                  if (c.pageCount != null &&
                                                      c.pageCount! > 0 &&
                                                      !widget.book.isLocked(
                                                          'pageCount'))
                                                    'pageCount',
                                                  if (c.synopsis != null &&
                                                      !widget.book
                                                          .isLocked('synopsis'))
                                                    'synopsis',
                                                  if ((c.coverUrl != null ||
                                                          _customCoverBytes !=
                                                              null) &&
                                                      !widget.book
                                                          .isLocked('cover'))
                                                    'cover',
                                                };
                                              });
                                            },
                                            child: const Text(
                                              'Pilih Semua',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                          ),
                                          TextButton(
                                            style: TextButton.styleFrom(
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            onPressed: () {
                                              setState(() {
                                                _selectedFields.clear();
                                              });
                                            },
                                            child: const Text(
                                              'Kosongkan',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),

                                      // Split View
                                      Expanded(
                                        child: _buildSplitView(
                                          _candidates[_selectedCandidateIndex],
                                        ),
                                      ),
                                    ],
                                  ),
              ),

              // Bottom Actions
              if (_candidates.isNotEmpty && !_applying && !_loading) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      'Kandidat ${_selectedCandidateIndex + 1} dari ${_candidates.length}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.6),
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Batal'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _selectedFields.isEmpty
                          ? null
                          : _applySelectedMetadata,
                      icon: const Icon(Icons.check, size: 18),
                      label: Text(
                        'Terapkan (${_selectedFields.length} field)',
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSplitView(MetadataCandidate candidate) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 540;
        if (!isWide) {
          return SingleChildScrollView(
            child: Column(
              children: [
                _buildDownloadedPanel(candidate),
                const SizedBox(height: 12),
                _buildCurrentBookPanel(),
              ],
            ),
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 5,
              child: _buildCurrentBookPanel(),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 6,
              child: _buildDownloadedPanel(candidate),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCurrentBookPanel() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(7)),
            ),
            child: const Row(
              children: [
                Icon(Icons.bookmark_border, size: 16),
                SizedBox(width: 6),
                Text(
                  'Data Buku Saat Ini',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        width: 72,
                        height: 104,
                        color: Colors.black26,
                        child: widget.book.coverImagePath != null &&
                                File(widget.book.coverImagePath!).existsSync()
                            ? Image.file(
                                File(widget.book.coverImagePath!),
                                fit: BoxFit.cover,
                              )
                            : const Icon(Icons.menu_book, size: 36),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildCurrentField(
                    'Judul',
                    widget.book.title,
                    isLocked: widget.book.isLocked('title'),
                  ),
                  _buildCurrentField(
                    'Penulis',
                    widget.book.author,
                    isLocked: widget.book.isLocked('author'),
                  ),
                  _buildCurrentField(
                    'Penerbit',
                    widget.book.publisher,
                    isLocked: widget.book.isLocked('publisher'),
                  ),
                  _buildCurrentField(
                    'Tahun',
                    widget.book.releaseYear?.toString(),
                    isLocked: widget.book.isLocked('releaseYear'),
                  ),
                  _buildCurrentField(
                    'ISBN',
                    widget.book.isbn,
                    isLocked: widget.book.isLocked('isbn'),
                  ),
                  _buildCurrentField(
                    'Genre',
                    widget.book.genres.isNotEmpty
                        ? widget.book.genres.join(', ')
                        : null,
                    isLocked: widget.book.isLocked('genres'),
                  ),
                  _buildCurrentField(
                    'Halaman',
                    widget.book.pageCount > 0
                        ? '${widget.book.pageCount} hlm'
                        : null,
                    isLocked: widget.book.isLocked('pageCount'),
                  ),
                  _buildCurrentField(
                    'Sinopsis',
                    widget.book.synopsis,
                    isLocked: widget.book.isLocked('synopsis'),
                    isMultiline: true,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCurrentField(
    String label,
    String? value, {
    bool isLocked = false,
    bool isMultiline = false,
  }) {
    final hasVal = value != null && value.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.6),
                ),
              ),
              if (isLocked) ...[
                const SizedBox(width: 4),
                const Icon(Icons.lock, size: 11, color: Colors.amber),
                const Text(
                  ' (Terkunci)',
                  style: TextStyle(fontSize: 10, color: Colors.amber),
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          Text(
            hasVal ? value : '-',
            maxLines: isMultiline ? 4 : 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              color: hasVal
                  ? Theme.of(context).colorScheme.onSurface
                  : Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.35),
              fontStyle: hasVal ? FontStyle.normal : FontStyle.italic,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDownloadedPanel(MetadataCandidate candidate) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: scheme.primary.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.12),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(7)),
            ),
            child: Row(
              children: [
                Icon(Icons.download_done, size: 16, color: scheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    candidate.source,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: scheme.primary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  '${_selectedFields.length} dipilih',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: scheme.primary,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              children: [
                _buildCoverOption(candidate),
                const Divider(height: 10),
                _buildFieldOption(
                  fieldKey: 'title',
                  label: 'Judul',
                  value: candidate.title,
                ),
                _buildFieldOption(
                  fieldKey: 'author',
                  label: 'Penulis',
                  value: candidate.author,
                ),
                _buildFieldOption(
                  fieldKey: 'publisher',
                  label: 'Penerbit',
                  value: candidate.publisher,
                ),
                _buildFieldOption(
                  fieldKey: 'releaseYear',
                  label: 'Tahun Terbit',
                  value: candidate.releaseYear?.toString(),
                ),
                _buildFieldOption(
                  fieldKey: 'isbn',
                  label: 'ISBN',
                  value: candidate.isbn,
                ),
                _buildFieldOption(
                  fieldKey: 'genres',
                  label: 'Genre / Kategori',
                  value: candidate.genres.isNotEmpty
                      ? candidate.genres.join(', ')
                      : null,
                ),
                _buildFieldOption(
                  fieldKey: 'pageCount',
                  label: 'Jumlah Halaman',
                  value: candidate.pageCount != null && candidate.pageCount! > 0
                      ? '${candidate.pageCount} hlm'
                      : null,
                ),
                _buildFieldOption(
                  fieldKey: 'synopsis',
                  label: 'Sinopsis',
                  value: candidate.synopsis,
                  maxLines: 5,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCoverOption(MetadataCandidate candidate) {
    final isLocked = widget.book.isLocked('cover');
    final isChecked = _selectedFields.contains('cover');
    final hasCoverData = _customCoverBytes != null || candidate.coverUrl != null;

    return CheckboxListTile(
      dense: true,
      value: isChecked,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      onChanged: (!isLocked && hasCoverData)
          ? (val) {
              setState(() {
                if (val == true) {
                  _selectedFields.add('cover');
                } else {
                  _selectedFields.remove('cover');
                }
              });
            }
          : null,
      title: Row(
        children: [
          const Text(
            'Sampul Buku (Cover)',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
          ),
          if (isLocked) ...[
            const SizedBox(width: 4),
            const Icon(Icons.lock, size: 12, color: Colors.amber),
            const Text(
              ' (Terkunci)',
              style: TextStyle(fontSize: 10.5, color: Colors.amber),
            ),
          ],
        ],
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Container(
                width: 52,
                height: 76,
                color: Colors.black26,
                child: _customCoverBytes != null
                    ? Image.memory(_customCoverBytes!, fit: BoxFit.cover)
                    : candidate.coverUrl != null
                        ? Image.network(
                            candidate.coverUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                const Icon(Icons.broken_image, size: 22),
                          )
                        : const Icon(Icons.menu_book, size: 22),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_customCoverBytes != null)
                    const Text(
                      '✓ Sampul kustom baru dipilih',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.green,
                        fontWeight: FontWeight.w600,
                      ),
                    )
                  else if (candidate.coverUrl != null)
                    Text(
                      'Dari: ${candidate.source}',
                      style: const TextStyle(fontSize: 11),
                    )
                  else
                    const Text(
                      'Tidak ada sampul dari sumber ini',
                      style: TextStyle(
                        fontSize: 11,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  const SizedBox(height: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                    ),
                    onPressed: isLocked ? null : _pickDifferentCover,
                    icon: const Icon(Icons.image_search, size: 15),
                    label: const Text(
                      'Cari Sampul Lain',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFieldOption({
    required String fieldKey,
    required String label,
    required String? value,
    int maxLines = 2,
  }) {
    final hasValue = value != null && value.trim().isNotEmpty;
    final isLocked = widget.book.isLocked(fieldKey);
    final isChecked = _selectedFields.contains(fieldKey);

    return CheckboxListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
      value: isChecked,
      onChanged: (hasValue && !isLocked)
          ? (val) {
              setState(() {
                if (val == true) {
                  _selectedFields.add(fieldKey);
                } else {
                  _selectedFields.remove(fieldKey);
                }
              });
            }
          : null,
      title: Row(
        children: [
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
          ),
          if (isLocked) ...[
            const SizedBox(width: 4),
            const Icon(Icons.lock, size: 12, color: Colors.amber),
            const Text(
              ' (Terkunci)',
              style: TextStyle(fontSize: 10, color: Colors.amber),
            ),
          ],
        ],
      ),
      subtitle: Text(
        hasValue ? value : '(Tidak ada data)',
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          color: hasValue
              ? Theme.of(context).colorScheme.onSurface
              : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.35),
          fontStyle: hasValue ? FontStyle.normal : FontStyle.italic,
        ),
      ),
    );
  }
}
