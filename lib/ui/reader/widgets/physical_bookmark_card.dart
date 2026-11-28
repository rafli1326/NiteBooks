import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../data/book_repository.dart';
import '../../../models/book.dart';

class CoverColorPalette {
  const CoverColorPalette({
    required this.dominantColor,
    required this.accentColor,
  });

  final Color dominantColor;
  final Color accentColor;

  static const fallback = CoverColorPalette(
    dominantColor: Color(0xFF263238),
    accentColor: Color(0xFFFFD54F),
  );
}

class CoverColorExtractor {
  CoverColorExtractor._();

  static final Map<String, CoverColorPalette> _cache = {};

  static CoverColorPalette getCachedOrFallback(String? path) {
    if (path == null) return CoverColorPalette.fallback;
    return _cache[path] ?? CoverColorPalette.fallback;
  }

  static void warmup(String path) {
    if (_cache.containsKey(path)) return;
    extract(path);
  }

  static Future<CoverColorPalette> extract(String path) async {
    if (_cache.containsKey(path)) return _cache[path]!;

    try {
      final file = File(path);
      if (!await file.exists()) return CoverColorPalette.fallback;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return CoverColorPalette.fallback;

      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 24,
        targetHeight: 32,
      );
      final frame = await codec.getNextFrame();
      final byteData = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );

      if (byteData == null) return CoverColorPalette.fallback;

      final buffer = byteData.buffer.asUint8List();
      int totalR = 0, totalG = 0, totalB = 0, count = 0;
      int maxSatR = 0, maxSatG = 0, maxSatB = 0;
      double maxSaturation = -1;

      for (int i = 0; i < buffer.length; i += 4) {
        final a = buffer[i + 3];
        if (a < 128) continue;
        final r = buffer[i];
        final g = buffer[i + 1];
        final b = buffer[i + 2];

        if ((r < 20 && g < 20 && b < 20) || (r > 240 && g > 240 && b > 240)) {
          continue;
        }

        totalR += r;
        totalG += g;
        totalB += b;
        count++;

        final maxVal = math.max(r, math.max(g, b));
        final minVal = math.min(r, math.min(g, b));
        final sat = maxVal == 0 ? 0.0 : (maxVal - minVal) / maxVal;
        if (sat > maxSaturation) {
          maxSaturation = sat;
          maxSatR = r;
          maxSatG = g;
          maxSatB = b;
        }
      }

      Color dominant;
      if (count > 0) {
        dominant = Color.fromARGB(
          255,
          totalR ~/ count,
          totalG ~/ count,
          totalB ~/ count,
        );
      } else {
        dominant = const Color(0xFF263238);
      }

      Color accent;
      if (maxSaturation > 0.25) {
        accent = Color.fromARGB(255, maxSatR, maxSatG, maxSatB);
      } else {
        accent = const Color(0xFFFFD54F);
      }

      final result = CoverColorPalette(
        dominantColor: dominant,
        accentColor: accent,
      );
      _cache[path] = result;
      return result;
    } catch (_) {
      return CoverColorPalette.fallback;
    }
  }
}

enum BookmarkCorner {
  auto,
  left,
  right;
}

class BookmarkNoteData {
  const BookmarkNoteData({
    required this.styleOrPath,
    this.corner = BookmarkCorner.auto,
  });

  final String styleOrPath;
  final BookmarkCorner corner;

  static BookmarkNoteData parse(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const BookmarkNoteData(styleOrPath: '');
    }
    final parts = raw.split('#corner=');
    final style = parts[0];
    final corner = parts.length > 1
        ? (parts[1] == 'left'
            ? BookmarkCorner.left
            : parts[1] == 'right'
                ? BookmarkCorner.right
                : BookmarkCorner.auto)
        : BookmarkCorner.auto;
    return BookmarkNoteData(styleOrPath: style, corner: corner);
  }

  String encode() {
    if (corner == BookmarkCorner.auto) return styleOrPath;
    return '$styleOrPath#corner=${corner.name}';
  }
}

class BookmarkStyleItem {
  const BookmarkStyleItem({
    required this.id,
    required this.title,
    required this.primaryColor,
    required this.secondaryColor,
    required this.quote,
    this.source,
    this.customImagePath,
  });

  final String id;
  final String title;
  final Color primaryColor;
  final Color secondaryColor;
  final String quote;
  final String? source;
  final String? customImagePath;
}

class BookmarkThemePresets {
  BookmarkThemePresets._();

  static const List<BookmarkStyleItem> presets = [
    BookmarkStyleItem(
      id: 'red_ornament',
      title: 'Merah Ornamen',
      primaryColor: Color(0xFFC62828),
      secondaryColor: Color(0xFFFFD54F),
      quote:
          '“Buku adalah sahabat paling setia, tak pernah mendebat dan tak pernah lelah memberi makna.”',
      source: '— Mutiara Literasi',
    ),
    BookmarkStyleItem(
      id: 'vintage_leather',
      title: 'Kulit Antik',
      primaryColor: Color(0xFF4E342E),
      secondaryColor: Color(0xFFFFCC80),
      quote:
          '“A reader lives a thousand lives before he dies. The man who never reads lives only one.”',
      source: '— George R.R. Martin',
    ),
    BookmarkStyleItem(
      id: 'celestial_blue',
      title: 'Biru Malam',
      primaryColor: Color(0xFF1A237E),
      secondaryColor: Color(0xFF80D8FF),
      quote:
          '“Ada keabadian di setiap helai halaman yang kau buka di dalam keheningan.”',
      source: '— Catatan Pembaca',
    ),
    BookmarkStyleItem(
      id: 'kraft_paper',
      title: 'Kertas Kuno',
      primaryColor: Color(0xFF795548),
      secondaryColor: Color(0xFFD7CCC8),
      quote:
          '“Buku yang baik tidak akan pernah selesai dibaca, ia terus hidup dalam dirimu.”',
      source: '— Mahakarya Kata',
    ),
    BookmarkStyleItem(
      id: 'emerald_garden',
      title: 'Zamrud Klasik',
      primaryColor: Color(0xFF1B5E20),
      secondaryColor: Color(0xFFA5D6A7),
      quote:
          '“Membaca adalah jembatan emas yang menghubungkan masa lalu dengan masa depan.”',
      source: '— Petuah Bijak',
    ),
  ];

  static BookmarkStyleItem resolve(
    String? note, {
    Book? book,
  }) {
    final parsed = BookmarkNoteData.parse(note);
    final cleanNote = parsed.styleOrPath;

    if (cleanNote.startsWith('custom:')) {
      final path = cleanNote.substring('custom:'.length);
      return BookmarkStyleItem(
        id: 'custom',
        title: 'Desain Koleksi',
        primaryColor: const Color(0xFF37474F),
        secondaryColor: Colors.white,
        quote: '',
        customImagePath: path,
      );
    }

    final hasValidCover = book != null &&
        book.coverImagePath != null &&
        File(book.coverImagePath!).existsSync();

    final isExplicitSmart1 =
        cleanNote == 'smart_cover' || cleanNote == 'style:smart_cover';
    final isExplicitSmart2 = cleanNote == 'smart_cover_split' ||
        cleanNote == 'style:smart_cover_split';
    final isUnspecified = cleanNote.isEmpty || cleanNote == 'default';

    // Smart Bookmark Opsi 2 (Split Poster Atas)
    if (isExplicitSmart2 && hasValidCover) {
      final palette =
          CoverColorExtractor.getCachedOrFallback(book.coverImagePath);
      CoverColorExtractor.warmup(book.coverImagePath!);

      return BookmarkStyleItem(
        id: 'smart_cover_split',
        title: 'Sampul Split',
        primaryColor: palette.dominantColor,
        secondaryColor: palette.accentColor,
        quote: book.synopsis != null && book.synopsis!.isNotEmpty
            ? book.synopsis!
            : '“Buku adalah jendela dunia, setiap halaman membawa petualangan baru.”',
        source: book.author != null && book.author!.isNotEmpty
            ? '— ${book.author}'
            : '— ${book.title}',
        customImagePath: book.coverImagePath,
      );
    }

    // Smart Bookmark Opsi 1 (Sampul Buku Ini) - DEFAULT jika buku memiliki cover
    if ((isExplicitSmart1 || isUnspecified) && hasValidCover) {
      final palette =
          CoverColorExtractor.getCachedOrFallback(book.coverImagePath);
      CoverColorExtractor.warmup(book.coverImagePath!);

      return BookmarkStyleItem(
        id: 'smart_cover',
        title: 'Sampul Bingkai',
        primaryColor: palette.dominantColor,
        secondaryColor: palette.accentColor,
        quote: book.synopsis != null && book.synopsis!.isNotEmpty
            ? book.synopsis!
            : '“Buku adalah jendela dunia, setiap halaman membawa petualangan baru.”',
        source: book.author != null && book.author!.isNotEmpty
            ? '— ${book.author}'
            : '— ${book.title}',
        customImagePath: book.coverImagePath,
      );
    }

    final id = cleanNote.startsWith('style:') == true
        ? cleanNote.substring('style:'.length)
        : cleanNote;

    for (final p in presets) {
      if (p.id == id) return p;
    }

    // Default fallback: if book has cover, prefer smart_cover; otherwise red_ornament
    if (hasValidCover) {
      final palette =
          CoverColorExtractor.getCachedOrFallback(book.coverImagePath);
      return BookmarkStyleItem(
        id: 'smart_cover',
        title: 'Sampul Buku',
        primaryColor: palette.dominantColor,
        secondaryColor: palette.accentColor,
        quote: book.synopsis != null && book.synopsis!.isNotEmpty
            ? book.synopsis!
            : '“Buku adalah jendela dunia, setiap halaman membawa petualangan baru.”',
        source: book.author != null && book.author!.isNotEmpty
            ? '— ${book.author}'
            : '— ${book.title}',
        customImagePath: book.coverImagePath,
      );
    }

    return presets.first;
  }
}

/// A realistic hanging bookmark ribbon & card with a thread and swipe-to-hide physics.
class PhysicalBookmarkOverlay extends StatefulWidget {
  const PhysicalBookmarkOverlay({
    super.key,
    required this.bookmark,
    required this.pageNumber,
    required this.onTapThemePicker,
    required this.onRemoveBookmark,
    this.onToggleCorner,
    this.book,
    this.isLeft = false,
    this.topOffset = 0.0,
    this.edgePadding = 20.0,
    this.left,
    this.right,
  });

  final Bookmark bookmark;
  final int pageNumber;
  final VoidCallback onTapThemePicker;
  final VoidCallback onRemoveBookmark;
  final VoidCallback? onToggleCorner;
  final Book? book;
  final bool isLeft;
  final double topOffset;
  final double edgePadding;
  final double? left;
  final double? right;

  @override
  State<PhysicalBookmarkOverlay> createState() =>
      _PhysicalBookmarkOverlayState();
}

class _PhysicalBookmarkOverlayState extends State<PhysicalBookmarkOverlay>
    with SingleTickerProviderStateMixin {
  late AnimationController _animCtrl;
  late Animation<double> _slideAnim;
  bool _isTuckedAway = false;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      value: 1.0,
    );
    _slideAnim = CurvedAnimation(
      parent: _animCtrl,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    );
    if (widget.book?.coverImagePath != null) {
      CoverColorExtractor.extract(widget.book!.coverImagePath!).then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  void _toggleTuck() {
    setState(() {
      _isTuckedAway = !_isTuckedAway;
      if (_isTuckedAway) {
        _animCtrl.reverse();
      } else {
        _animCtrl.forward();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final style = BookmarkThemePresets.resolve(
      widget.bookmark.note,
      book: widget.book,
    );

    final resolvedLeft =
        widget.left ?? (widget.isLeft ? widget.edgePadding : null);
    final resolvedRight =
        widget.right ?? (widget.isLeft ? null : widget.edgePadding);

    return Positioned(
      top: widget.topOffset,
      left: resolvedLeft,
      right: resolvedRight,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            // When card is tucked up, display a compact bookmark ribbon tab
            if (_isTuckedAway)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggleTuck,
                child: Container(
                  width: 38,
                  height: 48,
                  decoration: BoxDecoration(
                    color: style.primaryColor,
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(8),
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black45,
                        blurRadius: 6,
                        offset: Offset(2, 3),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.bookmark_rounded,
                        color: style.secondaryColor,
                        size: 22,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.pageNumber + 1}',
                        style: const TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              // Full Physical Bookmark Card (Long Vertical Strip)
              SizeTransition(
                sizeFactor: _slideAnim,
                // ignore: deprecated_member_use
                axisAlignment: -1.0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragEnd: (details) {
                    if (details.primaryVelocity != null &&
                        details.primaryVelocity! < -100) {
                      _toggleTuck();
                    }
                  },
                  child: _BookmarkCardView(
                    style: style,
                    pageNumber: widget.pageNumber,
                    onTapCard: _toggleTuck,
                    onTapThemePicker: widget.onTapThemePicker,
                    onRemoveBookmark: widget.onRemoveBookmark,
                    onToggleCorner: widget.onToggleCorner,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BookmarkCardView extends StatelessWidget {
  const _BookmarkCardView({
    required this.style,
    required this.pageNumber,
    required this.onTapCard,
    required this.onTapThemePicker,
    required this.onRemoveBookmark,
    this.onToggleCorner,
  });

  final BookmarkStyleItem style;
  final int pageNumber;
  final VoidCallback onTapCard;
  final VoidCallback onTapThemePicker;
  final VoidCallback onRemoveBookmark;
  final VoidCallback? onToggleCorner;

  @override
  Widget build(BuildContext context) {
    // Elegant vertical proportion (~1:2.8) matching physical bookmark strips
    const cardWidth = 142.0;
    const cardHeight = 390.0;

    final hasCustomImage = style.customImagePath != null &&
        File(style.customImagePath!).existsSync();

    return Container(
      width: cardWidth,
      height: cardHeight,
      decoration: BoxDecoration(
        color: style.primaryColor,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(10),
          bottom: Radius.circular(14),
        ),
        boxShadow: const [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 14,
            offset: Offset(4, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(10),
          bottom: Radius.circular(14),
        ),
        child: Stack(
          children: [
            if (style.id == 'smart_cover_split' && hasCustomImage) ...[
              // Opsi 2: Split Poster Card (Atas poster dengan lengkung arch ornamental, bawah kutipan buku & warna sampul)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTapCard,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          style.primaryColor,
                          Color.lerp(style.primaryColor, Colors.black, 0.65) ??
                              Colors.black87,
                        ],
                      ),
                    ),
                    child: Column(
                      children: [
                        // Bagian Atas: Poster Sampul ~56% tinggi dengan lengkung arch ornamental
                        SizedBox(
                          height: 222,
                          width: double.infinity,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ClipPath(
                                clipper: const _ArchClipper(),
                                child: Image.file(
                                  File(style.customImagePath!),
                                  fit: BoxFit.cover,
                                  alignment: Alignment.topCenter,
                                ),
                              ),
                              // Outline lengkung aksen dekoratif
                              CustomPaint(
                                painter: _ArchBorderPainter(
                                  borderColor:
                                      Colors.white.withValues(alpha: 0.9),
                                  accentColor: style.secondaryColor,
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Bagian Bawah: Kutipan Buku, Penulis/Sumber, dan Info Halaman
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  style.quote,
                                  maxLines: 5,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontStyle: FontStyle.italic,
                                    color: Colors.white.withValues(alpha: 0.95),
                                    height: 1.4,
                                    shadows: const [
                                      Shadow(
                                        color: Colors.black54,
                                        blurRadius: 3,
                                      ),
                                    ],
                                  ),
                                ),
                                if (style.source != null) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    style.source!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      color: style.secondaryColor,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),

                        // Footer Halaman
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                          color: Colors.black.withValues(alpha: 0.28),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'Halaman ${pageNumber + 1}',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 3),
                              const Text(
                                'Tap / swipe ke atas',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 8,
                                  color: Colors.white70,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ] else if (style.id == 'smart_cover' && hasCustomImage) ...[
              // Opsi 1: Framed Center Poster Card dengan warna dominan sampul
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTapCard,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          style.primaryColor,
                          Color.lerp(style.primaryColor, Colors.black, 0.65) ??
                              Colors.black87,
                        ],
                      ),
                    ),
                    child: Column(
                      children: [
                        // Header Atas (ruang untuk tombol aksi tanpa tali/eyelet)
                        const SizedBox(height: 38),

                        // Tengah: Bingkai Poster Miniatur Sampul (Utuh & Proporsional)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 4,
                            ),
                            child: Center(
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: style.secondaryColor
                                        .withValues(alpha: 0.65),
                                    width: 1.5,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Colors.black54,
                                      blurRadius: 10,
                                      offset: Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(5),
                                  child: Image.file(
                                    File(style.customImagePath!),
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),

                        // Bawah: Info Buku, Penulis/Sumber, dan Pil Nomor Halaman
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.38),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (style.source != null) ...[
                                Text(
                                  style.source!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white.withValues(alpha: 0.95),
                                    letterSpacing: 0.2,
                                  ),
                                ),
                                const SizedBox(height: 5),
                              ],
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'Halaman ${pageNumber + 1}',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 3),
                              const Text(
                                'Tap / swipe ke atas',
                                style: TextStyle(
                                  fontSize: 8,
                                  color: Colors.white70,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ] else if (hasCustomImage) ...[
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTapCard,
                  child: Image.file(
                    File(style.customImagePath!),
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              // Gradient footer overlay for custom image cards
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTapCard,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(6, 12, 6, 8),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Colors.black87],
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'Halaman ${pageNumber + 1}',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        const Text(
                          'Tap / swipe ke atas',
                          style: TextStyle(
                            fontSize: 8,
                            color: Colors.white70,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ] else
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTapCard,
                  child: Column(
                    children: [
                      // Top Ornament Header
                      Container(
                        height: 95,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.12),
                        ),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 14),
                            child: _MandalaOrnament(
                              primaryColor: style.secondaryColor,
                              accentColor: Colors.white,
                            ),
                          ),
                        ),
                      ),

                      // Center Quote section
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                style.quote,
                                textAlign: TextAlign.center,
                                maxLines: 7,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontStyle: FontStyle.italic,
                                  color: Colors.white.withValues(alpha: 0.95),
                                  height: 1.45,
                                  shadows: const [
                                    Shadow(
                                      color: Colors.black45,
                                      blurRadius: 3,
                                    ),
                                  ],
                                ),
                              ),
                              if (style.source != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  style.source!,
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    color: style.secondaryColor,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),

                      // Bottom info & hint
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
                        color: Colors.black.withValues(alpha: 0.28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'Halaman ${pageNumber + 1}',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Tap / swipe ke atas',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 8,
                                color: Colors.white70,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // Top action icons (Theme Picker, Swap Corner, & Delete Bookmark)
            Positioned(
              top: 6,
              left: 6,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onTapThemePicker,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.black45,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.palette_outlined,
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 6,
              right: 6,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onRemoveBookmark,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.black45,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.close,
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
  }
}

class _MandalaOrnament extends StatelessWidget {
  const _MandalaOrnament({
    required this.primaryColor,
    required this.accentColor,
  });

  final Color primaryColor;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: primaryColor, width: 2),
      ),
      child: Center(
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: accentColor, width: 1.5),
          ),
          child: Icon(
            Icons.flare_rounded,
            size: 24,
            color: primaryColor,
          ),
        ),
      ),
    );
  }
}

/// Reading Ribbon (Pita tipis penanda halaman aktif layaknya pita pembatas hardcover)
class ReadingRibbon extends StatelessWidget {
  const ReadingRibbon({
    super.key,
    required this.color,
  });

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      right: 48,
      child: CustomPaint(
        size: const Size(14, 30),
        painter: _RibbonPainter(color),
      ),
    );
  }
}

class _RibbonPainter extends CustomPainter {
  const _RibbonPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final shadowPaint = Paint()
      ..color = Colors.black26
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);

    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width / 2, size.height - 6)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(path.shift(const Offset(1, 2)), shadowPaint);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _RibbonPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Miniature bookmark card displayed in the Reader TOC & Bookmarks Drawer
class MiniBookmarkCard extends StatelessWidget {
  const MiniBookmarkCard({
    super.key,
    required this.bookmark,
    required this.onTap,
    required this.onDelete,
    this.book,
  });

  final Bookmark bookmark;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final Book? book;

  @override
  Widget build(BuildContext context) {
    final style = BookmarkThemePresets.resolve(
      bookmark.note,
      book: book,
    );

    final hasCustomImage = style.customImagePath != null &&
        File(style.customImagePath!).existsSync();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF22252E),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: style.primaryColor.withValues(alpha: 0.6),
            ),
          ),
          child: Row(
            children: [
              // Mini Card Thumbnail
              ClipRRect(
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(7),
                ),
                child: Container(
                  width: 38,
                  height: 54,
                  color: style.primaryColor,
                  child: hasCustomImage
                      ? Image.file(
                          File(style.customImagePath!),
                          fit: BoxFit.cover,
                        )
                      : Center(
                          child: Icon(
                            Icons.bookmark,
                            size: 20,
                            color: style.secondaryColor,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Halaman ${bookmark.pageNumber + 1}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      style.title,
                      style: TextStyle(
                        fontSize: 11,
                        color: style.secondaryColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (style.quote.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        style.quote,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Colors.white54,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 18),
                color: Colors.white54,
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dialog allowing users to pick bookmark card style or manage custom bookmark collection
class BookmarkThemePickerSheet extends StatefulWidget {
  const BookmarkThemePickerSheet({
    super.key,
    required this.currentNote,
    required this.onSelectNote,
    this.book,
    this.repo,
  });

  final String? currentNote;
  final ValueChanged<String> onSelectNote;
  final Book? book;
  final BookRepository? repo;

  static Future<String?> show(
    BuildContext context, {
    String? currentNote,
    Book? book,
    BookRepository? repo,
  }) {
    return showDialog<String>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: BookmarkThemePickerSheet(
          currentNote: currentNote,
          book: book,
          repo: repo,
          onSelectNote: (note) => Navigator.pop(context, note),
        ),
      ),
    );
  }

  @override
  State<BookmarkThemePickerSheet> createState() =>
      _BookmarkThemePickerSheetState();
}

class _BookmarkThemePickerSheetState extends State<BookmarkThemePickerSheet> {
  late String _selectedNote;
  late BookmarkCorner _corner;
  List<String> _customList = [];

  @override
  void initState() {
    super.initState();
    final parsed = BookmarkNoteData.parse(widget.currentNote);
    _corner = parsed.corner;
    final hasCover = widget.book?.coverImagePath != null &&
        File(widget.book!.coverImagePath!).existsSync();
    final style = parsed.styleOrPath;
    if (style.isEmpty) {
      _selectedNote = hasCover ? 'style:smart_cover' : 'style:red_ornament';
    } else if (style.startsWith('custom:') || style.startsWith('style:')) {
      _selectedNote = style;
    } else {
      _selectedNote = 'style:$style';
    }
    _loadCustomCollection();
  }

  Future<void> _loadCustomCollection() async {
    if (widget.repo != null) {
      final list = await widget.repo!.getCustomBookmarkCollection();
      if (mounted) {
        setState(() {
          _customList = list;
        });
      }
    }
  }

  Future<void> _addNewCustomImage() async {
    final picked = await FilePicker.pickFile(type: FileType.image);
    if (picked != null && picked.path != null && mounted) {
      String finalPath = picked.path!;
      if (widget.repo != null) {
        finalPath = await widget.repo!.addCustomBookmarkImage(picked.path!);
      }
      if (mounted) {
        setState(() {
          if (!_customList.contains(finalPath)) {
            _customList.insert(0, finalPath);
          }
          _selectedNote = 'custom:$finalPath';
        });
      }
    }
  }

  Future<void> _removeCustomImage(String path) async {
    if (widget.repo != null) {
      await widget.repo!.removeCustomBookmarkImage(path);
    }
    if (mounted) {
      setState(() {
        _customList.remove(path);
        if (_selectedNote == 'custom:$path') {
          _selectedNote = 'style:red_ornament';
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Gambar bookmark dihapus dari koleksi'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 580),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1E2028),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white12),
          boxShadow: const [
            BoxShadow(
              color: Colors.black54,
              blurRadius: 24,
              offset: Offset(0, 8),
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Row
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.palette_outlined,
                    size: 20,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pilih Desain Kartu Pembatas',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Pilih tema klasik atau gunakan koleksi desain gambar Anda',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Colors.white60,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white70, size: 20),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Section 1: Tema Klasik
            const Text(
              'TEMA KLASIK',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: Colors.white54,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 116,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  if (widget.book != null &&
                      widget.book!.coverImagePath != null &&
                      File(widget.book!.coverImagePath!).existsSync()) ...[
                    _SmartCoverThumbnailTile(
                      book: widget.book!,
                      isSelected: _selectedNote == 'smart_cover' ||
                          _selectedNote == 'style:smart_cover',
                      onTap: () {
                        setState(() {
                          _selectedNote = 'style:smart_cover';
                        });
                      },
                    ),
                    const SizedBox(width: 10),
                    _SmartCoverSplitThumbnailTile(
                      book: widget.book!,
                      isSelected: _selectedNote == 'smart_cover_split' ||
                          _selectedNote == 'style:smart_cover_split',
                      onTap: () {
                        setState(() {
                          _selectedNote = 'style:smart_cover_split';
                        });
                      },
                    ),
                    const SizedBox(width: 10),
                  ],
                  for (final p in BookmarkThemePresets.presets) ...[
                    _ThemeThumbnailTile(
                      style: p,
                      isSelected: _selectedNote == 'style:${p.id}' ||
                          (_selectedNote == p.id),
                      onTap: () {
                        setState(() {
                          _selectedNote = 'style:${p.id}';
                        });
                      },
                    ),
                    const SizedBox(width: 10),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Section 2: Koleksi Desain Custom Saya
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'KOLEKSI DESAIN SAYA',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: Colors.white54,
                  ),
                ),
                if (_customList.isNotEmpty)
                  Text(
                    '${_customList.length} kartu tersimpan',
                    style: const TextStyle(fontSize: 11, color: Colors.white38),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 116,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  // "+ Tambah Gambar" button tile
                  _AddCustomBookmarkTile(onTap: _addNewCustomImage),
                  const SizedBox(width: 10),

                  // User's custom bookmark collection
                  for (final path in _customList) ...[
                    _CustomBookmarkThumbnailTile(
                      imagePath: path,
                      isSelected: _selectedNote == 'custom:$path',
                      onTap: () {
                        setState(() {
                          _selectedNote = 'custom:$path';
                        });
                      },
                      onDelete: () => _removeCustomImage(path),
                    ),
                    const SizedBox(width: 10),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 22),

            // Action Button
            SizedBox(
              width: double.infinity,
              height: 44,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFE53935),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () {
                  final fullNote = BookmarkNoteData(
                    styleOrPath: _selectedNote,
                    corner: _corner,
                  ).encode();
                  widget.onSelectNote(fullNote);
                },
                child: const Text(
                  'SIMPAN PEMBATAS',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeThumbnailTile extends StatelessWidget {
  const _ThemeThumbnailTile({
    required this.style,
    required this.isSelected,
    required this.onTap,
  });

  final BookmarkStyleItem style;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 76,
        height: 112,
        decoration: BoxDecoration(
          color: style.primaryColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? Colors.redAccent : Colors.white24,
            width: isSelected ? 2.5 : 1,
          ),
          boxShadow: isSelected
              ? const [
                  BoxShadow(
                    color: Colors.redAccent,
                    blurRadius: 6,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Column(
          children: [
            Container(
              height: 38,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.18),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(6)),
              ),
              child: Center(
                child: Icon(
                  Icons.bookmark_rounded,
                  color: style.secondaryColor,
                  size: 20,
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Center(
                  child: Text(
                    style.title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
            if (isSelected)
              Container(
                width: double.infinity,
                color: Colors.redAccent,
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: const Icon(Icons.check, size: 12, color: Colors.white),
              ),
          ],
        ),
      ),
    );
  }
}

class _AddCustomBookmarkTile extends StatelessWidget {
  const _AddCustomBookmarkTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF262933),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 76,
          height: 112,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: Colors.white24,
              width: 1.2,
            ),
          ),
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.add_photo_alternate_outlined,
                size: 26,
                color: Colors.white70,
              ),
              SizedBox(height: 6),
              Text(
                '+ Tambah\nGambar',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: Colors.white70,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomBookmarkThumbnailTile extends StatelessWidget {
  const _CustomBookmarkThumbnailTile({
    required this.imagePath,
    required this.isSelected,
    required this.onTap,
    required this.onDelete,
  });

  final String imagePath;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final file = File(imagePath);
    final exists = file.existsSync();

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 76,
        height: 112,
        decoration: BoxDecoration(
          color: const Color(0xFF262933),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? Colors.redAccent : Colors.white24,
            width: isSelected ? 2.5 : 1,
          ),
          boxShadow: isSelected
              ? const [
                  BoxShadow(
                    color: Colors.redAccent,
                    blurRadius: 6,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Stack(
          children: [
            if (exists)
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.file(
                    file,
                    fit: BoxFit.cover,
                  ),
                ),
              )
            else
              const Center(
                child: Icon(Icons.broken_image_outlined,
                    size: 20, color: Colors.white38),
              ),

            // Delete button in upper right
            Positioned(
              top: 3,
              right: 3,
              child: Material(
                color: Colors.black54,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onDelete,
                  child: const Padding(
                    padding: EdgeInsets.all(3),
                    child: Icon(
                      Icons.delete_outline,
                      size: 13,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),

            // Selection checkmark bar at bottom
            if (isSelected)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  color: Colors.redAccent,
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: const Icon(Icons.check, size: 12, color: Colors.white),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SmartCoverThumbnailTile extends StatelessWidget {
  const _SmartCoverThumbnailTile({
    required this.book,
    required this.isSelected,
    required this.onTap,
  });

  final Book book;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasCover = book.coverImagePath != null &&
        File(book.coverImagePath!).existsSync();

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 76,
        height: 112,
        decoration: BoxDecoration(
          color: const Color(0xFF263238),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? const Color(0xFFFFD54F) : Colors.white24,
            width: isSelected ? 2.5 : 1,
          ),
          boxShadow: isSelected
              ? const [
                  BoxShadow(
                    color: Color(0xFFFFD54F),
                    blurRadius: 6,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (hasCover)
                Image.file(
                  File(book.coverImagePath!),
                  fit: BoxFit.cover,
                )
              else
                Container(
                  color: const Color(0xFF37474F),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.auto_stories,
                    color: Colors.white54,
                    size: 26,
                  ),
                ),
              // Gradient banner with "SMART" badge
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.black87],
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFD54F),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: const Text(
                          'SMART 1',
                          style: TextStyle(
                            fontSize: 7.5,
                            fontWeight: FontWeight.w900,
                            color: Colors.black,
                          ),
                        ),
                      ),
                      const SizedBox(height: 1),
                      const Text(
                        'Bingkai',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (isSelected)
                const Positioned(
                  top: 4,
                  right: 4,
                  child: CircleAvatar(
                    radius: 8,
                    backgroundColor: Color(0xFFFFD54F),
                    child: Icon(Icons.check, size: 11, color: Colors.black),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmartCoverSplitThumbnailTile extends StatelessWidget {
  const _SmartCoverSplitThumbnailTile({
    required this.book,
    required this.isSelected,
    required this.onTap,
  });

  final Book book;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasCover = book.coverImagePath != null &&
        File(book.coverImagePath!).existsSync();

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 76,
        height: 112,
        decoration: BoxDecoration(
          color: const Color(0xFF263238),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? const Color(0xFFFFD54F) : Colors.white24,
            width: isSelected ? 2.5 : 1,
          ),
          boxShadow: isSelected
              ? const [
                  BoxShadow(
                    color: Color(0xFFFFD54F),
                    blurRadius: 6,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (hasCover)
                Column(
                  children: [
                    SizedBox(
                      height: 62,
                      width: double.infinity,
                      child: ClipPath(
                        clipper: const _ArchClipper(),
                        child: Image.file(
                          File(book.coverImagePath!),
                          fit: BoxFit.cover,
                          alignment: Alignment.topCenter,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Container(
                        color: const Color(0xFF1E282D),
                      ),
                    ),
                  ],
                )
              else
                Container(
                  color: const Color(0xFF37474F),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.auto_stories,
                    color: Colors.white54,
                    size: 26,
                  ),
                ),
              // Gradient banner with "SMART 2" badge
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.black87],
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF8A65),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: const Text(
                          'SMART 2',
                          style: TextStyle(
                            fontSize: 7.5,
                            fontWeight: FontWeight.w900,
                            color: Colors.black,
                          ),
                        ),
                      ),
                      const SizedBox(height: 1),
                      const Text(
                        'Split Atas',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (isSelected)
                const Positioned(
                  top: 4,
                  right: 4,
                  child: CircleAvatar(
                    radius: 8,
                    backgroundColor: Color(0xFFFFD54F),
                    child: Icon(Icons.check, size: 11, color: Colors.black),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ArchClipper extends CustomClipper<Path> {
  const _ArchClipper();

  @override
  Path getClip(Size size) {
    final path = Path();
    final w = size.width;
    final h = size.height;
    path.lineTo(0, h - 22);
    // Smooth ornamental arch curving down towards a gentle center point
    path.quadraticBezierTo(w * 0.25, h - 22, w * 0.36, h - 12);
    path.quadraticBezierTo(w * 0.44, h, w * 0.5, h);
    path.quadraticBezierTo(w * 0.56, h, w * 0.64, h - 12);
    path.quadraticBezierTo(w * 0.75, h - 22, w, h - 22);
    path.lineTo(w, 0);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _ArchBorderPainter extends CustomPainter {
  const _ArchBorderPainter({
    required this.borderColor,
    required this.accentColor,
  });

  final Color borderColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path();
    path.moveTo(0, h - 22);
    path.quadraticBezierTo(w * 0.25, h - 22, w * 0.36, h - 12);
    path.quadraticBezierTo(w * 0.44, h, w * 0.5, h);
    path.quadraticBezierTo(w * 0.56, h, w * 0.64, h - 12);
    path.quadraticBezierTo(w * 0.75, h - 22, w, h - 22);

    final outerPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;

    final innerPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    canvas.drawPath(path, outerPaint);
    canvas.drawPath(path, innerPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
