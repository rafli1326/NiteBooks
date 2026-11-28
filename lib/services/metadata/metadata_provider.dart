import 'dart:convert';
import 'dart:typed_data';

import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import '../../models/book.dart';
import '../scanner/filename_cleaner.dart';

class ProviderOutcome {
  const ProviderOutcome({
    this.candidates = const [],
    this.warning,
  });

  final List<MetadataCandidate> candidates;
  final String? warning;
}

class MetadataSearchOutcome {
  const MetadataSearchOutcome({
    required this.candidates,
    this.warnings = const [],
  });

  final List<MetadataCandidate> candidates;
  final List<String> warnings;
}

abstract class MetadataProvider {
  String get name;
  Future<ProviderOutcome> search(String query, {String? isbn});
}

class GoogleBooksProvider implements MetadataProvider {
  GoogleBooksProvider(this._client, {this.apiKey});
  final http.Client _client;
  final String? apiKey;

  @override
  String get name => 'Google Books';

  @override
  Future<ProviderOutcome> search(String query, {String? isbn}) async {
    final q = (isbn != null && isbn.isNotEmpty) ? 'isbn:$isbn' : query;
    final params = <String, String>{
      'q': q,
      'maxResults': '8',
    };
    if (apiKey != null && apiKey!.trim().isNotEmpty) {
      params['key'] = apiKey!.trim();
    }
    final uri = Uri.https('www.googleapis.com', '/books/v1/volumes', params);

    try {
      final resp = await _client.get(uri).timeout(const Duration(seconds: 12));
      if (resp.statusCode == 429 || resp.statusCode == 403) {
        return const ProviderOutcome(
          warning:
              'Google Books melebihi batas kuota publik (429). Tambahkan Google Books API Key di Pengaturan atau cari dengan judul buku.',
        );
      }
      if (resp.statusCode != 200) return const ProviderOutcome();

      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      final items = json['items'] as List<dynamic>? ?? const [];

      final list = items.map((raw) {
        final vol = (raw as Map<String, dynamic>)['volumeInfo']
                as Map<String, dynamic>? ??
            const {};
        final authors = (vol['authors'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .join(', ');
        final categories = (vol['categories'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [];
        final images = vol['imageLinks'] as Map<String, dynamic>?;
        var coverUrl = (images?['extraLarge'] ??
                images?['large'] ??
                images?['medium'] ??
                images?['thumbnail'])
            ?.toString();
        if (coverUrl != null && coverUrl.startsWith('http://')) {
          coverUrl = coverUrl.replaceFirst('http://', 'https://');
        }
        String? foundIsbn;
        final identifiers =
            vol['industryIdentifiers'] as List<dynamic>? ?? const [];
        for (final id in identifiers) {
          final map = id as Map<String, dynamic>;
          final val = map['identifier']?.toString();
          if (val != null && val.length == 13) {
            foundIsbn = val;
            break;
          }
          foundIsbn ??= val;
        }

        return MetadataCandidate(
          source: name,
          title: vol['title']?.toString() ?? query,
          author: authors,
          publisher: vol['publisher']?.toString(),
          releaseYear: _extractYear(vol['publishedDate']?.toString()),
          synopsis: vol['description']?.toString(),
          genres: categories,
          isbn: foundIsbn,
          coverUrl: coverUrl,
          pageCount: (vol['pageCount'] as num?)?.toInt(),
        );
      }).toList();

      return ProviderOutcome(candidates: list);
    } catch (_) {
      return const ProviderOutcome();
    }
  }
}

class OpenLibraryProvider implements MetadataProvider {
  OpenLibraryProvider(this._client);
  final http.Client _client;

  @override
  String get name => 'Open Library';

  @override
  Future<ProviderOutcome> search(String query, {String? isbn}) async {
    final params = <String, String>{
      'limit': '8',
      'fields':
          'key,title,author_name,publisher,first_publish_year,subject,isbn,cover_i,number_of_pages_median',
    };
    if (isbn != null && isbn.isNotEmpty) {
      params['isbn'] = isbn;
    } else {
      params['q'] = query;
    }
    final uri = Uri.https('openlibrary.org', '/search.json', params);

    try {
      final resp = await _client.get(uri).timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return const ProviderOutcome();
      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      final docs = json['docs'] as List<dynamic>? ?? const [];

      final list = docs.map((raw) {
        final doc = raw as Map<String, dynamic>;
        final authors = (doc['author_name'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .join(', ');
        final publishers = (doc['publisher'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .firstOrNull;
        final subjects = (doc['subject'] as List<dynamic>?)
                ?.take(5)
                .map((e) => e.toString())
                .toList() ??
            const [];
        final coverId = doc['cover_i'];
        final coverUrl = coverId != null
            ? 'https://covers.openlibrary.org/b/id/$coverId-L.jpg'
            : null;
        final isbns =
            (doc['isbn'] as List<dynamic>?)?.map((e) => e.toString()).toList();
        final workKey = doc['key']?.toString();

        return MetadataCandidate(
          source: name,
          title: doc['title']?.toString() ?? query,
          author: authors,
          publisher: publishers,
          releaseYear: (doc['first_publish_year'] as num?)?.toInt(),
          genres: subjects,
          isbn: isbns?.firstOrNull,
          coverUrl: coverUrl,
          pageCount: (doc['number_of_pages_median'] as num?)?.toInt(),
          detailsUrl:
              workKey != null ? 'https://openlibrary.org$workKey.json' : null,
        );
      }).toList();

      return ProviderOutcome(candidates: list);
    } catch (_) {
      return const ProviderOutcome();
    }
  }
}

class GoodreadsProvider implements MetadataProvider {
  GoodreadsProvider(this._client);
  final http.Client _client;

  @override
  String get name => 'Goodreads';

  static final _thumbSuffixRegex = RegExp(r'\._S[XY]\d+_');

  @override
  Future<ProviderOutcome> search(String query, {String? isbn}) async {
    final searchTerm = (isbn != null && isbn.isNotEmpty) ? isbn : query;
    if (searchTerm.trim().isEmpty) return const ProviderOutcome();

    final uri = Uri.https('www.goodreads.com', '/book/auto_complete', {
      'format': 'json',
      'q': searchTerm,
    });

    try {
      final resp = await _client.get(
        uri,
        headers: {'User-Agent': 'Mozilla/5.0 (X11; Linux x86_64)'},
      ).timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return const ProviderOutcome();

      final decoded = jsonDecode(resp.body);
      if (decoded is! List) return const ProviderOutcome();

      final list = decoded.take(8).map((raw) {
        final item = raw as Map<String, dynamic>;
        final rawImg = item['imageUrl']?.toString();
        final coverUrl =
            rawImg?.replaceAll(_thumbSuffixRegex, '');
        final rawDesc = item['description']?['html']?.toString();
        final synopsis = rawDesc != null
            ? html_parser.parse(rawDesc).body?.text.trim()
            : null;
        final bookId = item['bookId']?.toString();
        final bookUrl = item['bookUrl']?.toString();
        final detailsUrl = bookId != null
            ? 'https://www.goodreads.com/book/show/$bookId'
            : (bookUrl != null ? 'https://www.goodreads.com$bookUrl' : null);

        return MetadataCandidate(
          source: name,
          title: (item['bookTitleBare'] ?? item['title'] ?? searchTerm)
              .toString(),
          author: item['author']?['name']?.toString(),
          synopsis: synopsis?.isNotEmpty == true ? synopsis : null,
          coverUrl: coverUrl,
          pageCount: (item['numPages'] as num?)?.toInt(),
          detailsUrl: detailsUrl,
        );
      }).toList();

      return ProviderOutcome(candidates: list);
    } catch (_) {
      return const ProviderOutcome();
    }
  }
}

class AniListProvider implements MetadataProvider {
  AniListProvider(this._client);
  final http.Client _client;

  @override
  String get name => 'AniList';

  static const _graphqlQuery = r'''
    query ($search: String) {
      Page(page: 1, perPage: 8) {
        media(search: $search, type: MANGA, sort: SEARCH_MATCH) {
          title {
            romaji
            english
          }
          description(asHtml: false)
          genres
          startDate {
            year
          }
          coverImage {
            extraLarge
            large
          }
          staff(perPage: 3) {
            nodes {
              name {
                full
              }
            }
          }
        }
      }
    }
  ''';

  @override
  Future<ProviderOutcome> search(String query, {String? isbn}) async {
    if (query.trim().isEmpty || isbn != null) return const ProviderOutcome();
    try {
      final resp = await _client
          .post(
            Uri.parse('https://graphql.anilist.co'),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'query': _graphqlQuery,
              'variables': {'search': query},
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return const ProviderOutcome();

      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      final mediaList =
          (json['data']?['Page']?['media'] as List<dynamic>?) ?? const [];

      final list = mediaList.map((raw) {
        final item = raw as Map<String, dynamic>;
        final titles = item['title'] as Map<String, dynamic>? ?? const {};
        final title =
            (titles['english'] ?? titles['romaji'] ?? query).toString();
        final staffNodes =
            (item['staff']?['nodes'] as List<dynamic>?) ?? const [];
        final authors = staffNodes
            .map((s) => s['name']?['full']?.toString())
            .whereType<String>()
            .toSet()
            .join(', ');
        final rawDesc = item['description']?.toString();
        final synopsis = rawDesc != null
            ? html_parser.parse(rawDesc).body?.text.trim()
            : null;
        final coverUrl =
            (item['coverImage']?['extraLarge'] ?? item['coverImage']?['large'])
                ?.toString();
        final genres = (item['genres'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [];

        return MetadataCandidate(
          source: name,
          title: title,
          author: authors.isNotEmpty ? authors : null,
          releaseYear: (item['startDate']?['year'] as num?)?.toInt(),
          synopsis: synopsis,
          genres: genres,
          coverUrl: coverUrl,
        );
      }).toList();

      return ProviderOutcome(candidates: list);
    } catch (_) {
      return const ProviderOutcome();
    }
  }
}

class ComicVineProvider implements MetadataProvider {
  ComicVineProvider(this._client, {this.apiKey});
  final http.Client _client;
  final String? apiKey;

  @override
  String get name => 'ComicVine';

  @override
  Future<ProviderOutcome> search(String query, {String? isbn}) async {
    if (apiKey == null || apiKey!.trim().isEmpty || query.trim().isEmpty) {
      return const ProviderOutcome();
    }
    final uri = Uri.https('comicvine.gamespot.com', '/api/search/', {
      'api_key': apiKey!.trim(),
      'format': 'json',
      'resources': 'volume,issue',
      'query': query,
      'limit': '6',
    });

    try {
      final resp = await _client
          .get(uri, headers: {'User-Agent': 'MyLibraryTabletApp/1.0'})
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return const ProviderOutcome();
      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      final results = json['results'] as List<dynamic>? ?? const [];

      final list = results.map((raw) {
        final item = raw as Map<String, dynamic>;
        final rawDesc = item['description']?.toString();
        final synopsis = rawDesc != null
            ? html_parser.parse(rawDesc).body?.text.trim()
            : null;
        final publisher = item['publisher']?['name']?.toString();
        final coverUrl =
            (item['image']?['super_url'] ?? item['image']?['medium_url'])
                ?.toString();

        return MetadataCandidate(
          source: name,
          title: (item['name'] ?? item['volume']?['name'] ?? query).toString(),
          publisher: publisher,
          releaseYear: _extractYear(
            item['start_year']?.toString() ?? item['cover_date']?.toString(),
          ),
          synopsis: synopsis,
          coverUrl: coverUrl,
        );
      }).toList();

      return ProviderOutcome(candidates: list);
    } catch (_) {
      return const ProviderOutcome();
    }
  }
}

class MetadataScraperManager {
  MetadataScraperManager({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;

  Future<MetadataSearchOutcome> searchWithDiagnostics(
    Book book, {
    String? customQuery,
    String? googleBooksApiKey,
    String? comicVineApiKey,
    bool includeAllSources = false,
  }) async {
    final rawQuery = (customQuery != null && customQuery.trim().isNotEmpty)
        ? customQuery.trim()
        : FilenameCleaner.cleanTitle(
            book.title.isNotEmpty ? book.title : book.filePath,
          );

    // Recognize ISBN typed directly into the search bar (even with hyphens)
    final queryIsbn = FilenameCleaner.extractIsbn(rawQuery);
    final effectiveIsbn = queryIsbn ?? book.isbn;
    final query = queryIsbn ?? rawQuery;

    final providers = <MetadataProvider>[];
    if (includeAllSources) {
      providers.addAll([
        GoodreadsProvider(_client),
        GoogleBooksProvider(_client, apiKey: googleBooksApiKey),
        OpenLibraryProvider(_client),
        AniListProvider(_client),
        ComicVineProvider(_client, apiKey: comicVineApiKey),
      ]);
    } else if (book.format.isComic) {
      providers.addAll([
        AniListProvider(_client),
        ComicVineProvider(_client, apiKey: comicVineApiKey),
        GoogleBooksProvider(_client, apiKey: googleBooksApiKey),
      ]);
    } else {
      providers.addAll([
        GoodreadsProvider(_client),
        GoogleBooksProvider(_client, apiKey: googleBooksApiKey),
        OpenLibraryProvider(_client),
      ]);
    }

    final outcomes = await Future.wait(
      providers.map((p) => p.search(query, isbn: effectiveIsbn)),
    );

    final warnings = <String>[];
    final combined = <MetadataCandidate>[];
    for (final outcome in outcomes) {
      if (outcome.warning != null) warnings.add(outcome.warning!);
      combined.addAll(outcome.candidates);
    }

    combined.sort(
      (a, b) => _scoreCandidate(b, query, effectiveIsbn)
          .compareTo(_scoreCandidate(a, query, effectiveIsbn)),
    );

    final finalCandidates = <MetadataCandidate>[];
    if (combined.length >= 2) {
      finalCandidates.add(_buildSmartMergedCandidate(combined));
    }
    finalCandidates.addAll(combined);

    return MetadataSearchOutcome(candidates: finalCandidates, warnings: warnings);
  }

  MetadataCandidate _buildSmartMergedCandidate(List<MetadataCandidate> list) {
    final top = list.first;
    String? longestSynopsis;
    String? bestCover = top.coverUrl;
    String? bestAuthor = top.author;
    String? bestPublisher = top.publisher;
    int? bestYear = top.releaseYear;
    String? bestIsbn = top.isbn;
    int? maxPages = top.pageCount;
    final allGenres = <String>{...top.genres};

    for (final c in list) {
      if (c.synopsis != null && c.synopsis!.trim().isNotEmpty) {
        if (longestSynopsis == null ||
            c.synopsis!.length > longestSynopsis.length) {
          longestSynopsis = c.synopsis;
        }
      }
      bestCover ??= c.coverUrl;
      bestAuthor ??= c.author;
      bestPublisher ??= c.publisher;
      bestYear ??= c.releaseYear;
      if (c.isbn != null && (bestIsbn == null || c.isbn!.length == 13)) {
        bestIsbn = c.isbn;
      }
      if (c.pageCount != null &&
          (maxPages == null || c.pageCount! > maxPages)) {
        maxPages = c.pageCount;
      }
      allGenres.addAll(c.genres);
    }

    return MetadataCandidate(
      source: '★ Rekomendasi Terlengkap (Smart Merge)',
      title: top.title,
      author: bestAuthor,
      publisher: bestPublisher,
      releaseYear: bestYear,
      synopsis: longestSynopsis ?? top.synopsis,
      genres: allGenres.take(6).toList(),
      isbn: bestIsbn,
      coverUrl: bestCover,
      pageCount: maxPages,
      detailsUrl: top.detailsUrl,
    );
  }

  Future<List<MetadataCandidate>> searchForBook(
    Book book, {
    String? customQuery,
    String? googleBooksApiKey,
    String? comicVineApiKey,
    bool includeAllSources = false,
  }) async {
    final res = await searchWithDiagnostics(
      book,
      customQuery: customQuery,
      googleBooksApiKey: googleBooksApiKey,
      comicVineApiKey: comicVineApiKey,
      includeAllSources: includeAllSources,
    );
    return res.candidates;
  }

  /// Enriches selected candidate with full synopsis, publisher, genres, and
  /// release year, falling back to Goodreads if synopsis is missing or truncated.
  Future<MetadataCandidate> enrichCandidate(MetadataCandidate candidate) async {
    var enriched = candidate;
    final url = candidate.detailsUrl;

    if (url != null && url.isNotEmpty) {
      try {
        if (candidate.source == 'Goodreads') {
          enriched = await _enrichFromGoodreadsUrl(candidate, url);
        } else if (candidate.source == 'Open Library') {
          enriched = await _enrichFromOpenLibraryWork(candidate, url);
        }
      } catch (_) {}
    }

    // Cross-source synopsis fallback: if synopsis is missing or truncated (ends with ...),
    // enrich with full synopsis from Goodreads.
    if (_isTruncatedOrWeakSynopsis(enriched.synopsis) &&
        enriched.title.trim().isNotEmpty) {
      // Fallback to Goodreads if still weak/missing
      if (_isTruncatedOrWeakSynopsis(enriched.synopsis) &&
          enriched.source != 'Goodreads') {
        try {
          final grOutcome = await GoodreadsProvider(_client).search(
            '${enriched.title} ${enriched.author ?? ''}'.trim(),
          );
          final match = grOutcome.candidates.firstOrNull;
          if (match != null) {
            final grFull = match.detailsUrl != null
                ? await _enrichFromGoodreadsUrl(match, match.detailsUrl!)
                : match;
            if (grFull.synopsis != null &&
                !_isTruncatedOrWeakSynopsis(grFull.synopsis)) {
              enriched = MetadataCandidate(
                source: enriched.source,
                title: enriched.title,
                author: enriched.author ?? grFull.author,
                publisher: enriched.publisher ?? grFull.publisher,
                releaseYear: enriched.releaseYear ?? grFull.releaseYear,
                synopsis: grFull.synopsis,
                genres:
                    enriched.genres.isNotEmpty ? enriched.genres : grFull.genres,
                isbn: enriched.isbn ?? grFull.isbn,
                coverUrl: enriched.coverUrl ?? grFull.coverUrl,
                pageCount: enriched.pageCount ?? grFull.pageCount,
                detailsUrl: enriched.detailsUrl,
              );
            }
          }
        } catch (_) {}
      }
    }

    return enriched;
  }

  Future<MetadataCandidate> _enrichFromGoodreadsUrl(
    MetadataCandidate candidate,
    String url,
  ) async {
    final resp = await _client.get(
      Uri.parse(url),
      headers: {'User-Agent': 'Mozilla/5.0 (X11; Linux x86_64)'},
    ).timeout(const Duration(seconds: 10));
    if (resp.statusCode != 200) return candidate;

    final match = RegExp(
      r'<script[^>]*id="__NEXT_DATA__"[^>]*>(.*?)</script>',
      dotAll: true,
    ).firstMatch(resp.body);
    if (match == null) return candidate;

    final data = jsonDecode(match.group(1)!) as Map<String, dynamic>;
    final apollo =
        data['props']?['pageProps']?['apolloState'] as Map<String, dynamic>?;
    if (apollo == null) return candidate;

    for (final entry in apollo.entries) {
      if (!entry.key.startsWith('Book:') || entry.value is! Map) continue;
      final bookJson = entry.value as Map<String, dynamic>;
      final details = bookJson['details'] as Map<String, dynamic>?;
      final rawDesc = bookJson['description']?.toString();
      if (details == null && (rawDesc == null || rawDesc.trim().isEmpty)) {
        continue;
      }

      final pubMs = (details?['publicationTime'] as num?)?.toInt();
      final pubYear = pubMs != null
          ? DateTime.fromMillisecondsSinceEpoch(pubMs).year
          : null;
      final cleanDesc = rawDesc != null
          ? html_parser.parse(rawDesc).body?.text.trim()
          : null;
      final genres = ((bookJson['bookGenres'] as List<dynamic>?) ?? const [])
          .map((g) => g['genre']?['name']?.toString())
          .whereType<String>()
          .toList();

      return MetadataCandidate(
        source: candidate.source,
        title: candidate.title,
        author: candidate.author,
        publisher: details?['publisher']?.toString() ?? candidate.publisher,
        releaseYear: pubYear ?? candidate.releaseYear,
        synopsis:
            cleanDesc?.isNotEmpty == true ? cleanDesc : candidate.synopsis,
        genres: genres.isNotEmpty ? genres : candidate.genres,
        isbn: (details?['isbn13'] ?? details?['isbn'] ?? candidate.isbn)
            ?.toString(),
        coverUrl: candidate.coverUrl,
        pageCount:
            (details?['numPages'] as num?)?.toInt() ?? candidate.pageCount,
        detailsUrl: url,
      );
    }
    return candidate;
  }

  Future<MetadataCandidate> _enrichFromOpenLibraryWork(
    MetadataCandidate candidate,
    String url,
  ) async {
    final resp =
        await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 8));
    if (resp.statusCode != 200) return candidate;
    final work = jsonDecode(resp.body) as Map<String, dynamic>;
    final rawDesc = work['description'];
    final desc = rawDesc is String
        ? rawDesc
        : (rawDesc is Map ? rawDesc['value']?.toString() : null);
    if (desc != null && desc.trim().isNotEmpty) {
      return MetadataCandidate(
        source: candidate.source,
        title: candidate.title,
        author: candidate.author,
        publisher: candidate.publisher,
        releaseYear: candidate.releaseYear,
        synopsis: desc.trim(),
        genres: candidate.genres,
        isbn: candidate.isbn,
        coverUrl: candidate.coverUrl,
        pageCount: candidate.pageCount,
        detailsUrl: url,
      );
    }
    return candidate;
  }

  Future<Uint8List?> downloadCover(String? url) async {
    if (url == null || url.isEmpty) return null;
    // F-10: reject cleartext http:// and enforce response size cap (20 MB)
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https') return null;
    const kMaxCoverBytes = 20 * 1024 * 1024; // 20 MB
    try {
      final resp = await _client
          .get(uri)
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode == 200 &&
          resp.bodyBytes.isNotEmpty &&
          resp.bodyBytes.length <= kMaxCoverBytes) {
        return resp.bodyBytes;
      }
    } catch (_) {}
    return null;
  }

  /// High-confidence match check: returns single confident match only
  /// when unambiguous, otherwise returns null so UI shows comparison dialog.
  MetadataCandidate? pickUnambiguousMatch(
    List<MetadataCandidate> candidates,
    Book book,
  ) {
    if (candidates.isEmpty) return null;
    if (book.isbn != null && book.isbn!.isNotEmpty) {
      final exactIsbn = candidates
          .where((c) => c.isbn?.toUpperCase() == book.isbn!.toUpperCase())
          .firstOrNull;
      if (exactIsbn != null) return exactIsbn;
    }
    if (candidates.length == 1) return candidates.first;

    final targetNorm = _normText(FilenameCleaner.cleanTitle(book.title));
    if (targetNorm.isEmpty) return null;

    final exactTitleMatches = candidates
        .where((c) => _normText(c.title) == targetNorm)
        .toList();
    if (exactTitleMatches.isEmpty) return null;

    final distinctAuthors = exactTitleMatches
        .map((c) => _normText(c.author ?? ''))
        .where((a) => a.isNotEmpty)
        .toSet();
    final bookAuthorNorm = _normText(book.author ?? '');

    if (bookAuthorNorm.isNotEmpty) {
      final authorMatches = exactTitleMatches
          .where((c) => _authorsCompatible(_normText(c.author ?? ''), bookAuthorNorm))
          .toList();
      if (authorMatches.length != exactTitleMatches.length &&
          distinctAuthors.any((a) => !_authorsCompatible(a, bookAuthorNorm))) {
        return null;
      }
    } else if (_hasConflictingAuthors(distinctAuthors)) {
      return null;
    }

    // Multiple providers/editions for the same work: pick richest entry.
    return exactTitleMatches.first;
  }

  static String _normText(String input) =>
      input.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  static bool _authorsCompatible(String a, String b) {
    if (a.isEmpty || b.isEmpty || a == b) return true;
    return a.contains(b) || b.contains(a);
  }

  static bool _hasConflictingAuthors(Set<String> authors) {
    final list = authors.toList();
    for (var i = 0; i < list.length; i++) {
      for (var j = i + 1; j < list.length; j++) {
        if (!_authorsCompatible(list[i], list[j])) return true;
      }
    }
    return false;
  }

  static bool _isTruncatedOrWeakSynopsis(String? text) {
    if (text == null) return true;
    final trimmed = text.trim();
    if (trimmed.isEmpty) return true;
    if (trimmed.endsWith('...') ||
        trimmed.endsWith('…') ||
        trimmed.endsWith('..') ||
        trimmed.endsWith('[+]') ||
        trimmed.endsWith('[-]') ||
        trimmed.endsWith('[more]') ||
        trimmed.endsWith('[read more]') ||
        trimmed.endsWith('(more)')) {
      return true;
    }
    if (trimmed.length < 90 &&
        !RegExp(r'[\.!?]["\u201d\u2019]?$').hasMatch(trimmed)) {
      return true;
    }
    return false;
  }

  static int _scoreCandidate(MetadataCandidate c, String query, String? isbn) {
    var score = 0;
    final qLower = query.toLowerCase();
    final tLower = c.title.toLowerCase();
    if (isbn != null && c.isbn == isbn) score += 100;
    if (tLower == qLower) score += 50;
    if (tLower.contains(qLower) || qLower.contains(tLower)) score += 20;
    if (c.coverUrl != null) score += 10;
    if (c.synopsis != null && c.synopsis!.isNotEmpty) {
      score += 8;
      if (!_isTruncatedOrWeakSynopsis(c.synopsis)) score += 6;
    }
    if (c.author != null && c.author!.isNotEmpty) score += 5;
    return score;
  }
}

int? _extractYear(String? raw) {
  if (raw == null) return null;
  final match = RegExp(r'\b(1[89]\d{2}|20\d{2})\b').firstMatch(raw);
  return match != null ? int.tryParse(match.group(0)!) : null;
}
