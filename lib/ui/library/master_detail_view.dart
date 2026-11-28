import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../models/book.dart';
import 'widgets/book_cover_widget.dart';

class MasterDetailView extends StatelessWidget {
  const MasterDetailView({
    super.key,
    required this.books,
    required this.selectedBookId,
    required this.onSelectBook,
    required this.onOpenBook,
    required this.onEditMetadata,
    required this.onAutoMetadata,
    required this.onDeleteBook,
    this.onSearchCover,
  });

  final List<Book> books;
  final String? selectedBookId;
  final ValueChanged<Book> onSelectBook;
  final ValueChanged<Book> onOpenBook;
  final ValueChanged<Book> onEditMetadata;
  final ValueChanged<Book> onAutoMetadata;
  final ValueChanged<Book> onDeleteBook;
  final ValueChanged<Book>? onSearchCover;

  @override
  Widget build(BuildContext context) {
    final selected = books.where((b) => b.id == selectedBookId).firstOrNull ??
        books.first;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isPortrait = constraints.maxHeight > constraints.maxWidth;
        final isWide = constraints.maxWidth >= 720;

        if (!isWide) {
          return Column(
            children: [
              SizedBox(
                height: 360,
                child: _HeroDetailPanel(
                  book: selected,
                  isPortrait: true,
                  onOpenBook: () => onOpenBook(selected),
                  onEditMetadata: () => onEditMetadata(selected),
                  onAutoMetadata: () => onAutoMetadata(selected),
                  onDeleteBook: () => onDeleteBook(selected),
                  onSearchCover: onSearchCover != null
                      ? () => onSearchCover!(selected)
                      : null,
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: _MasterList(
                  books: books,
                  selectedId: selected.id,
                  onSelectBook: onSelectBook,
                  isPortrait: true,
                ),
              ),
            ],
          );
        }

        final masterWidth = isPortrait
            ? (constraints.maxWidth * 0.33).clamp(240.0, 275.0)
            : 330.0;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: masterWidth,
              child: _MasterList(
                books: books,
                selectedId: selected.id,
                onSelectBook: onSelectBook,
                isPortrait: isPortrait,
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: _HeroDetailPanel(
                book: selected,
                isPortrait: isPortrait,
                onOpenBook: () => onOpenBook(selected),
                onEditMetadata: () => onEditMetadata(selected),
                onAutoMetadata: () => onAutoMetadata(selected),
                onDeleteBook: () => onDeleteBook(selected),
                onSearchCover: onSearchCover != null
                    ? () => onSearchCover!(selected)
                    : null,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MasterList extends StatelessWidget {
  const _MasterList({
    required this.books,
    required this.selectedId,
    required this.onSelectBook,
    this.isPortrait = false,
  });

  final List<Book> books;
  final String selectedId;
  final ValueChanged<Book> onSelectBook;
  final bool isPortrait;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: books.length,
      separatorBuilder: (_, _) => Divider(
        height: 1,
        indent: isPortrait ? 60 : 72,
      ),
      itemBuilder: (context, index) {
        final book = books[index];
        final isSelected = book.id == selectedId;
        final scheme = Theme.of(context).colorScheme;

        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: isPortrait ? 6 : 8,
            vertical: 2,
          ),
          child: ListTile(
            selected: isSelected,
            selectedTileColor: scheme.primary.withValues(alpha: 0.14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: isSelected
                  ? BorderSide(
                      color: scheme.primary.withValues(alpha: 0.35),
                      width: 1,
                    )
                  : BorderSide.none,
            ),
            contentPadding: EdgeInsets.symmetric(
              horizontal: isPortrait ? 10 : 14,
              vertical: isPortrait ? 4 : 6,
            ),
            leading: SizedBox(
              width: isPortrait ? 40 : 48,
              height: isPortrait ? 56 : 64,
              child: AdaptiveCoverLayout(
                book: book,
                maxWidth: isPortrait ? 40 : 48,
                maxHeight: isPortrait ? 56 : 64,
                builder: (context, coverSize) => Center(
                  child: SizedBox(
                    width: coverSize.width,
                    height: coverSize.height,
                    child: BookCoverWidget(
                      book: book,
                      borderRadius: 4,
                      showFormatBadge: false,
                    ),
                  ),
                ),
              ),
            ),
            title: Text(
              book.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                fontSize: isPortrait ? 13 : 14,
                height: 1.2,
              ),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                [
                  if (book.author != null && book.author!.isNotEmpty)
                    book.author!,
                  book.format.label,
                  if (book.currentPage > 0 && book.pageCount > 0)
                    '${(book.progress * 100).round()}%',
                ].join(' • '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: isPortrait ? 11 : 12,
                  color: isSelected
                      ? scheme.primary.withValues(alpha: 0.9)
                      : null,
                ),
              ),
            ),
            onTap: () => onSelectBook(book),
          ),
        );
      },
    );
  }
}

class _HeroDetailPanel extends StatelessWidget {
  const _HeroDetailPanel({
    required this.book,
    required this.onOpenBook,
    required this.onEditMetadata,
    required this.onAutoMetadata,
    required this.onDeleteBook,
    this.onSearchCover,
    this.isPortrait = false,
  });

  final Book book;
  final VoidCallback onOpenBook;
  final VoidCallback onEditMetadata;
  final VoidCallback onAutoMetadata;
  final VoidCallback onDeleteBook;
  final VoidCallback? onSearchCover;
  final bool isPortrait;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isLight = theme.brightness == Brightness.light;
    final hasCoverFile =
        book.coverImagePath != null && File(book.coverImagePath!).existsSync();

    return Stack(
      fit: StackFit.expand,
      children: [
        // Blurred Hero Backdrop
        if (hasCoverFile)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: isPortrait ? 330 : 290,
            child: ClipRect(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: Opacity(
                  opacity: isLight ? 0.20 : 0.35,
                  child: Image.file(
                    File(book.coverImagePath!),
                    key: ValueKey(book.coverImagePath),
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ),
          ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: isPortrait ? 340 : 300,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  theme.scaffoldBackgroundColor,
                ],
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              isPortrait ? 20 : 28,
              isPortrait ? 20 : 24,
              isPortrait ? 20 : 28,
              28,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AdaptiveCoverLayout(
                      book: book,
                      maxWidth: isPortrait ? 135 : 185,
                      maxHeight: isPortrait ? 180 : 235,
                      builder: (context, coverSize) => SizedBox(
                        width: coverSize.width,
                        height: coverSize.height,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black
                                    .withValues(alpha: isLight ? 0.22 : 0.5),
                                blurRadius: 20,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Material(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: onSearchCover,
                              child: BookCoverWidget(book: book, borderRadius: 10),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: isPortrait ? 18 : 24),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            book.title,
                            style: TextStyle(
                              fontSize: isPortrait ? 22 : 26,
                              fontWeight: FontWeight.w800,
                              height: 1.18,
                            ),
                          ),
                          if (book.author != null &&
                              book.author!.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              book.author!,
                              style: TextStyle(
                                fontSize: isPortrait ? 15 : 16,
                                color: scheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          SizedBox(height: isPortrait ? 10 : 14),
                          Wrap(
                            spacing: isPortrait ? 6 : 8,
                            runSpacing: isPortrait ? 6 : 8,
                            children: [
                              _InfoChip(label: book.format.label),
                              if (book.releaseYear != null)
                                _InfoChip(label: '${book.releaseYear}'),
                              if (book.publisher != null &&
                                  book.publisher!.isNotEmpty)
                                _InfoChip(label: book.publisher!),
                              if (book.pageCount > 0)
                                _InfoChip(label: '${book.pageCount} halaman'),
                              _InfoChip(
                                label:
                                    book.readingDirection == ReadingDirection.rtl
                                        ? 'RTL (Manga)'
                                        : 'LTR',
                              ),
                            ],
                          ),
                          if (isPortrait) ...[
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                onPressed: onOpenBook,
                                icon: const Icon(Icons.menu_book_rounded),
                                label: Text(
                                  book.currentPage > 0
                                      ? 'Lanjut Baca (Hal. ${book.currentPage + 1})'
                                      : 'Mulai Membaca',
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: onAutoMetadata,
                                    icon: const Icon(
                                      Icons.cloud_download_outlined,
                                      size: 16,
                                    ),
                                    label: const Text(
                                      'Metadata',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: onEditMetadata,
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 16,
                                    ),
                                    label: const Text(
                                      'Edit',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  tooltip: 'Hapus dari Pustaka',
                                  onPressed: onDeleteBook,
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ],
                            ),
                          ] else ...[
                            const SizedBox(height: 18),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                FilledButton.icon(
                                  onPressed: onOpenBook,
                                  icon: const Icon(Icons.menu_book_rounded),
                                  label: Text(
                                    book.currentPage > 0
                                        ? 'Lanjut Baca (Hal. ${book.currentPage + 1})'
                                        : 'Mulai Membaca',
                                  ),
                                ),
                                OutlinedButton.icon(
                                  onPressed: onAutoMetadata,
                                  icon:
                                      const Icon(Icons.cloud_download_outlined),
                                  label: const Text('Download Metadata'),
                                ),
                                if (onSearchCover != null)
                                  OutlinedButton.icon(
                                    onPressed: onSearchCover,
                                    icon: const Icon(
                                      Icons.image_search_rounded,
                                    ),
                                    label: const Text('Cari Cover'),
                                  ),
                                OutlinedButton.icon(
                                  onPressed: onEditMetadata,
                                  icon: const Icon(Icons.edit_outlined),
                                  label: const Text('Edit Metadata'),
                                ),
                                IconButton(
                                  tooltip: 'Hapus dari Pustaka',
                                  onPressed: onDeleteBook,
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (book.genres.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  Text(
                    'GENRE',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                      color: scheme.onSurface.withValues(alpha: 0.56),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: book.genres
                        .map((g) => Chip(label: Text(g)))
                        .toList(),
                  ),
                ],
                const SizedBox(height: 24),
                Text(
                  'SINOPSIS',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.1,
                    color: scheme.onSurface.withValues(alpha: 0.56),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  book.synopsis?.isNotEmpty == true
                      ? book.synopsis!
                      : 'Belum ada sinopsis. Gunakan tombol "Download Metadata" untuk mengambil sinopsis dan info buku secara otomatis, atau isi secara manual via "Edit Metadata".',
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.6,
                    color: book.synopsis?.isNotEmpty == true
                        ? scheme.onSurface.withValues(alpha: 0.88)
                        : scheme.onSurface.withValues(alpha: 0.56),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Lokasi file: ${book.filePath}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurface.withValues(alpha: 0.48),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: onSurface.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: onSurface.withValues(alpha: 0.14)),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
      ),
    );
  }
}

