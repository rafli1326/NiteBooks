import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfx/pdfx.dart';
import 'package:screen_brightness/screen_brightness.dart';

import 'package:uuid/uuid.dart';

import '../../data/book_repository.dart';
import '../../models/book.dart';
import '../../providers/library_providers.dart';
import '../../services/parsers/cbz_cbr_parser.dart';
import '../../services/parsers/document_parser.dart';
import '../../services/parsers/epub_paginator.dart';
import '../../services/parsers/epub_parser.dart';
import '../../services/scanner/library_scanner.dart';
import '../theme/app_theme.dart';
import 'page_curl_widget.dart';
import 'paper_sheet_widget.dart';
import 'reader_overlays.dart';
import 'widgets/physical_bookmark_card.dart';

class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({
    super.key,
    required this.book,
    this.isExternal = false,
  });

  final Book book;
  final bool isExternal;

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends ConsumerState<ReaderScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  late Book _book;
  late bool _isExternal;
  late int _currentPage;
  late ReadingDirection _direction;

  bool _loading = true;
  String? _loadError;
  bool _showHud = false;
  bool _showSettings = false;

  static const _kPaletteKey = 'reader_palette';
  static const _kFontSizeKey = 'reader_font_size';
  static const _kLineHeightKey = 'reader_line_height';
  static const _kMarginKey = 'reader_margin';
  static const _kBrightnessKey = 'reader_brightness';
  static const _kHaveCoverKey = 'reader_have_cover';
  static const _kSpineIntervalKey = 'reader_spine_interval';
  static const _kPaperSizeKey = 'reader_paper_size';
  static const _kPaperTextureKey = 'reader_paper_texture';
  static const _kPaperTextureOpacityKey = 'reader_paper_texture_opacity';

  late final BookRepository _repo;
  late final LibraryBooksNotifier _booksNotifier;

  // Reader settings
  ReaderPaletteMode _palette = ReaderPaletteMode.sepia;
  PaperTexturePreset _texture = PaperTexturePreset.antique;
  double _textureOpacity = 0.78;
  double _fontSize = 18.0;
  double _lineHeight = 1.55;
  double _margin = 28.0;
  double _brightness = 0.7;
  bool _haveCover = true;
  double _spineInterval = 0.0;
  EpubPaperSize _paperSize = EpubPaperSize.book;
  Timer? _settingsSaveTimer;
  bool _hasPendingSettingsSave = false;
  bool _userModifiedSettings = false;

  // Bookmarks & TOC
  List<TocEntry> _toc = const [];
  List<Bookmark> _bookmarks = const [];

  // Format-specific state
  List<EpubChapter> _epubChapters = const [];
  EpubPaginatedResult? _epubPaginated;
  String? _lastLayoutKey;

  PdfDocument? _pdfDoc;
  final LinkedHashMap<int, Uint8List> _pdfPageCache = LinkedHashMap();
  Future<void> _pdfRenderQueue = Future.value();
  static const int _maxCachedImagePages = 10;

  List<String> _cbzEntryNames = const [];
  final LinkedHashMap<int, Uint8List> _cbzPageCache = LinkedHashMap();

  List<File> _cbrFiles = const [];

  int get _totalPages {
    switch (_book.format) {
      case BookFormat.epub:
        return _epubPaginated?.pages.length ?? _book.pageCount;
      case BookFormat.pdf:
        return _pdfDoc?.pagesCount ?? 0;
      case BookFormat.cbz:
        return _cbzEntryNames.length;
      case BookFormat.cbr:
        return _cbrFiles.length;
    }
  }

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    _isExternal = widget.isExternal || _book.id.startsWith('ext_');
    _currentPage = _book.currentPage;
    _direction = _book.readingDirection;
    _repo = ref.read(bookRepositoryProvider);
    _booksNotifier = ref.read(libraryBooksProvider.notifier);
    _initReader();
  }

  @override
  void dispose() {
    _settingsSaveTimer?.cancel();
    if (_hasPendingSettingsSave) {
      _saveReaderSettingsNow();
    }
    _saveProgress();
    _pdfDoc?.close();
    _pdfPageCache.clear();
    _cbzPageCache.clear();
    ScreenBrightness.instance.resetApplicationScreenBrightness().catchError((_) {});
    super.dispose();
  }

  Future<void> _initReader() async {
    try {
      await _loadReaderSettings();
      if (!mounted) return;
      if (_isExternal) {
        _bookmarks = await _repo.getExternalBookmarks(_book.filePath);
      } else {
        _bookmarks = await _repo.getBookmarks(_book.id);
      }

      if (!File(_book.filePath).existsSync()) {
        throw Exception('File tidak ditemukan di: ${_book.filePath}');
      }

      switch (_book.format) {
        case BookFormat.epub:
          _epubChapters = await EpubParser.parseChapters(_book.filePath);
          break;
        case BookFormat.pdf:
          _pdfDoc = await PdfDocument.openFile(_book.filePath);
          _prefetchPdfAround(_currentPage);
          break;
        case BookFormat.cbz:
          _cbzEntryNames =
              await ComicArchiveParser.listCbzPageNames(_book.filePath);
          _prefetchCbzAround(_currentPage);
          break;
        case BookFormat.cbr:
          _cbrFiles = await ComicArchiveParser.extractCbrPages(
            _book.filePath,
            _book.id,
          );
          break;
      }

      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_book.format != BookFormat.epub && _totalPages > 0) {
          _currentPage = _currentPage.clamp(0, _totalPages - 1);
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = e.toString();
      });
    }
  }

  void _ensureEpubPaginated(
    BuildContext layoutContext,
    BoxConstraints constraints,
  ) {
    if (_book.format != BookFormat.epub || _epubChapters.isEmpty) return;

    final textScaler = MediaQuery.textScalerOf(layoutContext);
    final defaultStyle = DefaultTextStyle.of(layoutContext);
    final baseTextStyle = defaultStyle.style.copyWith(
      letterSpacing: 0.0,
      fontFamily: 'serif',
    );
    final textDirection = Directionality.of(layoutContext);
    final locale = Localizations.maybeLocaleOf(layoutContext);
    final textWidthBasis = defaultStyle.textWidthBasis;
    final textHeightBehavior = defaultStyle.textHeightBehavior ??
        DefaultTextHeightBehavior.maybeOf(layoutContext);

    final isDual = constraints.maxWidth > constraints.maxHeight &&
        constraints.maxWidth >= 680;
    final slotW = isDual ? constraints.maxWidth / 2 : constraints.maxWidth;
    final slotH = constraints.maxHeight;

    const verticalDeskMargin = 20.0;
    final paperH = (slotH - verticalDeskMargin).clamp(40.0, double.infinity);

    final targetPaperW = _paperSize.aspectRatio > 0
        ? (_paperSize.aspectRatio * paperH).clamp(160.0, slotW)
        : slotW;

    final outerMargin = switch (_paperSize) {
      EpubPaperSize.full => isDual ? 11.0 : 16.0,
      _ => 10.0,
    };

    final singleW =
        (targetPaperW - (_margin * 2) - outerMargin).clamp(20.0, double.infinity);
    const totalVerticalReserve = 104.0;
    final singleH =
        (paperH - totalVerticalReserve).clamp(40.0, double.infinity);

    final scaleKey = (textScaler.scale(10.0) / 10.0).toStringAsFixed(3);
    final layoutKey =
        '${isDual}_${_paperSize.name}_${singleW.toStringAsFixed(1)}x${singleH.toStringAsFixed(1)}_${_fontSize}_${_lineHeight}_${_margin}_${scaleKey}_${baseTextStyle.fontFamily}_${locale?.toLanguageTag()}';
    if (_lastLayoutKey == layoutKey && _epubPaginated != null) return;

    final prevCount = _epubPaginated?.pages.length ?? 0;
    final ratio = prevCount > 0 ? (_currentPage / prevCount) : 0.0;

    final result = EpubPaginator.paginate(
      chapters: _epubChapters,
      maxWidth: singleW,
      maxHeight: singleH,
      fontSize: _fontSize,
      lineHeight: _lineHeight,
      textScaler: textScaler,
      baseStyle: baseTextStyle,
      textDirection: textDirection,
      locale: locale,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
    );

    _lastLayoutKey = layoutKey;
    _epubPaginated = result;
    _toc = result.toc;
    if (result.pages.isNotEmpty) {
      if (prevCount > 0) {
        _currentPage = (ratio * result.pages.length)
            .round()
            .clamp(0, result.pages.length - 1);
      } else {
        _currentPage = _currentPage.clamp(0, result.pages.length - 1);
      }
    }
  }

  /// Serializes PdfRenderer access because Android PdfRenderer forbids parallel page opens.
  Future<Uint8List?> _renderPdfPageSerialized(int index) {
    final cached = _pdfPageCache[index];
    if (cached != null) return Future.value(cached);

    final doc = _pdfDoc;
    if (doc == null || doc.isClosed || index < 0 || index >= doc.pagesCount) {
      return Future.value(null);
    }

    final future = _pdfRenderQueue.then((_) async {
      if (_pdfPageCache.containsKey(index)) return _pdfPageCache[index];
      if (doc.isClosed) return null;

      final page = await doc.getPage(index + 1);
      try {
        const renderWidth = 1100.0;
        final ratio = page.width > 0 ? page.height / page.width : 1.4;
        final rendered = await page.render(
          width: renderWidth,
          height: (renderWidth * ratio).clamp(200.0, 2200.0),
          format: PdfPageImageFormat.jpeg,
          backgroundColor: '#FFFFFF',
          quality: 90,
        );
        final bytes = rendered?.bytes;
        if (bytes != null) {
          _putCacheEntry(_pdfPageCache, index, bytes);
        }
        return bytes;
      } finally {
        await page.close();
      }
    });

    _pdfRenderQueue = future.then((_) {}, onError: (_) {});
    return future;
  }

  void _prefetchPdfAround(int center) {
    final count = _pdfDoc?.pagesCount ?? 0;
    if (count == 0) return;
    final start = (center - 1).clamp(0, count - 1);
    final end = (center + 3).clamp(0, count - 1);
    for (var i = start; i <= end; i++) {
      if (_pdfPageCache.containsKey(i)) continue;
      _renderPdfPageSerialized(i).then((bytes) {
        if (bytes != null && mounted && (i == _currentPage || i == _currentPage + 1)) {
          setState(() {});
        }
      });
    }
  }

  Future<void> _prefetchCbzAround(int center) async {
    if (_cbzEntryNames.isEmpty) return;
    final start = (center - 1).clamp(0, _cbzEntryNames.length - 1);
    final end = (center + 3).clamp(0, _cbzEntryNames.length - 1);
    for (var i = start; i <= end; i++) {
      if (_cbzPageCache.containsKey(i)) continue;
      final bytes = await ComicArchiveParser.readCbzPageBytes(
        _book.filePath,
        _cbzEntryNames[i],
      );
      if (bytes != null && mounted) {
        _putCacheEntry(_cbzPageCache, i, bytes);
        if (i == _currentPage || i == _currentPage + 1) {
          setState(() {});
        }
      }
    }
  }

  void _putCacheEntry(LinkedHashMap<int, Uint8List> cache, int key, Uint8List value) {
    cache[key] = value;
    while (cache.length > _maxCachedImagePages) {
      cache.remove(cache.keys.first);
    }
  }

  Future<void> _saveProgress() async {
    if (_isExternal) {
      final remember =
          (await _repo.getSetting('remember_external_progress')) != 'false';
      if (remember) {
        await _repo.saveExternalProgress(_book.filePath, _currentPage);
      }
      return;
    }
    await _repo.updateReadingProgress(
      _book.id,
      _currentPage,
      pageCount: _totalPages > 0 ? _totalPages : null,
    );
    try {
      await _booksNotifier.reload();
    } catch (_) {
      // Provider container may already be disposed during teardown/tests.
    }
  }

  Future<void> _loadReaderSettings() async {
    final saved = await _repo.getSettings(const [
      _kPaletteKey,
      _kFontSizeKey,
      _kLineHeightKey,
      _kMarginKey,
      _kBrightnessKey,
      _kHaveCoverKey,
      _kSpineIntervalKey,
      _kPaperSizeKey,
      _kPaperTextureKey,
      _kPaperTextureOpacityKey,
    ]);

    var palette = _palette;
    var texture = _texture;
    var textureOpacity = _textureOpacity;
    var fontSize = _fontSize;
    var lineHeight = _lineHeight;
    var margin = _margin;
    var haveCover = _haveCover;
    var spineInterval = _spineInterval;
    var paperSize = _paperSize;
    double? savedBrightness;

    final paletteName = saved[_kPaletteKey];
    if (paletteName != null) {
      for (final mode in ReaderPaletteMode.values) {
        if (mode.name == paletteName) {
          palette = mode;
          break;
        }
      }
    }

    final savedTexture = saved[_kPaperTextureKey];
    if (savedTexture != null) {
      texture = PaperTexturePreset.fromString(savedTexture);
    }

    final parsedOpacity = double.tryParse(saved[_kPaperTextureOpacityKey] ?? '');
    if (parsedOpacity != null && parsedOpacity.isFinite) {
      textureOpacity = parsedOpacity.clamp(0.1, 1.0).toDouble();
    }

    final parsedFontSize = double.tryParse(saved[_kFontSizeKey] ?? '');
    if (parsedFontSize != null && parsedFontSize.isFinite) {
      fontSize = parsedFontSize.clamp(13.0, 28.0).toDouble();
    }

    final parsedLineHeight = double.tryParse(saved[_kLineHeightKey] ?? '');
    if (parsedLineHeight != null && parsedLineHeight.isFinite) {
      lineHeight = parsedLineHeight.clamp(1.2, 2.0).toDouble();
    }

    final parsedMargin = double.tryParse(saved[_kMarginKey] ?? '');
    if (parsedMargin != null && parsedMargin.isFinite) {
      margin = parsedMargin.clamp(16.0, 56.0).toDouble();
    }

    final savedHaveCover = saved[_kHaveCoverKey];
    if (savedHaveCover != null) {
      haveCover = savedHaveCover == 'true';
    }

    final parsedInterval = double.tryParse(saved[_kSpineIntervalKey] ?? '');
    if (parsedInterval != null && parsedInterval.isFinite) {
      spineInterval = parsedInterval.clamp(0.0, 32.0).toDouble();
    }

    final savedPaperSize = saved[_kPaperSizeKey];
    if (savedPaperSize != null) {
      paperSize = EpubPaperSize.fromString(savedPaperSize);
    }

    final parsedBrightness = double.tryParse(saved[_kBrightnessKey] ?? '');
    if (parsedBrightness != null && parsedBrightness.isFinite) {
      savedBrightness = parsedBrightness.clamp(0.05, 1.0).toDouble();
      ScreenBrightness.instance
          .setApplicationScreenBrightness(savedBrightness)
          .catchError((_) {});
    } else {
      try {
        final currentBrightness = await ScreenBrightness.instance.application;
        if (currentBrightness.isFinite && currentBrightness >= 0.0) {
          savedBrightness = currentBrightness.clamp(0.05, 1.0).toDouble();
        }
      } catch (_) {}
    }

    if (!mounted || _userModifiedSettings) return;
    setState(() {
      _palette = palette;
      _texture = texture;
      _textureOpacity = textureOpacity;
      _fontSize = fontSize;
      _lineHeight = lineHeight;
      _margin = margin;
      _haveCover = haveCover;
      _spineInterval = spineInterval;
      _paperSize = paperSize;
      if (savedBrightness != null) {
        _brightness = savedBrightness;
      }
    });
  }

  void _scheduleSaveReaderSettings() {
    _hasPendingSettingsSave = true;
    _settingsSaveTimer?.cancel();
    _settingsSaveTimer = Timer(
      const Duration(milliseconds: 250),
      _saveReaderSettingsNow,
    );
  }

  Future<void> _saveReaderSettingsNow() async {
    _settingsSaveTimer?.cancel();
    _settingsSaveTimer = null;
    _hasPendingSettingsSave = false;
    await _repo.setSettings({
      _kPaletteKey: _palette.name,
      _kFontSizeKey: _fontSize.toString(),
      _kLineHeightKey: _lineHeight.toString(),
      _kMarginKey: _margin.toString(),
      _kBrightnessKey: _brightness.toString(),
      _kHaveCoverKey: _haveCover.toString(),
      _kSpineIntervalKey: _spineInterval.toString(),
      _kPaperSizeKey: _paperSize.name,
      _kPaperTextureKey: _texture.name,
      _kPaperTextureOpacityKey: _textureOpacity.toString(),
    });
  }

  Future<void> _updateBookmarkNote(Bookmark bm, String newNote) async {
    if (_isExternal) {
      await _repo.updateExternalBookmarkNote(
        _book.filePath,
        bm.id,
        newNote,
      );
      final updated = await _repo.getExternalBookmarks(_book.filePath);
      if (mounted) setState(() => _bookmarks = updated);
    } else {
      await _repo.updateBookmarkNote(
        bm.id,
        newNote,
      );
      final updated = await _repo.getBookmarks(_book.id);
      if (mounted) setState(() => _bookmarks = updated);
    }
  }

  Future<void> _togglePageBookmark(int pageIndex) async {
    final repo = ref.read(bookRepositoryProvider);
    if (_isExternal) {
      await repo.toggleExternalBookmark(_book.filePath, pageIndex);
      final updated = await repo.getExternalBookmarks(_book.filePath);
      if (!mounted) return;
      setState(() => _bookmarks = updated);
      return;
    }
    await repo.toggleBookmark(_book.id, pageIndex);
    final updated = await repo.getBookmarks(_book.id);
    if (!mounted) return;
    setState(() => _bookmarks = updated);
  }

  (int? left, int? right) _getSpreadPages(int page, bool isDual) {
    if (!isDual) return (page, null);
    final maxPage = math.max(0, _totalPages - 1);
    final int clamped = page.clamp(0, maxPage).toInt();
    final int startPage;
    if (_haveCover) {
      if (clamped == 0) return (0, null);
      startPage = clamped.isOdd ? clamped : clamped - 1;
    } else {
      startPage = (clamped ~/ 2) * 2;
    }

    final hasSecond = startPage + 1 < _totalPages;
    final leftIndex = _direction == ReadingDirection.ltr
        ? startPage
        : (hasSecond ? startPage + 1 : null);
    final rightIndex = _direction == ReadingDirection.ltr
        ? (hasSecond ? startPage + 1 : null)
        : startPage;

    return (leftIndex, rightIndex);
  }

  Future<void> _handleBookmarkButtonTap(BuildContext context) async {
    final isDual = MediaQuery.sizeOf(context).width > 700 &&
        MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;

    final (leftPage, rightPage) = _getSpreadPages(_currentPage, isDual);

    if (!isDual || rightPage == null || leftPage == null) {
      if (leftPage != null) {
        await _togglePageBookmark(leftPage);
      } else if (rightPage != null) {
        await _togglePageBookmark(rightPage);
      }
      return;
    }

    final validLeftPage = leftPage;
    final validRightPage = rightPage;

    final leftBm =
        _bookmarks.where((b) => b.pageNumber == validLeftPage).firstOrNull;
    final rightBm =
        _bookmarks.where((b) => b.pageNumber == validRightPage).firstOrNull;

    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1E2129),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.bookmark_outline,
                        color: Colors.amber, size: 20),
                    const SizedBox(width: 8),
                    const Text(
                      'Pilih Halaman Bookmark',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close,
                          color: Colors.white70, size: 20),
                      onPressed: () => Navigator.pop(sheetContext),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ListTile(
                  leading: Icon(
                    leftBm != null ? Icons.bookmark : Icons.bookmark_border,
                    color: leftBm != null ? Colors.amber : Colors.white70,
                  ),
                  title: Text(
                    'Halaman Kiri (Hal ${validLeftPage + 1})',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    leftBm != null
                        ? 'Sudah ditandai — tap untuk hapus'
                        : 'Belum ditandai — tap untuk pasang',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.6),
                      fontSize: 12,
                    ),
                  ),
                  trailing: Icon(
                    leftBm != null
                        ? Icons.check_circle
                        : Icons.add_circle_outline,
                    color: leftBm != null ? Colors.amber : Colors.white54,
                    size: 20,
                  ),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    await _togglePageBookmark(validLeftPage);
                  },
                ),
                const Divider(color: Colors.white12, height: 1),
                ListTile(
                  leading: Icon(
                    rightBm != null ? Icons.bookmark : Icons.bookmark_border,
                    color: rightBm != null ? Colors.amber : Colors.white70,
                  ),
                  title: Text(
                    'Halaman Kanan (Hal ${validRightPage + 1})',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    rightBm != null
                        ? 'Sudah ditandai — tap untuk hapus'
                        : 'Belum ditandai — tap untuk pasang',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.6),
                      fontSize: 12,
                    ),
                  ),
                  trailing: Icon(
                    rightBm != null
                        ? Icons.check_circle
                        : Icons.add_circle_outline,
                    color: rightBm != null ? Colors.amber : Colors.white54,
                    size: 20,
                  ),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    await _togglePageBookmark(validRightPage);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _deleteBookmark(String id) async {
    final repo = ref.read(bookRepositoryProvider);
    if (_isExternal) {
      await repo.deleteExternalBookmark(_book.filePath, id);
      final updated = await repo.getExternalBookmarks(_book.filePath);
      if (!mounted) return;
      setState(() => _bookmarks = updated);
      return;
    }
    await repo.deleteBookmark(id);
    final updated = await repo.getBookmarks(_book.id);
    if (!mounted) return;
    setState(() => _bookmarks = updated);
  }

  Future<void> _pickBookmarkTheme(Bookmark targetBm) async {
    final newNote = await BookmarkThemePickerSheet.show(
      context,
      currentNote: targetBm.note,
      book: _book,
      repo: _repo,
    );
    if (newNote != null && mounted) {
      await _updateBookmarkNote(targetBm, newNote);
    }
  }

  Future<void> _promoteToLibrary() async {
    final scanner = LibraryScanner(_repo);
    Book? imported;
    try {
      imported = await scanner.importFile(_book.filePath);
    } catch (_) {}
    imported ??= Book(
      id: const Uuid().v4(),
      filePath: _book.filePath,
      format: _book.format,
      fileSize: _book.fileSize,
      title: _book.title,
      currentPage: _currentPage,
      pageCount: _totalPages > 0 ? _totalPages : _book.pageCount,
      readingDirection: _direction,
      createdAt: DateTime.now(),
    );
    await _repo.upsertBook(imported);
    await _repo.promoteExternalBookmarksToBook(_book.filePath, imported.id);
    try {
      await _booksNotifier.reload();
    } catch (_) {}
    final bms = await _repo.getBookmarks(imported.id);
    if (!mounted) return;
    setState(() {
      _book = imported!;
      _isExternal = false;
      _bookmarks = bms;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Buku berhasil disimpan ke dalam pustaka'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  bool get _isCurrentBookmarked {
    if (_bookmarks.isEmpty) return false;
    if (_bookmarks.any((b) => b.pageNumber == _currentPage)) return true;
    return _bookmarks.any((b) => b.pageNumber == _currentPage + 1);
  }

  @override
  Widget build(BuildContext context) {
    final bg = _palette.deskColor;
    final fg = _palette.textColor;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: bg,
      drawer: ReaderNavigationSheet(
        book: _book,
        toc: _toc,
        bookmarks: _bookmarks,
        currentPage: _currentPage,
        onJumpToPage: (page) {
          setState(() {
            _currentPage = page.clamp(0, (_totalPages - 1).clamp(0, 999999));
          });
          if (_book.format == BookFormat.cbz) _prefetchCbzAround(_currentPage);
          if (_book.format == BookFormat.pdf) _prefetchPdfAround(_currentPage);
          _saveProgress();
        },
        onDeleteBookmark: _deleteBookmark,
      ),
      body: SafeArea(
        child: _loading
            ? Center(
                child: CircularProgressIndicator(color: fg),
              )
            : _loadError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.error_outline, size: 42, color: fg),
                          const SizedBox(height: 12),
                          Text(
                            _loadError!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: fg),
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Kembali'),
                          ),
                        ],
                      ),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      _ensureEpubPaginated(context, constraints);
                      final pageCount = _totalPages;

                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          PageCurlReader(
                            pageCount: pageCount,
                            currentPage: _currentPage,
                            readingDirection: _direction,
                            deskColor: _palette.deskColor,
                            paperColor: _book.format == BookFormat.epub
                                ? _palette.epubPaperColor
                                : _palette.paperColor,
                            gutterColor: _book.format == BookFormat.epub
                                ? _palette.epubGutterColor
                                : _palette.gutterColor,
                            haveCover: _haveCover,
                            spineInterval: _spineInterval,
                            onToggleHud: () {
                              setState(() {
                                _showHud = !_showHud;
                                if (!_showHud) _showSettings = false;
                              });
                            },
                            onPageChanged: (newPage) {
                              setState(() {
                                _currentPage = newPage;
                              });
                              if (_book.format == BookFormat.cbz) {
                                _prefetchCbzAround(newPage);
                              } else if (_book.format == BookFormat.pdf) {
                                _prefetchPdfAround(newPage);
                              }
                              _saveProgress();
                            },
                            pageBuilder: _buildPageContent,
                          ),

                          // Bookmark overlay layer (Outside PageCurlReader to eliminate re-mounting flicker during page turns)
                          if (!_showHud)
                            Positioned.fill(
                              child: LayoutBuilder(
                                builder: (context, overlayConstraints) {
                                  final isDual = overlayConstraints.maxWidth > 700 &&
                                      overlayConstraints.maxWidth >
                                          overlayConstraints.maxHeight;

                                  final (leftPage, rightPage) =
                                      _getSpreadPages(_currentPage, isDual);

                                  final leftBm = leftPage != null
                                      ? _bookmarks
                                          .where((b) => b.pageNumber == leftPage)
                                          .firstOrNull
                                      : null;
                                  final rightBm = rightPage != null
                                      ? _bookmarks
                                          .where((b) => b.pageNumber == rightPage)
                                          .firstOrNull
                                      : null;

                                  const verticalDeskMargin = 20.0;
                                  final paperH =
                                      (overlayConstraints.maxHeight - verticalDeskMargin)
                                          .clamp(40.0, double.infinity);
                                  final slotW = isDual
                                      ? overlayConstraints.maxWidth / 2
                                      : overlayConstraints.maxWidth;
                                  final isEpub = _book.format == BookFormat.epub;
                                  final targetPaperW = isEpub &&
                                          _paperSize.aspectRatio > 0
                                      ? (_paperSize.aspectRatio * paperH)
                                          .clamp(160.0, slotW)
                                      : slotW;
                                  final paperTop = isEpub
                                      ? (overlayConstraints.maxHeight - paperH) / 2 +
                                          10.0
                                      : 8.0;

                                  const cardWidth = 142.0;

                                  return Stack(
                                    children: [
                                      if (leftBm != null && leftPage != null) ...[
                                        () {
                                          final double? leftPos;
                                          final double? rightPos;

                                          if (isDual) {
                                            leftPos = slotW - cardWidth - 16.0;
                                            rightPos = null;
                                          } else {
                                            final singleDeskMargin =
                                                (overlayConstraints.maxWidth -
                                                        targetPaperW) /
                                                    2;
                                            if (_direction ==
                                                ReadingDirection.rtl) {
                                              leftPos = null;
                                              rightPos = singleDeskMargin + 16.0;
                                            } else {
                                              leftPos = singleDeskMargin + 16.0;
                                              rightPos = null;
                                            }
                                          }

                                          return PhysicalBookmarkOverlay(
                                            key: ValueKey('bm_${leftBm.id}'),
                                            bookmark: leftBm,
                                            pageNumber: leftPage,
                                            book: _book,
                                            isLeft: true,
                                            topOffset: paperTop,
                                            left: leftPos,
                                            right: rightPos,
                                            onTapThemePicker: () =>
                                                _pickBookmarkTheme(leftBm),
                                            onRemoveBookmark: () =>
                                                _deleteBookmark(leftBm.id),
                                          );
                                        }(),
                                      ],
                                      if (rightBm != null && rightPage != null) ...[
                                        () {
                                          final leftPos = slotW + 16.0;
                                          const double? rightPos = null;

                                          return PhysicalBookmarkOverlay(
                                            key: ValueKey('bm_${rightBm.id}'),
                                            bookmark: rightBm,
                                            pageNumber: rightPage,
                                            book: _book,
                                            isLeft: false,
                                            topOffset: paperTop,
                                            left: leftPos,
                                            right: rightPos,
                                            onTapThemePicker: () =>
                                                _pickBookmarkTheme(rightBm),
                                            onRemoveBookmark: () =>
                                                _deleteBookmark(rightBm.id),
                                          );
                                        }(),
                                      ],
                                    ],
                                  );
                                },
                              ),
                            ),

                          if (_showHud)
                            Positioned(
                              top: 0,
                              left: 0,
                              right: 0,
                              child: Container(
                                color: const Color(0xFF14161C)
                                    .withValues(alpha: 0.92),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6),
                                child: Row(
                                  children: [
                                    IconButton(
                                      tooltip: 'Tutup Reader',
                                      onPressed: () => Navigator.pop(context),
                                      icon: const Icon(Icons.arrow_back),
                                    ),
                                    IconButton(
                                      tooltip: 'Daftar Isi & Bookmark',
                                      onPressed: () => _scaffoldKey.currentState
                                          ?.openDrawer(),
                                      icon: const Icon(Icons.menu_book_outlined),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _book.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ),
                                    if (_isExternal)
                                      Padding(
                                        padding: const EdgeInsets.only(right: 6),
                                        child: FilledButton.tonalIcon(
                                          onPressed: _promoteToLibrary,
                                          icon: const Icon(
                                            Icons.bookmark_add_outlined,
                                            size: 16,
                                          ),
                                          label: const Text(
                                            'Simpan ke Pustaka',
                                            style: TextStyle(fontSize: 12),
                                          ),
                                          style: FilledButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                          ),
                                        ),
                                      ),
                                    IconButton(
                                      tooltip: 'Bookmark Halaman',
                                      onPressed: () =>
                                          _handleBookmarkButtonTap(context),
                                      icon: Icon(
                                        _isCurrentBookmarked
                                            ? Icons.bookmark
                                            : Icons.bookmark_border,
                                        color: _isCurrentBookmarked
                                            ? Theme.of(context)
                                                .colorScheme
                                                .primary
                                            : null,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Pengaturan Tampilan',
                                      onPressed: () => setState(
                                        () => _showSettings = !_showSettings,
                                      ),
                                      icon: Icon(
                                        Icons.tune,
                                        color: _showSettings
                                            ? Theme.of(context)
                                                .colorScheme
                                                .primary
                                            : null,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                          if (_showHud && _showSettings)
                            Positioned(
                              top: 62,
                              right: 16,
                              child: ReaderSettingsPanel(
                                isEpub: _book.format == BookFormat.epub,
                                palette: _palette,
                                texture: _texture,
                                textureOpacity: _textureOpacity,
                                fontSize: _fontSize,
                                lineHeight: _lineHeight,
                                margin: _margin,
                                brightness: _brightness,
                                readingDirection: _direction,
                                haveCover: _haveCover,
                                spineInterval: _spineInterval,
                                paperSize: _paperSize,
                                onPaperSizeChanged: (ps) {
                                  setState(() => _paperSize = ps);
                                  _userModifiedSettings = true;
                                  _saveReaderSettingsNow();
                                },
                                onPaletteChanged: (p) {
                                  setState(() => _palette = p);
                                  _userModifiedSettings = true;
                                  _saveReaderSettingsNow();
                                },
                                onTextureChanged: (t) {
                                  setState(() => _texture = t);
                                  _userModifiedSettings = true;
                                  _saveReaderSettingsNow();
                                },
                                onTextureOpacityChanged: (op) {
                                  setState(() => _textureOpacity = op);
                                  _userModifiedSettings = true;
                                  _scheduleSaveReaderSettings();
                                },
                                onFontSizeChanged: (v) {
                                  setState(() => _fontSize = v);
                                  _userModifiedSettings = true;
                                  _scheduleSaveReaderSettings();
                                },
                                onLineHeightChanged: (v) {
                                  setState(() => _lineHeight = v);
                                  _userModifiedSettings = true;
                                  _scheduleSaveReaderSettings();
                                },
                                onMarginChanged: (v) {
                                  setState(() => _margin = v);
                                  _userModifiedSettings = true;
                                  _scheduleSaveReaderSettings();
                                },
                                onBrightnessChanged: (v) {
                                  setState(() => _brightness = v);
                                  _userModifiedSettings = true;
                                  ScreenBrightness.instance
                                      .setApplicationScreenBrightness(v)
                                      .catchError((_) {});
                                  _scheduleSaveReaderSettings();
                                },
                                onDirectionChanged: (dir) {
                                  setState(() {
                                    _direction = dir;
                                    _book = _book.copyWith(
                                      readingDirection: dir,
                                    );
                                  });
                                  // F-05: only persist direction for library books
                                  if (!_isExternal) {
                                    _booksNotifier.saveBook(_book);
                                  }
                                },
                                onHaveCoverChanged: (val) {
                                  setState(() => _haveCover = val);
                                  _userModifiedSettings = true;
                                  _saveReaderSettingsNow();
                                },
                                onSpineIntervalChanged: (val) {
                                  setState(() => _spineInterval = val);
                                  _userModifiedSettings = true;
                                  _saveReaderSettingsNow();
                                },
                              ),
                            ),

                          if (_showHud && pageCount > 0)
                            Positioned(
                              bottom: 0,
                              left: 0,
                              right: 0,
                              child: Container(
                                color: const Color(0xFF14161C)
                                    .withValues(alpha: 0.92),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 20, vertical: 10),
                                child: Row(
                                  children: [
                                    Text(
                                      'Hal. ${_currentPage + 1} / $pageCount',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Slider(
                                        value: _currentPage
                                            .toDouble()
                                            .clamp(0, (pageCount - 1).toDouble()),
                                        min: 0,
                                        max: (pageCount - 1)
                                            .clamp(1, 999999)
                                            .toDouble(),
                                        onChanged: pageCount > 1
                                            ? (val) {
                                                setState(() {
                                                  _currentPage = val.round();
                                                });
                                              }
                                            : null,
                                        onChangeEnd: (_) {
                                          if (_book.format == BookFormat.cbz) {
                                            _prefetchCbzAround(_currentPage);
                                          } else if (_book.format == BookFormat.pdf) {
                                            _prefetchPdfAround(_currentPage);
                                          }
                                          _saveProgress();
                                        },
                                      ),
                                    ),
                                    Text(
                                      '${(((_currentPage + 1) / pageCount) * 100).round()}%',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
      ),
    );
  }

  Widget _buildPageContent(BuildContext pageContext, int index) {
    final slot = PageSpreadSlot.of(pageContext);
    switch (_book.format) {
      case BookFormat.epub:
        return _buildEpubPage(pageContext, index);
      case BookFormat.pdf:
        return _buildPdfPage(index, slot);
      case BookFormat.cbz:
        return _buildCbzPage(index, slot);
      case BookFormat.cbr:
        return _buildCbrPage(index, slot);
    }
  }

  Widget _buildEpubPage(BuildContext pageContext, int index) {
    final pages = _epubPaginated?.pages;
    if (pages == null || index < 0 || index >= pages.length) {
      return const SizedBox.shrink();
    }
    final paragraphs = pages[index];
    final epubTextColor = _palette.epubTextColor;
    final epubPaperColor = _palette.epubPaperColor;
    final epubGutterColor = _palette.epubGutterColor;
    final baseTextStyle = DefaultTextStyle.of(pageContext).style.copyWith(
      letterSpacing: 0.0,
      fontFamily: 'serif',
    );
    final slot = PageSpreadSlot.of(pageContext);
    final chapterTitle = (_epubPaginated != null &&
            index < _epubPaginated!.pageChapterTitles.length)
        ? _epubPaginated!.pageChapterTitles[index]
        : '';

    // Running Header (Book title on left, Chapter title on right)
    final headerText = switch (slot) {
      PageSpreadSlot.left => _book.title.toUpperCase(),
      PageSpreadSlot.right => chapterTitle.isNotEmpty
          ? chapterTitle.toUpperCase()
          : _book.title.toUpperCase(),
      PageSpreadSlot.single => chapterTitle.isNotEmpty
          ? chapterTitle.toUpperCase()
          : _book.title.toUpperCase(),
    };

    final headerWidget = Padding(
      padding: EdgeInsets.fromLTRB(_margin, 8, _margin, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  headerText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: slot == PageSpreadSlot.left
                      ? TextAlign.left
                      : slot == PageSpreadSlot.right
                          ? TextAlign.right
                          : TextAlign.center,
                  style: baseTextStyle.merge(
                    TextStyle(
                      fontFamily: 'serif',
                      fontSize: 10.0,
                      letterSpacing: 1.2,
                      fontWeight: FontWeight.w600,
                      color: epubTextColor.withValues(alpha: 0.45),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Divider(
            height: 1,
            thickness: 0.5,
            color: epubTextColor.withValues(alpha: 0.12),
          ),
        ],
      ),
    );

    // Running Footer (Book Folio: outer aligned on spread, centered on single)
    final footerWidget = Padding(
      padding: EdgeInsets.fromLTRB(_margin, 4, _margin, 8),
      child: Text(
        switch (slot) {
          PageSpreadSlot.left => '${index + 1}',
          PageSpreadSlot.right => '${index + 1}',
          PageSpreadSlot.single => '— ${index + 1} —',
        },
        textAlign: slot == PageSpreadSlot.left
            ? TextAlign.left
            : slot == PageSpreadSlot.right
                ? TextAlign.right
                : TextAlign.center,
        style: baseTextStyle.merge(
          TextStyle(
            fontFamily: 'serif',
            fontSize: 11.0,
            letterSpacing: 0.8,
            color: epubTextColor.withValues(alpha: 0.45),
          ),
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        const verticalDeskMargin = 20.0;
        final paperH = (constraints.maxHeight - verticalDeskMargin)
            .clamp(40.0, double.infinity);
        final targetPaperW = _paperSize.aspectRatio > 0
            ? (_paperSize.aspectRatio * paperH)
                .clamp(160.0, constraints.maxWidth)
            : constraints.maxWidth;

        final isPaperDark =
            _palette.isDark && _palette != ReaderPaletteMode.darkOriginal;

        final sheet = SizedBox(
          width: targetPaperW,
          height: constraints.maxHeight,
          child: PaperSheet(
            paperColor: epubPaperColor,
            gutterColor: epubGutterColor,
            slot: slot,
            isDark: isPaperDark,
            texture: _texture,
            textureOpacity: _textureOpacity,
            header: headerWidget,
            footer: footerWidget,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: _margin, vertical: 12),
              child: SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: paragraphs.map((p) {
                      final style = EpubPaginator.resolveParagraphStyle(
                        para: p,
                        fontSize: _fontSize,
                        lineHeight: _lineHeight,
                        baseStyle: baseTextStyle,
                        color: epubTextColor,
                      );
                      return Padding(
                        padding: EdgeInsets.only(
                          bottom: EpubPaginator.paragraphSpacingAfter(
                            p,
                            _fontSize,
                          ),
                        ),
                        child: Text(
                          p.text,
                          style: style,
                          textAlign: EpubPaginator.paragraphTextAlign(p),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ),
          ),
        );

        return Align(
          alignment: switch (slot) {
            PageSpreadSlot.left => Alignment.centerRight,
            PageSpreadSlot.right => Alignment.centerLeft,
            PageSpreadSlot.single => Alignment.center,
          },
          child: sheet,
        );
      },
    );
  }

  Widget _buildPdfPage(int index, PageSpreadSlot slot) {
    if (_pdfDoc == null || index < 0 || index >= _pdfDoc!.pagesCount) {
      return const SizedBox.shrink();
    }
    return _buildCachedRasterPage(
      index: index,
      slot: slot,
      cache: _pdfPageCache,
      loader: () => _renderPdfPageSerialized(index),
      invertInDark: _palette.invertPdf,
    );
  }

  Widget _buildCbzPage(int index, PageSpreadSlot slot) {
    if (index < 0 || index >= _cbzEntryNames.length) {
      return const SizedBox.shrink();
    }
    return _buildCachedRasterPage(
      index: index,
      slot: slot,
      cache: _cbzPageCache,
      loader: () async {
        final bytes = await ComicArchiveParser.readCbzPageBytes(
          _book.filePath,
          _cbzEntryNames[index],
        );
        if (bytes != null) _putCacheEntry(_cbzPageCache, index, bytes);
        return bytes;
      },
      invertInDark: false,
    );
  }

  Alignment _alignmentForSlot(PageSpreadSlot slot) => switch (slot) {
        PageSpreadSlot.left => Alignment.centerRight,
        PageSpreadSlot.right => Alignment.centerLeft,
        PageSpreadSlot.single => Alignment.center,
      };

  EdgeInsets _paddingForSlot(PageSpreadSlot slot) => switch (slot) {
        PageSpreadSlot.left => const EdgeInsets.fromLTRB(4, 0, 0, 0),
        PageSpreadSlot.right => const EdgeInsets.fromLTRB(0, 0, 4, 0),
        PageSpreadSlot.single => EdgeInsets.zero,
      };

  Widget _wrapRasterPage(
    Widget imgWidget,
    PageSpreadSlot slot, {
    bool invertInDark = false,
  }) {
    var child = imgWidget;
    if (invertInDark) {
      child = ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          -0.9, 0, 0, 0, 235,
          0, -0.9, 0, 0, 235,
          0, 0, -0.9, 0, 235,
          0, 0, 0, 1, 0,
        ]),
        child: child,
      );
    }

    final isPaperDark =
        _palette.isDark && _palette != ReaderPaletteMode.darkOriginal;
    final assetPath = _texture.assetPath;
    final alignment = _alignmentForSlot(slot);

    Widget pageBody;
    if (_texture != PaperTexturePreset.none && assetPath != null) {
      // Librera method:
      // Background texture is scaled to match the EXACT dimensions of the PDF bitmap (fit: BoxFit.fill).
      // The PDF page is rendered over it with alpha transparency (78% opacity),
      // turning white backgrounds into aged paper (245, 244, 240) and keeping black ink crisp (39, 34, 28).
      final pageOpacity = isPaperDark
          ? 0.90
          : (1.0 - (_textureOpacity * 0.28)).clamp(0.65, 0.98);

      pageBody = Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: Image.asset(
              assetPath,
              fit: BoxFit.fill,
            ),
          ),
          Opacity(
            opacity: pageOpacity,
            child: child,
          ),
        ],
      );
    } else {
      pageBody = child;
    }

    return Padding(
      padding: _paddingForSlot(slot),
      child: FittedBox(
        fit: BoxFit.contain,
        alignment: alignment,
        child: DecoratedBox(
          decoration: BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: isPaperDark ? 0.35 : 0.12,
                ),
                blurRadius: 8,
                offset: switch (slot) {
                  PageSpreadSlot.left => const Offset(-2, 2),
                  PageSpreadSlot.right => const Offset(2, 2),
                  PageSpreadSlot.single => const Offset(0, 3),
                },
              ),
            ],
          ),
          child: pageBody,
        ),
      ),
    );
  }

  Widget _buildCachedRasterPage({
    required int index,
    required PageSpreadSlot slot,
    required LinkedHashMap<int, Uint8List> cache,
    required Future<Uint8List?> Function() loader,
    required bool invertInDark,
  }) {
    Widget buildMemory(Uint8List bytes) => _wrapRasterPage(
          Image.memory(
            bytes,
            gaplessPlayback: true,
          ),
          slot,
          invertInDark: invertInDark,
        );

    final cached = cache[index];
    if (cached != null) return buildMemory(cached);

    return FutureBuilder<Uint8List?>(
      future: loader(),
      builder: (context, snapshot) {
        if (snapshot.hasData && snapshot.data != null) {
          return buildMemory(snapshot.data!);
        }
        return Center(
          child: CircularProgressIndicator(color: _palette.textColor),
        );
      },
    );
  }

  Widget _buildCbrPage(int index, PageSpreadSlot slot) {
    if (index < 0 || index >= _cbrFiles.length) {
      return const SizedBox.shrink();
    }
    return _wrapRasterPage(
      Image.file(
        _cbrFiles[index],
        gaplessPlayback: true,
      ),
      slot,
    );
  }
}
