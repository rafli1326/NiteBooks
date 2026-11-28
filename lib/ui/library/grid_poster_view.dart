import 'package:flutter/material.dart';

import '../../models/book.dart';
import 'widgets/book_cover_widget.dart';

class GridPosterView extends StatelessWidget {
  const GridPosterView({
    super.key,
    required this.books,
    required this.scale,
    required this.onScaleChanged,
    required this.onOpenBook,
    required this.onOpenActions,
  });

  final List<Book> books;
  final double scale;
  final ValueChanged<double> onScaleChanged;
  final ValueChanged<Book> onOpenBook;
  final ValueChanged<Book> onOpenActions;

  @override
  Widget build(BuildContext context) {
    final maxExtent = 185.0 * scale;

    return Column(
      children: [
        // Thumbnail scale slider bar for 8-13" tablets
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Row(
            children: [
              Text(
                '${books.length} buku',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65),
                  fontSize: 13,
                ),
              ),
              const Spacer(),
              const Icon(Icons.photo_size_select_small, size: 16),
              SizedBox(
                width: 150,
                child: Slider(
                  value: scale,
                  min: 0.7,
                  max: 1.5,
                  onChanged: onScaleChanged,
                ),
              ),
              const Icon(Icons.photo_size_select_large, size: 18),
            ],
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: maxExtent,
              mainAxisSpacing: 18,
              crossAxisSpacing: 16,
              childAspectRatio: 0.56,
            ),
            itemCount: books.length,
            itemBuilder: (context, index) {
              final book = books[index];
              final pct = (book.progress * 100).round();

              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => onOpenBook(book),
                onLongPress: () => onOpenActions(book),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          return AdaptiveCoverLayout(
                            book: book,
                            maxWidth: constraints.maxWidth,
                            maxHeight: constraints.maxHeight,
                            builder: (context, coverSize) {
                              return Align(
                                alignment: Alignment.bottomCenter,
                                child: SizedBox(
                                  width: coverSize.width,
                                  height: coverSize.height,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      BookCoverWidget(
                                        book: book,
                                        borderRadius: 8,
                                      ),
                                      Positioned(
                                        bottom: 8,
                                        right: 8,
                                        child: Material(
                                          color: Colors.black
                                              .withValues(alpha: 0.65),
                                          shape: const CircleBorder(),
                                          child: InkWell(
                                            customBorder: const CircleBorder(),
                                            onTap: () => onOpenActions(book),
                                            child: const Padding(
                                              padding: EdgeInsets.all(6),
                                              child: Icon(
                                                Icons.more_vert,
                                                size: 16,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      book.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            book.author ?? book.format.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: 0.6),
                            ),
                          ),
                        ),
                        if (book.currentPage > 0)
                          Text(
                            '$pct%',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

