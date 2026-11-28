import 'dart:convert';
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../models/book.dart';
import 'database_helper.dart';

class BookRepository {
  BookRepository(this._dbHelper, {this.coversDirOverride});

  final DatabaseHelper _dbHelper;
  final String? coversDirOverride;
  static const _uuid = Uuid();
  static int _coverSeq = 0;

  Future<String> getCoversDirectory() async {
    if (coversDirOverride != null) {
      final dir = Directory(coversDirOverride!);
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir.path;
    }
    final appDir = await getApplicationSupportDirectory();
    final coversDir = Directory(p.join(appDir.path, 'covers'));
    if (!await coversDir.exists()) {
      await coversDir.create(recursive: true);
    }
    return coversDir.path;
  }

  /// Writes cover bytes to a unique versioned path so Flutter's ImageCache
  /// never keeps rendering stale pixels from an overwritten file path.
  Future<String> saveCoverBytes(String bookId, List<int> bytes,
      {String ext = 'jpg'}) async {
    final dirPath = await getCoversDirectory();
    final cleanExt = ext.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase();
    final finalExt = cleanExt.isEmpty ? 'jpg' : cleanExt;
    final stamp = '${DateTime.now().microsecondsSinceEpoch}_${_coverSeq++}';
    final file = File(p.join(dirPath, '${bookId}_$stamp.$finalExt'));
    await file.writeAsBytes(bytes, flush: true);

    await _cleanupOldCovers(Directory(dirPath), bookId, keepPath: file.path);
    return file.path;
  }

  Future<void> _cleanupOldCovers(
    Directory dir,
    String bookId, {
    String? keepPath,
  }) async {
    if (!await dir.exists()) return;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File || entity.path == keepPath) continue;
      final name = p.basename(entity.path);
      if (!name.startsWith('$bookId.') && !name.startsWith('${bookId}_')) {
        continue;
      }
      try {
        await FileImage(entity).evict();
      } catch (_) {}
      try {
        await entity.delete();
      } catch (_) {}
    }
  }

  Future<List<Book>> getAllBooks() async {
    final db = await _dbHelper.database;
    final rows = await db.query('books', orderBy: 'created_at DESC');
    return rows.map(Book.fromMap).toList();
  }

  Future<Book?> getBookById(String id) async {
    final db = await _dbHelper.database;
    final rows = await db.query('books', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return Book.fromMap(rows.first);
  }

  Future<Book?> getBookByPath(String filePath) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'books',
      where: 'file_path = ?',
      whereArgs: [filePath],
    );
    if (rows.isEmpty) return null;
    return Book.fromMap(rows.first);
  }

  Future<void> upsertBook(Book book) async {
    final db = await _dbHelper.database;
    // Avoid ConflictAlgorithm.replace because it fires ON DELETE CASCADE on bookmarks table
    final count = await db.update(
      'books',
      book.toMap(),
      where: 'id = ?',
      whereArgs: [book.id],
    );
    if (count == 0) {
      await db.insert(
        'books',
        book.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<void> deleteBook(String id) async {
    final book = await getBookById(id);
    final db = await _dbHelper.database;
    await db.delete('books', where: 'id = ?', whereArgs: [id]);
    // F-06: only delete cover file if it is inside the known covers directory
    if (book?.coverImagePath != null) {
      final coverFile = File(book!.coverImagePath!);
      try {
        final coversDir = await getCoversDirectory();
        final canonical = coverFile.absolute.path;
        final coversCanonical = Directory(coversDir).absolute.path;
        if (canonical.startsWith('$coversCanonical${Platform.pathSeparator}') ||
            canonical.startsWith('$coversCanonical/')) {
          if (await coverFile.exists()) await coverFile.delete();
        }
      } catch (_) {}
    }
  }

  Future<void> updateReadingProgress(
    String bookId,
    int currentPage, {
    int? pageCount,
  }) async {
    final db = await _dbHelper.database;
    final values = <String, Object?>{
      'current_page': currentPage,
      'last_read_at': DateTime.now().toIso8601String(),
    };
    if (pageCount != null && pageCount > 0) {
      values['page_count'] = pageCount;
    }
    await db.update('books', values, where: 'id = ?', whereArgs: [bookId]);
  }

  /// Applies downloaded metadata onto [existing] while honoring locked fields
  /// and preserving custom covers unless unlocked.
  Book mergeCandidate(
    Book existing,
    MetadataCandidate candidate, {
    String? downloadedCoverPath,
  }) {
    final lockCover = existing.isLocked('cover') || existing.isCustomCover;
    return existing.copyWith(
      title: existing.isLocked('title') || candidate.title.trim().isEmpty
          ? existing.title
          : candidate.title.trim(),
      author: existing.isLocked('author')
          ? existing.author
          : (candidate.author ?? existing.author),
      publisher: existing.isLocked('publisher')
          ? existing.publisher
          : (candidate.publisher ?? existing.publisher),
      releaseYear: existing.isLocked('releaseYear')
          ? existing.releaseYear
          : (candidate.releaseYear ?? existing.releaseYear),
      synopsis: existing.isLocked('synopsis')
          ? existing.synopsis
          : (candidate.synopsis ?? existing.synopsis),
      genres: existing.isLocked('genres')
          ? existing.genres
          : (candidate.genres.isNotEmpty ? candidate.genres : existing.genres),
      isbn: existing.isLocked('isbn')
          ? existing.isbn
          : (candidate.isbn ?? existing.isbn),
      pageCount: existing.pageCount > 0
          ? existing.pageCount
          : (candidate.pageCount ?? existing.pageCount),
      coverImagePath:
          lockCover ? existing.coverImagePath : (downloadedCoverPath ?? existing.coverImagePath),
      isCustomCover: lockCover ? existing.isCustomCover : false,
    );
  }

  Book mergeCandidateWithSelection(
    Book existing,
    MetadataCandidate candidate, {
    required Set<String> selectedFields,
    String? downloadedCoverPath,
    bool isCustomCover = false,
  }) {
    final lockCover = existing.isLocked('cover');
    final applyCover = selectedFields.contains('cover') && !lockCover && downloadedCoverPath != null;

    return existing.copyWith(
      title: selectedFields.contains('title') &&
              !existing.isLocked('title') &&
              candidate.title.trim().isNotEmpty
          ? candidate.title.trim()
          : existing.title,
      author: selectedFields.contains('author') && !existing.isLocked('author')
          ? (candidate.author ?? existing.author)
          : existing.author,
      publisher: selectedFields.contains('publisher') && !existing.isLocked('publisher')
          ? (candidate.publisher ?? existing.publisher)
          : existing.publisher,
      releaseYear: selectedFields.contains('releaseYear') && !existing.isLocked('releaseYear')
          ? (candidate.releaseYear ?? existing.releaseYear)
          : existing.releaseYear,
      synopsis: selectedFields.contains('synopsis') && !existing.isLocked('synopsis')
          ? (candidate.synopsis ?? existing.synopsis)
          : existing.synopsis,
      genres: selectedFields.contains('genres') && !existing.isLocked('genres')
          ? (candidate.genres.isNotEmpty ? candidate.genres : existing.genres)
          : existing.genres,
      isbn: selectedFields.contains('isbn') && !existing.isLocked('isbn')
          ? (candidate.isbn ?? existing.isbn)
          : existing.isbn,
      pageCount: selectedFields.contains('pageCount') &&
              candidate.pageCount != null &&
              candidate.pageCount! > 0
          ? candidate.pageCount!
          : existing.pageCount,
      coverImagePath:
          applyCover ? downloadedCoverPath : existing.coverImagePath,
      isCustomCover: applyCover ? isCustomCover : existing.isCustomCover,
    );
  }

  // Bookmarks
  Future<List<Bookmark>> getBookmarks(String bookId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'bookmarks',
      where: 'book_id = ?',
      whereArgs: [bookId],
      orderBy: 'page_number ASC',
    );
    return rows.map(Bookmark.fromMap).toList();
  }

  Future<Bookmark> toggleBookmark(String bookId, int pageNumber, {String? note}) async {
    final db = await _dbHelper.database;
    final existing = await db.query(
      'bookmarks',
      where: 'book_id = ? AND page_number = ?',
      whereArgs: [bookId, pageNumber],
    );
    if (existing.isNotEmpty) {
      final bookmark = Bookmark.fromMap(existing.first);
      await db.delete('bookmarks', where: 'id = ?', whereArgs: [bookmark.id]);
      return bookmark;
    }
    final created = Bookmark(
      id: _uuid.v4(),
      bookId: bookId,
      pageNumber: pageNumber,
      note: note,
      createdAt: DateTime.now(),
    );
    await db.insert('bookmarks', created.toMap());
    return created;
  }

  Future<void> deleteBookmark(String bookmarkId) async {
    final db = await _dbHelper.database;
    await db.delete('bookmarks', where: 'id = ?', whereArgs: [bookmarkId]);
  }

  Future<void> updateBookmarkNote(String bookmarkId, String note) async {
    final db = await _dbHelper.database;
    await db.update(
      'bookmarks',
      {'note': note},
      where: 'id = ?',
      whereArgs: [bookmarkId],
    );
  }

  // External Standalone File Progress & Bookmarks (persisted in settings table)
  // F-04: use deterministic base64url encoding of path instead of non-stable 32-bit hashCode
  static String _extKey(String prefix, String filePath) {
    final encoded = base64Url.encode(utf8.encode(filePath));
    // Settings keys are varchar; truncate to 200 chars to stay within sane DB limits
    final safe = encoded.length <= 200 ? encoded : encoded.substring(0, 200);
    return '${prefix}_$safe';
  }

  Future<int?> getExternalProgress(String filePath) async {
    final val = await getSetting(_extKey('ext_page', filePath));
    if (val == null) return null;
    return int.tryParse(val);
  }

  Future<void> saveExternalProgress(String filePath, int page) async {
    await setSetting(_extKey('ext_page', filePath), page.toString());
  }

  Future<List<Bookmark>> getExternalBookmarks(String filePath) async {
    final raw = await getSetting(_extKey('ext_bms', filePath));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((item) => Bookmark.fromMap(Map<String, dynamic>.from(item as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<Bookmark> toggleExternalBookmark(
    String filePath,
    int pageNumber, {
    String? note,
  }) async {
    final bookmarks = List<Bookmark>.from(await getExternalBookmarks(filePath));
    final index = bookmarks.indexWhere((b) => b.pageNumber == pageNumber);
    if (index >= 0) {
      final removed = bookmarks.removeAt(index);
      await _saveExternalBookmarks(filePath, bookmarks);
      return removed;
    }
    final created = Bookmark(
      id: _uuid.v4(),
      bookId: _extKey('ext_book', filePath),
      pageNumber: pageNumber,
      note: note,
      createdAt: DateTime.now(),
    );
    bookmarks.add(created);
    bookmarks.sort((a, b) => a.pageNumber.compareTo(b.pageNumber));
    await _saveExternalBookmarks(filePath, bookmarks);
    return created;
  }

  Future<void> updateExternalBookmarkNote(
    String filePath,
    String bookmarkId,
    String note,
  ) async {
    final bookmarks = List<Bookmark>.from(await getExternalBookmarks(filePath));
    final index = bookmarks.indexWhere((b) => b.id == bookmarkId);
    if (index >= 0) {
      final old = bookmarks[index];
      bookmarks[index] = Bookmark(
        id: old.id,
        bookId: old.bookId,
        pageNumber: old.pageNumber,
        note: note,
        createdAt: old.createdAt,
      );
      await _saveExternalBookmarks(filePath, bookmarks);
    }
  }

  Future<void> deleteExternalBookmark(String filePath, String bookmarkId) async {
    final bookmarks = List<Bookmark>.from(await getExternalBookmarks(filePath));
    bookmarks.removeWhere((b) => b.id == bookmarkId);
    await _saveExternalBookmarks(filePath, bookmarks);
  }

  Future<void> _saveExternalBookmarks(
    String filePath,
    List<Bookmark> bookmarks,
  ) async {
    final encoded = jsonEncode(bookmarks.map((b) => b.toMap()).toList());
    await setSetting(_extKey('ext_bms', filePath), encoded);
  }

  Future<void> promoteExternalBookmarksToBook(
    String filePath,
    String bookId,
  ) async {
    final externalBms = await getExternalBookmarks(filePath);
    if (externalBms.isEmpty) return;
    final db = await _dbHelper.database;
    for (final bm in externalBms) {
      final newBm = Bookmark(
        id: _uuid.v4(),
        bookId: bookId,
        pageNumber: bm.pageNumber,
        note: bm.note,
        createdAt: bm.createdAt,
      );
      await db.insert(
        'bookmarks',
        newBm.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    // Clean up migrated external settings to avoid stale keys
    await db.delete('settings', where: 'key = ?', whereArgs: [_extKey('ext_bms', filePath)]);
    await db.delete('settings', where: 'key = ?', whereArgs: [_extKey('ext_page', filePath)]);
  }

  // Custom Bookmark Image Collection
  Future<List<String>> getCustomBookmarkCollection() async {
    final raw = await getSetting('custom_bookmark_images');
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => e.toString())
          .where((p) => File(p).existsSync())
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<String> addCustomBookmarkImage(String sourcePath) async {
    final String customDirPath;
    if (coversDirOverride != null) {
      customDirPath = p.join(p.dirname(coversDirOverride!), 'custom_bookmarks');
    } else {
      final appDir = await getApplicationSupportDirectory();
      customDirPath = p.join(appDir.path, 'custom_bookmarks');
    }
    final customDir = Directory(customDirPath);
    if (!await customDir.exists()) {
      await customDir.create(recursive: true);
    }
    final ext = p.extension(sourcePath);
    final fileName = 'bm_${DateTime.now().millisecondsSinceEpoch}$ext';
    final destPath = p.join(customDir.path, fileName);
    await File(sourcePath).copy(destPath);

    final current = List<String>.from(await getCustomBookmarkCollection());
    if (!current.contains(destPath)) {
      current.insert(0, destPath);
      await setSetting('custom_bookmark_images', jsonEncode(current));
    }
    return destPath;
  }

  Future<void> removeCustomBookmarkImage(String filePath) async {
    final current = List<String>.from(await getCustomBookmarkCollection());
    current.remove(filePath);
    await setSetting('custom_bookmark_images', jsonEncode(current));
    // F-07: only delete file if it is inside the known custom_bookmarks directory
    try {
      final String customDirPath;
      if (coversDirOverride != null) {
        customDirPath = p.join(p.dirname(coversDirOverride!), 'custom_bookmarks');
      } else {
        final appDir = await getApplicationSupportDirectory();
        customDirPath = p.join(appDir.path, 'custom_bookmarks');
      }
      final canonical = File(filePath).absolute.path;
      final customCanonical = Directory(customDirPath).absolute.path;
      if (canonical.startsWith('$customCanonical${Platform.pathSeparator}') ||
          canonical.startsWith('$customCanonical/')) {
        final f = File(filePath);
        if (await f.exists()) await f.delete();
      }
    } catch (_) {}
  }

  // Scan folders
  Future<List<String>> getScanFolders() async {
    final db = await _dbHelper.database;
    final rows = await db.query('scan_folders', orderBy: 'added_at ASC');
    return rows.map((r) => r['path'] as String).toList();
  }

  Future<void> addScanFolder(String folderPath) async {
    final db = await _dbHelper.database;
    await db.insert(
      'scan_folders',
      {'path': folderPath, 'added_at': DateTime.now().toIso8601String()},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> removeScanFolder(String folderPath) async {
    final db = await _dbHelper.database;
    await db.delete('scan_folders', where: 'path = ?', whereArgs: [folderPath]);
  }

  // Settings
  Future<String?> getSetting(String key) async {
    final db = await _dbHelper.database;
    final rows = await db.query('settings', where: 'key = ?', whereArgs: [key]);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
  }

  Future<Map<String, String>> getSettings(List<String> keys) async {
    if (keys.isEmpty) return const {};
    final db = await _dbHelper.database;
    final placeholders = List.filled(keys.length, '?').join(', ');
    final rows = await db.query(
      'settings',
      where: 'key IN ($placeholders)',
      whereArgs: keys,
    );
    return {
      for (final row in rows) row['key'] as String: row['value'] as String,
    };
  }

  Future<void> setSetting(String key, String value) async {
    final db = await _dbHelper.database;
    await db.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> setSettings(Map<String, String> values) async {
    if (values.isEmpty) return;
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final entry in values.entries) {
        batch.insert(
          'settings',
          {'key': entry.key, 'value': entry.value},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }
}

