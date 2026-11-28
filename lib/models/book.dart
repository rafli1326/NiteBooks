import 'dart:convert';

enum BookFormat {
  epub,
  pdf,
  cbz,
  cbr;

  static BookFormat? fromExtension(String ext) {
    final normalized = ext.toLowerCase().replaceAll('.', '');
    for (final value in values) {
      if (value.name == normalized) return value;
    }
    return null;
  }

  bool get isComic => this == cbz || this == cbr;
  String get label => name.toUpperCase();
}

enum ReadingDirection {
  ltr,
  rtl;

  static ReadingDirection fromString(String? value) =>
      value == 'rtl' ? ReadingDirection.rtl : ReadingDirection.ltr;
}

/// Paper dimensions / proportions for rendering realistic book paper leaves.
enum EpubPaperSize {
  book(
    'Buku',
    0.7466, // Standard physical book (3:4 ratio ~ 0.747, matches the Dilan novel PDF format)
    description: 'Buku Standar (3:4)',
  ),
  a5(
    'A5',
    0.7071, // 1 : 1.414 (standard novel / paperback format)
    description: 'Format A5 (1:1.41)',
  ),
  pocket(
    'Saku',
    0.6250, // 1 : 1.60 (compact pocket novel)
    description: 'Buku Saku (1:1.60)',
  ),
  full(
    'Penuh',
    0.0, // Stretches across the available screen slot
    description: 'Fit Layar (Penuh)',
  );

  const EpubPaperSize(
    this.label,
    this.aspectRatio, {
    required this.description,
  });

  final String label;
  final double aspectRatio; // width / height (0.0 = fill slot)
  final String description;

  static EpubPaperSize fromString(String? val) {
    if (val == null) return EpubPaperSize.book;
    for (final v in values) {
      if (v.name == val) return v;
    }
    return EpubPaperSize.book;
  }
}

class Book {
  const Book({
    required this.id,
    required this.filePath,
    required this.format,
    required this.fileSize,
    required this.title,
    this.author,
    this.publisher,
    this.releaseYear,
    this.synopsis,
    this.genres = const [],
    this.isbn,
    this.pageCount = 0,
    this.currentPage = 0,
    this.coverImagePath,
    this.isCustomCover = false,
    this.readingDirection = ReadingDirection.ltr,
    this.lockedFields = const {},
    this.lastReadAt,
    required this.createdAt,
  });

  final String id;
  final String filePath;
  final BookFormat format;
  final int fileSize;
  final String title;
  final String? author;
  final String? publisher;
  final int? releaseYear;
  final String? synopsis;
  final List<String> genres;
  final String? isbn;
  final int pageCount;
  final int currentPage;
  final String? coverImagePath;
  final bool isCustomCover;
  final ReadingDirection readingDirection;
  final Set<String> lockedFields;
  final DateTime? lastReadAt;
  final DateTime createdAt;

  double get progress =>
      pageCount > 0 ? (currentPage / pageCount).clamp(0.0, 1.0) : 0.0;

  bool isLocked(String field) => lockedFields.contains(field);

  Book copyWith({
    String? id,
    String? filePath,
    BookFormat? format,
    int? fileSize,
    String? title,
    String? author,
    String? publisher,
    int? releaseYear,
    String? synopsis,
    List<String>? genres,
    String? isbn,
    int? pageCount,
    int? currentPage,
    String? coverImagePath,
    bool? isCustomCover,
    ReadingDirection? readingDirection,
    Set<String>? lockedFields,
    DateTime? lastReadAt,
    DateTime? createdAt,
    bool clearAuthor = false,
    bool clearPublisher = false,
    bool clearReleaseYear = false,
    bool clearSynopsis = false,
    bool clearIsbn = false,
    bool clearCoverImagePath = false,
  }) {
    return Book(
      id: id ?? this.id,
      filePath: filePath ?? this.filePath,
      format: format ?? this.format,
      fileSize: fileSize ?? this.fileSize,
      title: title ?? this.title,
      author: clearAuthor ? null : (author ?? this.author),
      publisher: clearPublisher ? null : (publisher ?? this.publisher),
      releaseYear: clearReleaseYear ? null : (releaseYear ?? this.releaseYear),
      synopsis: clearSynopsis ? null : (synopsis ?? this.synopsis),
      genres: genres ?? this.genres,
      isbn: clearIsbn ? null : (isbn ?? this.isbn),
      pageCount: pageCount ?? this.pageCount,
      currentPage: currentPage ?? this.currentPage,
      coverImagePath:
          clearCoverImagePath ? null : (coverImagePath ?? this.coverImagePath),
      isCustomCover: isCustomCover ?? this.isCustomCover,
      readingDirection: readingDirection ?? this.readingDirection,
      lockedFields: lockedFields ?? this.lockedFields,
      lastReadAt: lastReadAt ?? this.lastReadAt,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'file_path': filePath,
      'file_format': format.name,
      'file_size': fileSize,
      'title': title,
      'author': author,
      'publisher': publisher,
      'release_year': releaseYear,
      'synopsis': synopsis,
      'genres': jsonEncode(genres),
      'isbn': isbn,
      'page_count': pageCount,
      'current_page': currentPage,
      'cover_image_path': coverImagePath,
      'is_custom_cover': isCustomCover ? 1 : 0,
      'reading_direction': readingDirection.name,
      'locked_fields': jsonEncode(lockedFields.toList()),
      'last_read_at': lastReadAt?.toIso8601String(),
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory Book.fromMap(Map<String, Object?> map) {
    return Book(
      id: map['id'] as String,
      filePath: map['file_path'] as String,
      format: BookFormat.fromExtension(map['file_format'] as String) ??
          BookFormat.epub,
      fileSize: (map['file_size'] as num).toInt(),
      title: map['title'] as String,
      author: map['author'] as String?,
      publisher: map['publisher'] as String?,
      releaseYear: (map['release_year'] as num?)?.toInt(),
      synopsis: map['synopsis'] as String?,
      genres: _decodeStringList(map['genres'] as String?),
      isbn: map['isbn'] as String?,
      pageCount: (map['page_count'] as num?)?.toInt() ?? 0,
      currentPage: (map['current_page'] as num?)?.toInt() ?? 0,
      coverImagePath: map['cover_image_path'] as String?,
      isCustomCover: ((map['is_custom_cover'] as num?)?.toInt() ?? 0) == 1,
      readingDirection:
          ReadingDirection.fromString(map['reading_direction'] as String?),
      lockedFields: _decodeStringList(map['locked_fields'] as String?).toSet(),
      lastReadAt: _parseDateTime(map['last_read_at'] as String?),
      createdAt:
          _parseDateTime(map['created_at'] as String?) ?? DateTime.now(),
    );
  }

  static List<String> _decodeStringList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
      }
    } catch (_) {}
    return const [];
  }

  static DateTime? _parseDateTime(String? raw) =>
      raw == null || raw.isEmpty ? null : DateTime.tryParse(raw);
}

class Bookmark {
  const Bookmark({
    required this.id,
    required this.bookId,
    required this.pageNumber,
    this.note,
    required this.createdAt,
  });

  final String id;
  final String bookId;
  final int pageNumber;
  final String? note;
  final DateTime createdAt;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'book_id': bookId,
      'page_number': pageNumber,
      'note': note,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory Bookmark.fromMap(Map<String, Object?> map) {
    return Bookmark(
      id: map['id'] as String,
      bookId: map['book_id'] as String,
      pageNumber: (map['page_number'] as num).toInt(),
      note: map['note'] as String?,
      createdAt:
          DateTime.tryParse((map['created_at'] as String?) ?? '') ??
              DateTime.now(),
    );
  }
}

class MetadataCandidate {
  const MetadataCandidate({
    required this.source,
    required this.title,
    this.author,
    this.publisher,
    this.releaseYear,
    this.synopsis,
    this.genres = const [],
    this.isbn,
    this.coverUrl,
    this.pageCount,
    this.detailsUrl,
  });

  final String source;
  final String title;
  final String? author;
  final String? publisher;
  final int? releaseYear;
  final String? synopsis;
  final List<String> genres;
  final String? isbn;
  final String? coverUrl;
  final int? pageCount;
  final String? detailsUrl;
}

