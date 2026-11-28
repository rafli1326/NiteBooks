import 'package:flutter/painting.dart';

import 'document_parser.dart';

class EpubPaginatedResult {
  const EpubPaginatedResult({
    required this.pages,
    required this.toc,
    this.pageChapterTitles = const [],
  });

  final List<List<EpubParagraph>> pages;
  final List<TocEntry> toc;
  final List<String> pageChapterTitles;
}

class EpubPaginator {
  static TextStyle resolveParagraphStyle({
    required EpubParagraph para,
    required double fontSize,
    required double lineHeight,
    TextStyle? baseStyle,
    Color? color,
  }) {
    final override = para.isHeading
        ? TextStyle(
            color: color,
            fontSize: fontSize + (4 - para.headingLevel).clamp(1, 4) * 2.5,
            height: 1.3,
            fontWeight: FontWeight.w700,
          )
        : TextStyle(
            color: color,
            fontSize: fontSize,
            height: lineHeight,
          );
    return baseStyle != null ? baseStyle.merge(override) : override;
  }

  static double paragraphSpacingAfter(EpubParagraph para, double fontSize) =>
      para.isHeading ? fontSize * 0.85 : fontSize * 0.55;

  static TextAlign paragraphTextAlign(EpubParagraph para) =>
      para.isHeading ? TextAlign.start : TextAlign.justify;

  /// Prepends classic 4-nbsp first-line indent to body paragraphs.
  static String formatParagraphInitialText({
    required EpubParagraph para,
  }) {
    if (para.isHeading) return para.text.trim();
    final trimmed = para.text.trimLeft();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('•')) return trimmed;
    if (trimmed.startsWith('\u00A0') ||
        trimmed.startsWith('\u2003') ||
        trimmed.startsWith('\u3000') ||
        trimmed.startsWith('\t')) {
      return trimmed;
    }
    return '\u00A0\u00A0\u00A0\u00A0$trimmed';
  }

  static EpubPaginatedResult paginate({
    required List<EpubChapter> chapters,
    required double maxWidth,
    required double maxHeight,
    required double fontSize,
    required double lineHeight,
    TextScaler textScaler = TextScaler.noScaling,
    TextStyle? baseStyle,
    TextDirection textDirection = TextDirection.ltr,
    Locale? locale,
    TextWidthBasis textWidthBasis = TextWidthBasis.parent,
    TextHeightBehavior? textHeightBehavior,
  }) {
    if (chapters.isEmpty || maxWidth <= 20 || maxHeight <= 40) {
      return const EpubPaginatedResult(pages: [], toc: []);
    }

    const epsilon = 0.5;
    final pages = <List<EpubParagraph>>[];
    final toc = <TocEntry>[];
    final pageChapterTitles = <String>[];
    final minOrphanHeight = textScaler.scale(fontSize) * lineHeight * 2.5;

    for (final chapter in chapters) {
      toc.add(TocEntry(title: chapter.title, pageIndex: pages.length));
      var currentPage = <EpubParagraph>[];
      double usedHeight = 0.0;

      void flushPage() {
        if (currentPage.isNotEmpty) {
          pages.add(currentPage);
          pageChapterTitles.add(chapter.title);
          currentPage = <EpubParagraph>[];
          usedHeight = 0.0;
        }
      }

      for (final para in chapter.paragraphs) {
        final textAlign = paragraphTextAlign(para);
        final style = resolveParagraphStyle(
          para: para,
          fontSize: fontSize,
          lineHeight: lineHeight,
          baseStyle: baseStyle,
        );
        final spacingAfter = paragraphSpacingAfter(para, fontSize);

        // Split oversized paragraphs cleanly across pages so text never clips
        var remaining = formatParagraphInitialText(para: para);
        var isFirstPart = true;

        while (remaining.isNotEmpty) {
          final painter = TextPainter(
            text: TextSpan(text: remaining, style: style),
            textAlign: textAlign,
            textDirection: textDirection,
            textScaler: textScaler,
            locale: locale,
            textWidthBasis: textWidthBasis,
            textHeightBehavior: textHeightBehavior,
          )..layout(maxWidth: maxWidth);

          final needed = painter.height + spacingAfter;
          final available = maxHeight - usedHeight;

          if (needed <= available - epsilon) {
            currentPage.add(EpubParagraph(
              text: remaining,
              isHeading: para.isHeading && isFirstPart,
              headingLevel: para.headingLevel,
            ));
            usedHeight += needed;
            remaining = '';
          } else if (available < minOrphanHeight && currentPage.isNotEmpty) {
            flushPage();
          } else {
            final targetHeight =
                (available - spacingAfter - epsilon).clamp(0.0, maxHeight);
            if (targetHeight <= 0 && currentPage.isNotEmpty) {
              flushPage();
              continue;
            }

            // Find exact line/word break that fits in remaining height
            final breakPos = painter.getPositionForOffset(
              Offset(maxWidth, targetHeight),
            );
            var splitIdx = breakPos.offset.clamp(0, remaining.length);
            if (splitIdx <= 0) {
              if (currentPage.isNotEmpty) {
                flushPage();
                continue;
              }
              splitIdx = remaining.length;
            } else if (splitIdx < remaining.length) {
              // Snap back to whitespace boundary if possible
              final lastSpace = remaining.lastIndexOf(' ', splitIdx);
              if (lastSpace > 0) splitIdx = lastSpace;
            }

            // Verify actual rendered height of the candidate slice (handles
            // getPositionForOffset landing past the bottom line on a page).
            var slice = remaining.substring(0, splitIdx).trimRight();
            while (slice.isNotEmpty &&
                _measureHeight(
                          slice,
                          style,
                          maxWidth,
                          textScaler,
                          textAlign,
                          textDirection,
                          locale,
                          textWidthBasis,
                          textHeightBehavior,
                        ) +
                        spacingAfter >
                    available - epsilon) {
              final prevSpace = remaining.lastIndexOf(' ', splitIdx - 1);
              if (prevSpace > 0) {
                splitIdx = prevSpace;
                slice = remaining.substring(0, splitIdx).trimRight();
              } else if (currentPage.isNotEmpty) {
                splitIdx = 0;
                slice = '';
                break;
              } else {
                // Empty page with no fitting word boundary: binary search
                // character boundary, always advancing at least 1 character.
                int low = 1;
                int high = splitIdx - 1;
                int best = 1;
                while (low <= high) {
                  final mid = (low + high) ~/ 2;
                  final candidate = remaining.substring(0, mid).trimRight();
                  if (candidate.isEmpty ||
                      _measureHeight(
                                candidate,
                                style,
                                maxWidth,
                                textScaler,
                                textAlign,
                                textDirection,
                                locale,
                                textWidthBasis,
                                textHeightBehavior,
                              ) +
                              spacingAfter <=
                          available - epsilon) {
                    best = mid;
                    low = mid + 1;
                  } else {
                    high = mid - 1;
                  }
                }
                splitIdx = best;
                slice = remaining.substring(0, splitIdx).trimRight();
                break;
              }
            }

            if (splitIdx <= 0) {
              flushPage();
              continue;
            }

            if (slice.isNotEmpty) {
              currentPage.add(EpubParagraph(
                text: slice,
                isHeading: para.isHeading && isFirstPart,
                headingLevel: para.headingLevel,
              ));
              isFirstPart = false;
              flushPage();
            }
            remaining = remaining.substring(splitIdx).trimLeft();
          }
        }
      }

      flushPage();
    }

    return EpubPaginatedResult(
      pages: pages,
      toc: toc,
      pageChapterTitles: pageChapterTitles,
    );
  }

  static double _measureHeight(
    String text,
    TextStyle style,
    double maxWidth,
    TextScaler textScaler,
    TextAlign textAlign,
    TextDirection textDirection,
    Locale? locale,
    TextWidthBasis textWidthBasis,
    TextHeightBehavior? textHeightBehavior,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: textAlign,
      textDirection: textDirection,
      textScaler: textScaler,
      locale: locale,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
    )..layout(maxWidth: maxWidth);
    return painter.height;
  }
}

