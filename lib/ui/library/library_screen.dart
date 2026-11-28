import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../models/book.dart';
import '../../providers/library_providers.dart';
import '../../services/external_file_service.dart';
import '../metadata/cover_image_search_dialog.dart';
import '../metadata/metadata_editor_sheet.dart';
import '../metadata/metadata_search_dialog.dart';
import '../reader/reader_screen.dart';
import '../theme/app_theme.dart';
import 'bookshelf_view.dart';
import 'grid_poster_view.dart';
import 'master_detail_view.dart';

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _scanning = false;
  String _scanStatus = '';

  @override
  void initState() {
    super.initState();
    _initExternalFileHandling();
  }

  void _initExternalFileHandling() {
    ExternalFileService.getInitialFile().then((path) {
      if (path != null && path.isNotEmpty && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            ExternalFileService.openFileInReader(
              context: context,
              ref: ref,
              filePath: path,
            );
          }
        });
      }
    });

    ExternalFileService.setFileOpenHandler((path) {
      if (mounted) {
        ExternalFileService.openFileInReader(
          context: context,
          ref: ref,
          filePath: path,
        );
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<bool> _ensureStoragePermission() async {
    if (!Platform.isAndroid) return true;
    if (await Permission.manageExternalStorage.isGranted ||
        await Permission.storage.isGranted) {
      return true;
    }

    if (!mounted) return false;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.folder_open_rounded, size: 22),
            SizedBox(width: 10),
            Expanded(child: Text('Izin Akses Folder Buku')),
          ],
        ),
        content: const Text(
          'Untuk memindai koleksi buku beserta subfoldernya secara otomatis, '
          'NiteBooks memerlukan izin akses penyimpanan lokal.\n\n'
          'Jaminan Privasi:\n'
          '• Hanya membaca file EPUB, PDF, CBZ, dan CBR di folder pilihan Anda.\n'
          '• Tidak pernah mengubah, menghapus, atau mengunggah file Anda.\n'
          '• Folder sistem Android dan folder tersembunyi otomatis dilewati.\n\n'
          'Jika Anda lebih nyaman tanpa izin akses penuh, Anda dapat membatalkan '
          'dan menggunakan menu "Import File" untuk memilih buku satu per satu.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Lanjutkan'),
          ),
        ],
      ),
    );
    if (proceed != true) return false;

    final manage = await Permission.manageExternalStorage.request();
    if (manage.isGranted) return true;
    final legacy = await Permission.storage.request();
    return legacy.isGranted;
  }

  Future<void> _pickAndScanFolder() async {
    final granted = await _ensureStoragePermission();
    if (!granted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Pemindaian folder dibatalkan. Anda tetap dapat memakai Import File satuan.',
            ),
          ),
        );
      }
      return;
    }

    final dirPath = await FilePicker.getDirectoryPath(
      dialogTitle: 'Pilih Folder Koleksi Ebook / Komik',
    );
    if (dirPath == null || !mounted) return;

    setState(() {
      _scanning = true;
      _scanStatus = 'Memindai $dirPath...';
    });

    final result = await ref.read(libraryBooksProvider.notifier).scanFolder(
      dirPath,
      onProgress: (file, count) {
        if (!mounted) return;
        setState(() {
          _scanStatus = 'Memproses ($count): $file';
        });
      },
    );

    if (!mounted) return;
    setState(() => _scanning = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Scan selesai: +${result.added} baru, ${result.updated} diperbarui, ${result.skipped} dilewati.',
        ),
      ),
    );

    if (result.added > 0) {
      final repo = ref.read(bookRepositoryProvider);
      final autoMeta = await repo.getSetting('auto_download_metadata') ?? 'true';
      if (autoMeta == 'true') {
        _autoDownloadMissingMetadata();
      }
    }
  }

  Future<void> _pickAndImportFile() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['epub', 'pdf', 'cbz', 'cbr'],
    );
    final path = picked?.path;
    if (path == null || !mounted) return;

    setState(() {
      _scanning = true;
      _scanStatus = 'Mengimpor file...';
    });
    final book = await ref.read(libraryBooksProvider.notifier).importFile(path);
    if (!mounted) return;
    setState(() => _scanning = false);

    if (book != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Berhasil menambahkan "${book.title}"')),
      );
      final repo = ref.read(bookRepositoryProvider);
      final autoMeta = await repo.getSetting('auto_download_metadata') ?? 'true';
      if (autoMeta == 'true') {
        _autoDownloadMissingMetadata();
      }
    }
  }

  Future<void> _autoDownloadMissingMetadata() async {
    final books = ref.read(libraryBooksProvider).value ?? const [];
    final targets = books
        .where((b) =>
            (b.synopsis == null || b.synopsis!.isEmpty) ||
            (b.coverImagePath == null && !b.isCustomCover))
        .toList();

    if (targets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Semua buku sudah memiliki metadata lengkap.')),
      );
      return;
    }

    setState(() {
      _scanning = true;
      _scanStatus = 'Mengunduh metadata (${targets.length} buku)...';
    });

    final repo = ref.read(bookRepositoryProvider);
    final scraper = ref.read(metadataScraperProvider);
    final cvKey = await repo.getSetting('comicvine_api_key');
    final gbKey = await repo.getSetting('google_books_api_key');

    int updatedCount = 0;
    for (var i = 0; i < targets.length; i++) {
      final book = targets[i];
      if (!mounted) break;
      setState(() {
        _scanStatus = 'Auto-metadata (${i + 1}/${targets.length}): ${book.title}';
      });

      final candidates = await scraper.searchForBook(
        book,
        googleBooksApiKey: gbKey,
        comicVineApiKey: cvKey,
      );
      final match = scraper.pickUnambiguousMatch(candidates, book);
      if (match != null) {
        await ref
            .read(libraryBooksProvider.notifier)
            .applyMetadataCandidate(book, match);
        updatedCount++;
      }
    }

    if (!mounted) return;
    setState(() => _scanning = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Auto-metadata selesai: $updatedCount dari ${targets.length} buku diperbarui otomatis. Untuk hasil ambigu, pilih manual per buku.',
        ),
      ),
    );
  }

  void _openReader(Book book) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ReaderScreen(book: book)),
    );
  }

  Future<void> _openAutoMetadata(Book book) async {
    final updated = await showDialog<Book>(
      context: context,
      builder: (_) => MetadataSearchDialog(book: book),
    );
    if (updated != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Metadata "${updated.title}" diperbarui')),
      );
    }
  }

  Future<void> _openMetadataEditor(Book book) async {
    await showDialog<Book>(
      context: context,
      builder: (_) => MetadataEditorDialog(book: book),
    );
  }

  Future<void> _openCoverSearch(Book book) async {
    await showDialog<CoverImagePickResult>(
      context: context,
      barrierDismissible: true,
      builder: (_) => CoverImageSearchDialog(book: book),
    );
  }

  Future<void> _confirmDelete(Book book) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus dari Pustaka?'),
        content: Text(
          '"${book.title}" akan dihapus dari daftar pustaka. File asli di penyimpanan Anda tetap aman dan tidak dihapus.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(libraryBooksProvider.notifier).deleteBook(book.id);
    }
  }

  void _showBookActions(Book book) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                book.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(book.author ?? book.format.label),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.menu_book_rounded),
              title: const Text('Baca Sekarang'),
              onTap: () {
                Navigator.pop(ctx);
                _openReader(book);
              },
            ),
            ListTile(
              leading: const Icon(Icons.cloud_download_outlined),
              title: const Text('Download Metadata'),
              onTap: () {
                Navigator.pop(ctx);
                _openAutoMetadata(book);
              },
            ),
            ListTile(
              leading: const Icon(Icons.image_search_rounded),
              title: const Text('Cari Sampul Online'),
              subtitle: const Text('Cari & pasang cover buku via pencarian gambar web'),
              onTap: () {
                Navigator.pop(ctx);
                _openCoverSearch(book);
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit Metadata & Custom Cover'),
              onTap: () {
                Navigator.pop(ctx);
                _openMetadataEditor(book);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
              title: const Text('Hapus dari Pustaka'),
              onTap: () {
                Navigator.pop(ctx);
                _confirmDelete(book);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openSettingsDialog() async {
    final repo = ref.read(bookRepositoryProvider);
    final folders = await repo.getScanFolders();
    final currentCvKey = await repo.getSetting('comicvine_api_key') ?? '';
    final currentGbKey = await repo.getSetting('google_books_api_key') ?? '';
    final autoMetaSetting =
        await repo.getSetting('auto_download_metadata') ?? 'true';
    bool autoMetaEnabled = autoMetaSetting == 'true';

    final addExternalSetting =
        await repo.getSetting('add_external_to_library') ?? 'false';
    bool addExternalEnabled = addExternalSetting == 'true';

    final rememberExternalSetting =
        await repo.getSetting('remember_external_progress') ?? 'true';
    bool rememberExternalEnabled = rememberExternalSetting != 'false';

    final cvCtrl = TextEditingController(text: currentCvKey);
    final gbCtrl = TextEditingController(text: currentGbKey);

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final onSurface = Theme.of(ctx).colorScheme.onSurface;
          return AlertDialog(
            title: const Text('Pengaturan Aplikasi & Pustaka'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Tema Aplikasi',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Consumer(
                      builder: (context, innerRef, _) {
                        final currentTheme = innerRef.watch(
                          libraryFilterProvider.select((s) => s.appThemeMode),
                        );
                        return SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<AppThemeMode>(
                            segments: const [
                              ButtonSegment(
                                value: AppThemeMode.dark,
                                icon: Icon(Icons.dark_mode_outlined, size: 17),
                                label: Text('Gelap'),
                              ),
                              ButtonSegment(
                                value: AppThemeMode.light,
                                icon: Icon(Icons.light_mode_outlined, size: 17),
                                label: Text('Terang'),
                              ),
                            ],
                            selected: {currentTheme},
                            onSelectionChanged: (set) {
                              innerRef
                                  .read(libraryFilterProvider.notifier)
                                  .setAppThemeMode(set.first);
                            },
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Unduh metadata otomatis saat impor',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                      subtitle: const Text(
                        'Menerapkan metadata dengan kecocokan pasti (unambiguous) di latar belakang',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      value: autoMetaEnabled,
                      onChanged: (val) {
                        setDialogState(() => autoMetaEnabled = val);
                      },
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Tambahkan file eksternal ke pustaka',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                      subtitle: const Text(
                        'File yang dibuka via "Open With" otomatis didaftarkan ke pustaka',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      value: addExternalEnabled,
                      onChanged: (val) {
                        setDialogState(() => addExternalEnabled = val);
                      },
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Ingat posisi baca file eksternal',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                      subtitle: const Text(
                        'Menyimpan bookmark & posisi halaman file eksternal tanpa masuk ke pustaka',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      value: rememberExternalEnabled,
                      onChanged: (val) {
                        setDialogState(() => rememberExternalEnabled = val);
                      },
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Google Books API Key (Opsional - hindari limit kuota 429)',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: gbCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Tempel Google Books API Key...',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'ComicVine API Key (Opsional untuk komik Barat)',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: cvCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Tempel ComicVine API Key...',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Folder Terindeks',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    if (folders.isEmpty)
                      Text(
                        'Belum ada folder terdaftar.',
                        style: TextStyle(
                          color: onSurface.withValues(alpha: 0.6),
                          fontSize: 12.5,
                        ),
                      )
                    else
                      ...folders.map(
                        (f) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.folder_outlined, size: 18),
                          title: Text(f, style: const TextStyle(fontSize: 12.5)),
                          trailing: IconButton(
                            icon: const Icon(Icons.close, size: 16),
                            onPressed: () async {
                              await repo.removeScanFolder(f);
                              folders.remove(f);
                              setDialogState(() {});
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Tutup'),
              ),
              FilledButton(
                onPressed: () async {
                  await repo.setSetting(
                      'google_books_api_key', gbCtrl.text.trim());
                  await repo.setSetting('comicvine_api_key', cvCtrl.text.trim());
                  await repo.setSetting(
                      'auto_download_metadata', autoMetaEnabled ? 'true' : 'false');
                  await repo.setSetting('add_external_to_library',
                      addExternalEnabled ? 'true' : 'false');
                  await repo.setSetting('remember_external_progress',
                      rememberExternalEnabled ? 'true' : 'false');
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Simpan'),
              ),
            ],
          );
        },
      ),
    );
    cvCtrl.dispose();
    gbCtrl.dispose();
  }

  void _handleLibraryAction(String action) async {
    switch (action) {
      case 'scan':
        _pickAndScanFolder();
      case 'file':
        _pickAndImportFile();
      case 'rescan':
        final repo = ref.read(bookRepositoryProvider);
        final result =
            await ref.read(libraryBooksProvider.notifier).rescanAllFolders();
        if (result.added > 0) {
          final autoMeta =
              await repo.getSetting('auto_download_metadata') ?? 'true';
          if (autoMeta == 'true') {
            _autoDownloadMissingMetadata();
          }
        }
      case 'auto_meta':
        _autoDownloadMissingMetadata();
      case 'settings':
        _openSettingsDialog();
    }
  }

  void _showFilterModal(BuildContext context, List<String> genres) {
    showDialog<void>(
      context: context,
      builder: (_) => _LibraryFilterDialog(genres: genres),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(libraryFilterProvider);
    final filterNotifier = ref.read(libraryFilterProvider.notifier);
    final booksAsync = ref.watch(libraryBooksProvider);
    final books = ref.watch(filteredBooksProvider);
    final genres = ref.watch(availableGenresProvider);
    final shelves = ref.watch(availableShelvesProvider);
    final bookShelves = ref.watch(bookShelvesProvider);
    final width = MediaQuery.sizeOf(context).width;
    final headerPalette = _HeaderPalette.forLibrary(
      filter.viewMode,
      filter.shelfStyle,
      filter.appThemeMode,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: headerPalette.isLight
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: filter.viewMode == LibraryViewMode.bookshelf &&
                headerPalette.isLight
            ? headerPalette.background
            : null,
        body: Column(
          children: [
            _MinimalLibraryHeader(
              palette: headerPalette,
              width: width,
              searchController: _searchCtrl,
              filter: filter,
              hasGenres: genres.isNotEmpty,
              onSearchChanged: filterNotifier.setSearchQuery,
              onClearSearch: () {
                _searchCtrl.clear();
                filterNotifier.setSearchQuery('');
              },
              onOpenFilterModal: () => _showFilterModal(context, genres),
              onClearFilter: () {
                filterNotifier.setFormatFilter(null);
                filterNotifier.setGenreFilter(null);
              },
              onSelectViewMode: filterNotifier.setViewMode,
              onSelectAppTheme: filterNotifier.setAppThemeMode,
              onSelectShelfStyle: filterNotifier.setShelfStyle,
              onSelectAction: _handleLibraryAction,
            ),

            if (shelves.length > 1)
              _ShelfTabBar(
                palette: headerPalette,
                shelves: shelves,
                bookShelves: bookShelves,
                selectedShelf: filter.shelfFilter,
                totalCount: booksAsync.value?.length ?? 0,
                onSelectShelf: filterNotifier.setShelfFilter,
              ),

            if (_scanning)
              MaterialBanner(
                content: Text(_scanStatus),
                leading: const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                actions: const [SizedBox.shrink()],
              ),

            Expanded(
              child: booksAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text('Terjadi kesalahan: $err')),
              data: (allBooks) {
                if (allBooks.isEmpty) {
                  return _EmptyLibraryView(
                    onScanFolder: _pickAndScanFolder,
                    onImportFile: _pickAndImportFile,
                  );
                }
                if (books.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.search_off_rounded,
                          size: 46,
                          color: headerPalette.muted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Tidak ada buku yang cocok dengan filter.',
                          style: TextStyle(color: headerPalette.foreground),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () {
                            _searchCtrl.clear();
                            filterNotifier.setSearchQuery('');
                            filterNotifier.setFormatFilter(null);
                            filterNotifier.setGenreFilter(null);
                            filterNotifier.setShelfFilter(null);
                          },
                          child: const Text('Reset Filter'),
                        ),
                      ],
                    ),
                  );
                }

                switch (filter.viewMode) {
                  case LibraryViewMode.bookshelf:
                    return BookshelfView(
                      books: books,
                      shelfStyle: filter.shelfStyle,
                      bookShelves: bookShelves,
                      shelfOrder: shelves,
                      showSectionHeaders:
                          filter.shelfFilter == null && shelves.length > 1,
                      onOpenBook: _openReader,
                      onOpenActions: _showBookActions,
                    );
                  case LibraryViewMode.grid:
                    return GridPosterView(
                      books: books,
                      scale: filter.gridScale,
                      onScaleChanged: filterNotifier.setGridScale,
                      onOpenBook: _openReader,
                      onOpenActions: _showBookActions,
                    );
                  case LibraryViewMode.masterDetail:
                    return MasterDetailView(
                      books: books,
                      selectedBookId: filter.selectedBookId,
                      onSelectBook: (b) => filterNotifier.selectBook(b.id),
                      onOpenBook: _openReader,
                      onEditMetadata: _openMetadataEditor,
                      onAutoMetadata: _openAutoMetadata,
                      onSearchCover: _openCoverSearch,
                      onDeleteBook: _confirmDelete,
                    );
                }
              },
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _ShelfTabBar extends StatelessWidget {
  const _ShelfTabBar({
    required this.palette,
    required this.shelves,
    required this.bookShelves,
    required this.selectedShelf,
    required this.totalCount,
    required this.onSelectShelf,
  });

  final _HeaderPalette palette;
  final List<String> shelves;
  final Map<String, String> bookShelves;
  final String? selectedShelf;
  final int totalCount;
  final ValueChanged<String?> onSelectShelf;

  @override
  Widget build(BuildContext context) {
    final counts = <String, int>{};
    for (final shelf in bookShelves.values) {
      counts[shelf] = (counts[shelf] ?? 0) + 1;
    }

    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: palette.background,
        border: Border(bottom: BorderSide(color: palette.borderBottom)),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        itemCount: shelves.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final isAll = index == 0;
          final shelf = isAll ? null : shelves[index - 1];
          final label = isAll ? 'Semua' : shelf!;
          final count = isAll ? totalCount : (counts[shelf] ?? 0);
          final selected = selectedShelf == shelf;

          return Material(
            color: selected ? palette.accent : palette.pillFill,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => onSelectShelf(selected && !isAll ? null : shelf),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!isAll) ...[
                      Icon(
                        Icons.shelves,
                        size: 14,
                        color: selected ? Colors.white : palette.muted,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? Colors.white : palette.foreground,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: selected
                            ? Colors.white.withValues(alpha: 0.85)
                            : palette.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _HeaderPalette {
  const _HeaderPalette({
    required this.isLight,
    required this.background,
    required this.borderBottom,
    required this.foreground,
    required this.muted,
    required this.pillFill,
    required this.activeCard,
    required this.accent,
  });

  final bool isLight;
  final Color background;
  final Color borderBottom;
  final Color foreground;
  final Color muted;
  final Color pillFill;
  final Color activeCard;
  final Color accent;

  static _HeaderPalette forLibrary(
    LibraryViewMode viewMode,
    ShelfStyle shelfStyle,
    AppThemeMode appThemeMode,
  ) {
    if (appThemeMode == AppThemeMode.light) {
      if (viewMode == LibraryViewMode.bookshelf) {
        if (shelfStyle == ShelfStyle.modernMinimal) {
          return const _HeaderPalette(
            isLight: true,
            background: Color(0xFFF6F1E7),
            borderBottom: Color(0xFFE0D5C1),
            foreground: Color(0xFF282018),
            muted: Color(0xFF706354),
            pillFill: Color(0x0E282018),
            activeCard: Color(0xFFFFFFFF),
            accent: Color(0xFFB36F28),
          );
        }
        if (shelfStyle == ShelfStyle.slateLight) {
          return const _HeaderPalette(
            isLight: true,
            background: Color(0xFFF2F5F9),
            borderBottom: Color(0xFFD5DDE9),
            foreground: Color(0xFF1B2331),
            muted: Color(0xFF5D6A7E),
            pillFill: Color(0x0D1B2331),
            activeCard: Color(0xFFFFFFFF),
            accent: Color(0xFF3366CC),
          );
        }
      }
      return const _HeaderPalette(
        isLight: true,
        background: Color(0xFFFFFFFF),
        borderBottom: Color(0xFFE2E6EE),
        foreground: Color(0xFF1A1D24),
        muted: Color(0xFF5D6472),
        pillFill: Color(0x0C1A1D24),
        activeCard: Color(0xFFF0F2F6),
        accent: Color(0xFFB67122),
      );
    }
    return const _HeaderPalette(
      isLight: false,
      background: Color(0xFF16181D),
      borderBottom: Color(0x14FFFFFF),
      foreground: Color(0xFFECEEF2),
      muted: Color(0xFF9198A6),
      pillFill: Color(0x11FFFFFF),
      activeCard: Color(0xFF272A34),
      accent: Color(0xFFD99B52),
    );
  }
}

class _MinimalLibraryHeader extends StatelessWidget {
  const _MinimalLibraryHeader({
    required this.palette,
    required this.width,
    required this.searchController,
    required this.filter,
    required this.hasGenres,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onOpenFilterModal,
    required this.onClearFilter,
    required this.onSelectViewMode,
    required this.onSelectAppTheme,
    required this.onSelectShelfStyle,
    required this.onSelectAction,
  });

  final _HeaderPalette palette;
  final double width;
  final TextEditingController searchController;
  final LibraryFilterState filter;
  final bool hasGenres;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onOpenFilterModal;
  final VoidCallback onClearFilter;
  final ValueChanged<LibraryViewMode> onSelectViewMode;
  final ValueChanged<AppThemeMode> onSelectAppTheme;
  final ValueChanged<ShelfStyle> onSelectShelfStyle;
  final ValueChanged<String> onSelectAction;

  @override
  Widget build(BuildContext context) {
    final isWide = width >= 760;
    final compactFilterLabel = width < 520;

    final titleText = Text(
      'NiteBooks',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: palette.foreground,
        fontSize: 16.5,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
    );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: palette.background,
        border: Border(bottom: BorderSide(color: palette.borderBottom)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          bottom: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: isWide ? 58 : 52,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: isWide ? 18 : 14),
                  child: Row(
                    children: [
                      Icon(
                        Icons.auto_stories_rounded,
                        size: 19,
                        color: palette.accent,
                      ),
                      const SizedBox(width: 8),
                      if (isWide) ...[
                        titleText,
                        const SizedBox(width: 20),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 300),
                              child: _SearchPill(
                                palette: palette,
                                controller: searchController,
                                hasQuery: filter.searchQuery.isNotEmpty,
                                onChanged: onSearchChanged,
                                onClear: onClearSearch,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                      ] else ...[
                        Expanded(child: titleText),
                        const SizedBox(width: 8),
                      ],
                      _FilterPillButton(
                        palette: palette,
                        filter: filter,
                        hasGenres: hasGenres,
                        compactLabel: compactFilterLabel,
                        onTap: onOpenFilterModal,
                        onClear: onClearFilter,
                      ),
                      const SizedBox(width: 8),
                      _MinimalViewModeSwitcher(
                        palette: palette,
                        selected: filter.viewMode,
                        onSelected: onSelectViewMode,
                      ),
                      const SizedBox(width: 6),
                      _ThemeMenuButton(
                        palette: palette,
                        currentAppTheme: filter.appThemeMode,
                        currentStyle: filter.shelfStyle,
                        showShelfStyles:
                            filter.viewMode == LibraryViewMode.bookshelf,
                        onSelectAppTheme: onSelectAppTheme,
                        onSelectStyle: onSelectShelfStyle,
                      ),
                      const SizedBox(width: 6),
                      _ActionsMenuButton(
                        palette: palette,
                        onSelected: onSelectAction,
                      ),
                    ],
                  ),
                ),
              ),
              if (!isWide)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                  child: _SearchPill(
                    palette: palette,
                    controller: searchController,
                    hasQuery: filter.searchQuery.isNotEmpty,
                    onChanged: onSearchChanged,
                    onClear: onClearSearch,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchPill extends StatelessWidget {
  const _SearchPill({
    required this.palette,
    required this.controller,
    required this.hasQuery,
    required this.onChanged,
    required this.onClear,
  });

  final _HeaderPalette palette;
  final TextEditingController controller;
  final bool hasQuery;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        style: TextStyle(fontSize: 13.5, color: palette.foreground),
        cursorColor: palette.accent,
        decoration: InputDecoration(
          hintText: 'Cari judul atau penulis...',
          hintStyle: TextStyle(fontSize: 13, color: palette.muted),
          prefixIcon: Icon(
            Icons.search_rounded,
            size: 17,
            color: palette.muted,
          ),
          suffixIcon: hasQuery
              ? IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: palette.muted,
                  ),
                  onPressed: onClear,
                )
              : null,
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          filled: true,
          fillColor: palette.pillFill,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide(
              color: palette.accent.withValues(alpha: 0.45),
              width: 1,
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterPillButton extends StatelessWidget {
  const _FilterPillButton({
    required this.palette,
    required this.filter,
    required this.hasGenres,
    required this.compactLabel,
    required this.onTap,
    required this.onClear,
  });

  final _HeaderPalette palette;
  final LibraryFilterState filter;
  final bool hasGenres;
  final bool compactLabel;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final parts = <String>[
      if (filter.formatFilter != null) filter.formatFilter!.label,
      if (filter.genreFilter != null) filter.genreFilter!,
    ];
    final hasActiveFilter = parts.isNotEmpty;
    final hasCustomSort = filter.sortField != SortField.lastRead;

    final pillBg = hasActiveFilter
        ? palette.accent.withValues(alpha: palette.isLight ? 0.14 : 0.22)
        : palette.pillFill;
    final pillFg = hasActiveFilter ? palette.accent : palette.foreground;

    return Tooltip(
      message: hasGenres ? 'Filter & Urutkan' : 'Filter Format & Urutkan',
      child: Material(
        color: pillBg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          key: const Key('header_filter_button'),
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            height: 34,
            padding: EdgeInsets.symmetric(
              horizontal: compactLabel && !hasActiveFilter ? 9 : 11,
            ),
            decoration: hasActiveFilter
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: palette.accent.withValues(alpha: 0.38),
                    ),
                  )
                : null,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(Icons.tune_rounded, size: 16, color: pillFg),
                    if (!hasActiveFilter && hasCustomSort)
                      Positioned(
                        right: -2,
                        top: -2,
                        child: Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: palette.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
                if (hasActiveFilter) ...[
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: Text(
                      parts.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: pillFg,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onClear,
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(Icons.close_rounded, size: 14, color: pillFg),
                    ),
                  ),
                ] else if (!compactLabel) ...[
                  const SizedBox(width: 6),
                  Text(
                    'Filter',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: pillFg,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MinimalViewModeSwitcher extends StatelessWidget {
  const _MinimalViewModeSwitcher({
    required this.palette,
    required this.selected,
    required this.onSelected,
  });

  final _HeaderPalette palette;
  final LibraryViewMode selected;
  final ValueChanged<LibraryViewMode> onSelected;

  static const _items = [
    (LibraryViewMode.bookshelf, Icons.shelves, 'Rak Buku'),
    (LibraryViewMode.grid, Icons.grid_view_rounded, 'Grid Poster'),
    (LibraryViewMode.masterDetail, Icons.view_sidebar_outlined, 'Split Detail'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 34,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: palette.pillFill,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: _items.map((item) {
          final isSelected = item.$1 == selected;
          return Tooltip(
            message: item.$3,
            child: InkWell(
              borderRadius: BorderRadius.circular(7),
              onTap: () => onSelected(item.$1),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 32,
                height: 28,
                decoration: BoxDecoration(
                  color: isSelected ? palette.activeCard : Colors.transparent,
                  borderRadius: BorderRadius.circular(7),
                  boxShadow: isSelected && palette.isLight
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
                child: Icon(
                  item.$2,
                  size: 16,
                  color: isSelected ? palette.accent : palette.muted,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _ThemeMenuButton extends StatelessWidget {
  const _ThemeMenuButton({
    required this.palette,
    required this.currentAppTheme,
    required this.currentStyle,
    required this.showShelfStyles,
    required this.onSelectAppTheme,
    required this.onSelectStyle,
  });

  final _HeaderPalette palette;
  final AppThemeMode currentAppTheme;
  final ShelfStyle currentStyle;
  final bool showShelfStyles;
  final ValueChanged<AppThemeMode> onSelectAppTheme;
  final ValueChanged<ShelfStyle> onSelectStyle;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<Object>(
      key: const Key('header_theme_button'),
      tooltip: 'Tema & Tampilan',
      onSelected: (value) {
        if (value is AppThemeMode) {
          onSelectAppTheme(value);
        } else if (value is ShelfStyle) {
          onSelectStyle(value);
        }
      },
      itemBuilder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        final mutedColor = scheme.onSurface.withValues(alpha: 0.56);
        return [
          PopupMenuItem<Object>(
            enabled: false,
            height: 28,
            child: Text(
              'TEMA APLIKASI',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.9,
                color: mutedColor,
              ),
            ),
          ),
          ...AppThemeMode.values.map((mode) {
            final active = mode == currentAppTheme;
            return PopupMenuItem<Object>(
              value: mode,
              child: Row(
                children: [
                  Icon(
                    mode == AppThemeMode.dark
                        ? Icons.dark_mode_outlined
                        : Icons.light_mode_outlined,
                    size: 16,
                    color: active ? scheme.primary : mutedColor,
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text('Mode ${mode.label}')),
                  if (active)
                    Icon(Icons.check_rounded, size: 16, color: scheme.primary),
                ],
              ),
            );
          }),
          if (showShelfStyles) ...[
            const PopupMenuDivider(),
            PopupMenuItem<Object>(
              enabled: false,
              height: 28,
              child: Text(
                'TEMA RAK BUKU',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.9,
                  color: mutedColor,
                ),
              ),
            ),
            ...ShelfStyle.values.map((s) {
              final active = s == currentStyle;
              return PopupMenuItem<Object>(
                value: s,
                child: Row(
                  children: [
                    Icon(
                      active ? Icons.check_rounded : Icons.circle_outlined,
                      size: 16,
                      color: active ? scheme.primary : mutedColor,
                    ),
                    const SizedBox(width: 10),
                    Text(s.label),
                  ],
                ),
              );
            }),
          ],
        ];
      },
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: palette.pillFill,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          Icons.palette_outlined,
          size: 17,
          color: palette.foreground,
        ),
      ),
    );
  }
}

class _ActionsMenuButton extends StatelessWidget {
  const _ActionsMenuButton({
    required this.palette,
    required this.onSelected,
  });

  final _HeaderPalette palette;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Aksi Pustaka',
      onSelected: onSelected,
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: 'scan',
          child: Row(
            children: [
              Icon(Icons.create_new_folder_outlined, size: 20),
              SizedBox(width: 12),
              Expanded(child: Text('Scan Folder Buku')),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'file',
          child: Row(
            children: [
              Icon(Icons.note_add_outlined, size: 20),
              SizedBox(width: 12),
              Expanded(child: Text('Tambah File Tunggal')),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'rescan',
          child: Row(
            children: [
              Icon(Icons.refresh, size: 20),
              SizedBox(width: 12),
              Expanded(child: Text('Scan Ulang Folder Terdaftar')),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'auto_meta',
          child: Row(
            children: [
              Icon(Icons.auto_awesome, size: 20),
              SizedBox(width: 12),
              Expanded(child: Text('Auto-Download Metadata')),
            ],
          ),
        ),
        PopupMenuDivider(),
        PopupMenuItem(
          value: 'settings',
          child: Row(
            children: [
              Icon(Icons.settings_outlined, size: 20),
              SizedBox(width: 12),
              Expanded(child: Text('Pengaturan & Tema')),
            ],
          ),
        ),
      ],
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: palette.pillFill,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          Icons.add_rounded,
          size: 19,
          color: palette.foreground,
        ),
      ),
    );
  }
}

class _LibraryFilterDialog extends ConsumerWidget {
  const _LibraryFilterDialog({required this.genres});

  final List<String> genres;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(libraryFilterProvider);
    final notifier = ref.read(libraryFilterProvider.notifier);
    final accent = Theme.of(context).colorScheme.primary;
    final hasAnyResettable = filter.formatFilter != null ||
        filter.genreFilter != null ||
        filter.sortField != SortField.lastRead;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Filter & Urutkan',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (hasAnyResettable)
                    TextButton(
                      onPressed: () {
                        notifier.setFormatFilter(null);
                        notifier.setGenreFilter(null);
                        notifier.setSortField(SortField.lastRead);
                      },
                      child: const Text('Reset'),
                    ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const _DialogSectionLabel('URUTKAN'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: SortField.values.map((s) {
                  return _MinimalOptionPill(
                    label: s.label,
                    selected: filter.sortField == s,
                    accent: accent,
                    onTap: () => notifier.setSortField(s),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              const _DialogSectionLabel('FORMAT'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _MinimalOptionPill(
                    label: 'Semua',
                    selected: filter.formatFilter == null,
                    accent: accent,
                    onTap: () => notifier.setFormatFilter(null),
                  ),
                  ...BookFormat.values.map((fmt) {
                    final active = filter.formatFilter == fmt;
                    return _MinimalOptionPill(
                      label: fmt.label,
                      selected: active,
                      accent: accent,
                      onTap: () =>
                          notifier.setFormatFilter(active ? null : fmt),
                    );
                  }),
                ],
              ),
              if (genres.isNotEmpty) ...[
                const SizedBox(height: 16),
                const _DialogSectionLabel('GENRE'),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 210),
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _MinimalOptionPill(
                          label: 'Semua',
                          selected: filter.genreFilter == null,
                          accent: accent,
                          onTap: () => notifier.setGenreFilter(null),
                        ),
                        ...genres.map((genre) {
                          final active = filter.genreFilter == genre;
                          return _MinimalOptionPill(
                            label: genre,
                            selected: active,
                            accent: accent,
                            onTap: () => notifier.setGenreFilter(
                              active ? null : genre,
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DialogSectionLabel extends StatelessWidget {
  const _DialogSectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.9,
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.56),
      ),
    );
  }
}

class _MinimalOptionPill extends StatelessWidget {
  const _MinimalOptionPill({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Material(
      color: selected
          ? accent.withValues(alpha: 0.18)
          : onSurface.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: selected
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: accent.withValues(alpha: 0.55)),
                )
              : null,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? accent : onSurface.withValues(alpha: 0.86),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyLibraryView extends StatelessWidget {
  const _EmptyLibraryView({
    required this.onScanFolder,
    required this.onImportFile,
  });

  final VoidCallback onScanFolder;
  final VoidCallback onImportFile;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Card(
          margin: const EdgeInsets.all(24),
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.shelves,
                  size: 60,
                  color: scheme.primary,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Pustaka Tablet Masih Kosong',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                Text(
                  'Pindai folder buku atau komik Anda (EPUB, PDF, CBZ, CBR) langsung di tempat tanpa menduplikasi file.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: scheme.onSurface.withValues(alpha: 0.72),
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 24),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: onScanFolder,
                      icon: const Icon(Icons.folder_open),
                      label: const Text('Scan Folder Buku'),
                    ),
                    OutlinedButton.icon(
                      onPressed: onImportFile,
                      icon: const Icon(Icons.note_add_outlined),
                      label: const Text('Tambah File'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
