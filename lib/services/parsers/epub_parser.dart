import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../scanner/filename_cleaner.dart';
import 'document_parser.dart';

class EpubParser {
  // F-08: limits to prevent ZIP-bomb denial of service
  static const _kMaxTotalUncompressedBytes = 500 * 1024 * 1024; // 500 MB
  static const _kMaxSingleEntryBytes = 100 * 1024 * 1024; // 100 MB

  static Future<ParsedMetadata> extractMetadata(String filePath) async {
    final input = InputFileStream(filePath);
    try {
      final archive = ZipDecoder().decodeStream(input);
      // F-08: reject archives that would exceed safe decompressed size
      _assertSafeTotalSize(archive);
      try {
        final opfPath = _findOpfPath(archive);
        if (opfPath == null) {
          return ParsedMetadata(title: FilenameCleaner.cleanTitle(filePath));
        }

        final opfFile = _findArchiveFile(archive, opfPath);
        if (opfFile == null) {
          return ParsedMetadata(title: FilenameCleaner.cleanTitle(filePath));
        }

        final opfDir = p.posix.dirname(opfPath);
        final opfDoc = XmlDocument.parse(utf8.decode(opfFile.content, allowMalformed: true));

        final title = _readDcText(opfDoc, 'title') ??
            FilenameCleaner.cleanTitle(filePath);
        final author = _readDcText(opfDoc, 'creator');
        final publisher = _readDcText(opfDoc, 'publisher');
        final dateStr = _readDcText(opfDoc, 'date');
        final releaseYear = _parseYear(dateStr);
        final rawDesc = _readDcText(opfDoc, 'description');
        final synopsis = rawDesc != null
            ? html_parser.parse(rawDesc).body?.text.trim()
            : null;
        final genres = opfDoc
            .findAllElements('*')
            .where((e) => e.localName == 'subject')
            .map((e) => e.innerText.trim())
            .where((t) => t.isNotEmpty)
            .toSet()
            .toList();

        String? isbn;
        for (final el in opfDoc.findAllElements('*')) {
          if (el.localName == 'identifier') {
            isbn = FilenameCleaner.extractIsbn(el.innerText);
            if (isbn != null) break;
          }
        }

        final manifest = _parseManifest(opfDoc);
        final spineIds = _parseSpineIds(opfDoc);

        // Estimate page count from spine HTML text length (~1500 chars/page)
        int totalChars = 0;
        for (final id in spineIds) {
          final href = manifest[id];
          if (href == null) continue;
          final resolved = _resolvePath(opfDir, href);
          final file = _findArchiveFile(archive, resolved);
          if (file != null) {
            totalChars += file.size;
          }
        }
        final estimatedPages = (totalChars / 2200).ceil().clamp(10, 5000);

        // Find cover image
        Uint8List? coverBytes;
        String coverExt = 'jpg';
        final coverHref = _findCoverHref(opfDoc, manifest);
        if (coverHref != null) {
          final resolved = _resolvePath(opfDir, coverHref);
          final coverFile = _findArchiveFile(archive, resolved);
          if (coverFile != null) {
            coverBytes = coverFile.content;
            final ext = p.posix.extension(resolved).replaceAll('.', '').toLowerCase();
            if (ext.isNotEmpty) coverExt = ext;
          }
        }

        return ParsedMetadata(
          title: title,
          author: author,
          publisher: publisher,
          releaseYear: releaseYear,
          synopsis: synopsis?.isNotEmpty == true ? synopsis : null,
          genres: genres,
          isbn: isbn,
          pageCount: estimatedPages,
          coverBytes: coverBytes,
          coverExtension: coverExt,
        );
      } finally {
        archive.clearSync();
      }
    } finally {
      await input.close();
    }
  }

  static Future<List<EpubChapter>> parseChapters(String filePath) async {
    final input = InputFileStream(filePath);
    try {
      final archive = ZipDecoder().decodeStream(input);
      // F-08: reject archives that would exceed safe decompressed size
      _assertSafeTotalSize(archive);
      try {
        final opfPath = _findOpfPath(archive);
        if (opfPath == null) return const [];

        final opfFile = _findArchiveFile(archive, opfPath);
        if (opfFile == null) return const [];

        final opfDir = p.posix.dirname(opfPath);
        final opfDoc = XmlDocument.parse(utf8.decode(opfFile.content, allowMalformed: true));
        final manifest = _parseManifest(opfDoc);
        final spineIds = _parseSpineIds(opfDoc);
        final ncxTitles = _parseNcxTitles(archive, opfDoc, opfDir, manifest);

        final chapters = <EpubChapter>[];
        for (var i = 0; i < spineIds.length; i++) {
          final id = spineIds[i];
          final href = manifest[id];
          if (href == null) continue;
          final resolved = _resolvePath(opfDir, href);
          final itemFile = _findArchiveFile(archive, resolved);
          if (itemFile == null) continue;

          final htmlStr = utf8.decode(itemFile.content, allowMalformed: true);
          final doc = html_parser.parse(htmlStr);
          final paragraphs = _extractParagraphs(doc.body);
          if (paragraphs.isEmpty) continue;

          final firstHeading = paragraphs
              .where((p) => p.isHeading)
              .map((p) => p.text)
              .firstOrNull;
          final chapterTitle = ncxTitles[resolved] ??
              ncxTitles[href] ??
              firstHeading ??
              'Bagian ${chapters.length + 1}';

          chapters.add(EpubChapter(
            title: chapterTitle,
            href: resolved,
            paragraphs: paragraphs,
          ));
        }
        return chapters;
      } finally {
        archive.clearSync();
      }
    } finally {
      await input.close();
    }
  }

  static List<EpubParagraph> _extractParagraphs(dom.Element? body) {
    if (body == null) return const [];
    final results = <EpubParagraph>[];

    void walk(dom.Node node) {
      if (node is dom.Element) {
        final tag = node.localName?.toLowerCase();
        if (tag == 'script' || tag == 'style') return;
        if (tag == 'h1' || tag == 'h2' || tag == 'h3') {
          final text = _normalizeSpace(node.text);
          if (text.isNotEmpty) {
            results.add(EpubParagraph(
              text: text,
              isHeading: true,
              headingLevel: int.parse(tag!.substring(1)),
            ));
          }
          return;
        }
        if (tag == 'p' || tag == 'blockquote' || tag == 'li') {
          final text = _normalizeSpace(node.text);
          if (text.isNotEmpty) {
            results.add(EpubParagraph(text: tag == 'li' ? '• $text' : text));
          }
          return;
        }
        for (final child in node.nodes) {
          walk(child);
        }
      }
    }

    walk(body);

    // Fallback for EPUBs using <div> without <p> tags
    if (results.isEmpty) {
      final fallbackText = _normalizeSpace(body.text);
      if (fallbackText.isNotEmpty) {
        for (final chunk in fallbackText.split('\n')) {
          final trimmed = chunk.trim();
          if (trimmed.isNotEmpty) {
            results.add(EpubParagraph(text: trimmed));
          }
        }
      }
    }
    return results;
  }

  static String _normalizeSpace(String input) =>
      input.replaceAll(RegExp(r'\s+'), ' ').trim();

  /// F-08: Throws if total uncompressed bytes exceed safe limits to prevent ZIP-bomb DoS.
  static void _assertSafeTotalSize(Archive archive) {
    int total = 0;
    for (final f in archive.files) {
      if (!f.isFile) continue;
      final entrySize = f.size; // uncompressed size from ZIP header
      if (entrySize > _kMaxSingleEntryBytes) {
        throw FormatException(
            'EPUB/CBZ entry exceeds single-entry size limit: ${f.name} ($entrySize bytes)');
      }
      total += entrySize;
      if (total > _kMaxTotalUncompressedBytes) {
        throw FormatException(
            'EPUB/CBZ archive exceeds total uncompressed size limit ($total bytes)');
      }
    }
  }

  static String? _findOpfPath(Archive archive) {
    final container = _findArchiveFile(archive, 'META-INF/container.xml');
    if (container != null) {
      try {
        final doc = XmlDocument.parse(utf8.decode(container.content, allowMalformed: true));
        for (final el in doc.findAllElements('*')) {
          if (el.localName == 'rootfile') {
            final fullPath = el.getAttribute('full-path');
            if (fullPath != null && fullPath.isNotEmpty) return fullPath;
          }
        }
      } catch (_) {}
    }
    for (final file in archive.files) {
      if (file.name.toLowerCase().endsWith('.opf')) return file.name;
    }
    return null;
  }

  static ArchiveFile? _findArchiveFile(Archive archive, String path) {
    final normalized = _cleanZipPath(path);
    final exact = archive.find(normalized);
    if (exact != null) return exact;
    final lower = normalized.toLowerCase();
    for (final f in archive.files) {
      if (_cleanZipPath(f.name).toLowerCase() == lower) return f;
    }
    return null;
  }

  static String _cleanZipPath(String path) {
    var clean = path.replaceAll(r'\', '/');
    while (clean.startsWith('./')) {
      clean = clean.substring(2);
    }
    if (clean.startsWith('/')) clean = clean.substring(1);
    return clean;
  }

  static String _resolvePath(String baseDir, String href) {
    final cleanHref = Uri.decodeComponent(href.split('#').first);
    if (baseDir == '.' || baseDir.isEmpty) return _cleanZipPath(cleanHref);
    return _cleanZipPath(p.posix.normalize(p.posix.join(baseDir, cleanHref)));
  }

  static String? _readDcText(XmlDocument doc, String localName) {
    for (final el in doc.findAllElements('*')) {
      if (el.localName == localName) {
        final txt = el.innerText.trim();
        if (txt.isNotEmpty) return txt;
      }
    }
    return null;
  }

  static int? _parseYear(String? raw) {
    if (raw == null) return null;
    final match = RegExp(r'\b(1[89]\d{2}|20\d{2})\b').firstMatch(raw);
    return match != null ? int.tryParse(match.group(0)!) : null;
  }

  static Map<String, String> _parseManifest(XmlDocument opfDoc) {
    final map = <String, String>{};
    for (final el in opfDoc.findAllElements('*')) {
      if (el.localName == 'item') {
        final id = el.getAttribute('id');
        final href = el.getAttribute('href');
        if (id != null && href != null) map[id] = href;
      }
    }
    return map;
  }

  static List<String> _parseSpineIds(XmlDocument opfDoc) {
    final ids = <String>[];
    for (final el in opfDoc.findAllElements('*')) {
      if (el.localName == 'itemref') {
        final idref = el.getAttribute('idref');
        if (idref != null) ids.add(idref);
      }
    }
    return ids;
  }

  static String? _findCoverHref(XmlDocument opfDoc, Map<String, String> manifest) {
    // 1. EPUB 3 properties="cover-image"
    for (final el in opfDoc.findAllElements('*')) {
      if (el.localName == 'item') {
        final props = el.getAttribute('properties') ?? '';
        if (props.split(' ').contains('cover-image')) {
          return el.getAttribute('href');
        }
      }
    }
    // 2. EPUB 2 <meta name="cover" content="cover-id"/>
    for (final el in opfDoc.findAllElements('*')) {
      if (el.localName == 'meta' && el.getAttribute('name') == 'cover') {
        final coverId = el.getAttribute('content');
        if (coverId != null && manifest.containsKey(coverId)) {
          return manifest[coverId];
        }
      }
    }
    // 3. Heuristic by item id or href
    for (final entry in manifest.entries) {
      final lower = entry.value.toLowerCase();
      if ((entry.key.toLowerCase().contains('cover') || lower.contains('cover')) &&
          (lower.endsWith('.jpg') ||
              lower.endsWith('.jpeg') ||
              lower.endsWith('.png') ||
              lower.endsWith('.webp'))) {
        return entry.value;
      }
    }
    return null;
  }

  static Map<String, String> _parseNcxTitles(
    Archive archive,
    XmlDocument opfDoc,
    String opfDir,
    Map<String, String> manifest,
  ) {
    final titles = <String, String>{};
    String? ncxHref;
    for (final entry in manifest.entries) {
      if (entry.value.toLowerCase().endsWith('.ncx')) {
        ncxHref = entry.value;
        break;
      }
    }
    if (ncxHref == null) return titles;

    final ncxFile = _findArchiveFile(archive, _resolvePath(opfDir, ncxHref));
    if (ncxFile == null) return titles;

    try {
      final ncxDoc = XmlDocument.parse(utf8.decode(ncxFile.content, allowMalformed: true));
      final ncxDir = p.posix.dirname(_resolvePath(opfDir, ncxHref));
      for (final point in ncxDoc.findAllElements('*').where((e) => e.localName == 'navPoint')) {
        final label = point
            .findAllElements('*')
            .where((e) => e.localName == 'text')
            .map((e) => e.innerText.trim())
            .firstOrNull;
        final src = point
            .findAllElements('*')
            .where((e) => e.localName == 'content')
            .map((e) => e.getAttribute('src'))
            .firstOrNull;
        if (label != null && label.isNotEmpty && src != null && src.isNotEmpty) {
          final resolved = _resolvePath(ncxDir, src);
          titles.putIfAbsent(resolved, () => label);
        }
      }
    } catch (_) {}
    return titles;
  }
}

