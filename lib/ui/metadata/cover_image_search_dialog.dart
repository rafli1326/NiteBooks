import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/book.dart';
import '../../providers/library_providers.dart';
import '../../services/metadata/cover_image_search_service.dart';

class CoverImagePickResult {
  const CoverImagePickResult({
    required this.bytes,
    required this.ext,
    required this.sourceUrl,
  });

  final Uint8List bytes;
  final String ext;
  final String sourceUrl;
}

class CoverImageSearchDialog extends ConsumerStatefulWidget {
  const CoverImageSearchDialog({
    super.key,
    this.book,
    this.initialQuery,
  }) : assert(book != null || initialQuery != null);

  final Book? book;
  final String? initialQuery;

  static Future<CoverImagePickResult?> pickCover(
    BuildContext context, {
    Book? book,
    String? initialQuery,
  }) {
    return showDialog<CoverImagePickResult>(
      context: context,
      barrierDismissible: true,
      builder: (_) => CoverImageSearchDialog(
        book: book,
        initialQuery: initialQuery,
      ),
    );
  }

  @override
  ConsumerState<CoverImageSearchDialog> createState() =>
      _CoverImageSearchDialogState();
}

class _CoverImageSearchDialogState
    extends ConsumerState<CoverImageSearchDialog> {
  late final TextEditingController _queryCtrl;
  late final CoverImageSearchService _searchService;

  bool _searching = false;
  String? _error;
  List<CoverImageItem> _results = [];
  int? _downloadingIndex;

  @override
  void initState() {
    super.initState();
    _searchService = ref.read(coverImageSearchServiceProvider);

    final defaultQuery = widget.initialQuery ??
        (widget.book != null
            ? '${widget.book!.title} ${widget.book!.author ?? ''}'.trim()
            : '');
    _queryCtrl = TextEditingController(text: defaultQuery);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_queryCtrl.text.trim().isNotEmpty) {
        _performSearch();
      }
    });
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  Future<void> _performSearch([String? customQuery]) async {
    final q = (customQuery ?? _queryCtrl.text).trim();
    if (q.isEmpty) return;

    if (customQuery != null) {
      _queryCtrl.text = customQuery;
    }

    setState(() {
      _searching = true;
      _error = null;
      _downloadingIndex = null;
    });

    try {
      final items = await _searchService.searchCovers(q);
      if (!mounted) return;
      setState(() {
        _results = items;
        _searching = false;
        if (items.isEmpty) {
          _error = 'Tidak ada sampul yang ditemukan untuk pencarian ini.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = 'Gagal mencari sampul: $e';
      });
    }
  }

  Future<void> _selectCover(int index, CoverImageItem item) async {
    if (_downloadingIndex != null) return;

    setState(() => _downloadingIndex = index);

    try {
      final bytesList = await _searchService.downloadImage(
        item.fullImageUrl,
        fallbackUrl: item.thumbnailUrl,
      );

      if (!mounted) return;

      if (bytesList == null || bytesList.isEmpty) {
        setState(() => _downloadingIndex = null);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Gagal mengunduh gambar ini. Silakan coba gambar lain.'),
          ),
        );
        return;
      }

      final bytes = Uint8List.fromList(bytesList);
      final ext = CoverImageSearchService.detectExtension(bytes, item.fullImageUrl);

      // If invoked for a specific book directly, save to DB and notify library
      if (widget.book != null) {
        final notifier = ref.read(libraryBooksProvider.notifier);
        await notifier.updateBookCover(widget.book!, bytes, ext: ext);

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Sampul "${widget.book!.title}" berhasil diperbarui!'),
          ),
        );
        Navigator.pop(
          context,
          CoverImagePickResult(
            bytes: bytes,
            ext: ext,
            sourceUrl: item.fullImageUrl,
          ),
        );
      } else {
        // Pick mode: return bytes to caller
        Navigator.pop(
          context,
          CoverImagePickResult(
            bytes: bytes,
            ext: ext,
            sourceUrl: item.fullImageUrl,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _downloadingIndex = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Terjadi kesalahan saat memasang cover: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bookTitle = widget.book?.title ?? widget.initialQuery ?? '';

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: 680,
          maxHeight: 740,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.image_search_rounded,
                      color: scheme.onPrimaryContainer,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Cari Sampul Buku Online',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (widget.book != null)
                          Text(
                            widget.book!.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurface.withValues(alpha: 0.65),
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: _downloadingIndex != null
                        ? null
                        : () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Search bar
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _queryCtrl,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _performSearch(),
                      decoration: InputDecoration(
                        hintText: 'Cari judul buku atau penulis...',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        suffixIcon: _queryCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () {
                                  _queryCtrl.clear();
                                  setState(() {});
                                },
                              )
                            : null,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _searching ? null : () => _performSearch(),
                    icon: _searching
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.search, size: 18),
                    label: const Text('Cari'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ],
              ),

              // Suggestion chips
              if (bookTitle.isNotEmpty) ...[
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ActionChip(
                        avatar: const Icon(Icons.refresh, size: 14),
                        label: Text(bookTitle),
                        onPressed: () => _performSearch(bookTitle),
                      ),
                      const SizedBox(width: 6),
                      ActionChip(
                        avatar: const Icon(Icons.auto_awesome, size: 14),
                        label: Text('$bookTitle cover'),
                        onPressed: () => _performSearch('$bookTitle cover'),
                      ),
                      if (widget.book?.author != null &&
                          widget.book!.author!.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        ActionChip(
                          avatar: const Icon(Icons.person_outline, size: 14),
                          label: Text(
                            '${widget.book!.title} ${widget.book!.author}',
                          ),
                          onPressed: () => _performSearch(
                            '${widget.book!.title} ${widget.book!.author}',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),

              // Results grid or status
              Expanded(
                child: _searching
                    ? const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 14),
                            Text(
                              'Mencari cover sampul di web...',
                              style: TextStyle(fontSize: 13.5),
                            ),
                          ],
                        ),
                      )
                    : _error != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.image_not_supported_outlined,
                                    size: 48,
                                    color: scheme.onSurface.withValues(alpha: 0.4),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _error!,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: scheme.onSurface.withValues(alpha: 0.75),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  OutlinedButton.icon(
                                    onPressed: () => _performSearch(),
                                    icon: const Icon(Icons.refresh, size: 16),
                                    label: const Text('Coba Lagi'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : _results.isEmpty
                            ? Center(
                                child: Text(
                                  'Ketik judul buku dan tekan Cari untuk menemukan cover.',
                                  style: TextStyle(
                                    color: scheme.onSurface.withValues(alpha: 0.6),
                                  ),
                                ),
                              )
                            : LayoutBuilder(
                                builder: (context, constraints) {
                                  final cols = constraints.maxWidth > 520
                                      ? 4
                                      : constraints.maxWidth > 380
                                          ? 3
                                          : 2;

                                  return GridView.builder(
                                    itemCount: _results.length,
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: cols,
                                      crossAxisSpacing: 10,
                                      mainAxisSpacing: 10,
                                      childAspectRatio: 0.67,
                                    ),
                                    itemBuilder: (ctx, index) {
                                      final item = _results[index];
                                      final isDownloading =
                                          _downloadingIndex == index;

                                      return _CoverItemCard(
                                        item: item,
                                        isDownloading: isDownloading,
                                        disabled: _downloadingIndex != null &&
                                            !isDownloading,
                                        onTap: () => _selectCover(index, item),
                                      );
                                    },
                                  );
                                },
                              ),
              ),

              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _results.isNotEmpty
                        ? 'Klik gambar cover untuk memasang langsung'
                        : '',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurface.withValues(alpha: 0.55),
                    ),
                  ),
                  TextButton(
                    onPressed: _downloadingIndex != null
                        ? null
                        : () => Navigator.pop(context),
                    child: const Text('Tutup'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CoverItemCard extends StatelessWidget {
  const _CoverItemCard({
    required this.item,
    required this.isDownloading,
    required this.disabled,
    required this.onTap,
  });

  final CoverImageItem item;
  final bool isDownloading;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: disabled ? null : onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isDownloading
                  ? scheme.primary
                  : scheme.outlineVariant.withValues(alpha: 0.5),
              width: isDownloading ? 2 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Image
              Image.network(
                item.thumbnailUrl,
                fit: BoxFit.cover,
                errorBuilder: (ctx, error, stackTrace) => Container(
                  color: scheme.surfaceContainerHighest,
                  child: Center(
                    child: Icon(
                      Icons.broken_image_outlined,
                      color: scheme.onSurface.withValues(alpha: 0.4),
                      size: 28,
                    ),
                  ),
                ),
                loadingBuilder: (ctx, child, progress) {
                  if (progress == null) return child;
                  return Container(
                    color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
                    child: const Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                },
              ),

              // Bottom info overlay (source domain and resolution)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.8),
                      ],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.sourceDomain,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (item.resolutionLabel.isNotEmpty)
                        Text(
                          item.resolutionLabel,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.8),
                            fontSize: 9,
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              // Downloading overlay
              if (isDownloading)
                Container(
                  color: Colors.black.withValues(alpha: 0.6),
                  child: const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(color: Colors.white),
                        SizedBox(height: 8),
                        Text(
                          'Memasang...',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
