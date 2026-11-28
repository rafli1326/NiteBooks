import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:pdfx/pdfx.dart';

import '../scanner/filename_cleaner.dart';
import 'document_parser.dart';

class PdfParser {
  static Future<ParsedMetadata> extractMetadata(String filePath) async {
    if (!kIsWeb &&
        !(Platform.isAndroid ||
            Platform.isIOS ||
            Platform.isMacOS ||
            Platform.isWindows)) {
      return ParsedMetadata(title: FilenameCleaner.cleanTitle(filePath));
    }

    PdfDocument? doc;
    try {
      doc = await PdfDocument.openFile(filePath);
      final pageCount = doc.pagesCount;
      Uint8List? coverBytes;

      if (pageCount > 0) {
        final page = await doc.getPage(1);
        try {
          const targetWidth = 420.0;
          final ratio = page.width > 0 ? page.height / page.width : 1.4;
          final rendered = await page.render(
            width: targetWidth,
            height: (targetWidth * ratio).clamp(160.0, 1100.0),
            format: PdfPageImageFormat.jpeg,
            backgroundColor: '#FFFFFF',
            quality: 85,
          );
          coverBytes = rendered?.bytes;
        } finally {
          await page.close();
        }
      }

      return ParsedMetadata(
        title: FilenameCleaner.cleanTitle(filePath),
        pageCount: pageCount,
        coverBytes: coverBytes,
        coverExtension: 'jpg',
      );
    } catch (_) {
      return ParsedMetadata(title: FilenameCleaner.cleanTitle(filePath));
    } finally {
      await doc?.close();
    }
  }
}
