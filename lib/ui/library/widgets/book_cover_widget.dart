import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../models/book.dart';

/// Reads and caches cover image aspect ratios from file headers without full bitmap decode.
class CoverDimensionCache {
  CoverDimensionCache._();

  static const double defaultAspectRatio = 2 / 3;
  static const double minAspectRatio = 0.45;
  static const double maxAspectRatio = 1.45;
  static const int _maxEntries = 400;

  static final Map<String, double> _cache = <String, double>{};
  static final Map<String, Future<double>> _inFlight =
      <String, Future<double>>{};

  static double? cachedAspectRatio(String? path) {
    if (path == null || path.isEmpty) return defaultAspectRatio;
    final ratio = _cache.remove(path);
    if (ratio != null) {
      _cache[path] = ratio;
    }
    return ratio;
  }

  static Future<double> resolveAspectRatio(String? path) {
    if (path == null || path.isEmpty) {
      return Future.value(defaultAspectRatio);
    }
    final cached = cachedAspectRatio(path);
    if (cached != null) return Future.value(cached);

    return _inFlight.putIfAbsent(path, () async {
      ui.ImmutableBuffer? buffer;
      ui.ImageDescriptor? descriptor;
      try {
        final file = File(path);
        if (!await file.exists()) return defaultAspectRatio;
        buffer = await ui.ImmutableBuffer.fromFilePath(path);
        descriptor = await ui.ImageDescriptor.encoded(buffer);
        final w = descriptor.width;
        final h = descriptor.height;
        if (w <= 0 || h <= 0) return defaultAspectRatio;

        final ratio = (w / h).clamp(minAspectRatio, maxAspectRatio).toDouble();
        if (_cache.length >= _maxEntries) {
          _cache.remove(_cache.keys.first);
        }
        _cache[path] = ratio;
        return ratio;
      } catch (_) {
        return defaultAspectRatio;
      } finally {
        descriptor?.dispose();
        buffer?.dispose();
        _inFlight.remove(path);
      }
    });
  }

  static Size fitCoverSize({
    required double aspectRatio,
    required double maxWidth,
    required double maxHeight,
  }) {
    if (maxWidth <= 0 || maxHeight <= 0) return Size.zero;
    final ratio = aspectRatio.clamp(minAspectRatio, maxAspectRatio).toDouble();
    if (maxWidth / maxHeight > ratio) {
      final h = maxHeight;
      return Size(h * ratio, h);
    } else {
      final w = maxWidth;
      return Size(w, w / ratio);
    }
  }

  @visibleForTesting
  static void clear() {
    _cache.clear();
  }
}

/// Sizes a book cover container to the actual image aspect ratio within [maxWidth] x [maxHeight].
class AdaptiveCoverLayout extends StatefulWidget {
  const AdaptiveCoverLayout({
    super.key,
    required this.book,
    required this.maxWidth,
    required this.maxHeight,
    required this.builder,
  });

  final Book book;
  final double maxWidth;
  final double maxHeight;
  final Widget Function(BuildContext context, Size coverSize) builder;

  @override
  State<AdaptiveCoverLayout> createState() => _AdaptiveCoverLayoutState();
}

class _AdaptiveCoverLayoutState extends State<AdaptiveCoverLayout> {
  late double _aspectRatio;

  @override
  void initState() {
    super.initState();
    _syncOrResolveAspectRatio();
  }

  @override
  void didUpdateWidget(covariant AdaptiveCoverLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.book.coverImagePath != widget.book.coverImagePath) {
      _syncOrResolveAspectRatio();
    }
  }

  void _syncOrResolveAspectRatio() {
    final path = widget.book.coverImagePath;
    final cached = CoverDimensionCache.cachedAspectRatio(path);
    _aspectRatio = cached ?? CoverDimensionCache.defaultAspectRatio;
    if (cached != null || path == null || path.isEmpty) return;

    CoverDimensionCache.resolveAspectRatio(path).then((resolved) {
      if (!mounted || widget.book.coverImagePath != path) return;
      if ((resolved - _aspectRatio).abs() > 0.001) {
        setState(() => _aspectRatio = resolved);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final coverSize = CoverDimensionCache.fitCoverSize(
      aspectRatio: _aspectRatio,
      maxWidth: widget.maxWidth,
      maxHeight: widget.maxHeight,
    );
    return widget.builder(context, coverSize);
  }
}

class BookCoverWidget extends StatelessWidget {
  const BookCoverWidget({
    super.key,
    required this.book,
    this.borderRadius = 6,
    this.showFormatBadge = true,
    this.showProgressBar = true,
  });

  final Book book;
  final double borderRadius;
  final bool showFormatBadge;
  final bool showProgressBar;

  Color _fallbackColor() {
    final palette = [
      const Color(0xFF2D4356),
      const Color(0xFF435334),
      const Color(0xFF6B3E2E),
      const Color(0xFF3E3B5B),
      const Color(0xFF5A3D4C),
      const Color(0xFF2F4F4F),
    ];
    return palette[book.title.hashCode.abs() % palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final hasFile =
        book.coverImagePath != null && File(book.coverImagePath!).existsSync();

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasFile)
            ColoredBox(
              color: const Color(0xFF1A1C22),
              child: Image.file(
                File(book.coverImagePath!),
                key: ValueKey(book.coverImagePath),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => _GeneratedCover(
                  book: book,
                  color: _fallbackColor(),
                ),
              ),
            )
          else
            _GeneratedCover(book: book, color: _fallbackColor()),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.black.withValues(alpha: 0.35),
                    Colors.white.withValues(alpha: 0.12),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          if (showFormatBadge)
            Positioned(
              top: 6,
              right: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                  ),
                ),
                child: Text(
                  book.format.label,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          if (showProgressBar && book.currentPage > 0 && book.pageCount > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: LinearProgressIndicator(
                value: book.progress,
                minHeight: 4,
                backgroundColor: Colors.black54,
                valueColor: AlwaysStoppedAnimation<Color>(
                  Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _GeneratedCover extends StatelessWidget {
  const _GeneratedCover({required this.book, required this.color});

  final Book book;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color,
            Color.lerp(color, Colors.black, 0.45)!,
          ],
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxHeight < 95 || constraints.maxWidth < 70) {
            return Center(
              child: Text(
                book.title.isNotEmpty ? book.title[0].toUpperCase() : 'B',
                style: const TextStyle(
                  color: Color(0xFFF3EFE6),
                  fontWeight: FontWeight.w800,
                  fontSize: 18,
                ),
              ),
            );
          }

          return Padding(
            padding: const EdgeInsets.fromLTRB(14, 16, 12, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 28,
                  height: 2,
                  color: Colors.amber.shade200.withValues(alpha: 0.7),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: Text(
                    book.title,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFF3EFE6),
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      height: 1.25,
                    ),
                  ),
                ),
                if (book.author != null && book.author!.isNotEmpty)
                  Text(
                    book.author!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.72),
                      fontSize: 11,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
