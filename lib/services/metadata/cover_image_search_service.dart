import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../scanner/filename_cleaner.dart';

class CoverImageItem {
  const CoverImageItem({
    required this.thumbnailUrl,
    required this.fullImageUrl,
    required this.title,
    required this.sourceDomain,
    this.width,
    this.height,
  });

  final String thumbnailUrl;
  final String fullImageUrl;
  final String title;
  final String sourceDomain;
  final int? width;
  final int? height;

  String get resolutionLabel {
    if (width != null && height != null && width! > 0 && height! > 0) {
      return '$width × $height';
    }
    return '';
  }
}

class CoverImageSearchService {
  CoverImageSearchService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const Map<String, String> _browserHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
    'Accept':
        'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8',
    'Accept-Language': 'id-ID,id;q=0.9,en-US;q=0.8,en;q=0.7',
  };

  /// Searches for book cover images using web image search (Google/Bing/OpenLibrary)
  Future<List<CoverImageItem>> searchCovers(String query, {int limit = 40}) async {
    final cleaned = FilenameCleaner.cleanTitle(query).trim();
    if (cleaned.isEmpty) return const [];

    final results = <CoverImageItem>[];
    final seenUrls = <String>{};

    // 1. Search Web Image Search Engine (Bing Images scraper)
    try {
      final webQuery = cleaned.toLowerCase().contains('cover') ? cleaned : '$cleaned cover book';
      final uri = Uri.parse(
        'https://www.bing.com/images/search?q=${Uri.encodeComponent(webQuery)}&form=HDRSC2&first=1',
      );

      final resp = await _client
          .get(uri, headers: _browserHeaders)
          .timeout(const Duration(seconds: 12));

      if (resp.statusCode == 200) {
        final parsed = _parseBingImages(resp.body);
        for (final item in parsed) {
          if (seenUrls.add(item.fullImageUrl)) {
            results.add(item);
          }
        }
      }
    } catch (e) {
      debugPrint('[CoverImageSearch] Web image search error: $e');
    }

    // 2. Query Open Library covers as reliable secondary book source
    try {
      final olUri = Uri.parse(
        'https://openlibrary.org/search.json?q=${Uri.encodeComponent(cleaned)}&limit=6',
      );
      final olResp = await _client
          .get(olUri, headers: {'User-Agent': 'MyLibrary/1.0'})
          .timeout(const Duration(seconds: 8));

      if (olResp.statusCode == 200) {
        final data = jsonDecode(olResp.body) as Map<String, dynamic>;
        final docs = (data['docs'] as List<dynamic>?) ?? [];
        for (final doc in docs) {
          if (doc is Map<String, dynamic>) {
            final coverId = doc['cover_i'];
            if (coverId != null) {
              final thumb = 'https://covers.openlibrary.org/b/id/$coverId-M.jpg';
              final full = 'https://covers.openlibrary.org/b/id/$coverId-L.jpg';
              if (seenUrls.add(full)) {
                results.add(
                  CoverImageItem(
                    thumbnailUrl: thumb,
                    fullImageUrl: full,
                    title: (doc['title'] as String?) ?? cleaned,
                    sourceDomain: 'openlibrary.org',
                  ),
                );
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint('[CoverImageSearch] OpenLibrary covers error: $e');
    }

    if (results.length > limit) {
      return results.sublist(0, limit);
    }
    return results;
  }

  List<CoverImageItem> _parseBingImages(String html) {
    final items = <CoverImageItem>[];
    final tagPattern = RegExp(
      r'<a[^>]+class="iusc"[^>]+m="([^"]+)"[^>]*>',
      caseSensitive: false,
    );

    for (final match in tagPattern.allMatches(html)) {
      final rawJson = match.group(1);
      if (rawJson == null) continue;

      final unescaped = rawJson
          .replaceAll('&quot;', '"')
          .replaceAll('&amp;', '&')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>');

      try {
        final data = jsonDecode(unescaped) as Map<String, dynamic>;
        final murl = data['murl'] as String?;
        // F-11: only accept https:// URLs to prevent cleartext image downloads
        if (murl == null || murl.isEmpty || !murl.startsWith('https://')) continue;

        final turl = (data['turl'] as String?) ?? murl;
        // F-11: also enforce https for thumbnail URL
        final safeTurl = (turl.startsWith('https://')) ? turl : murl;
        final title = (data['t'] as String?) ?? (data['desc'] as String?) ?? 'Cover Image';
        final purl = data['purl'] as String?;

        String domain = 'web';
        if (purl != null) {
          final uri = Uri.tryParse(purl);
          if (uri != null && uri.host.isNotEmpty) {
            domain = uri.host.replaceFirst(RegExp(r'^www\.'), '');
          }
        }

        int? w;
        int? h;
        final tagText = match.group(0) ?? '';
        final wMatch = RegExp(r'expw=(\d+)').firstMatch(tagText);
        final hMatch = RegExp(r'exph=(\d+)').firstMatch(tagText);
        if (wMatch != null) w = int.tryParse(wMatch.group(1)!);
        if (hMatch != null) h = int.tryParse(hMatch.group(1)!);

        items.add(
          CoverImageItem(
            thumbnailUrl: safeTurl,
            fullImageUrl: murl,
            title: title,
            sourceDomain: domain,
            width: w,
            height: h,
          ),
        );
      } catch (_) {
        continue;
      }
    }

    return items;
  }

  /// Downloads cover image bytes with fallback to thumbnail if full image fails or is blocked
  Future<List<int>?> downloadImage(String url, {String? fallbackUrl}) async {
    const kMaxImageBytes = 20 * 1024 * 1024; // 20 MB max
    const downloadHeaders = {
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
      'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
    };

    // 1. Try full image URL (enforce https)
    final uri = Uri.tryParse(url);
    if (uri != null && uri.scheme == 'https') {
      try {
        final resp = await _client
            .get(uri, headers: downloadHeaders)
            .timeout(const Duration(seconds: 15));
        if (resp.statusCode == 200 &&
            resp.bodyBytes.isNotEmpty &&
            resp.bodyBytes.length <= kMaxImageBytes) {
          return resp.bodyBytes;
        }
      } catch (e) {
        debugPrint('[CoverImageSearch] Failed downloading full image ($url): $e');
      }
    }

    // 2. Fallback to thumbnail URL (enforce https)
    if (fallbackUrl != null && fallbackUrl.isNotEmpty && fallbackUrl != url) {
      final fallbackUri = Uri.tryParse(fallbackUrl);
      if (fallbackUri != null && fallbackUri.scheme == 'https') {
        try {
          final resp = await _client
              .get(fallbackUri, headers: downloadHeaders)
              .timeout(const Duration(seconds: 10));
          if (resp.statusCode == 200 &&
              resp.bodyBytes.isNotEmpty &&
              resp.bodyBytes.length <= kMaxImageBytes) {
            return resp.bodyBytes;
          }
        } catch (e) {
          debugPrint('[CoverImageSearch] Failed downloading fallback image ($fallbackUrl): $e');
        }
      }
    }

    return null;
  }

  /// Detects image extension (jpg, png, webp) from bytes magic numbers or URL
  static String detectExtension(List<int> bytes, [String? url]) {
    if (bytes.length >= 12) {
      if (bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) {
        return 'png';
      }
      if (bytes[0] == 0x52 &&
          bytes[1] == 0x49 &&
          bytes[2] == 0x46 &&
          bytes[3] == 0x46 &&
          bytes[8] == 0x57 &&
          bytes[9] == 0x45 &&
          bytes[10] == 0x42 &&
          bytes[11] == 0x50) {
        return 'webp';
      }
      if (bytes[0] == 0xFF && bytes[1] == 0xD8) {
        return 'jpg';
      }
    }
    if (url != null) {
      final lower = url.toLowerCase();
      if (lower.contains('.png')) return 'png';
      if (lower.contains('.webp')) return 'webp';
      if (lower.contains('.jpeg') || lower.contains('.jpg')) return 'jpg';
    }
    return 'jpg';
  }
}
