import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_library/data/book_repository.dart';
import 'package:my_library/data/database_helper.dart';
import 'package:my_library/models/book.dart';
import 'package:my_library/services/external_file_service.dart';
import 'package:my_library/services/metadata/cover_image_search_service.dart';
import 'package:my_library/services/metadata/metadata_provider.dart';
import 'package:my_library/services/parsers/cbz_cbr_parser.dart';
import 'package:my_library/services/parsers/document_parser.dart';
import 'package:my_library/services/parsers/epub_paginator.dart';
import 'package:my_library/services/parsers/epub_parser.dart';
import 'package:my_library/services/scanner/filename_cleaner.dart';
import 'package:my_library/services/scanner/library_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('FilenameCleaner', () {
    test('cleans tags, resolution, volume and year tokens', () {
      expect(
        FilenameCleaner.cleanTitle(
          '/books/[Group] One Piece Vol. 01 (2020) (Digital) [1080p].cbz',
        ),
        'One Piece',
      );
      expect(
        FilenameCleaner.cleanTitle('Dune_Frank_Herbert_(1965).epub'),
        'Dune Frank Herbert',
      );
      expect(
        FilenameCleaner.cleanTitle('ketika-cinta-bertasbih-2.pdf'),
        'ketika cinta bertasbih 2',
      );
    });

    test('extracts valid ISBN-10 and ISBN-13', () {
      expect(
        FilenameCleaner.extractIsbn('urn:isbn:978-0-14-044913-6'),
        '9780140449136',
      );
      expect(FilenameCleaner.extractIsbn('0-306-40615-2'), '0306406152');
    });
  });

  group('SQLite Database & BookRepository', () {
    late Directory tempDir;
    late DatabaseHelper dbHelper;
    late BookRepository repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('my_library_db_test_');
      dbHelper = DatabaseHelper(
        dbPathOverride: p.join(tempDir.path, 'test.db'),
      );
      repo = BookRepository(
        dbHelper,
        coversDirOverride: p.join(tempDir.path, 'covers'),
      );
    });

    tearDown(() async {
      await dbHelper.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('persists books, bookmarks, reading progress, and locked fields', () async {
      final book = Book(
        id: 'book-1',
        filePath: '/tmp/dune.epub',
        format: BookFormat.epub,
        fileSize: 2048,
        title: 'Dune Custom Title',
        author: 'Frank Herbert',
        pageCount: 400,
        isCustomCover: true,
        coverImagePath: '/tmp/custom_cover.jpg',
        lockedFields: {'title'},
        createdAt: DateTime.now(),
      );

      await repo.upsertBook(book);
      await repo.updateReadingProgress('book-1', 45);
      await repo.toggleBookmark('book-1', 45, note: 'Bagus');

      final fetched = await repo.getBookById('book-1');
      expect(fetched, isNotNull);
      expect(fetched!.currentPage, 45);
      expect(fetched.isLocked('title'), isTrue);

      final bookmarks = await repo.getBookmarks('book-1');
      expect(bookmarks.length, 1);
      expect(bookmarks.first.pageNumber, 45);
      expect(bookmarks.first.note, 'Bagus');

      // Merging remote candidate must preserve locked title & custom cover
      final merged = repo.mergeCandidate(
        fetched,
        const MetadataCandidate(
          source: 'Google Books',
          title: 'Dune (Deluxe Edition)',
          author: 'F. Herbert',
          synopsis: 'Desert planet Arrakis.',
          genres: ['Sci-Fi'],
          coverUrl: 'https://example.com/cover.jpg',
        ),
        downloadedCoverPath: '/tmp/new_cover.jpg',
      );
      expect(merged.title, 'Dune Custom Title');
      expect(merged.coverImagePath, '/tmp/custom_cover.jpg');
      expect(merged.synopsis, 'Desert planet Arrakis.');
      expect(merged.genres, ['Sci-Fi']);

      // Overwriting a book cover uses a new versioned path and removes the old file
      final firstCover = await repo.saveCoverBytes('book-1', [1, 2, 3]);
      final secondCover = await repo.saveCoverBytes('book-1', [4, 5, 6]);
      expect(secondCover, isNot(equals(firstCover)));
      expect(File(firstCover).existsSync(), isFalse);
      expect(await File(secondCover).readAsBytes(), [4, 5, 6]);
    });

    test('mergeCandidateWithSelection respects selected fields and locked status', () {
      final book = Book(
        id: 'book-merge-test',
        filePath: '/tmp/test.epub',
        format: BookFormat.epub,
        fileSize: 100,
        title: 'Original Title',
        author: 'Original Author',
        publisher: 'Original Publisher',
        releaseYear: 1999,
        isbn: '1111111111',
        synopsis: 'Short summary...',
        genres: const ['Fiction'],
        pageCount: 120,
        coverImagePath: '/tmp/old_cover.jpg',
        isCustomCover: true,
        lockedFields: {'author'},
        createdAt: DateTime.now(),
      );

      final candidate = MetadataCandidate(
        source: 'Google Books',
        title: 'Updated Title',
        author: 'Ignored Author',
        publisher: 'Updated Publisher',
        releaseYear: 2024,
        isbn: '9781234567890',
        synopsis: 'Full long synopsis for review dialog.',
        genres: const ['Sci-Fi', 'Fantasy'],
        pageCount: 350,
      );

      // Select title, author, synopsis, cover (with customCover = false)
      final merged = repo.mergeCandidateWithSelection(
        book,
        candidate,
        selectedFields: {'title', 'author', 'synopsis', 'cover'},
        downloadedCoverPath: '/tmp/new_cover.jpg',
        isCustomCover: false,
      );

      expect(merged.title, 'Updated Title');
      expect(merged.author, 'Original Author'); // Locked
      expect(merged.publisher, 'Original Publisher'); // Not selected
      expect(merged.releaseYear, 1999); // Not selected
      expect(merged.synopsis, 'Full long synopsis for review dialog.'); // Selected
      expect(merged.coverImagePath, '/tmp/new_cover.jpg'); // Selected and applied
      expect(merged.isCustomCover, isFalse);
    });

    test('getSettings & setSettings persist and overwrite reader settings',
        () async {
      final tempDir =
          await Directory.systemTemp.createTemp('my_library_settings_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final dbHelper = DatabaseHelper(
        dbPathOverride: p.join(tempDir.path, 'settings.db'),
      );
      addTearDown(dbHelper.close);
      final repo = BookRepository(
        dbHelper,
        coversDirOverride: p.join(tempDir.path, 'covers'),
      );

      expect(await repo.getSettings(const []), isEmpty);
      await repo.setSettings(const {});

      await repo.setSettings(const {
        'reader_palette': 'dark',
        'reader_font_size': '21.5',
        'reader_line_height': '1.7',
        'reader_margin': '36.0',
        'reader_brightness': '0.55',
      });

      var loaded = await repo.getSettings(const [
        'reader_palette',
        'reader_font_size',
        'reader_line_height',
        'reader_margin',
        'reader_brightness',
        'missing_key',
      ]);
      expect(loaded, {
        'reader_palette': 'dark',
        'reader_font_size': '21.5',
        'reader_line_height': '1.7',
        'reader_margin': '36.0',
        'reader_brightness': '0.55',
      });

      await repo.setSettings(const {
        'reader_palette': 'amoled',
        'reader_font_size': '24.0',
      });
      loaded = await repo.getSettings(const [
        'reader_palette',
        'reader_font_size',
        'reader_line_height',
      ]);
      expect(loaded, {
        'reader_palette': 'amoled',
        'reader_font_size': '24.0',
        'reader_line_height': '1.7',
      });
    });
  });

  group('EPUB & CBZ Parsers + LibraryScanner + EpubPaginator', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('my_library_parse_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('parses EPUB metadata, chapters, TOC, and paginates text', () async {
      final epubPath = p.join(tempDir.path, 'sample.epub');
      final archive = Archive()
        ..addFile(ArchiveFile.string(
          'META-INF/container.xml',
          '''<?xml version="1.0"?>
          <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
            <rootfiles>
              <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
            </rootfiles>
          </container>''',
        ))
        ..addFile(ArchiveFile.string(
          'OEBPS/content.opf',
          '''<?xml version="1.0" encoding="utf-8"?>
          <package xmlns="http://www.idpf.org/2007/opf" version="2.0">
            <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
              <dc:title>Bumi Manusia</dc:title>
              <dc:creator>Pramoedya Ananta Toer</dc:creator>
              <dc:publisher>Hasta Mitra</dc:publisher>
              <dc:date>1980-08-25</dc:date>
              <dc:subject>Historical Fiction</dc:subject>
              <dc:identifier>9789799731234</dc:identifier>
              <dc:description>&lt;p&gt;Kisah Minke di Hindia Belanda.&lt;/p&gt;</dc:description>
              <meta name="cover" content="cover-img"/>
            </metadata>
            <manifest>
              <item id="ch1" href="chap1.xhtml" media-type="application/xhtml+xml"/>
              <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
              <item id="cover-img" href="cover.jpg" media-type="image/jpeg"/>
            </manifest>
            <spine toc="ncx">
              <itemref idref="ch1"/>
            </spine>
          </package>''',
        ))
        ..addFile(ArchiveFile.string(
          'OEBPS/toc.ncx',
          '''<?xml version="1.0" encoding="utf-8"?>
          <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
            <navMap>
              <navPoint id="p1" playOrder="1">
                <navLabel><text>Bab 1: Minke</text></navLabel>
                <content src="chap1.xhtml"/>
              </navPoint>
            </navMap>
          </ncx>''',
        ))
        ..addFile(ArchiveFile.string(
          'OEBPS/chap1.xhtml',
          '''<html><body>
            <h1>Bab 1: Minke</h1>
            <p>${List.filled(45, 'Ini adalah kalimat panjang untuk menguji paginasi halaman EPUB secara akurat.').join(' ')}</p>
          </body></html>''',
        ))
        ..addFile(ArchiveFile.noCompress(
          'OEBPS/cover.jpg',
          4,
          [0xFF, 0xD8, 0xFF, 0xE0],
        ));

      await File(epubPath).writeAsBytes(ZipEncoder().encode(archive));

      final meta = await EpubParser.extractMetadata(epubPath);
      expect(meta.title, 'Bumi Manusia');
      expect(meta.author, 'Pramoedya Ananta Toer');
      expect(meta.publisher, 'Hasta Mitra');
      expect(meta.releaseYear, 1980);
      expect(meta.isbn, '9789799731234');
      expect(meta.genres, ['Historical Fiction']);
      expect(meta.synopsis, 'Kisah Minke di Hindia Belanda.');
      expect(meta.coverBytes, isNotNull);

      final chapters = await EpubParser.parseChapters(epubPath);
      expect(chapters.length, 1);
      expect(chapters.first.title, 'Bab 1: Minke');

      final paginated = EpubPaginator.paginate(
        chapters: chapters,
        maxWidth: 360,
        maxHeight: 420,
        fontSize: 18,
        lineHeight: 1.5,
      );
      expect(paginated.pages.length, greaterThan(1));
      expect(paginated.toc.first.title, 'Bab 1: Minke');
      expect(paginated.toc.first.pageIndex, 0);
    });

    test('EpubPaginator keeps every page within maxHeight across scales', () {
      const longPara =
          'MADILOG ialah paduan dari permulaan suku kata Materialisme, Dialektika, dan Logika. '
          'Cara berpikir yang teratur mencegah kita tersesat dalam hafalan perkara tetek bengek '
          'yang bertumpuk-tumpuk tanpa pegangan dasar atau metode penyelidikan yang jernih. ';
      final chapters = [
        EpubChapter(
          title: 'Bagian I: Pengantar',
          href: 'ch1.xhtml',
          paragraphs: [
            const EpubParagraph(
              text: 'Bagian I: Pengantar',
              isHeading: true,
              headingLevel: 2,
            ),
            for (var i = 0; i < 14; i++)
              EpubParagraph(text: 'Paragraf ${i + 1}: ${longPara * 3}'),
          ],
        ),
      ];

      for (final scaler in const [
        TextScaler.noScaling,
        TextScaler.linear(1.25),
      ]) {
        for (final maxHeight in const [320.0, 480.0, 612.0]) {
          const maxWidth = 420.0;
          const fontSize = 18.0;
          const lineHeight = 1.55;

          final result = EpubPaginator.paginate(
            chapters: chapters,
            maxWidth: maxWidth,
            maxHeight: maxHeight,
            fontSize: fontSize,
            lineHeight: lineHeight,
            textScaler: scaler,
          );

          expect(result.pages, isNotEmpty);

          for (final page in result.pages) {
            double totalHeight = 0.0;
            for (final para in page) {
              final style = para.isHeading
                  ? TextStyle(
                      fontSize:
                          fontSize + (4 - para.headingLevel).clamp(1, 4) * 2.5,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                    )
                  : const TextStyle(
                      fontSize: fontSize,
                      height: lineHeight,
                    );
              final painter = TextPainter(
                text: TextSpan(text: para.text, style: style),
                textAlign:
                    para.isHeading ? TextAlign.start : TextAlign.justify,
                textDirection: TextDirection.ltr,
                textScaler: scaler,
              )..layout(maxWidth: maxWidth);
              final spacingAfter =
                  para.isHeading ? fontSize * 0.85 : fontSize * 0.55;
              totalHeight += painter.height + spacingAfter;
            }
            expect(
              totalHeight,
              lessThanOrEqualTo(maxHeight),
              reason:
                  'Page overflowed maxHeight=$maxHeight under scaler=$scaler (measured $totalHeight)',
            );
          }

          final sourceWords = chapters
              .expand((c) => c.paragraphs)
              .expand((p) => p.text.split(RegExp(r'\s+')))
              .where((w) => w.isNotEmpty)
              .toList();
          final paginatedWords = result.pages
              .expand((page) => page)
              .expand((p) => p.text.split(RegExp(r'\s+')))
              .where((w) => w.isNotEmpty)
              .toList();
          expect(paginatedWords, equals(sourceWords));
        }
      }
    });

    test('parses CBZ with natural page sorting & scans folder in-place', () async {
      final cbzPath = p.join(tempDir.path, 'Manga_Vol_01.cbz');
      final archive = Archive()
        ..addFile(ArchiveFile.noCompress('page_10.jpg', 3, [1, 2, 3]))
        ..addFile(ArchiveFile.noCompress('page_2.jpg', 3, [4, 5, 6]))
        ..addFile(ArchiveFile.noCompress('page_1.jpg', 3, [7, 8, 9]))
        ..addFile(ArchiveFile.string(
          'ComicInfo.xml',
          '<ComicInfo><Series>Vagabond</Series><Writer>Takehiko Inoue</Writer><Year>1998</Year></ComicInfo>',
        ));
      await File(cbzPath).writeAsBytes(ZipEncoder().encode(archive));

      final pages = await ComicArchiveParser.listCbzPageNames(cbzPath);
      expect(pages, ['page_1.jpg', 'page_2.jpg', 'page_10.jpg']);

      final dbHelper = DatabaseHelper(
        dbPathOverride: p.join(tempDir.path, 'scan.db'),
      );
      final repo = BookRepository(
        dbHelper,
        coversDirOverride: p.join(tempDir.path, 'covers'),
      );
      final scanner = LibraryScanner(repo);
      final result = await scanner.scanFolder(tempDir.path);
      expect(result.added, 1);

      final books = await repo.getAllBooks();
      expect(books.first.title, 'Vagabond');
      expect(books.first.readingDirection, ReadingDirection.rtl);
      expect(books.first.pageCount, 3);

      // Re-scanning unchanged folder skips unchanged files
      final secondScan = await scanner.scanFolder(tempDir.path);
      expect(secondScan.skipped, 1);
      expect(secondScan.added, 0);

      await dbHelper.close();
    });
  });

  group('MetadataScraperManager', () {
    test('queries Google Books, Open Library and AniList in parallel', () async {
      final client = MockClient((request) async {
        if (request.url.host == 'www.googleapis.com') {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'volumeInfo': {
                    'title': 'Dune',
                    'authors': ['Frank Herbert'],
                    'publisher': 'Chilton Books',
                    'publishedDate': '1965-08-01',
                    'categories': ['Science Fiction'],
                    'industryIdentifiers': [
                      {'type': 'ISBN_13', 'identifier': '9780441172719'}
                    ],
                  }
                }
              ]
            }),
            200,
          );
        }
        if (request.url.host == 'openlibrary.org') {
          return http.Response(jsonEncode({'docs': []}), 200);
        }
        if (request.url.host == 'graphql.anilist.co') {
          return http.Response(
            jsonEncode({
              'data': {
                'Page': {'media': []}
              }
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final manager = MetadataScraperManager(client: client);
      final book = Book(
        id: '1',
        filePath: '/books/dune.epub',
        format: BookFormat.epub,
        fileSize: 100,
        title: 'Dune',
        isbn: '9780441172719',
        createdAt: DateTime.now(),
      );

      final candidates = await manager.searchForBook(book);
      expect(candidates.length, 1);
      expect(candidates.first.source, 'Google Books');
      expect(candidates.first.releaseYear, 1965);

      final unambiguous = manager.pickUnambiguousMatch(candidates, book);
      expect(unambiguous, isNotNull);
      expect(unambiguous!.title, 'Dune');
    });

    test('uses Goodreads, surfaces Google Books 429 warning, and detects ISBN query', () async {
      final client = MockClient((request) async {
        if (request.url.host == 'www.googleapis.com') {
          return http.Response('{"error":{"code":429}}', 429);
        }
        if (request.url.host == 'openlibrary.org') {
          expect(request.url.queryParameters['isbn'], '9786237458852');
          return http.Response(jsonEncode({'docs': []}), 200);
        }
        if (request.url.host == 'www.goodreads.com' &&
            request.url.path == '/book/auto_complete') {
          return http.Response(
            jsonEncode([
              {
                'bookId': '2267679',
                'bookTitleBare': 'Ketika Cinta Bertasbih: Episode 2',
                'numPages': 412,
                'imageUrl': 'https://i.gr-assets.com/books/2267679._SY75_.jpg',
                'author': {'name': 'Habiburrahman El-Shirazy'},
                'description': {'html': '<p>Kisah Azzam...</p>'},
              }
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      });

      final manager = MetadataScraperManager(client: client);
      final book = Book(
        id: 'kcb2',
        filePath: '/books/ketika-cinta-bertasbih-2.pdf',
        format: BookFormat.pdf,
        fileSize: 500,
        title: 'ketika-cinta-bertasbih-2',
        createdAt: DateTime.now(),
      );

      final outcome = await manager.searchWithDiagnostics(
        book,
        customQuery: '978-623-7458-85-2',
      );
      expect(outcome.warnings.length, 1);
      expect(outcome.warnings.first, contains('429'));
      expect(outcome.candidates.length, 1);
      expect(outcome.candidates.first.source, 'Goodreads');
      expect(
        outcome.candidates.first.coverUrl,
        'https://i.gr-assets.com/books/2267679.jpg',
      );
      expect(outcome.candidates.first.pageCount, 412);
    });

    test('enrichCandidate skips empty Goodreads Book stub and falls back from Open Library', () async {
      final client = MockClient((request) async {
        if (request.url.host == 'openlibrary.org') {
          return http.Response(jsonEncode({'title': 'Ketika cinta bertasbih'}), 200);
        }
        if (request.url.host == 'www.goodreads.com' &&
            request.url.path == '/book/auto_complete') {
          return http.Response(
            jsonEncode([
              {
                'bookId': '1456628',
                'bookTitleBare': 'Ketika Cinta Bertasbih: Episode 1',
                'author': {'name': 'Habiburrahman El-Shirazy'},
                'description': {'html': 'Sinopsis ringkas'},
              }
            ]),
            200,
          );
        }
        if (request.url.host == 'www.goodreads.com' &&
            request.url.path == '/book/show/1456628') {
          final nextData = jsonEncode({
            'props': {
              'pageProps': {
                'apolloState': {
                  'Book:empty_stub': {'title': null},
                  'Book:full': {
                    'title': 'Ketika Cinta Bertasbih: Episode 1',
                    'description': '<p>Sinopsis lengkap episode 1.</p>',
                    'details': {
                      'publisher': 'Republika - Basmala',
                      'publicationTime': 1167638400000,
                      'numPages': 477,
                    },
                    'bookGenres': [
                      {'genre': {'name': 'Novels'}},
                    ],
                  },
                },
              },
            },
          });
          return http.Response(
            '<html><script id="__NEXT_DATA__" type="application/json">$nextData</script></html>',
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final manager = MetadataScraperManager(client: client);
      const olCandidate = MetadataCandidate(
        source: 'Open Library',
        title: 'Ketika cinta bertasbih',
        author: 'Habiburrahman El Shirazy',
        detailsUrl: 'https://openlibrary.org/works/OL11899592W.json',
      );

      final enriched = await manager.enrichCandidate(olCandidate);
      expect(enriched.synopsis, 'Sinopsis lengkap episode 1.');
      expect(enriched.publisher, 'Republika - Basmala');
      expect(enriched.genres, ['Novels']);
    });

    test('CoverImageSearchService parses search results from image search HTML', () async {
      final html = '''
      <html><body>
      <a class="iusc" style="height:144px;width:194px" m="{&quot;murl&quot;:&quot;https://cdn.example.com/madilog_full.jpg&quot;,&quot;turl&quot;:&quot;https://cdn.example.com/madilog_thumb.jpg&quot;,&quot;desc&quot;:&quot;Buku Madilog Tan Malaka&quot;,&quot;purl&quot;:&quot;https://gramedia.com/products/madilog&quot;}" expw=1200 exph=1800></a>
      <a class="iusc" style="height:144px;width:194px" m="{&quot;murl&quot;:&quot;https://cdn.example.com/cover2.png&quot;,&quot;turl&quot;:&quot;https://cdn.example.com/cover2_thumb.png&quot;,&quot;t&quot;:&quot;Madilog Dialektika&quot;,&quot;purl&quot;:&quot;https://goodreads.com/book/show/123&quot;}"></a>
      </body></html>
      ''';

      final client = MockClient((request) async {
        if (request.url.host == 'www.bing.com') {
          return http.Response(html, 200);
        }
        if (request.url.host == 'openlibrary.org') {
          return http.Response(
            jsonEncode({
              'docs': [
                {
                  'title': 'Madilog',
                  'cover_i': 12345,
                }
              ]
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final service = CoverImageSearchService(client: client);
      final results = await service.searchCovers('Madilog Tan Malaka');

      expect(results.length, 3);
      expect(results[0].fullImageUrl, 'https://cdn.example.com/madilog_full.jpg');
      expect(results[0].thumbnailUrl, 'https://cdn.example.com/madilog_thumb.jpg');
      expect(results[0].sourceDomain, 'gramedia.com');
      expect(results[0].resolutionLabel, '1200 × 1800');

      expect(results[1].fullImageUrl, 'https://cdn.example.com/cover2.png');
      expect(results[1].sourceDomain, 'goodreads.com');

      expect(results[2].fullImageUrl, 'https://covers.openlibrary.org/b/id/12345-L.jpg');
      expect(results[2].sourceDomain, 'openlibrary.org');
    });

    test('CoverImageSearchService downloads image with fallback to thumbnail', () async {
      final client = MockClient((request) async {
        if (request.url.toString() == 'https://cdn.example.com/full_blocked.jpg') {
          return http.Response('Forbidden', 403);
        }
        if (request.url.toString() == 'https://cdn.example.com/fallback_thumb.jpg') {
          return http.Response.bytes([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10], 200);
        }
        return http.Response('Not Found', 404);
      });

      final service = CoverImageSearchService(client: client);
      final bytes = await service.downloadImage(
        'https://cdn.example.com/full_blocked.jpg',
        fallbackUrl: 'https://cdn.example.com/fallback_thumb.jpg',
      );

      expect(bytes, isNotNull);
      expect(bytes!.length, 6);
      expect(CoverImageSearchService.detectExtension(bytes), 'jpg');
    });

    test('CoverImageSearchService detects file extensions from bytes and urls', () {
      final pngBytes = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0];
      final webpBytes = [
        0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0,
        0x57, 0x45, 0x42, 0x50, 0, 0, 0, 0,
      ];
      final jpgBytes = [0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0];

      expect(CoverImageSearchService.detectExtension(pngBytes), 'png');
      expect(CoverImageSearchService.detectExtension(webpBytes), 'webp');
      expect(CoverImageSearchService.detectExtension(jpgBytes), 'jpg');
      expect(CoverImageSearchService.detectExtension([], 'https://test.com/art.png'), 'png');
    });

    test('pickUnambiguousMatch accepts cross-provider duplicates of the same book and rejects conflicting authors', () {
      final manager = MetadataScraperManager(client: MockClient((_) async => http.Response('{}', 404)));
      final madilogBook = Book(
        id: 'm1',
        filePath: '/tmp/MADILOG.pdf',
        format: BookFormat.pdf,
        fileSize: 100,
        title: 'Madilog',
        createdAt: DateTime.now(),
      );

      final match = manager.pickUnambiguousMatch([
        const MetadataCandidate(
          source: 'Goodreads',
          title: 'Madilog',
          author: 'Tan Malaka',
          synopsis: 'Ditulis di Rajawati...',
          coverUrl: 'https://example.com/madilog.jpg',
        ),
        const MetadataCandidate(
          source: 'Open Library',
          title: 'Madilog',
          author: 'Tan Malaka',
        ),
        const MetadataCandidate(
          source: 'Open Library',
          title: 'Madilog',
        ),
      ], madilogBook);

      expect(match, isNotNull);
      expect(match!.source, 'Goodreads');

      final ambiguous = manager.pickUnambiguousMatch([
        const MetadataCandidate(
          source: 'Goodreads',
          title: 'Madilog',
          author: 'Tan Malaka',
        ),
        const MetadataCandidate(
          source: 'Open Library',
          title: 'Madilog',
          author: 'Penulis Berbeda',
        ),
      ], madilogBook);

      expect(ambiguous, isNull);
    });

    test('searchWithDiagnostics generates Smart Merged candidate when 2+ candidates found', () async {
      final client = MockClient((request) async {
        if (request.url.host == 'www.googleapis.com') {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'volumeInfo': {
                    'title': 'Madilog',
                    'authors': ['Tan Malaka'],
                    'publisher': 'Puspa Swara',
                    'publishedDate': '2000',
                    'pageCount': 400,
                    'industryIdentifiers': [
                      {'type': 'ISBN_13', 'identifier': '9789791682855'},
                    ],
                    'categories': ['Philosophy', 'Politics'],
                    'imageLinks': {
                      'thumbnail': 'https://books.google.com/madilog.jpg',
                    },
                    'description': 'Short description.',
                  },
                },
              ],
            }),
            200,
          );
        }
        if (request.url.host == 'www.goodreads.com' &&
            request.url.path == '/book/auto_complete') {
          return http.Response(
            jsonEncode([
              {
                'bookId': '12345',
                'bookTitleBare': 'Madilog',
                'numPages': 420,
                'imageUrl': 'https://i.gr-assets.com/books/madilog_gr.jpg',
                'author': {'name': 'Tan Malaka'},
                'description': {
                  'html': '<p>Very detailed and long synopsis of Madilog by Tan Malaka that exceeds Google Books description.</p>',
                },
              },
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      });

      final manager = MetadataScraperManager(client: client);
      final book = Book(
        id: 'madilog-smart',
        filePath: '/books/madilog.pdf',
        format: BookFormat.pdf,
        fileSize: 1000,
        title: 'Madilog',
        createdAt: DateTime.now(),
      );

      final outcome = await manager.searchWithDiagnostics(book);
      // Expect Smart Merge + Google Books + Goodreads
      expect(outcome.candidates.length, greaterThanOrEqualTo(2));
      final top = outcome.candidates.first;
      expect(top.source, contains('Smart Merge'));
      expect(top.title, 'Madilog');
      expect(top.author, 'Tan Malaka');
      expect(top.publisher, 'Puspa Swara');
      expect(top.releaseYear, 2000);
      expect(top.isbn, '9789791682855');
      expect(top.pageCount, 420); // took max page count
      expect(top.genres, contains('Philosophy'));
      expect(top.synopsis, contains('Very detailed and long synopsis'));
    });
  });

  group('ExternalFileService', () {
    late Directory tempDir;

    setUp(() async {
      tempDir =
          await Directory.systemTemp.createTemp('my_library_external_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('handles getInitialFile and prepareBookForPath', () async {
      const channel = MethodChannel('com.mylibrary.tablet/open_file');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getInitialFile') {
          return '/tmp/test_book.pdf';
        }
        return null;
      });

      final initial = await ExternalFileService.getInitialFile();
      expect(initial, '/tmp/test_book.pdf');

      final dbHelper = DatabaseHelper(
        dbPathOverride: p.join(tempDir.path, 'open_file_test.db'),
      );
      final repo = BookRepository(
        dbHelper,
        coversDirOverride: p.join(tempDir.path, 'covers'),
      );

      final samplePdf = File(p.join(tempDir.path, 'Catatan Buat Emak.pdf'));
      await samplePdf.writeAsString('Dummy PDF content');

      // In default standalone mode (SumatraPDF style), file is NOT added to DB
      final prepared =
          await ExternalFileService.prepareBookForPath(repo, samplePdf.path);
      expect(prepared, isNotNull);
      expect(prepared!.title, 'Catatan Buat Emak');
      expect(prepared.format, BookFormat.pdf);
      expect(prepared.filePath, samplePdf.path);
      expect(prepared.id.startsWith('ext_'), isTrue);

      final inDbStandalone = await repo.getBookByPath(samplePdf.path);
      expect(inDbStandalone, isNull,
          reason: 'Default standalone mode must not insert into books table');

      // Standalone progress & bookmarks persistence
      await repo.saveExternalProgress(samplePdf.path, 42);
      final savedProgress = await repo.getExternalProgress(samplePdf.path);
      expect(savedProgress, 42);

      final bm = await repo.toggleExternalBookmark(samplePdf.path, 42,
          note: 'style:celestial_blue');
      expect(bm.pageNumber, 42);
      expect(bm.note, 'style:celestial_blue');

      var bms = await repo.getExternalBookmarks(samplePdf.path);
      expect(bms.length, 1);

      await repo.updateExternalBookmarkNote(
          samplePdf.path, bm.id, 'style:kraft_paper');
      bms = await repo.getExternalBookmarks(samplePdf.path);
      expect(bms.first.note, 'style:kraft_paper');

      // Now enable add_external_to_library:
      await repo.setSetting('add_external_to_library', 'true');
      final secondPdf = File(p.join(tempDir.path, 'Buku Baru.pdf'));
      await secondPdf.writeAsString('Dummy content');

      final preparedImport =
          await ExternalFileService.prepareBookForPath(repo, secondPdf.path);
      expect(preparedImport, isNotNull);

      final inDb = await repo.getBookByPath(secondPdf.path);
      expect(inDb, isNotNull);
      expect(inDb!.title, 'Buku Baru');

      // Promote bookmarks when standalone book is saved to library
      await repo.promoteExternalBookmarksToBook(samplePdf.path, inDb.id);
      final promotedBms = await repo.getBookmarks(inDb.id);
      expect(promotedBms.length, 1);
      expect(promotedBms.first.pageNumber, 42);

      // Delete external bookmark
      await repo.deleteExternalBookmark(samplePdf.path, bm.id);
      final emptyBms = await repo.getExternalBookmarks(samplePdf.path);
      expect(emptyBms.isEmpty, isTrue);

      // Non-ebook files (like .xapk, .apk, .zip, etc.) must be strictly rejected
      final nonEbook = File(p.join(tempDir.path, 'sample_app.xapk'));
      await nonEbook.writeAsString('Dummy XAPK content');
      final rejected =
          await ExternalFileService.prepareBookForPath(repo, nonEbook.path);
      expect(rejected, isNull);

      // Custom bookmark image collection management
      final customSample = File(p.join(tempDir.path, 'my_custom_card.png'));
      await customSample.writeAsString('PNG bytes');
      final savedCustomPath =
          await repo.addCustomBookmarkImage(customSample.path);
      var customList = await repo.getCustomBookmarkCollection();
      expect(customList.length, 1);
      expect(customList.first, equals(savedCustomPath));

      await repo.removeCustomBookmarkImage(savedCustomPath);
      customList = await repo.getCustomBookmarkCollection();
      expect(customList.isEmpty, isTrue);

      await dbHelper.close();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
  });
}

