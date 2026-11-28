import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../data/book_repository.dart';
import '../models/book.dart';
import '../providers/library_providers.dart';
import '../ui/reader/reader_screen.dart';
import 'scanner/library_scanner.dart';

class ExternalFileService {
  ExternalFileService._();

  static const MethodChannel _channel =
      MethodChannel('com.mylibrary.tablet/open_file');
  static const _uuid = Uuid();
  static bool _handlerRegistered = false;

  static Future<String?> getInitialFile() async {
    try {
      return await _channel.invokeMethod<String>('getInitialFile');
    } catch (_) {
      return null;
    }
  }

  static void setFileOpenHandler(void Function(String filePath) onFile) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onOpenFile' && call.arguments is String) {
        final path = call.arguments as String;
        if (path.isNotEmpty) {
          onFile(path);
        }
      }
    });
    _handlerRegistered = true;
  }

  static bool get hasHandler => _handlerRegistered;

  static Future<Book?> prepareBookForPath(
    BookRepository repo,
    String filePath,
  ) async {
    final ext = p.extension(filePath);
    final format = BookFormat.fromExtension(ext);
    if (format == null) {
      debugPrint('ExternalFileService: Ignoring non-ebook file: $filePath');
      return null;
    }

    // 1. If book is already in the library database, use it directly
    final existing = await repo.getBookByPath(filePath);
    if (existing != null) {
      return existing;
    }

    // 2. Check if user configured external files to be added to library
    final addSetting = await repo.getSetting('add_external_to_library');
    final shouldAddToLibrary = addSetting == 'true';

    if (shouldAddToLibrary) {
      final scanner = LibraryScanner(repo);
      Book? book;
      try {
        book = await scanner.importFile(filePath);
      } catch (e) {
        debugPrint('ExternalFileService: Error importing single file: $e');
      }

      if (book != null) {
        return book;
      }

      final file = File(filePath);
      final size = await file.exists() ? await file.length() : 0;
      final fallbackBook = Book(
        id: _uuid.v4(),
        filePath: filePath,
        format: format,
        fileSize: size,
        title: p.basenameWithoutExtension(filePath),
        readingDirection:
            format.isComic ? ReadingDirection.rtl : ReadingDirection.ltr,
        createdAt: DateTime.now(),
      );

      try {
        await repo.upsertBook(fallbackBook);
      } catch (_) {}

      return fallbackBook;
    }

    // 3. Standalone mode (SumatraPDF style): do NOT insert into library database
    final rememberSetting =
        await repo.getSetting('remember_external_progress');
    final remember = rememberSetting != 'false';
    final savedPage =
        remember ? (await repo.getExternalProgress(filePath) ?? 0) : 0;

    final file = File(filePath);
    final size = await file.exists() ? await file.length() : 0;
    // F-04: use deterministic base64url encoding instead of non-stable hashCode
    final pathKey = base64Url.encode(utf8.encode(filePath));
    final safeKey = pathKey.length <= 200 ? pathKey : pathKey.substring(0, 200);
    return Book(
      id: 'ext_$safeKey',
      filePath: filePath,
      format: format,
      fileSize: size,
      title: p.basenameWithoutExtension(filePath),
      currentPage: savedPage,
      readingDirection:
          format.isComic ? ReadingDirection.rtl : ReadingDirection.ltr,
      createdAt: DateTime.now(),
    );
  }

  static Future<void> openFileInReader({
    required BuildContext context,
    required WidgetRef ref,
    required String filePath,
  }) async {
    final repo = ref.read(bookRepositoryProvider);
    final book = await prepareBookForPath(repo, filePath);
    if (book == null) return;

    final isExternal = book.id.startsWith('ext_');
    if (!isExternal) {
      await ref.read(libraryBooksProvider.notifier).reload();
    }

    if (!context.mounted) return;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReaderScreen(
          book: book,
          isExternal: isExternal,
        ),
      ),
    );
  }
}
