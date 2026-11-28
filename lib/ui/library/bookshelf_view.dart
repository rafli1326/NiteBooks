import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/book.dart';
import '../../providers/library_providers.dart';
import 'widgets/book_cover_widget.dart';

class BookshelfView extends StatelessWidget {
  const BookshelfView({
    super.key,
    required this.books,
    required this.shelfStyle,
    required this.onOpenBook,
    required this.onOpenActions,
    this.bookShelves = const {},
    this.shelfOrder = const [],
    this.showSectionHeaders = false,
  });

  final List<Book> books;
  final ShelfStyle shelfStyle;
  final ValueChanged<Book> onOpenBook;
  final ValueChanged<Book> onOpenActions;
  final Map<String, String> bookShelves;
  final List<String> shelfOrder;
  final bool showSectionHeaders;

  _ShelfPalette _paletteFor(ShelfStyle style) {
    switch (style) {
      case ShelfStyle.warmOak:
        return const _ShelfPalette(
          surfaceMode: _ShelfSurfaceMode.naturalWood,
          wallTop: Color(0xFF9C6635),
          wallBottom: Color(0xFF70451E),
          wallHighlight: Color(0xFFC28952),
          plankTop: Color(0xFFD2995E),
          plankTopBack: Color(0xFF8C5A2C),
          lipHighlight: Color(0xFFF0C794),
          plankFrontTop: Color(0xFFB87B40),
          plankFrontBottom: Color(0xFF885323),
          grainColor: Color(0xFF5E3310),
          labelColor: Color(0xFFFFF6EA),
        );
      case ShelfStyle.walnutDark:
        return const _ShelfPalette(
          surfaceMode: _ShelfSurfaceMode.naturalWood,
          wallTop: Color(0xFF5A3B2A),
          wallBottom: Color(0xFF392317),
          wallHighlight: Color(0xFF78513B),
          plankTop: Color(0xFF8C5E44),
          plankTopBack: Color(0xFF543524),
          lipHighlight: Color(0xFFBA8B6E),
          plankFrontTop: Color(0xFF6E4731),
          plankFrontBottom: Color(0xFF472B1C),
          grainColor: Color(0xFF2E170C),
          labelColor: Color(0xFFF6EBE0),
        );
      case ShelfStyle.modernMinimal:
        return const _ShelfPalette(
          surfaceMode: _ShelfSurfaceMode.minimalWood,
          wallTop: Color(0xFFE9DCC5),
          wallBottom: Color(0xFFD2BE9C),
          wallHighlight: Color(0xFFF7EEDF),
          plankTop: Color(0xFFF4E8D1),
          plankTopBack: Color(0xFFCBB590),
          lipHighlight: Color(0xFFFFFBF2),
          plankFrontTop: Color(0xFFE7D6B8),
          plankFrontBottom: Color(0xFFC8B08A),
          grainColor: Color(0x466B4E2E),
          labelColor: Color(0xFF2B1F13),
        );
      case ShelfStyle.slateDark:
        return const _ShelfPalette(
          surfaceMode: _ShelfSurfaceMode.matteSlate,
          wallTop: Color(0xFF222833),
          wallBottom: Color(0xFF141820),
          wallHighlight: Color(0xFF343D4F),
          plankTop: Color(0xFF454E60),
          plankTopBack: Color(0xFF242A36),
          lipHighlight: Color(0xFF66738A),
          plankFrontTop: Color(0xFF2F3644),
          plankFrontBottom: Color(0xFF1D222B),
          grainColor: Color(0x00000000),
          labelColor: Color(0xFFE9EEF6),
        );
      case ShelfStyle.slateLight:
        return const _ShelfPalette(
          surfaceMode: _ShelfSurfaceMode.matteSlate,
          wallTop: Color(0xFFDDE3EC),
          wallBottom: Color(0xFFC2CBD8),
          wallHighlight: Color(0xFFF1F4F9),
          plankTop: Color(0xFFEDF1F7),
          plankTopBack: Color(0xFFB7C1D0),
          lipHighlight: Color(0xFFFFFFFF),
          plankFrontTop: Color(0xFFE1E6EE),
          plankFrontBottom: Color(0xFFC0C9D7),
          grainColor: Color(0x00000000),
          labelColor: Color(0xFF1E2633),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = _paletteFor(shelfStyle);

    return CustomPaint(
      painter: _ShelfBackWallPainter(palette: palette),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final perShelf = math.max(3, (width / 176).floor());

          if (showSectionHeaders && bookShelves.isNotEmpty) {
            final grouped = <String, List<Book>>{};
            for (final book in books) {
              final shelf = bookShelves[book.id] ?? defaultShelfName;
              grouped.putIfAbsent(shelf, () => []).add(book);
            }
            final orderedShelves = [
              ...shelfOrder.where(grouped.containsKey),
              ...grouped.keys.where((k) => !shelfOrder.contains(k)),
            ];

            final items = <Object>[];
            for (final shelfName in orderedShelves) {
              final sectionBooks = grouped[shelfName]!;
              items.add(_ShelfHeaderEntry(shelfName, sectionBooks.length));
              for (var i = 0; i < sectionBooks.length; i += perShelf) {
                items.add(
                  sectionBooks.sublist(
                    i,
                    math.min(i + perShelf, sectionBooks.length),
                  ),
                );
              }
            }

            return ListView.builder(
              padding: EdgeInsets.zero,
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                if (item is _ShelfHeaderEntry) {
                  return _ShelfSectionHeader(
                    title: item.title,
                    count: item.count,
                    palette: palette,
                    isFirst: index == 0,
                  );
                }
                return _ShelfRow(
                  books: item as List<Book>,
                  slotsPerRow: perShelf,
                  palette: palette,
                  onOpenBook: onOpenBook,
                  onOpenActions: onOpenActions,
                );
              },
            );
          }

          final rows = <List<Book>>[];
          for (var i = 0; i < books.length; i += perShelf) {
            rows.add(books.sublist(i, math.min(i + perShelf, books.length)));
          }

          return ListView.builder(
            padding: EdgeInsets.zero,
            itemCount: rows.length,
            itemBuilder: (context, rowIndex) {
              return _ShelfRow(
                books: rows[rowIndex],
                slotsPerRow: perShelf,
                palette: palette,
                onOpenBook: onOpenBook,
                onOpenActions: onOpenActions,
              );
            },
          );
        },
      ),
    );
  }
}

class _ShelfHeaderEntry {
  const _ShelfHeaderEntry(this.title, this.count);
  final String title;
  final int count;
}

class _ShelfSectionHeader extends StatelessWidget {
  const _ShelfSectionHeader({
    required this.title,
    required this.count,
    required this.palette,
    required this.isFirst,
  });

  final String title;
  final int count;
  final _ShelfPalette palette;
  final bool isFirst;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(24, isFirst ? 14 : 20, 24, 2),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  palette.plankFrontTop,
                  palette.plankFrontBottom,
                ],
              ),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: palette.lipHighlight.withValues(alpha: 0.45),
                width: 1,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x45000000),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.shelves,
                  size: 15,
                  color: palette.labelColor.withValues(alpha: 0.9),
                ),
                const SizedBox(width: 7),
                Text(
                  title,
                  style: TextStyle(
                    color: palette.labelColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: palette.labelColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      color: palette.labelColor.withValues(alpha: 0.9),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ShelfRow extends StatelessWidget {
  const _ShelfRow({
    required this.books,
    required this.slotsPerRow,
    required this.palette,
    required this.onOpenBook,
    required this.onOpenActions,
  });

  final List<Book> books;
  final int slotsPerRow;
  final _ShelfPalette palette;
  final ValueChanged<Book> onOpenBook;
  final ValueChanged<Book> onOpenActions;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _ShelfBayPainter(palette: palette),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Books resting directly onto the receding 22px wooden shelf deck
          Stack(
            alignment: Alignment.bottomCenter,
            children: [
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 22,
                child: CustomPaint(
                  painter: _ShelfLedgePainter(palette: palette),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 22, 24, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: List.generate(slotsPerRow, (idx) {
                    if (idx >= books.length) {
                      return const Expanded(child: SizedBox.shrink());
                    }
                    final book = books[idx];
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: _SkeuomorphicBookItem(
                          book: book,
                          onTap: () => onOpenBook(book),
                          onLongPress: () => onOpenActions(book),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ],
          ),
          // Bevelled wooden shelf front fascia holding book titles & metadata
          _ShelfFascia(
            palette: palette,
            books: books,
            slotsPerRow: slotsPerRow,
            onOpenBook: onOpenBook,
            onOpenActions: onOpenActions,
          ),
        ],
      ),
    );
  }
}

class _SkeuomorphicBookItem extends StatefulWidget {
  const _SkeuomorphicBookItem({
    required this.book,
    required this.onTap,
    required this.onLongPress,
  });

  final Book book;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  State<_SkeuomorphicBookItem> createState() => _SkeuomorphicBookItemState();
}

class _SkeuomorphicBookItemState extends State<_SkeuomorphicBookItem> {
  bool _pressed = false;

  /// Calculates proportional fore-edge thickness (5px..14px) from pageCount.
  double get _paperThickness {
    final pages = widget.book.pageCount;
    if (pages <= 0) return 7.0;
    return (5.0 + (pages / 95.0)).clamp(5.0, 14.0);
  }

  @override
  Widget build(BuildContext context) {
    final thickness = _paperThickness;
    final book = widget.book;

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 110),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Crisp physical book assembly: front cover + recessed fore-edge + back board
            SizedBox(
              height: 210,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final maxCoverW = math.min(
                    155.0,
                    math.max(48.0, constraints.maxWidth - thickness),
                  );
                  return AdaptiveCoverLayout(
                    book: book,
                    maxWidth: maxCoverW,
                    maxHeight: 204.0,
                    builder: (context, coverSize) {
                      return Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.48),
                                blurRadius: 12,
                                offset: const Offset(2, 5),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              // Crisp front cover board
                              Container(
                                width: coverSize.width,
                                height: coverSize.height,
                                decoration: BoxDecoration(
                                  borderRadius: const BorderRadius.horizontal(
                                    left: Radius.circular(3),
                                    right: Radius.circular(1.5),
                                  ),
                                  border: Border.all(
                                    color: Colors.black.withValues(alpha: 0.28),
                                    width: 0.6,
                                  ),
                                ),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    BookCoverWidget(book: book, borderRadius: 3),
                                    // Subtle glossy highlight along right cover edge
                                    Positioned(
                                      top: 0,
                                      bottom: 0,
                                      right: 0,
                                      width: 1.2,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: Colors.white
                                              .withValues(alpha: 0.16),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      bottom: 6,
                                      right: 6,
                                      child: Material(
                                        color:
                                            Colors.black.withValues(alpha: 0.62),
                                        shape: const CircleBorder(),
                                        child: InkWell(
                                          customBorder: const CircleBorder(),
                                          onTap: widget.onLongPress,
                                          child: const Padding(
                                            padding: EdgeInsets.all(5),
                                            child: Icon(
                                              Icons.more_horiz,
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
                              // Recessed paper fore-edge + outer back-cover board
                              CustomPaint(
                                size: Size(thickness, coverSize.height),
                                painter: _PaperEdgePainter(
                                  thickness: thickness,
                                  pageCount: book.pageCount,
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
          ],
        ),
      ),
    );
  }
}

class _PaperEdgePainter extends CustomPainter {
  _PaperEdgePainter({required this.thickness, required this.pageCount});

  final double thickness;
  final int pageCount;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rimW = (w * 0.22).clamp(1.4, 2.2);
    final paperW = (w - rimW).clamp(2.5, w);

    // 1. Back cover board tapering inward into perspective
    final backPath = Path()
      ..moveTo(0, 1.5)
      ..lineTo(w, 3.2)
      ..lineTo(w, h - 3.2)
      ..lineTo(0, h - 1.5)
      ..close();
    canvas.drawPath(
      backPath,
      Paint()
        ..color = const Color(0xFF2B2623)
        ..isAntiAlias = true,
    );

    // Subtle matte edge highlight along outer back cover
    canvas.drawLine(
      Offset(w - 0.5, 3.4),
      Offset(w - 0.5, h - 3.4),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.14)
        ..strokeWidth = 0.7
        ..isAntiAlias = true,
    );

    // 2. Recessed paper block sandwiched between front and back covers
    final paperPath = Path()
      ..moveTo(0, 3.0)
      ..lineTo(paperW, 4.2)
      ..lineTo(paperW, h - 4.2)
      ..lineTo(0, h - 3.0)
      ..close();

    canvas.save();
    canvas.clipPath(paperPath);

    final paperRect = Rect.fromLTWH(0, 3.0, paperW, h - 6.0);
    canvas.drawRect(
      paperRect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFC0B69F), Color(0xFFE5DEC9), Color(0xFFC8BEA7)],
        ).createShader(paperRect),
    );

    // Vertical ambient cover-overhang shadow at top & bottom
    canvas.drawRect(
      paperRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.08, 0.92, 1.0],
          colors: [
            Colors.black.withValues(alpha: 0.24),
            Colors.transparent,
            Colors.transparent,
            Colors.black.withValues(alpha: 0.24),
          ],
        ).createShader(paperRect),
    );

    // Front cover contact shadow along left edge of the pages
    final seamShadowW = math.min(paperW, 3.0);
    canvas.drawRect(
      Rect.fromLTWH(0, 3.0, seamShadowW, h - 6.0),
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.black.withValues(alpha: 0.34),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, 3.0, seamShadowW, h - 6.0)),
    );

    // Fine anti-aliased hairline paper striations
    final linePaint = Paint()
      ..color = const Color(0x22685D4C)
      ..strokeWidth = 0.45
      ..isAntiAlias = true;
    const step = 1.6;
    for (var x = step; x < paperW - 0.6; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), linePaint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PaperEdgePainter old) =>
      old.thickness != thickness || old.pageCount != pageCount;
}

class _WoodGrainSpec {
  const _WoodGrainSpec({
    required this.wallAccentAlpha,
    required this.wallBaseAlpha,
    required this.wallAccentWidth,
    required this.wallBaseWidth,
    required this.wallLightStreakAlpha,
    required this.wallDarkGrooveAlpha,
    required this.wallLightGrooveAlpha,
    required this.ledgeSegW,
    required this.ledgeWaveAmp,
    required this.ledgeStrokeWidth,
    required this.ledgeAlpha,
    required this.ledgeHighlightAlpha,
    required this.ledgeLipAlpha,
    required this.fasciaLines,
    required this.fasciaSegW,
    required this.fasciaWaveAmp,
    required this.fasciaEndWaveFactor,
    required this.fasciaStrongWidth,
    required this.fasciaWeakWidth,
    required this.fasciaStrongAlpha,
    required this.fasciaWeakAlpha,
    required this.fasciaHighlightAlpha,
    required this.fasciaSheenAlpha,
    required this.fasciaBottomColor,
    required this.fasciaBottomWidth,
  });

  final double wallAccentAlpha;
  final double wallBaseAlpha;
  final double wallAccentWidth;
  final double wallBaseWidth;
  final double wallLightStreakAlpha;
  final double? wallDarkGrooveAlpha;
  final double wallLightGrooveAlpha;
  final double ledgeSegW;
  final double ledgeWaveAmp;
  final double ledgeStrokeWidth;
  final double ledgeAlpha;
  final double ledgeHighlightAlpha;
  final double ledgeLipAlpha;
  final int fasciaLines;
  final double fasciaSegW;
  final double fasciaWaveAmp;
  final double fasciaEndWaveFactor;
  final double fasciaStrongWidth;
  final double fasciaWeakWidth;
  final double fasciaStrongAlpha;
  final double fasciaWeakAlpha;
  final double fasciaHighlightAlpha;
  final double fasciaSheenAlpha;
  final Color? fasciaBottomColor;
  final double fasciaBottomWidth;

  /// Exact preserved Minimalis Terang woodwork specification.
  static const minimal = _WoodGrainSpec(
    wallAccentAlpha: 0.45,
    wallBaseAlpha: 0.26,
    wallAccentWidth: 1.1,
    wallBaseWidth: 0.65,
    wallLightStreakAlpha: 0.08,
    wallDarkGrooveAlpha: null,
    wallLightGrooveAlpha: 0.22,
    ledgeSegW: 140.0,
    ledgeWaveAmp: 1.1,
    ledgeStrokeWidth: 0.7,
    ledgeAlpha: 0.34,
    ledgeHighlightAlpha: 0.0,
    ledgeLipAlpha: 0.62,
    fasciaLines: 7,
    fasciaSegW: 160.0,
    fasciaWaveAmp: 1.4,
    fasciaEndWaveFactor: 0.2,
    fasciaStrongWidth: 0.95,
    fasciaWeakWidth: 0.55,
    fasciaStrongAlpha: 0.42,
    fasciaWeakAlpha: 0.24,
    fasciaHighlightAlpha: 0.0,
    fasciaSheenAlpha: 0.32,
    fasciaBottomColor: null,
    fasciaBottomWidth: 1.5,
  );

  /// Balanced crisp oak & walnut grain matching Minimalis Terang's refinement.
  static const natural = _WoodGrainSpec(
    wallAccentAlpha: 0.26,
    wallBaseAlpha: 0.15,
    wallAccentWidth: 0.85,
    wallBaseWidth: 0.55,
    wallLightStreakAlpha: 0.075,
    wallDarkGrooveAlpha: 0.25,
    wallLightGrooveAlpha: 0.14,
    ledgeSegW: 185.0,
    ledgeWaveAmp: 0.85,
    ledgeStrokeWidth: 0.62,
    ledgeAlpha: 0.21,
    ledgeHighlightAlpha: 0.06,
    ledgeLipAlpha: 0.48,
    fasciaLines: 6,
    fasciaSegW: 210.0,
    fasciaWaveAmp: 0.85,
    fasciaEndWaveFactor: 0.0,
    fasciaStrongWidth: 0.72,
    fasciaWeakWidth: 0.48,
    fasciaStrongAlpha: 0.22,
    fasciaWeakAlpha: 0.13,
    fasciaHighlightAlpha: 0.06,
    fasciaSheenAlpha: 0.28,
    fasciaBottomColor: Color(0x3D000000),
    fasciaBottomWidth: 1.2,
  );

  static _WoodGrainSpec forMode(_ShelfSurfaceMode mode) =>
      mode == _ShelfSurfaceMode.minimalWood ? minimal : natural;
}

class _ShelfBackWallPainter extends CustomPainter {
  _ShelfBackWallPainter({required this.palette});

  final _ShelfPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.wallTop, palette.wallBottom],
        ).createShader(rect),
    );

    if (palette.surfaceMode == _ShelfSurfaceMode.matteSlate) return;

    final spec = _WoodGrainSpec.forMode(palette.surfaceMode);
    _paintPaneledWoodWall(canvas, size, spec);
  }

  void _paintPaneledWoodWall(
    Canvas canvas,
    Size size,
    _WoodGrainSpec spec,
  ) {
    const panelWidth = 58.0;
    final boardCount = (size.width / panelWidth).ceil();

    final darkGroove = Paint()
      ..color = spec.wallDarkGrooveAlpha == null
          ? palette.grainColor
          : palette.grainColor.withValues(alpha: spec.wallDarkGrooveAlpha!)
      ..strokeWidth = 1.2;
    final lightGroove = Paint()
      ..color = palette.lipHighlight.withValues(alpha: spec.wallLightGrooveAlpha)
      ..strokeWidth = 0.9;

    for (var b = 0; b < boardCount; b++) {
      final x0 = b * panelWidth;
      final bw = math.min(panelWidth, size.width - x0);
      if (bw <= 0) break;

      final boardRect = Rect.fromLTWH(x0, 0, bw, size.height);
      final hash = ((b * 73) ^ (b * 19)) % 9;
      final isLighter = hash.isEven;
      final tintAlpha = 0.04 + (hash % 4) * 0.025;

      canvas.save();
      canvas.clipRect(boardRect);

      canvas.drawRect(
        boardRect,
        Paint()
          ..shader = LinearGradient(
            colors: [
              (isLighter ? palette.lipHighlight : palette.grainColor)
                  .withValues(alpha: tintAlpha),
              Colors.transparent,
              palette.grainColor.withValues(alpha: tintAlpha * 0.9),
            ],
          ).createShader(boardRect),
      );

      const grainCycle = 240.0;
      final cycles = (size.height / grainCycle).ceil() + 1;
      for (var i = 0; i < 6; i++) {
        final seed = (b * 31 + i * 17) % 29;
        final baseX = x0 + 6.0 + ((bw - 12.0) / 5.0) * i + (seed % 5) - 2.0;
        final waveAmp = 2.2 + (seed % 4) * 0.9;
        final phase = (seed % 2) == 0 ? 1.0 : -1.0;

        final path = Path()..moveTo(baseX, 0);
        for (var c = 0; c < cycles; c++) {
          final yStart = c * grainCycle;
          final yMid = yStart + grainCycle * 0.5;
          final yEnd = yStart + grainCycle;
          path.cubicTo(
            baseX + waveAmp * phase,
            yStart + grainCycle * 0.22,
            baseX - waveAmp * phase,
            yMid + grainCycle * 0.08,
            baseX + (waveAmp * 0.35 * phase),
            yEnd,
          );
        }

        final isAccent = (i + b) % 3 == 0;
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = isAccent ? spec.wallAccentWidth : spec.wallBaseWidth
            ..isAntiAlias = true
            ..color = palette.grainColor.withValues(
              alpha: isAccent ? spec.wallAccentAlpha : spec.wallBaseAlpha,
            ),
        );
      }

      for (var i = 0; i < 4; i++) {
        final fx = x0 + 10.0 + ((bw - 20.0) / 3.0) * i + ((b * 11 + i) % 4);
        canvas.drawLine(
          Offset(fx, 0),
          Offset(fx, size.height),
          Paint()
            ..color =
                palette.lipHighlight.withValues(alpha: spec.wallLightStreakAlpha)
            ..strokeWidth = 0.5,
        );
      }

      canvas.restore();

      if (x0 > 0) {
        canvas.drawLine(Offset(x0, 0), Offset(x0, size.height), darkGroove);
        canvas.drawLine(
          Offset(x0 + 1.1, 0),
          Offset(x0 + 1.1, size.height),
          lightGroove,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ShelfBackWallPainter old) =>
      old.palette != palette;
}

class _ShelfBayPainter extends CustomPainter {
  _ShelfBayPainter({required this.palette});

  final _ShelfPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // Soft center-wall spotlight behind the books
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, 0.1),
          radius: 0.85,
          colors: [
            palette.wallHighlight.withValues(alpha: 0.34),
            Colors.transparent,
          ],
        ).createShader(rect),
    );

    // Deep shadow cast down from the shelf plank directly above
    final topShadowRect = Rect.fromLTWH(0, 0, size.width, 28);
    canvas.drawRect(
      topShadowRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.44),
            Colors.black.withValues(alpha: 0.14),
            Colors.transparent,
          ],
        ).createShader(topShadowRect),
    );

    // Subtle left & right alcove vignette
    const edgeW = 24.0;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, edgeW, size.height),
      Paint()
        ..shader = LinearGradient(
          colors: [Colors.black.withValues(alpha: 0.22), Colors.transparent],
        ).createShader(Rect.fromLTWH(0, 0, edgeW, size.height)),
    );
    canvas.drawRect(
      Rect.fromLTWH(size.width - edgeW, 0, edgeW, size.height),
      Paint()
        ..shader = LinearGradient(
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.22)],
        ).createShader(
          Rect.fromLTWH(size.width - edgeW, 0, edgeW, size.height),
        ),
    );
  }

  @override
  bool shouldRepaint(covariant _ShelfBayPainter old) =>
      old.palette != palette;
}

class _ShelfLedgePainter extends CustomPainter {
  _ShelfLedgePainter({required this.palette});

  final _ShelfPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.plankTopBack, palette.plankTop],
        ).createShader(rect),
    );

    final isLightSlate = palette.surfaceMode == _ShelfSurfaceMode.matteSlate &&
        palette.plankFrontTop.computeLuminance() > 0.45;

    // Back wall seam shadow
    canvas.drawLine(
      Offset.zero,
      Offset(size.width, 0),
      Paint()
        ..color = Colors.black.withValues(alpha: isLightSlate ? 0.22 : 0.35)
        ..strokeWidth = 1.2,
    );

    var lipAlpha = isLightSlate ? 0.85 : 0.52;
    var lipWidth = 1.35;

    if (palette.surfaceMode != _ShelfSurfaceMode.matteSlate) {
      final spec = _WoodGrainSpec.forMode(palette.surfaceMode);
      lipAlpha = spec.ledgeLipAlpha;
      lipWidth = palette.surfaceMode == _ShelfSurfaceMode.minimalWood
          ? 1.4
          : 1.3;
      for (var i = 0; i < 4; i++) {
        final baseY = 4.5 + i * 4.4;
        final path = Path()..moveTo(0, baseY);
        for (var x = 0.0; x < size.width; x += spec.ledgeSegW) {
          final sign = (((x ~/ spec.ledgeSegW) + i).isEven) ? 1.0 : -1.0;
          path.quadraticBezierTo(
            x + spec.ledgeSegW * 0.5,
            baseY + spec.ledgeWaveAmp * sign,
            math.min(size.width, x + spec.ledgeSegW),
            baseY,
          );
        }
        final isWarmVein = spec.ledgeHighlightAlpha > 0 && i == 1;
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = spec.ledgeStrokeWidth
            ..isAntiAlias = true
            ..color = (isWarmVein ? palette.lipHighlight : palette.grainColor)
                .withValues(
              alpha: isWarmVein ? spec.ledgeHighlightAlpha : spec.ledgeAlpha,
            ),
        );
      }
    }

    canvas.drawLine(
      Offset(0, size.height - 0.7),
      Offset(size.width, size.height - 0.7),
      Paint()
        ..color = palette.lipHighlight.withValues(alpha: lipAlpha)
        ..strokeWidth = lipWidth,
    );
  }

  @override
  bool shouldRepaint(covariant _ShelfLedgePainter old) =>
      old.palette != palette;
}

class _ShelfFasciaPainter extends CustomPainter {
  _ShelfFasciaPainter({required this.palette});

  final _ShelfPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.plankFrontTop, palette.plankFrontBottom],
        ).createShader(rect),
    );

    canvas.save();
    canvas.clipRect(rect);

    if (palette.surfaceMode == _ShelfSurfaceMode.matteSlate) {
      final isLightSlate = palette.plankFrontTop.computeLuminance() > 0.45;
      canvas.drawLine(
        const Offset(0, 1.0),
        Offset(size.width, 1.0),
        Paint()
          ..color =
              palette.lipHighlight.withValues(alpha: isLightSlate ? 0.55 : 0.28)
          ..strokeWidth = 0.9,
      );
      canvas.drawLine(
        Offset(0, size.height - 0.8),
        Offset(size.width, size.height - 0.8),
        Paint()
          ..color = Colors.black.withValues(alpha: isLightSlate ? 0.14 : 0.34)
          ..strokeWidth = 1.4,
      );
      canvas.restore();
      return;
    }

    final spec = _WoodGrainSpec.forMode(palette.surfaceMode);
    for (var i = 0; i < spec.fasciaLines; i++) {
      final baseY = 3.5 +
          ((size.height - 7.0) / math.max(1, spec.fasciaLines - 1)) * i;
      final path = Path()..moveTo(0, baseY);
      for (var x = 0.0; x < size.width; x += spec.fasciaSegW) {
        final wave = ((x ~/ spec.fasciaSegW) + i).isEven
            ? spec.fasciaWaveAmp
            : -spec.fasciaWaveAmp;
        path.cubicTo(
          x + spec.fasciaSegW * 0.35,
          baseY + wave,
          x + spec.fasciaSegW * 0.7,
          baseY - wave * 0.7,
          math.min(size.width, x + spec.fasciaSegW),
          baseY + (wave * spec.fasciaEndWaveFactor),
        );
      }

      final isWarmVein = spec.fasciaHighlightAlpha > 0 && i == 2;
      final isStrong = i.isEven;
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth =
              isStrong ? spec.fasciaStrongWidth : spec.fasciaWeakWidth
          ..isAntiAlias = true
          ..color = (isWarmVein ? palette.lipHighlight : palette.grainColor)
              .withValues(
            alpha: isWarmVein
                ? spec.fasciaHighlightAlpha
                : (isStrong ? spec.fasciaStrongAlpha : spec.fasciaWeakAlpha),
          ),
      );
    }

    canvas.drawLine(
      const Offset(0, 1.0),
      Offset(size.width, 1.0),
      Paint()
        ..color = palette.lipHighlight.withValues(alpha: spec.fasciaSheenAlpha)
        ..strokeWidth = 0.9,
    );
    canvas.drawLine(
      Offset(0, size.height - 0.8),
      Offset(size.width, size.height - 0.8),
      Paint()
        ..color = spec.fasciaBottomColor ?? palette.grainColor
        ..strokeWidth = spec.fasciaBottomWidth,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ShelfFasciaPainter old) =>
      old.palette != palette;
}

class _ShelfFascia extends StatelessWidget {
  const _ShelfFascia({
    required this.palette,
    required this.books,
    required this.slotsPerRow,
    required this.onOpenBook,
    required this.onOpenActions,
  });

  final _ShelfPalette palette;
  final List<Book> books;
  final int slotsPerRow;
  final ValueChanged<Book> onOpenBook;
  final ValueChanged<Book> onOpenActions;

  @override
  Widget build(BuildContext context) {
    final isLightText = palette.labelColor.computeLuminance() > 0.5;
    final labelShadows = isLightText
        ? const [
            Shadow(
              color: Color(0x88000000),
              offset: Offset(0, 1),
              blurRadius: 2,
            ),
          ]
        : const [
            Shadow(
              color: Color(0x55FFFFFF),
              offset: Offset(0, 1),
              blurRadius: 1,
            ),
          ];

    return DecoratedBox(
      decoration: BoxDecoration(
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.36),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _ShelfFasciaPainter(palette: palette),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
          child: Row(
            children: List.generate(slotsPerRow, (idx) {
              if (idx >= books.length) {
                return const Expanded(child: SizedBox.shrink());
              }
              final book = books[idx];
              final subtitle = book.pageCount > 0
                  ? '${book.pageCount} hlm${book.currentPage > 0 ? ' • ${(book.progress * 100).round()}%' : ''}'
                  : book.format.label;

              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onOpenBook(book),
                  onLongPress: () => onOpenActions(book),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          book.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.labelColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                            shadows: labelShadows,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.labelColor.withValues(alpha: 0.72),
                            fontSize: 10,
                            height: 1.15,
                            shadows: labelShadows,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

enum _ShelfSurfaceMode {
  naturalWood,
  minimalWood,
  matteSlate,
}

class _ShelfPalette {
  const _ShelfPalette({
    required this.surfaceMode,
    required this.wallTop,
    required this.wallBottom,
    required this.wallHighlight,
    required this.plankTop,
    required this.plankTopBack,
    required this.lipHighlight,
    required this.plankFrontTop,
    required this.plankFrontBottom,
    required this.grainColor,
    required this.labelColor,
  });

  final _ShelfSurfaceMode surfaceMode;
  final Color wallTop;
  final Color wallBottom;
  final Color wallHighlight;
  final Color plankTop;
  final Color plankTopBack;
  final Color lipHighlight;
  final Color plankFrontTop;
  final Color plankFrontBottom;
  final Color grainColor;
  final Color labelColor;
}

