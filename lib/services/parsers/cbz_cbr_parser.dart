import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:rar/rar.dart';
import 'package:xml/xml.dart';

import '../scanner/filename_cleaner.dart';
import 'document_parser.dart';

class ComicArchiveParser {
  static const _imageExts = {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp'};

  // F-08: limits to prevent ZIP-bomb denial of service
  static const _kMaxTotalUncompressedBytes = 500 * 1024 * 1024; // 500 MB
  static const _kMaxSingleEntryBytes = 100 * 1024 * 1024; // 100 MB

  /// F-08: Throws if total uncompressed bytes exceed safe limits.
  static void _assertSafeTotalSize(Archive archive) {
    int total = 0;
    for (final f in archive.files) {
      if (!f.isFile) continue;
      final entrySize = f.size;
      if (entrySize > _kMaxSingleEntryBytes) {
        throw FormatException(
            'CBZ entry exceeds single-entry size limit: ${f.name} ($entrySize bytes)');
      }
      total += entrySize;
      if (total > _kMaxTotalUncompressedBytes) {
        throw FormatException(
            'CBZ archive exceeds total uncompressed size limit ($total bytes)');
      }
    }
  }

  static bool isImagePath(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('__macosx') || p.basename(lower).startsWith('._')) {
      return false;
    }
    return _imageExts.contains(p.extension(lower));
  }

  /// Natural comparator so page_2 comes before page_10.
  static int naturalCompare(String a, String b) {
    final re = RegExp(r'(\d+|\D+)');
    final ma = re.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
    final mb = re.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();
    final len = ma.length < mb.length ? ma.length : mb.length;
    for (var i = 0; i < len; i++) {
      final na = int.tryParse(ma[i]);
      final nb = int.tryParse(mb[i]);
      final cmp = (na != null && nb != null)
          ? na.compareTo(nb)
          : ma[i].compareTo(mb[i]);
      if (cmp != 0) return cmp;
    }
    return ma.length.compareTo(mb.length);
  }

  static Future<ParsedMetadata> extractCbzMetadata(String filePath) async {
    final input = InputFileStream(filePath);
    try {
      final archive = ZipDecoder().decodeStream(input);
      // F-08: reject ZIP bombs
      _assertSafeTotalSize(archive);
      try {
        final imageEntries = archive.files
            .where((f) => f.isFile && isImagePath(f.name))
            .toList()
          ..sort((a, b) => naturalCompare(a.name, b.name));

        Uint8List? coverBytes;
        String coverExt = 'jpg';
        if (imageEntries.isNotEmpty) {
          coverBytes = imageEntries.first.content;
          final ext = p.extension(imageEntries.first.name).replaceAll('.', '').toLowerCase();
          if (ext.isNotEmpty) coverExt = ext;
        }

        final comicInfoFile = archive.files
            .where((f) => f.isFile && p.basename(f.name).toLowerCase() == 'comicinfo.xml')
            .firstOrNull;

        return _buildComicMetadata(
          filePath: filePath,
          pageCount: imageEntries.length,
          coverBytes: coverBytes,
          coverExt: coverExt,
          comicInfoXml: comicInfoFile != null
              ? utf8.decode(comicInfoFile.content, allowMalformed: true)
              : null,
        );
      } finally {
        archive.clearSync();
      }
    } finally {
      await input.close();
    }
  }

  static Future<ParsedMetadata> extractCbrMetadata(
    String filePath, {
    String? cacheDirPath,
  }) async {
    try {
      final listRes = await Rar.listRarContents(rarFilePath: filePath);
      if (listRes['success'] != true) {
        return ParsedMetadata(title: FilenameCleaner.cleanTitle(filePath));
      }
      final files = (listRes['files'] as List).cast<String>();
      final images = files.where(isImagePath).toList()..sort(naturalCompare);

      Uint8List? coverBytes;
      String coverExt = 'jpg';
      String? comicInfoXml;

      if (images.isNotEmpty) {
        final tempRoot = cacheDirPath ?? (await getTemporaryDirectory()).path;
        final extractDir = Directory(
          p.join(tempRoot, 'cbr_scan_${filePath.hashCode.abs()}'),
        );
        if (!await extractDir.exists()) {
          await extractDir.create(recursive: true);
        }
        try {
          final res = await Rar.extractRarFile(
            rarFilePath: filePath,
            destinationPath: extractDir.path,
          );
          if (res['success'] == true) {
            final extractedImages = await _collectExtractedImages(extractDir);
            if (extractedImages.isNotEmpty) {
              coverBytes = await extractedImages.first.readAsBytes();
              final ext = p.extension(extractedImages.first.path).replaceAll('.', '').toLowerCase();
              if (ext.isNotEmpty) coverExt = ext;
            }
            final comicInfo = File(p.join(extractDir.path, 'ComicInfo.xml'));
            if (await comicInfo.exists()) {
              comicInfoXml = await comicInfo.readAsString();
            }
          }
        } finally {
          if (await extractDir.exists()) {
            await extractDir.delete(recursive: true);
          }
        }
      }

      return _buildComicMetadata(
        filePath: filePath,
        pageCount: images.length,
        coverBytes: coverBytes,
        coverExt: coverExt,
        comicInfoXml: comicInfoXml,
      );
    } catch (_) {
      return ParsedMetadata(title: FilenameCleaner.cleanTitle(filePath));
    }
  }

  static Future<List<String>> listCbzPageNames(String filePath) async {
    final input = InputFileStream(filePath);
    try {
      final archive = ZipDecoder().decodeStream(input);
      // F-08: reject ZIP bombs
      _assertSafeTotalSize(archive);
      try {
        final names = archive.files
            .where((f) => f.isFile && isImagePath(f.name))
            .map((f) => f.name)
            .toList()
          ..sort(naturalCompare);
        return names;
      } finally {
        archive.clearSync();
      }
    } finally {
      await input.close();
    }
  }

  static Future<Uint8List?> readCbzPageBytes(String filePath, String entryName) async {
    final input = InputFileStream(filePath);
    try {
      final archive = ZipDecoder().decodeStream(input);
      // F-08: reject ZIP bombs
      _assertSafeTotalSize(archive);
      try {
        final entry = archive.find(entryName);
        return entry?.content;
      } finally {
        archive.clearSync();
      }
    } finally {
      await input.close();
    }
  }

  static Future<List<File>> extractCbrPages(String filePath, String bookId) async {
    final tempRoot = (await getTemporaryDirectory()).path;
    // F-09: Prune older CBR extraction directories if more than 3 exist
    try {
      final tempDir = Directory(tempRoot);
      final cbrDirs = <Directory>[];
      await for (final entity in tempDir.list(followLinks: false)) {
        if (entity is Directory && p.basename(entity.path).startsWith('cbr_reader_')) {
          cbrDirs.add(entity);
        }
      }
      if (cbrDirs.length >= 3) {
        cbrDirs.sort((a, b) => a.statSync().modified.compareTo(b.statSync().modified));
        for (var i = 0; i < cbrDirs.length - 2; i++) {
          try {
            await cbrDirs[i].delete(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {}

    final destDir = Directory(p.join(tempRoot, 'cbr_reader_$bookId'));
    if (await destDir.exists()) {
      final cached = await _collectExtractedImages(destDir);
      if (cached.isNotEmpty) return cached;
    } else {
      await destDir.create(recursive: true);
    }
    final res = await Rar.extractRarFile(
      rarFilePath: filePath,
      destinationPath: destDir.path,
    );
    if (res['success'] != true) {
      throw Exception(res['message'] ?? 'Gagal mengekstrak file CBR');
    }
    return _collectExtractedImages(destDir);
  }

  static Future<List<File>> _collectExtractedImages(Directory dir) async {
    final files = <File>[];
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File && isImagePath(entity.path)) {
        files.add(entity);
      }
    }
    files.sort((a, b) => naturalCompare(a.path, b.path));
    return files;
  }

  static ParsedMetadata _buildComicMetadata({
    required String filePath,
    required int pageCount,
    Uint8List? coverBytes,
    required String coverExt,
    String? comicInfoXml,
  }) {
    String title = FilenameCleaner.cleanTitle(filePath);
    String? author;
    String? publisher;
    int? year;
    String? synopsis;
    List<String> genres = const [];

    if (comicInfoXml != null && comicInfoXml.isNotEmpty) {
      try {
        final doc = XmlDocument.parse(comicInfoXml);
        String? tag(String name) =>
            doc.findAllElements(name).map((e) => e.innerText.trim()).where((s) => s.isNotEmpty).firstOrNull;
        title = tag('Series') ?? tag('Title') ?? title;
        author = tag('Writer') ?? tag('Penciller');
        publisher = tag('Publisher');
        year = int.tryParse(tag('Year') ?? '');
        synopsis = tag('Summary');
        final genreStr = tag('Genre');
        if (genreStr != null) {
          genres = genreStr.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
        }
      } catch (_) {}
    }

    return ParsedMetadata(
      title: title,
      author: author,
      publisher: publisher,
      releaseYear: year,
      synopsis: synopsis,
      genres: genres,
      pageCount: pageCount,
      coverBytes: coverBytes,
      coverExtension: coverExt,
    );
  }
}

