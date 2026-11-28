import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../data/book_repository.dart';
import '../../models/book.dart';
import '../parsers/cbz_cbr_parser.dart';
import '../parsers/document_parser.dart';
import '../parsers/epub_parser.dart';
import '../parsers/pdf_parser.dart';
import 'filename_cleaner.dart';

class ScanResult {
  const ScanResult({
    required this.added,
    required this.updated,
    required this.skipped,
    this.errors = const [],
  });

  final int added;
  final int updated;
  final int skipped;
  final List<String> errors;
}

class LibraryScanner {
  LibraryScanner(this._repo);

  final BookRepository _repo;
  static const _uuid = Uuid();

  static bool isRestrictedPath(String path) {
    final normalized = p.normalize(path).replaceAll('\\', '/');
    final segments = normalized.split('/');
    for (var i = 0; i < segments.length; i++) {
      final seg = segments[i];
      if (seg.startsWith('.') && seg != '.' && seg != '..') {
        return true;
      }
      if (seg == 'Android' &&
          i + 1 < segments.length &&
          (segments[i + 1] == 'data' ||
              segments[i + 1] == 'obb' ||
              segments[i + 1] == 'media')) {
        return true;
      }
    }
    return false;
  }

  Future<ScanResult> scanFolder(
    String folderPath, {
    void Function(String currentFile, int processed)? onProgress,
  }) async {
    if (isRestrictedPath(folderPath)) {
      return const ScanResult(
        added: 0,
        updated: 0,
        skipped: 0,
        errors: ['Folder sistem Android atau folder tersembunyi tidak diizinkan untuk dipindai.'],
      );
    }
    final dir = Directory(folderPath);
    if (!await dir.exists()) {
      return const ScanResult(
        added: 0,
        updated: 0,
        skipped: 0,
        errors: ['Folder tidak ditemukan'],
      );
    }

    await _repo.addScanFolder(folderPath);

    int added = 0;
    int updated = 0;
    int skipped = 0;
    final errors = <String>[];
    int processed = 0;

    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      if (isRestrictedPath(entity.path)) continue;
      final name = p.basename(entity.path);
      if (name.startsWith('.')) continue;

      final format = BookFormat.fromExtension(p.extension(entity.path));
      if (format == null) continue;

      processed++;
      onProgress?.call(name, processed);

      try {
        final stat = await entity.stat();
        final existing = await _repo.getBookByPath(entity.path);

        if (existing != null && existing.fileSize == stat.size) {
          skipped++;
          continue;
        }

        final parsed = await _parseByFormat(entity.path, format);
        final String bookId;
    if (existing != null && !existing.id.startsWith('ext_')) {
      bookId = existing.id;
    } else {
      bookId = _uuid.v4();
    }

        String? coverPath = existing?.coverImagePath;
        final canUpdateCover = existing == null ||
            (!existing.isCustomCover && !existing.isLocked('cover'));

        if (canUpdateCover && parsed.coverBytes != null) {
          coverPath = await _repo.saveCoverBytes(
            bookId,
            parsed.coverBytes!,
            ext: parsed.coverExtension,
          );
        }

        final book = _mergeParsedBook(
          existing: existing,
          bookId: bookId,
          filePath: entity.path,
          format: format,
          fileSize: stat.size,
          parsed: parsed,
          coverPath: coverPath,
        );

        await _repo.upsertBook(book);
        if (existing == null) {
          added++;
        } else {
          updated++;
        }
      } catch (e) {
        errors.add('$name: $e');
      }
    }

    return ScanResult(
      added: added,
      updated: updated,
      skipped: skipped,
      errors: errors,
    );
  }

  Future<Book?> importFile(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) return null;
    final format = BookFormat.fromExtension(p.extension(filePath));
    if (format == null) return null;

    final stat = await file.stat();
    final existing = await _repo.getBookByPath(filePath);
    ParsedMetadata parsed;
    try {
      parsed = await _parseByFormat(filePath, format);
    } catch (_) {
      parsed = ParsedMetadata(
        title: FilenameCleaner.cleanTitle(p.basename(filePath)),
      );
    }
    final String bookId;
    if (existing != null && !existing.id.startsWith('ext_')) {
      bookId = existing.id;
    } else {
      bookId = _uuid.v4();
    }

    String? coverPath = existing?.coverImagePath;
    if ((existing == null || (!existing.isCustomCover && !existing.isLocked('cover'))) &&
        parsed.coverBytes != null) {
      coverPath = await _repo.saveCoverBytes(
        bookId,
        parsed.coverBytes!,
        ext: parsed.coverExtension,
      );
    }

    final book = _mergeParsedBook(
      existing: existing,
      bookId: bookId,
      filePath: filePath,
      format: format,
      fileSize: stat.size,
      parsed: parsed,
      coverPath: coverPath,
    );
    await _repo.upsertBook(book);
    return book;
  }

  Future<ParsedMetadata> _parseByFormat(String filePath, BookFormat format) {
    switch (format) {
      case BookFormat.epub:
        return EpubParser.extractMetadata(filePath);
      case BookFormat.pdf:
        return PdfParser.extractMetadata(filePath);
      case BookFormat.cbz:
        return ComicArchiveParser.extractCbzMetadata(filePath);
      case BookFormat.cbr:
        return ComicArchiveParser.extractCbrMetadata(filePath);
    }
  }

  Book _mergeParsedBook({
    Book? existing,
    required String bookId,
    required String filePath,
    required BookFormat format,
    required int fileSize,
    required ParsedMetadata parsed,
    String? coverPath,
  }) {
    if (existing == null) {
      return Book(
        id: bookId,
        filePath: filePath,
        format: format,
        fileSize: fileSize,
        title: parsed.title,
        author: parsed.author,
        publisher: parsed.publisher,
        releaseYear: parsed.releaseYear,
        synopsis: parsed.synopsis,
        genres: parsed.genres,
        isbn: parsed.isbn,
        pageCount: parsed.pageCount,
        coverImagePath: coverPath,
        readingDirection: format.isComic
            ? ReadingDirection.rtl
            : ReadingDirection.ltr,
        createdAt: DateTime.now(),
      );
    }

    return existing.copyWith(
      fileSize: fileSize,
      title: existing.isLocked('title') ? existing.title : parsed.title,
      author: existing.isLocked('author')
          ? existing.author
          : (parsed.author ?? existing.author),
      publisher: existing.isLocked('publisher')
          ? existing.publisher
          : (parsed.publisher ?? existing.publisher),
      releaseYear: existing.isLocked('releaseYear')
          ? existing.releaseYear
          : (parsed.releaseYear ?? existing.releaseYear),
      synopsis: existing.isLocked('synopsis')
          ? existing.synopsis
          : (parsed.synopsis ?? existing.synopsis),
      genres: existing.isLocked('genres')
          ? existing.genres
          : (parsed.genres.isNotEmpty ? parsed.genres : existing.genres),
      isbn: existing.isLocked('isbn')
          ? existing.isbn
          : (parsed.isbn ?? existing.isbn),
      pageCount: parsed.pageCount > 0 ? parsed.pageCount : existing.pageCount,
      coverImagePath: coverPath,
    );
  }
}

