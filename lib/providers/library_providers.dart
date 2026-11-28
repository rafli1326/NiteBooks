import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../data/book_repository.dart';
import '../data/database_helper.dart';
import '../models/book.dart';
import '../services/metadata/cover_image_search_service.dart';
import '../services/metadata/metadata_provider.dart';
import '../services/scanner/library_scanner.dart';
import '../ui/theme/app_theme.dart';

enum LibraryViewMode { bookshelf, grid, masterDetail }

enum ShelfStyle {
  warmOak('Kayu Ek Hangat'),
  walnutDark('Walnut Gelap'),
  modernMinimal('Minimalis Terang'),
  slateDark('Modern Slate Gelap'),
  slateLight('Modern Slate Terang');

  const ShelfStyle(this.label);
  final String label;
}

enum SortField {
  lastRead('Terakhir Dibaca'),
  title('Judul (A-Z)'),
  author('Penulis'),
  dateAdded('Baru Ditambahkan');

  const SortField(this.label);
  final String label;
}

class LibraryFilterState {
  const LibraryFilterState({
    this.viewMode = LibraryViewMode.bookshelf,
    this.shelfStyle = ShelfStyle.walnutDark,
    this.appThemeMode = AppThemeMode.dark,
    this.sortField = SortField.lastRead,
    this.searchQuery = '',
    this.formatFilter,
    this.genreFilter,
    this.shelfFilter,
    this.gridScale = 1.0,
    this.selectedBookId,
  });

  final LibraryViewMode viewMode;
  final ShelfStyle shelfStyle;
  final AppThemeMode appThemeMode;
  final SortField sortField;
  final String searchQuery;
  final BookFormat? formatFilter;
  final String? genreFilter;
  final String? shelfFilter;
  final double gridScale;
  final String? selectedBookId;

  LibraryFilterState copyWith({
    LibraryViewMode? viewMode,
    ShelfStyle? shelfStyle,
    AppThemeMode? appThemeMode,
    SortField? sortField,
    String? searchQuery,
    BookFormat? formatFilter,
    String? genreFilter,
    String? shelfFilter,
    double? gridScale,
    String? selectedBookId,
    bool clearFormat = false,
    bool clearGenre = false,
    bool clearShelf = false,
    bool clearSelected = false,
  }) {
    return LibraryFilterState(
      viewMode: viewMode ?? this.viewMode,
      shelfStyle: shelfStyle ?? this.shelfStyle,
      appThemeMode: appThemeMode ?? this.appThemeMode,
      sortField: sortField ?? this.sortField,
      searchQuery: searchQuery ?? this.searchQuery,
      formatFilter: clearFormat ? null : (formatFilter ?? this.formatFilter),
      genreFilter: clearGenre ? null : (genreFilter ?? this.genreFilter),
      shelfFilter: clearShelf ? null : (shelfFilter ?? this.shelfFilter),
      gridScale: gridScale ?? this.gridScale,
      selectedBookId:
          clearSelected ? null : (selectedBookId ?? this.selectedBookId),
    );
  }
}

final databaseHelperProvider = Provider<DatabaseHelper>((ref) {
  final helper = DatabaseHelper();
  ref.onDispose(helper.close);
  return helper;
});

final bookRepositoryProvider = Provider<BookRepository>((ref) {
  return BookRepository(ref.watch(databaseHelperProvider));
});

final libraryScannerProvider = Provider<LibraryScanner>((ref) {
  return LibraryScanner(ref.watch(bookRepositoryProvider));
});

final metadataScraperProvider = Provider<MetadataScraperManager>((ref) {
  return MetadataScraperManager();
});

final coverImageSearchServiceProvider =
    Provider<CoverImageSearchService>((ref) {
  return CoverImageSearchService();
});

class LibraryFilterNotifier extends Notifier<LibraryFilterState> {
  @override
  LibraryFilterState build() {
    _restorePreferences();
    return const LibraryFilterState();
  }

  Future<void> _restorePreferences() async {
    final repo = ref.read(bookRepositoryProvider);
    final saved = await repo.getSettings(const [
      'view_mode',
      'shelf_style',
      'app_theme_mode',
    ]);
    if (!ref.mounted) return;
    final viewName = saved['view_mode'];
    final shelfName = saved['shelf_style'];
    final themeName = saved['app_theme_mode'];
    LibraryViewMode? restoredView;
    ShelfStyle? restoredShelf;
    AppThemeMode? restoredTheme;
    if (viewName != null) {
      restoredView = LibraryViewMode.values
          .where((v) => v.name == viewName)
          .firstOrNull;
    }
    if (shelfName != null) {
      restoredShelf = ShelfStyle.values
          .where((s) => s.name == shelfName)
          .firstOrNull;
    }
    if (themeName != null) {
      restoredTheme = AppThemeMode.values
          .where((t) => t.name == themeName)
          .firstOrNull;
    }
    if (restoredView != null || restoredShelf != null || restoredTheme != null) {
      state = state.copyWith(
        viewMode: restoredView,
        shelfStyle: restoredShelf,
        appThemeMode: restoredTheme,
      );
    }
  }

  void setViewMode(LibraryViewMode mode) {
    state = state.copyWith(viewMode: mode);
    ref.read(bookRepositoryProvider).setSetting('view_mode', mode.name);
  }

  void setShelfStyle(ShelfStyle style) {
    state = state.copyWith(shelfStyle: style);
    ref.read(bookRepositoryProvider).setSetting('shelf_style', style.name);
  }

  void setAppThemeMode(AppThemeMode mode) {
    state = state.copyWith(appThemeMode: mode);
    ref.read(bookRepositoryProvider).setSetting('app_theme_mode', mode.name);
  }

  void setSortField(SortField sort) => state = state.copyWith(sortField: sort);

  void setSearchQuery(String query) =>
      state = state.copyWith(searchQuery: query);

  void setFormatFilter(BookFormat? format) => state = format == null
      ? state.copyWith(clearFormat: true)
      : state.copyWith(formatFilter: format);

  void setGenreFilter(String? genre) => state = genre == null
      ? state.copyWith(clearGenre: true)
      : state.copyWith(genreFilter: genre);

  void setShelfFilter(String? shelf) => state = shelf == null
      ? state.copyWith(clearShelf: true)
      : state.copyWith(shelfFilter: shelf);

  void setGridScale(double scale) =>
      state = state.copyWith(gridScale: scale.clamp(0.7, 1.5));

  void selectBook(String? bookId) => state = bookId == null
      ? state.copyWith(clearSelected: true)
      : state.copyWith(selectedBookId: bookId);
}

final libraryFilterProvider =
    NotifierProvider<LibraryFilterNotifier, LibraryFilterState>(
  LibraryFilterNotifier.new,
);

class LibraryBooksNotifier extends AsyncNotifier<List<Book>> {
  @override
  Future<List<Book>> build() async {
    return ref.read(bookRepositoryProvider).getAllBooks();
  }

  Future<void> reload() async {
    state = AsyncData(await ref.read(bookRepositoryProvider).getAllBooks());
  }

  Future<ScanResult> scanFolder(
    String path, {
    void Function(String currentFile, int count)? onProgress,
  }) async {
    final result = await ref
        .read(libraryScannerProvider)
        .scanFolder(path, onProgress: onProgress);
    await reload();
    return result;
  }

  Future<ScanResult> rescanAllFolders({
    void Function(String currentFile, int count)? onProgress,
  }) async {
    final repo = ref.read(bookRepositoryProvider);
    final folders = await repo.getScanFolders();
    int added = 0, updated = 0, skipped = 0;
    final errors = <String>[];
    for (final folder in folders) {
      final res = await ref
          .read(libraryScannerProvider)
          .scanFolder(folder, onProgress: onProgress);
      added += res.added;
      updated += res.updated;
      skipped += res.skipped;
      errors.addAll(res.errors);
    }
    await reload();
    return ScanResult(
      added: added,
      updated: updated,
      skipped: skipped,
      errors: errors,
    );
  }

  Future<Book?> importFile(String filePath) async {
    final book = await ref.read(libraryScannerProvider).importFile(filePath);
    await reload();
    return book;
  }

  Future<void> saveBook(Book book) async {
    await ref.read(bookRepositoryProvider).upsertBook(book);
    await reload();
  }

  Future<void> deleteBook(String id) async {
    await ref.read(bookRepositoryProvider).deleteBook(id);
    await reload();
  }

  Future<Book> applyMetadataCandidate(
    Book book,
    MetadataCandidate candidate, {
    Set<String>? selectedFields,
    List<int>? customCoverBytes,
    String customCoverExt = 'jpg',
  }) async {
    final repo = ref.read(bookRepositoryProvider);
    final scraper = ref.read(metadataScraperProvider);

    final enriched = await scraper.enrichCandidate(candidate);

    String? downloadedCoverPath;
    if (customCoverBytes != null && customCoverBytes.isNotEmpty) {
      downloadedCoverPath = await repo.saveCoverBytes(
        book.id,
        customCoverBytes,
        ext: customCoverExt,
      );
    } else if (selectedFields == null || selectedFields.contains('cover')) {
      if (!book.isCustomCover &&
          !book.isLocked('cover') &&
          enriched.coverUrl != null) {
        final bytes = await scraper.downloadCover(enriched.coverUrl);
        if (bytes != null) {
          downloadedCoverPath = await repo.saveCoverBytes(book.id, bytes);
        }
      }
    }

    final isCustom = customCoverBytes != null && customCoverBytes.isNotEmpty;
    final merged = selectedFields != null
        ? repo.mergeCandidateWithSelection(
            book,
            enriched,
            selectedFields: selectedFields,
            downloadedCoverPath: downloadedCoverPath,
            isCustomCover: isCustom,
          )
        : repo.mergeCandidate(
            book,
            enriched,
            downloadedCoverPath: downloadedCoverPath,
          );
    await repo.upsertBook(merged);
    await reload();
    return merged;
  }

  Future<Book> updateBookCover(
    Book book,
    List<int> coverBytes, {
    String ext = 'jpg',
  }) async {
    final repo = ref.read(bookRepositoryProvider);
    final savedPath = await repo.saveCoverBytes(book.id, coverBytes, ext: ext);
    final updated = book.copyWith(
      coverImagePath: savedPath,
      isCustomCover: true,
      lockedFields: {...book.lockedFields, 'cover'},
    );
    await repo.upsertBook(updated);
    await reload();
    return updated;
  }
}

final libraryBooksProvider =
    AsyncNotifierProvider<LibraryBooksNotifier, List<Book>>(
  LibraryBooksNotifier.new,
);

const String defaultShelfName = 'Umum';

/// Resolves a book's shelf name from its [filePath] relative to the longest
/// matching scanned root folder (Option A: level-1 subfolder becomes the shelf).
String resolveBookShelf(String filePath, List<String> scanFolders) {
  final normalizedFile = p.normalize(filePath);
  String? bestRoot;
  for (final rawRoot in scanFolders) {
    final root = p.normalize(rawRoot);
    if (p.isWithin(root, normalizedFile)) {
      if (bestRoot == null || root.length > bestRoot.length) {
        bestRoot = root;
      }
    }
  }
  if (bestRoot == null) return defaultShelfName;

  final relative = p.relative(normalizedFile, from: bestRoot);
  final segments = p.split(relative);
  if (segments.length > 1 && segments.first.isNotEmpty && segments.first != '.') {
    return segments.first;
  }
  return defaultShelfName;
}

final scanFoldersProvider = FutureProvider<List<String>>((ref) async {
  ref.watch(libraryBooksProvider);
  return ref.read(bookRepositoryProvider).getScanFolders();
});

final bookShelvesProvider = Provider<Map<String, String>>((ref) {
  final books = ref.watch(libraryBooksProvider).value ?? const [];
  final scanFolders = ref.watch(scanFoldersProvider).value ?? const [];
  return {
    for (final book in books)
      book.id: resolveBookShelf(book.filePath, scanFolders),
  };
});

final availableShelvesProvider = Provider<List<String>>((ref) {
  final shelfMap = ref.watch(bookShelvesProvider);
  final shelves = shelfMap.values.toSet().toList();
  shelves.sort((a, b) {
    if (a == defaultShelfName && b != defaultShelfName) return 1;
    if (b == defaultShelfName && a != defaultShelfName) return -1;
    return a.toLowerCase().compareTo(b.toLowerCase());
  });
  return shelves;
});

final filteredBooksProvider = Provider<List<Book>>((ref) {
  final booksAsync = ref.watch(libraryBooksProvider);
  final filter = ref.watch(libraryFilterProvider);
  final bookShelves = ref.watch(bookShelvesProvider);
  final books = booksAsync.value ?? const [];

  final query = filter.searchQuery.trim().toLowerCase();
  final filtered = books.where((b) {
    if (filter.shelfFilter != null &&
        bookShelves[b.id] != filter.shelfFilter) {
      return false;
    }
    if (filter.formatFilter != null && b.format != filter.formatFilter) {
      return false;
    }
    if (filter.genreFilter != null && !b.genres.contains(filter.genreFilter)) {
      return false;
    }
    if (query.isNotEmpty) {
      final matchesTitle = b.title.toLowerCase().contains(query);
      final matchesAuthor = (b.author ?? '').toLowerCase().contains(query);
      final matchesGenre = b.genres.any((g) => g.toLowerCase().contains(query));
      if (!matchesTitle && !matchesAuthor && !matchesGenre) return false;
    }
    return true;
  }).toList();

  filtered.sort((a, b) {
    switch (filter.sortField) {
      case SortField.lastRead:
        final ad = a.lastReadAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bd = b.lastReadAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final cmp = bd.compareTo(ad);
        return cmp != 0
            ? cmp
            : a.title.toLowerCase().compareTo(b.title.toLowerCase());
      case SortField.title:
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      case SortField.author:
        final aa = (a.author ?? 'zzz').toLowerCase();
        final ba = (b.author ?? 'zzz').toLowerCase();
        final cmp = aa.compareTo(ba);
        return cmp != 0
            ? cmp
            : a.title.toLowerCase().compareTo(b.title.toLowerCase());
      case SortField.dateAdded:
        return b.createdAt.compareTo(a.createdAt);
    }
  });

  return filtered;
});

final availableGenresProvider = Provider<List<String>>((ref) {
  final books = ref.watch(libraryBooksProvider).value ?? const [];
  final genres = <String>{};
  for (final book in books) {
    genres.addAll(book.genres);
  }
  final list = genres.toList()..sort();
  return list;
});

