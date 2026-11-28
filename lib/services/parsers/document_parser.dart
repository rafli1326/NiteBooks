import 'dart:typed_data';

class ParsedMetadata {
  const ParsedMetadata({
    required this.title,
    this.author,
    this.publisher,
    this.releaseYear,
    this.synopsis,
    this.genres = const [],
    this.isbn,
    this.pageCount = 0,
    this.coverBytes,
    this.coverExtension = 'jpg',
  });

  final String title;
  final String? author;
  final String? publisher;
  final int? releaseYear;
  final String? synopsis;
  final List<String> genres;
  final String? isbn;
  final int pageCount;
  final Uint8List? coverBytes;
  final String coverExtension;
}

class TocEntry {
  const TocEntry({
    required this.title,
    required this.pageIndex,
  });

  final String title;
  final int pageIndex;
}

class EpubParagraph {
  const EpubParagraph({
    required this.text,
    this.isHeading = false,
    this.headingLevel = 0,
  });

  final String text;
  final bool isHeading;
  final int headingLevel;
}

class EpubChapter {
  const EpubChapter({
    required this.title,
    required this.href,
    required this.paragraphs,
  });

  final String title;
  final String href;
  final List<EpubParagraph> paragraphs;
}

