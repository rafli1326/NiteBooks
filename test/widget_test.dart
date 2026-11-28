import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_library/app.dart';
import 'package:my_library/data/database_helper.dart';
import 'package:my_library/models/book.dart';
import 'package:my_library/providers/library_providers.dart';
import 'package:my_library/ui/library/bookshelf_view.dart';
import 'package:my_library/ui/library/grid_poster_view.dart';
import 'package:my_library/ui/library/library_screen.dart';
import 'package:my_library/ui/library/master_detail_view.dart';
import 'package:my_library/ui/library/widgets/book_cover_widget.dart';
import 'package:my_library/ui/reader/page_curl_widget.dart';
import 'package:my_library/ui/reader/reader_overlays.dart';
import 'package:my_library/ui/reader/reader_screen.dart';
import 'package:my_library/ui/reader/widgets/physical_bookmark_card.dart';
import 'package:my_library/ui/theme/app_theme.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final sampleBooks = [
    Book(
      id: 'b1',
      filePath: '/books/laskar.epub',
      format: BookFormat.epub,
      fileSize: 1024,
      title: 'Laskar Pelangi',
      author: 'Andrea Hirata',
      pageCount: 529,
      currentPage: 120,
      genres: const ['Fiksi'],
      synopsis: 'Kisah anak-anak Belitung.',
      createdAt: DateTime(2026, 1, 1),
    ),
    Book(
      id: 'b2',
      filePath: '/books/manga.cbz',
      format: BookFormat.cbz,
      fileSize: 2048,
      title: 'Slam Dunk',
      author: 'Takehiko Inoue',
      pageCount: 190,
      readingDirection: ReadingDirection.rtl,
      genres: const ['Sports', 'Manga'],
      createdAt: DateTime(2026, 1, 2),
    ),
  ];

  testWidgets('BookshelfView, GridPosterView, and MasterDetailView render cleanly on tablet',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkLibraryTheme(),
        home: Scaffold(
          body: BookshelfView(
            books: sampleBooks,
            shelfStyle: ShelfStyle.walnutDark,
            onOpenBook: (_) {},
            onOpenActions: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('Laskar Pelangi'), findsWidgets);
    expect(find.text('Slam Dunk'), findsWidgets);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkLibraryTheme(),
        home: Scaffold(
          body: GridPosterView(
            books: sampleBooks,
            scale: 1.0,
            onScaleChanged: (_) {},
            onOpenBook: (_) {},
            onOpenActions: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('2 buku'), findsOneWidget);
    expect(find.text('Laskar Pelangi'), findsWidgets);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkLibraryTheme(),
        home: Scaffold(
          body: MasterDetailView(
            books: sampleBooks,
            selectedBookId: 'b1',
            onSelectBook: (_) {},
            onOpenBook: (_) {},
            onEditMetadata: (_) {},
            onAutoMetadata: (_) {},
            onDeleteBook: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('Kisah anak-anak Belitung.'), findsOneWidget);
    expect(find.text('Lanjut Baca (Hal. 121)'), findsOneWidget);
  });

  testWidgets(
      'PageCurlReader displays solo cover first, then dual-page spreads LTR',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    int currentPage = 0;
    final builtSlots = <int, PageSpreadSlot>{};

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return PageCurlReader(
                pageCount: 6,
                currentPage: currentPage,
                readingDirection: ReadingDirection.ltr,
                paperColor: ReaderPaletteMode.sepia.paperColor,
                gutterColor: ReaderPaletteMode.sepia.gutterColor,
                onToggleHud: () {},
                onPageChanged: (p) => setState(() => currentPage = p),
                pageBuilder: (ctx, index) {
                  builtSlots[index] = PageSpreadSlot.of(ctx);
                  return SizedBox.expand(
                    key: ValueKey('page_box_$index'),
                    child: Center(child: Text('PAGE_$index')),
                  );
                },
              );
            },
          ),
        ),
      ),
    );

    // Page 1 (index 0) displays alone as centered cover.
    expect(find.text('PAGE_0'), findsOneWidget);
    expect(find.text('PAGE_1'), findsNothing);
    expect(builtSlots[0], PageSpreadSlot.single);
    final coverRect = tester.getRect(find.byKey(const ValueKey('page_box_0')));
    expect(coverRect.left, 320.0);
    expect(coverRect.right, 960.0);

    // Tap right edge to flip from cover (0) to first 2-page spread (1 & 2).
    await tester.tapAt(const Offset(1200, 400));
    await tester.pumpAndSettle();

    expect(currentPage, 1);
    expect(find.text('PAGE_0'), findsNothing);
    expect(find.text('PAGE_1'), findsOneWidget);
    expect(find.text('PAGE_2'), findsOneWidget);
    expect(builtSlots[1], PageSpreadSlot.left);
    expect(builtSlots[2], PageSpreadSlot.right);

    // Facing pages meet flush at the center spine (width / 2 = 640.0).
    final leftRect = tester.getRect(find.byKey(const ValueKey('page_box_1')));
    final rightRect = tester.getRect(find.byKey(const ValueKey('page_box_2')));
    expect(leftRect.left, 0.0);
    expect(leftRect.right, 640.0);
    expect(rightRect.left, 640.0);
    expect(rightRect.right, 1280.0);
    expect(leftRect.right, rightRect.left);

    // Tap right edge again to advance (+2) to 3 & 4.
    await tester.tapAt(const Offset(1200, 400));
    await tester.pumpAndSettle();

    expect(currentPage, 3);
    expect(find.text('PAGE_3'), findsOneWidget);
    expect(find.text('PAGE_4'), findsOneWidget);
    expect(builtSlots[3], PageSpreadSlot.left);
    expect(builtSlots[4], PageSpreadSlot.right);

    // Tap left edge to step back (-2) to 1 & 2, then (-1) back to solo cover 0.
    await tester.tapAt(const Offset(60, 400));
    await tester.pumpAndSettle();
    expect(currentPage, 1);
    expect(find.text('PAGE_1'), findsOneWidget);
    expect(find.text('PAGE_2'), findsOneWidget);

    await tester.tapAt(const Offset(60, 400));
    await tester.pumpAndSettle();
    expect(currentPage, 0);
    expect(find.text('PAGE_0'), findsOneWidget);
    expect(find.text('PAGE_1'), findsNothing);
    expect(builtSlots[0], PageSpreadSlot.single);

    // Step forward to page 1, then rotate to portrait single-page mode.
    await tester.tapAt(const Offset(1200, 400));
    await tester.pumpAndSettle();
    expect(currentPage, 1);

    tester.view.physicalSize = const Size(600, 900);
    await tester.pumpAndSettle();
    expect(find.text('PAGE_1'), findsOneWidget);
    expect(find.text('PAGE_2'), findsNothing);
    expect(builtSlots[1], PageSpreadSlot.single);
  });

  testWidgets('PageCurlReader handles solo cover and RTL manga direction',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    int currentPage = 0;
    final builtSlots = <int, PageSpreadSlot>{};

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return PageCurlReader(
                pageCount: 6,
                currentPage: currentPage,
                readingDirection: ReadingDirection.rtl,
                paperColor: ReaderPaletteMode.day.paperColor,
                gutterColor: ReaderPaletteMode.day.gutterColor,
                onToggleHud: () {},
                onPageChanged: (p) => setState(() => currentPage = p),
                pageBuilder: (ctx, index) {
                  builtSlots[index] = PageSpreadSlot.of(ctx);
                  return SizedBox.expand(
                    key: ValueKey('manga_box_$index'),
                    child: Center(child: Text('MANGA_$index')),
                  );
                },
              );
            },
          ),
        ),
      ),
    );

    // Cover page 0 is shown alone even in RTL manga mode.
    expect(find.text('MANGA_0'), findsOneWidget);
    expect(find.text('MANGA_1'), findsNothing);
    expect(builtSlots[0], PageSpreadSlot.single);

    // In RTL, tap left edge flips forward (+1) to spread 1 (right) & 2 (left).
    await tester.tapAt(const Offset(60, 400));
    await tester.pumpAndSettle();

    expect(currentPage, 1);
    expect(find.text('MANGA_1'), findsOneWidget);
    expect(find.text('MANGA_2'), findsOneWidget);
    expect(builtSlots[1], PageSpreadSlot.right);
    expect(builtSlots[2], PageSpreadSlot.left);

    final rightPageRect =
        tester.getRect(find.byKey(const ValueKey('manga_box_1')));
    final leftPageRect =
        tester.getRect(find.byKey(const ValueKey('manga_box_2')));
    expect(rightPageRect.left, 640.0);
    expect(rightPageRect.right, 1280.0);
    expect(leftPageRect.left, 0.0);
    expect(leftPageRect.right, 640.0);
    expect(leftPageRect.right, rightPageRect.left);

    // Tap left edge again (+2) to 3 & 4, then right edge twice back to 0.
    await tester.tapAt(const Offset(60, 400));
    await tester.pumpAndSettle();
    expect(currentPage, 3);
    expect(find.text('MANGA_3'), findsOneWidget);
    expect(find.text('MANGA_4'), findsOneWidget);

    await tester.tapAt(const Offset(1200, 400));
    await tester.pumpAndSettle();
    expect(currentPage, 1);

    await tester.tapAt(const Offset(1200, 400));
    await tester.pumpAndSettle();
    expect(currentPage, 0);
    expect(find.text('MANGA_0'), findsOneWidget);
    expect(find.text('MANGA_1'), findsNothing);
  });

  testWidgets(
      'PageCurlReader curls active leaf over center spine leaving opposite page static',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    int currentPage = 1;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return PageCurlReader(
                pageCount: 10,
                currentPage: currentPage,
                readingDirection: ReadingDirection.ltr,
                paperColor: ReaderPaletteMode.day.paperColor,
                gutterColor: ReaderPaletteMode.day.gutterColor,
                onToggleHud: () {},
                onPageChanged: (p) => setState(() => currentPage = p),
                pageBuilder: (ctx, index) {
                  return SizedBox.expand(
                    key: ValueKey('leaf_box_$index'),
                    child: Center(child: Text('LEAF_$index')),
                  );
                },
              );
            },
          ),
        ),
      ),
    );

    // Initial facing spread: 1 on left, 2 on right
    expect(find.text('LEAF_1'), findsOneWidget);
    expect(find.text('LEAF_2'), findsOneWidget);

    // Tap right edge to initiate leaf flip over the center spine
    await tester.tapAt(const Offset(1200, 400));
    // Mid-curl (Phase 1): Left page (LEAF_1) remains completely visible & static
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('LEAF_1'), findsOneWidget);
    final leftRect = tester.getRect(find.byKey(const ValueKey('leaf_box_1')));
    expect(leftRect.left, 0.0);
    expect(leftRect.right, 640.0);

    // Complete the animation to spread 3 & 4
    await tester.pumpAndSettle();

    expect(currentPage, 3);
    expect(find.text('LEAF_3'), findsOneWidget);
    expect(find.text('LEAF_4'), findsOneWidget);
  });

  testWidgets(
      'PageCurlReader centers cover and aligns facing spread slots flush at spine',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    late Uint8List portraitPng;
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawRect(
        const ui.Rect.fromLTWH(0, 0, 200, 400),
        ui.Paint()..color = const Color(0xFF336699),
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(200, 400);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      portraitPng = data!.buffer.asUint8List();
    });

    int currentPage = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return PageCurlReader(
                pageCount: 4,
                currentPage: currentPage,
                readingDirection: ReadingDirection.ltr,
                paperColor: ReaderPaletteMode.sepia.paperColor,
                gutterColor: ReaderPaletteMode.sepia.gutterColor,
                onToggleHud: () {},
                onPageChanged: (p) => setState(() => currentPage = p),
                pageBuilder: (ctx, index) {
                  final slot = PageSpreadSlot.of(ctx);
                  final alignment = switch (slot) {
                    PageSpreadSlot.left => Alignment.centerRight,
                    PageSpreadSlot.right => Alignment.centerLeft,
                    PageSpreadSlot.single => Alignment.center,
                  };
                  final padding = switch (slot) {
                    PageSpreadSlot.left =>
                      const EdgeInsets.fromLTRB(8, 8, 0, 8),
                    PageSpreadSlot.right =>
                      const EdgeInsets.fromLTRB(0, 8, 8, 8),
                    PageSpreadSlot.single => const EdgeInsets.all(8),
                  };
                  return Padding(
                    padding: padding,
                    child: SizedBox.expand(
                      key: ValueKey('raster_slot_$index'),
                      child: Image.memory(
                        portraitPng,
                        fit: BoxFit.contain,
                        alignment: alignment,
                        gaplessPlayback: true,
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsOneWidget);
    final coverImage = tester.widget<Image>(find.byType(Image).first);
    expect(coverImage.alignment, Alignment.center);
    expect(coverImage.fit, BoxFit.contain);

    // Flip to facing spread (pages 2 & 3 -> indices 1 & 2).
    await tester.tapAt(const Offset(1200, 400));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();

    final leftImageRect =
        tester.getRect(find.byKey(const ValueKey('raster_slot_1')));
    final rightImageRect =
        tester.getRect(find.byKey(const ValueKey('raster_slot_2')));
    expect(leftImageRect.right, 640.0);
    expect(rightImageRect.left, 640.0);
    expect(leftImageRect.right, rightImageRect.left);

    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    expect(images, hasLength(2));
    expect(images[0].alignment, Alignment.centerRight);
    expect(images[1].alignment, Alignment.centerLeft);
  });

  testWidgets(
      'PageCurlReader supports haveCover: false and spineInterval spacing',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    int currentPage = 0;
    final builtSlots = <int, PageSpreadSlot>{};

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return PageCurlReader(
                pageCount: 6,
                currentPage: currentPage,
                haveCover: false,
                spineInterval: 24.0,
                readingDirection: ReadingDirection.ltr,
                paperColor: ReaderPaletteMode.sepia.paperColor,
                gutterColor: ReaderPaletteMode.sepia.gutterColor,
                onToggleHud: () {},
                onPageChanged: (p) => setState(() => currentPage = p),
                pageBuilder: (ctx, index) {
                  builtSlots[index] = PageSpreadSlot.of(ctx);
                  return SizedBox.expand(
                    key: ValueKey('page_box_$index'),
                    child: Center(child: Text('PAGE_$index')),
                  );
                },
              );
            },
          ),
        ),
      ),
    );

    // haveCover: false means page 0 and 1 are immediately paired on the first spread.
    expect(find.text('PAGE_0'), findsOneWidget);
    expect(find.text('PAGE_1'), findsOneWidget);
    expect(builtSlots[0], PageSpreadSlot.left);
    expect(builtSlots[1], PageSpreadSlot.right);

    // Spine interval of 24px: left page width is (1280 - 24) / 2 = 628, right page starts at 628 + 24 = 652
    final leftRect = tester.getRect(find.byKey(const ValueKey('page_box_0')));
    final rightRect = tester.getRect(find.byKey(const ValueKey('page_box_1')));
    expect(leftRect.left, 0.0);
    expect(leftRect.right, 628.0);
    expect(rightRect.left, 652.0);
    expect(rightRect.right, 1280.0);
    expect(rightRect.left - leftRect.right, 24.0);
  });

  testWidgets(
      'ReaderSettingsPanel allows toggling haveCover and spineInterval',
      (tester) async {
    bool cover = true;
    double spine = 0.0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkLibraryTheme(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return ReaderSettingsPanel(
                isEpub: false,
                palette: ReaderPaletteMode.darkOriginal,
                fontSize: 18,
                lineHeight: 1.5,
                margin: 24,
                brightness: 0.7,
                readingDirection: ReadingDirection.ltr,
                haveCover: cover,
                onHaveCoverChanged: (v) => setState(() => cover = v),
                spineInterval: spine,
                onSpineIntervalChanged: (v) => setState(() => spine = v),
                onPaletteChanged: (_) {},
                onFontSizeChanged: (_) {},
                onLineHeightChanged: (_) {},
                onMarginChanged: (_) {},
                onBrightnessChanged: (_) {},
                onDirectionChanged: (_) {},
              );
            },
          ),
        ),
      ),
    );

    expect(find.text('Sampul Halaman 1'), findsOneWidget);
    expect(find.text('Solo'), findsOneWidget);
    expect(find.text('Ganda'), findsOneWidget);
    expect(find.text('Celah Punggung'), findsOneWidget);
    expect(find.text('Rapat'), findsOneWidget);
    expect(find.text('Kecil'), findsOneWidget);
    expect(find.text('Lebar'), findsOneWidget);

    await tester.tap(find.text('Ganda'));
    await tester.pumpAndSettle();
    expect(cover, isFalse);

    await tester.tap(find.text('Lebar'));
    await tester.pumpAndSettle();
    expect(spine, 24.0);
  });

  testWidgets(
      'ReaderSettingsPanel allows choosing paperSize for EPUB (Buku, A5, Saku, Penuh)',
      (tester) async {
    EpubPaperSize selectedSize = EpubPaperSize.book;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkLibraryTheme(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return ReaderSettingsPanel(
                isEpub: true,
                palette: ReaderPaletteMode.darkOriginal,
                fontSize: 18,
                lineHeight: 1.5,
                margin: 24,
                brightness: 0.7,
                readingDirection: ReadingDirection.ltr,
                paperSize: selectedSize,
                onPaperSizeChanged: (ps) => setState(() => selectedSize = ps),
                onPaletteChanged: (_) {},
                onFontSizeChanged: (_) {},
                onLineHeightChanged: (_) {},
                onMarginChanged: (_) {},
                onBrightnessChanged: (_) {},
                onDirectionChanged: (_) {},
              );
            },
          ),
        ),
      ),
    );

    expect(find.text('Ukuran Kertas'), findsOneWidget);
    expect(find.text('Buku'), findsOneWidget);
    expect(find.text('A5'), findsOneWidget);
    expect(find.text('Saku'), findsOneWidget);
    expect(find.text('Penuh'), findsOneWidget);

    await tester.tap(find.text('A5'));
    await tester.pumpAndSettle();
    expect(selectedSize, EpubPaperSize.a5);

    await tester.tap(find.text('Saku'));
    await tester.pumpAndSettle();
    expect(selectedSize, EpubPaperSize.pocket);
  });

  testWidgets(
      'ReaderScreen persists settings across files and renders EPUB without overflow',
      (tester) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;

    tester.view.physicalSize = const Size(700, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    late Directory tempDir;
    late String epub1Path;
    late String epub2Path;
    late DatabaseHelper dbHelper;
    late Book book1;
    late Book book2;

    await tester.runAsync(() async {
      tempDir =
          await Directory.systemTemp.createTemp('my_library_reader_widget_');

      Future<String> buildSampleEpub(String fileName, String title) async {
        final path = p.join(tempDir.path, fileName);
        final paragraphs = List.generate(
          18,
          (i) =>
              '<p>Paragraf ${i + 1}: Kenyang tiadalah mengandung arti lapar menurut dialektika. '
              'Sebaliknya pikiran yang terlatih membandingkan gejala alam serta sosial secara jernih.</p>',
        ).join('\n');
        final archive = Archive()
          ..addFile(ArchiveFile.string('mimetype', 'application/epub+zip'))
          ..addFile(ArchiveFile.string(
            'META-INF/container.xml',
            '<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>',
          ))
          ..addFile(ArchiveFile.string(
            'OEBPS/content.opf',
            '<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="2.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>$title</dc:title><dc:creator>Tan Malaka</dc:creator></metadata><manifest><item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="ch1"/></spine></package>',
          ))
          ..addFile(ArchiveFile.string(
            'OEBPS/ch1.xhtml',
            '<html><body><h1>$title</h1>$paragraphs</body></html>',
          ));
        await File(path).writeAsBytes(ZipEncoder().encode(archive));
        return path;
      }

      epub1Path = await buildSampleEpub('book1.epub', 'Madilog');
      epub2Path = await buildSampleEpub('book2.epub', 'Naar de Republiek');
      dbHelper = DatabaseHelper(
        dbPathOverride: p.join(tempDir.path, 'reader_widget.db'),
      );

      book1 = Book(
        id: 'b-epub-1',
        filePath: epub1Path,
        format: BookFormat.epub,
        fileSize: 4096,
        title: 'Madilog',
        createdAt: DateTime(2026, 1, 1),
      );
      book2 = Book(
        id: 'b-epub-2',
        filePath: epub2Path,
        format: BookFormat.epub,
        fileSize: 4096,
        title: 'Naar de Republiek',
        createdAt: DateTime(2026, 1, 2),
      );

      final db = await dbHelper.database;
      await db.insert('books', book1.toMap());
      await db.insert('books', book2.toMap());
    });

    addTearDown(() async {
      await tester.runAsync(() async {
        await dbHelper.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
    });

    Future<void> pumpUntilLoaded() async {
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
        if (find.textContaining('Paragraf 1:').evaluate().isNotEmpty) {
          break;
        }
      }
      await tester.pumpAndSettle();
    }

    void expectNoEpubClipping() {
      final scrollViews = find.byType(SingleChildScrollView);
      expect(scrollViews, findsWidgets);
      for (final element in scrollViews.evaluate()) {
        final svFinder = find.byElementPredicate((e) => e == element);
        final colFinder = find.descendant(
          of: svFinder,
          matching: find.byType(Column),
        );
        final viewportH = tester.getSize(svFinder).height;
        final contentH = tester.getSize(colFinder.first).height;
        expect(
          contentH,
          lessThanOrEqualTo(viewportH),
          reason: 'EPUB content clipped: $contentH > $viewportH',
        );
      }
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseHelperProvider.overrideWithValue(dbHelper),
        ],
        child: MaterialApp(
          theme: AppTheme.darkLibraryTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.2),
            ),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ReaderScreen(book: book1),
                      ),
                    ),
                    child: const Text('Buka Buku 1'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ReaderScreen(book: book2),
                      ),
                    ),
                    child: const Text('Buka Buku 2'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open Book 1 under 1.2x text scale: must render EPUB without overflow or clipping.
    await tester.tap(find.text('Buka Buku 1'));
    await tester.pump();
    await pumpUntilLoaded();
    expect(tester.takeException(), isNull);
    final bodyTextFinder = find.textContaining('Paragraf 1:');
    expect(bodyTextFinder, findsOneWidget);
    expect(tester.widget<Text>(bodyTextFinder).textAlign, TextAlign.justify);
    expectNoEpubClipping();

    // Toggle HUD & open ReaderSettingsPanel.
    await tester.tapAt(const Offset(350, 480));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();

    // Change palette to Dark and increase font size slider (index 1), then pop immediately.
    await tester.tap(find.text(ReaderPaletteMode.dark.label.split(' ').first));
    await tester.pump();
    await tester.drag(find.byType(Slider).at(1), const Offset(80, 0));
    await tester.pump();
    expect(find.text('Ukuran Font (18 pt)'), findsNothing);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    expect(tester.takeException(), isNull);

    // Reopen a different book in landscape dual-spread and verify persistence + zero clipping.
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Buka Buku 2'));
    await tester.pump();
    await pumpUntilLoaded();
    expect(tester.takeException(), isNull);
    expectNoEpubClipping();

    // Turn page forward in landscape dual-spread and verify both spread halves fit cleanly.
    await tester.tapAt(const Offset(1220, 400));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expectNoEpubClipping();

    final readerScaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
    expect(
      readerScaffold.backgroundColor,
      ReaderPaletteMode.dark.paperColor,
    );

    await tester.tapAt(const Offset(640, 400));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    expect(find.text('Ukuran Font (18 pt)'), findsNothing);

    // Close Book 2 cleanly before ProviderScope teardown.
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Book covers adapt dynamically to image aspect ratios without cropping',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(CoverDimensionCache.clear);

    late Directory tempDir;
    late String widePath;
    late String slimPath;

    await tester.runAsync(() async {
      tempDir = await Directory.systemTemp.createTemp('my_library_covers_');
      Future<String> writePng(String name, int w, int h) async {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas.drawRect(
          ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
          ui.Paint()..color = const Color(0xFFCC8844),
        );
        final picture = recorder.endRecording();
        final image = await picture.toImage(w, h);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        picture.dispose();
        final filePath = p.join(tempDir.path, name);
        await File(filePath).writeAsBytes(bytes!.buffer.asUint8List());
        return filePath;
      }

      widePath = await writePng('wide.png', 200, 160); // 1.25 aspect ratio
      slimPath = await writePng('slim.png', 100, 200); // 0.50 aspect ratio
    });

    addTearDown(() async {
      await tester.runAsync(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
    });

    final wideBook = Book(
      id: 'w1',
      filePath: '/books/wide.pdf',
      format: BookFormat.pdf,
      fileSize: 1000,
      title: 'Wide Cover Book',
      coverImagePath: widePath,
      createdAt: DateTime(2026, 1, 1),
    );
    final slimBook = Book(
      id: 's1',
      filePath: '/books/slim.cbz',
      format: BookFormat.cbz,
      fileSize: 1000,
      title: 'Slim Manga Book',
      coverImagePath: slimPath,
      createdAt: DateTime(2026, 1, 2),
    );
    final books = [wideBook, slimBook];

    // 1. BookshelfView resolves uncached ratios asynchronously & adapts frame geometry per book
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkLibraryTheme(),
        home: Scaffold(
          body: BookshelfView(
            books: books,
            shelfStyle: ShelfStyle.walnutDark,
            onOpenBook: (_) {},
            onOpenActions: (_) {},
          ),
        ),
      ),
    );
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
      if (CoverDimensionCache.cachedAspectRatio(widePath) != null &&
          CoverDimensionCache.cachedAspectRatio(slimPath) != null) {
        break;
      }
    }
    await tester.pumpAndSettle();

    final wideSizeShelf =
        tester.getSize(find.byType(BookCoverWidget).at(0));
    final slimSizeShelf =
        tester.getSize(find.byType(BookCoverWidget).at(1));
    expect(
      wideSizeShelf.width / wideSizeShelf.height,
      closeTo(1.25, 0.05),
    );
    expect(
      slimSizeShelf.width / slimSizeShelf.height,
      closeTo(0.50, 0.05),
    );

    // Covers render with BoxFit.contain inside dynamically sized frames
    for (final imageWidget in tester.widgetList<Image>(find.byType(Image))) {
      expect(imageWidget.fit, BoxFit.contain);
    }

    // 2. GridPosterView preserves exact cover aspect ratio per item
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkLibraryTheme(),
        home: Scaffold(
          body: GridPosterView(
            books: books,
            scale: 1.0,
            onScaleChanged: (_) {},
            onOpenBook: (_) {},
            onOpenActions: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final wideSizeGrid = tester.getSize(find.byType(BookCoverWidget).at(0));
    final slimSizeGrid = tester.getSize(find.byType(BookCoverWidget).at(1));
    expect(
      wideSizeGrid.width / wideSizeGrid.height,
      closeTo(1.25, 0.05),
    );
    expect(
      slimSizeGrid.width / slimSizeGrid.height,
      closeTo(0.50, 0.05),
    );

    // 3. MasterDetailView hero poster respects wide aspect ratio without cropping
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkLibraryTheme(),
        home: Scaffold(
          body: MasterDetailView(
            books: books,
            selectedBookId: 'w1',
            onSelectBook: (_) {},
            onOpenBook: (_) {},
            onEditMetadata: (_) {},
            onAutoMetadata: (_) {},
            onDeleteBook: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final heroCoverSize =
        tester.getSize(find.byType(BookCoverWidget).last);
    expect(
      heroCoverSize.width / heroCoverSize.height,
      closeTo(1.25, 0.05),
    );
  });

  testWidgets('All ShelfStyle presets paint cleanly without errors',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    expect(ShelfStyle.values, containsAll(const [
      ShelfStyle.warmOak,
      ShelfStyle.walnutDark,
      ShelfStyle.modernMinimal,
      ShelfStyle.slateDark,
      ShelfStyle.slateLight,
    ]));
    expect(ShelfStyle.slateLight.label, 'Modern Slate Terang');

    for (final style in ShelfStyle.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkLibraryTheme(),
          home: Scaffold(
            body: BookshelfView(
              books: sampleBooks,
              shelfStyle: style,
              onOpenBook: (_) {},
              onOpenActions: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Failed on $style');
      expect(find.text('Laskar Pelangi'), findsWidgets);
    }
  });

  testWidgets('LibraryScreen minimalist header consolidates filters without chip clutter',
      (tester) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    late Directory tempDir;
    late DatabaseHelper dbHelper;

    await tester.runAsync(() async {
      tempDir =
          await Directory.systemTemp.createTemp('my_library_header_widget_');
      dbHelper = DatabaseHelper(
        dbPathOverride: p.join(tempDir.path, 'header_widget.db'),
      );
      final db = await dbHelper.database;
      for (final b in sampleBooks) {
        await db.insert('books', b.toMap());
      }
      await db.insert('settings', {
        'key': 'shelf_style',
        'value': ShelfStyle.modernMinimal.name,
      });
    });

    addTearDown(() async {
      await tester.runAsync(() async {
        await dbHelper.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
    });

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseHelperProvider.overrideWithValue(dbHelper),
        ],
        child: MaterialApp(
          theme: AppTheme.darkLibraryTheme(),
          home: const LibraryScreen(),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('My Library'), findsOneWidget);
    expect(find.byType(FilterChip), findsNothing);
    expect(find.byKey(const Key('header_filter_button')), findsOneWidget);
    expect(find.text('Laskar Pelangi'), findsWidgets);
    expect(find.text('Slam Dunk'), findsWidgets);

    // Narrow mobile/portrait check renders cleanly with zero overflow
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();

    // Open minimalist filter & sort modal
    await tester.tap(find.byKey(const Key('header_filter_button')));
    await tester.pumpAndSettle();

    expect(find.text('Filter & Urutkan'), findsOneWidget);
    expect(find.text('FORMAT'), findsOneWidget);
    expect(find.text('GENRE'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('EPUB'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Fiksi'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byIcon(Icons.close_rounded),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('EPUB · Fiksi'), findsOneWidget);
    expect(find.text('Laskar Pelangi'), findsWidgets);
    expect(find.text('Slam Dunk'), findsNothing);

    // Inline quick clear resets format & genre immediately
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('EPUB · Fiksi'), findsNothing);
    expect(find.text('Slam Dunk'), findsWidgets);
  });

  testWidgets(
      'ReaderPaletteMode.darkOriginal keeps PDF colors uninverted and appears in ReaderSettingsPanel',
      (tester) async {
    expect(ReaderPaletteMode.darkOriginal.isDark, isTrue);
    expect(ReaderPaletteMode.darkOriginal.invertPdf, isFalse);
    expect(ReaderPaletteMode.dark.invertPdf, isTrue);
    expect(ReaderPaletteMode.amoled.invertPdf, isTrue);
    expect(ReaderPaletteMode.day.invertPdf, isFalse);
    expect(ReaderPaletteMode.sepia.invertPdf, isFalse);

    ReaderPaletteMode selected = ReaderPaletteMode.sepia;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkLibraryTheme(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return ReaderSettingsPanel(
                isEpub: false,
                palette: selected,
                fontSize: 18,
                lineHeight: 1.5,
                margin: 24,
                brightness: 0.7,
                readingDirection: ReadingDirection.ltr,
                onPaletteChanged: (m) => setState(() => selected = m),
                onFontSizeChanged: (_) {},
                onLineHeightChanged: (_) {},
                onMarginChanged: (_) {},
                onBrightnessChanged: (_) {},
                onDirectionChanged: (_) {},
              );
            },
          ),
        ),
      ),
    );

    expect(find.text('Gelap'), findsOneWidget);
    expect(find.text('Asli'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);
    expect(find.text('Invert'), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Gelap'));
    await tester.pumpAndSettle();
    expect(selected, ReaderPaletteMode.darkOriginal);
    expect(selected.isDark, isTrue);
    expect(selected.invertPdf, isFalse);
  });

  testWidgets(
      'MasterDetailView anchors cover and hero metadata to top edge in dark and light themes',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1280);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    for (final theme in [
      AppTheme.darkLibraryTheme(),
      AppTheme.lightLibraryTheme(),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: MasterDetailView(
              books: sampleBooks,
              selectedBookId: 'b1',
              onSelectBook: (_) {},
              onOpenBook: (_) {},
              onEditMetadata: (_) {},
              onAutoMetadata: (_) {},
              onDeleteBook: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final heroCoverTop = tester.getTopLeft(find.byType(BookCoverWidget).last).dy;
      final heroTitleTop = tester.getTopLeft(find.text('Laskar Pelangi').last).dy;
      expect(heroCoverTop, lessThan(40.0));
      expect(heroTitleTop, lessThan(40.0));
      expect((heroCoverTop - heroTitleTop).abs(), lessThan(4.0));
    }
  });

  testWidgets(
      'MyLibraryApp toggles between dark and light themes across views and persists setting',
      (tester) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    late Directory tempDir;
    late DatabaseHelper dbHelper;

    await tester.runAsync(() async {
      tempDir = await Directory.systemTemp.createTemp('my_library_app_theme_');
      dbHelper = DatabaseHelper(
        dbPathOverride: p.join(tempDir.path, 'app_theme_widget.db'),
      );
      final db = await dbHelper.database;
      for (final b in sampleBooks) {
        await db.insert('books', b.toMap());
      }
    });

    addTearDown(() async {
      await tester.runAsync(() async {
        await dbHelper.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
    });

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseHelperProvider.overrideWithValue(dbHelper),
        ],
        child: const MyLibraryApp(),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(
      Theme.of(tester.element(find.byType(LibraryScreen))).brightness,
      Brightness.dark,
    );

    // Switch to Split Detail view and verify palette button stays available
    await tester.tap(find.byIcon(Icons.view_sidebar_outlined));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('header_theme_button')), findsOneWidget);

    // Switch app theme to Terang via header menu
    await tester.tap(find.byKey(const Key('header_theme_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mode Terang'));
    await tester.pumpAndSettle();

    expect(
      Theme.of(tester.element(find.byType(LibraryScreen))).brightness,
      Brightness.light,
    );
    expect(tester.takeException(), isNull);

    // Verify preference persisted in SQLite settings table
    late List<Map<String, Object?>> savedRows;
    await tester.runAsync(() async {
      final db = await dbHelper.database;
      savedRows = await db.query(
        'settings',
        where: 'key = ?',
        whereArgs: ['app_theme_mode'],
      );
    });
    expect(savedRows.single['value'], AppThemeMode.light.name);

    // Open Pengaturan & Tema dialog and switch back to Gelap
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pengaturan & Tema'));
    await tester.pumpAndSettle();
    for (var i = 0;
        i < 25 && find.byType(AlertDialog).evaluate().isEmpty;
        i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
    }
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Gelap'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      Theme.of(tester.element(find.byType(LibraryScreen))).brightness,
      Brightness.dark,
    );
    await tester.tap(find.text('Tutup'));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'PageCurlReader smoothly animates opening cover to facing spread without background bleed',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    int currentPage = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return PageCurlReader(
                pageCount: 6,
                currentPage: currentPage,
                readingDirection: ReadingDirection.ltr,
                paperColor: ReaderPaletteMode.day.paperColor,
                gutterColor: ReaderPaletteMode.day.gutterColor,
                onToggleHud: () {},
                onPageChanged: (p) => setState(() => currentPage = p),
                pageBuilder: (ctx, index) {
                  return SizedBox.expand(
                    key: ValueKey('anim_leaf_$index'),
                    child: Center(child: Text('ANIM_LEAF_$index')),
                  );
                },
              );
            },
          ),
        ),
      ),
    );

    // Initial state: solo cover 0 centered
    expect(find.text('ANIM_LEAF_0'), findsOneWidget);
    expect(find.text('ANIM_LEAF_1'), findsNothing);
    expect(find.text('ANIM_LEAF_2'), findsNothing);

    final initialCoverRect =
        tester.getRect(find.byKey(const ValueKey('anim_leaf_0')));
    expect(initialCoverRect.left, 320.0);
    expect(initialCoverRect.right, 960.0);

    // Tap right edge to trigger opening flip
    await tester.tapAt(const Offset(1200, 400));
    await tester.pump(); // Process tap event and trigger animation start

    // Phase 1 (progress <= 0.5): Cover 0 is curling, revealing Page 2 underneath.
    // Page 1 is NOT yet on screen (no sticking-out half pages on the left).
    await tester.pump(const Duration(milliseconds: 30));
    expect(find.text('ANIM_LEAF_0'), findsOneWidget);
    expect(find.text('ANIM_LEAF_2'), findsOneWidget);
    expect(find.text('ANIM_LEAF_1'), findsNothing);

    // Phase 2 (progress > 0.5): Page 1 unfolds from spine to left, Page 2 is uncovered on right
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('ANIM_LEAF_1'), findsOneWidget);
    expect(find.text('ANIM_LEAF_2'), findsOneWidget);

    // Settle to completed spread 1 & 2
    await tester.pumpAndSettle();
    expect(currentPage, 1);
    expect(find.text('ANIM_LEAF_0'), findsNothing);
    expect(find.text('ANIM_LEAF_1'), findsOneWidget);
    expect(find.text('ANIM_LEAF_2'), findsOneWidget);

    final leftRect =
        tester.getRect(find.byKey(const ValueKey('anim_leaf_1')));
    final rightRect =
        tester.getRect(find.byKey(const ValueKey('anim_leaf_2')));
    expect(leftRect.left, 0.0);
    expect(leftRect.right, 640.0);
    expect(rightRect.left, 640.0);
    expect(rightRect.right, 1280.0);

    // Now test backward turn: closing spread 1 & 2 back to cover 0
    await tester.tapAt(const Offset(60, 400));
    await tester.pump(); // Process tap event and trigger animation start

    // Phase 1 (backward): Page 1 is curling toward spine, Page 2 is visible
    await tester.pump(const Duration(milliseconds: 30));
    expect(find.text('ANIM_LEAF_1'), findsOneWidget);
    expect(find.text('ANIM_LEAF_2'), findsOneWidget);

    // Phase 2 (backward): Cover 0 is unfolding over Page 2 on right
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('ANIM_LEAF_0'), findsOneWidget);
    expect(find.text('ANIM_LEAF_2'), findsOneWidget);

    // Settle to closed cover 0
    await tester.pumpAndSettle();
    expect(currentPage, 0);
    expect(find.text('ANIM_LEAF_0'), findsOneWidget);
    expect(find.text('ANIM_LEAF_1'), findsNothing);
    expect(find.text('ANIM_LEAF_2'), findsNothing);
  });

  testWidgets(
      'PhysicalBookmarkOverlay anchors to top corner of paper sheet for left and right pages',
      (tester) async {
    final leftBm = Bookmark(
      id: 'bm-left',
      bookId: 'b1',
      pageNumber: 1,
      createdAt: DateTime.now(),
    );
    final rightBm = Bookmark(
      id: 'bm-right',
      bookId: 'b1',
      pageNumber: 2,
      createdAt: DateTime.now(),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 500,
              height: 700,
              child: Stack(
                children: [
                  PhysicalBookmarkOverlay(
                    key: const ValueKey('overlay-left'),
                    bookmark: leftBm,
                    pageNumber: 1,
                    isLeft: true,
                    topOffset: 10,
                    edgePadding: 20,
                    onTapThemePicker: () {},
                    onRemoveBookmark: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final leftPos = tester.widget<Positioned>(
      find.descendant(
        of: find.byKey(const ValueKey('overlay-left')),
        matching: find.byType(Positioned),
      ).first,
    );
    expect(leftPos.top, 10.0);
    expect(leftPos.left, 20.0);
    expect(leftPos.right, isNull);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 500,
              height: 700,
              child: Stack(
                children: [
                  PhysicalBookmarkOverlay(
                    key: const ValueKey('overlay-right'),
                    bookmark: rightBm,
                    pageNumber: 2,
                    isLeft: false,
                    topOffset: 10,
                    edgePadding: 20,
                    onTapThemePicker: () {},
                    onRemoveBookmark: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rightPos = tester.widget<Positioned>(
      find.descendant(
        of: find.byKey(const ValueKey('overlay-right')),
        matching: find.byType(Positioned),
      ).first,
    );
    expect(rightPos.top, 10.0);
    expect(rightPos.right, 20.0);
    expect(rightPos.left, isNull);
  });

  testWidgets(
      'ReaderSettingsPanel allows choosing Librera paper textures and adjusting opacity',
      (tester) async {
    expect(PaperTexturePreset.values.length, 4);
    expect(PaperTexturePreset.fromString('antique'), PaperTexturePreset.antique);
    expect(PaperTexturePreset.fromString('sepia'), PaperTexturePreset.sepia);
    expect(PaperTexturePreset.fromString('manuscript'), PaperTexturePreset.manuscript);
    expect(PaperTexturePreset.fromString('unknown'), PaperTexturePreset.none);

    var currentTexture = PaperTexturePreset.none;
    var currentOpacity = 0.78;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return ReaderSettingsPanel(
                isEpub: true,
                palette: ReaderPaletteMode.sepia,
                texture: currentTexture,
                textureOpacity: currentOpacity,
                fontSize: 18,
                lineHeight: 1.5,
                margin: 24,
                brightness: 0.7,
                readingDirection: ReadingDirection.ltr,
                onPaletteChanged: (_) {},
                onTextureChanged: (t) => setState(() => currentTexture = t),
                onTextureOpacityChanged: (op) => setState(() => currentOpacity = op),
                onFontSizeChanged: (_) {},
                onLineHeightChanged: (_) {},
                onMarginChanged: (_) {},
                onBrightnessChanged: (_) {},
                onDirectionChanged: (_) {},
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify paper texture options are displayed
    expect(find.text('Tekstur Kertas (Librera)'), findsOneWidget);
    expect(find.text('Polos'), findsOneWidget);
    expect(find.text('Antik'), findsOneWidget);
    expect(find.text('Klasik'), findsOneWidget);
    expect(find.text('Manuskrip'), findsOneWidget);

    // When Polos (none) is active, opacity slider is hidden
    expect(find.textContaining('Kepekatan Tekstur'), findsNothing);

    // Tap 'Antik' to switch texture
    await tester.tap(find.text('Antik'));
    await tester.pumpAndSettle();

    expect(currentTexture, PaperTexturePreset.antique);
    expect(find.text('Kepekatan Tekstur (78%)'), findsOneWidget);

    // Tap 'Manuskrip'
    await tester.tap(find.text('Manuskrip'));
    await tester.pumpAndSettle();

    expect(currentTexture, PaperTexturePreset.manuscript);
    expect(tester.takeException(), isNull);
  });
}
