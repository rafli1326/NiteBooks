class FilenameCleaner {
  static final _bracketTags = RegExp(r'\[[^\]]*\]|\([^)]*\)');
  static final _resolutionOrQuality = RegExp(
    r'\b(digital|webrip|hq|hd|sd|scan|fixed|retail|v\d+|c2c|epub|pdf|cbz|cbr|1080p|720p)\b',
    caseSensitive: false,
  );
  static final _volumeSuffix = RegExp(
    r'\b(vol\.?|volume|ch\.?|chapter|part)\s*\d+.*$',
    caseSensitive: false,
  );
  static final _yearToken = RegExp(r'\b(19|20)\d{2}\b');
  static final _isbnRegex = RegExp(
    r'\b(?:97[89][-\s]?)?(?:\d[-\s]?){9}[\dXx]\b',
  );

  /// Cleans a raw file path or filename into a search-friendly book/manga title.
  static String cleanTitle(String fileNameOrPath) {
    var name = fileNameOrPath.split('/').last.split(r'\').last;
    final dotIdx = name.lastIndexOf('.');
    if (dotIdx > 0) {
      name = name.substring(0, dotIdx);
    }

    name = name.replaceAll('_', ' ');
    name = name.replaceAll(RegExp(r'(?<=[a-zA-Z0-9])-(?=[a-zA-Z0-9])'), ' ');
    name = name.replaceAll(_bracketTags, ' ');
    name = name.replaceAll(_resolutionOrQuality, ' ');
    name = name.replaceAll(_volumeSuffix, ' ');
    name = name.replaceAll(_yearToken, ' ');
    name = name.replaceAll(RegExp(r'\s+-\s+$'), '');
    name = name.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
    return name.isEmpty ? fileNameOrPath.split('/').last : name;
  }

  /// Extracts a clean 10 or 13 digit ISBN from arbitrary text/identifier.
  static String? extractIsbn(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final match = _isbnRegex.firstMatch(raw);
    if (match == null) return null;
    final digits = match.group(0)!.replaceAll(RegExp(r'[^0-9Xx]'), '');
    if (digits.length == 10 || digits.length == 13) {
      return digits.toUpperCase();
    }
    return null;
  }
}

