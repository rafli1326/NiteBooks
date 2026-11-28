import 'package:flutter/material.dart';

/// Application-wide appearance mode for library chrome, dialogs, and views.
enum AppThemeMode {
  dark('Gelap'),
  light('Terang');

  const AppThemeMode(this.label);
  final String label;
}

/// Reader canvas & paper palette presets.
enum ReaderPaletteMode {
  day(
    'Paper White',
    Color(0xFFFBFBF7),
    Color(0xFF1E1E1E),
    Color(0xFFE4E1D6),
    shortLabel: 'Paper',
  ),
  sepia(
    'Sepia',
    Color(0xFFF3E9D2),
    Color(0xFF42311E),
    Color(0xFFDECBA8),
    shortLabel: 'Sepia',
  ),
  darkOriginal(
    'Gelap (PDF Asli)',
    Color(0xFF181B21),
    Color(0xFFE4E8F0),
    Color(0xFF252A34),
    shortLabel: 'Gelap',
    sublabel: 'Asli',
    invertPdf: false,
  ),
  dark(
    'Dark',
    Color(0xFF1D1F24),
    Color(0xFFDDE1E8),
    Color(0xFF2D3139),
    shortLabel: 'Dark',
    sublabel: 'Invert',
    invertPdf: true,
  ),
  amoled(
    'AMOLED',
    Color(0xFF000000),
    Color(0xFFCFCFCF),
    Color(0xFF1C1C1C),
    shortLabel: 'AMOLED',
    sublabel: 'Invert',
    invertPdf: true,
  );

  const ReaderPaletteMode(
    this.label,
    this.paperColor,
    this.textColor,
    this.gutterColor, {
    required this.shortLabel,
    this.sublabel,
    this.invertPdf = false,
  });

  final String label;
  final String shortLabel;
  final String? sublabel;
  final Color paperColor;
  final Color textColor;
  final Color gutterColor;

  /// Whether PDF pages should be color-inverted under this palette.
  final bool invertPdf;

  bool get isDark =>
      this == darkOriginal || this == dark || this == amoled;

  /// Background desk / table color behind the physical book.
  Color get deskColor => switch (this) {
        day => const Color(0xFFEBE8DF),
        sepia => const Color(0xFFDFD4BD),
        darkOriginal => const Color(0xFF181B21),
        dark => const Color(0xFF1D1F24),
        amoled => const Color(0xFF000000),
      };

  /// Paper sheet surface color for EPUB.
  /// Under [darkOriginal], EPUB renders as clean white physical book paper
  /// sitting on top of the dark reading desk (matching PDF original rendering).
  Color get epubPaperColor => this == darkOriginal
      ? const Color(0xFFFBFBF7)
      : paperColor;

  /// Body typography color for EPUB.
  Color get epubTextColor => this == darkOriginal
      ? const Color(0xFF1E1E1E)
      : textColor;

  /// Inner gutter curvature / binding shade for EPUB.
  Color get epubGutterColor => this == darkOriginal
      ? const Color(0xFFE4E1D6)
      : gutterColor;
}

/// Paper texture presets adapted from Librera Reader (bg1, bg2, bg3).
enum PaperTexturePreset {
  none(
    label: 'Polos',
    shortLabel: 'Polos',
    description: 'Tanpa tekstur (prosedural halus)',
    assetPath: null,
  ),
  antique(
    label: 'Kertas Antik',
    shortLabel: 'Antik',
    description: 'Serat kertas vintage organik (Librera bg1)',
    assetPath: 'assets/textures/paper_1.jpg',
  ),
  sepia(
    label: 'Sepia Klasik',
    shortLabel: 'Klasik',
    description: 'Tekstur kertas kerajinan hangat (Librera bg2)',
    assetPath: 'assets/textures/paper_2.jpg',
  ),
  manuscript(
    label: 'Manuskrip',
    shortLabel: 'Manuskrip',
    description: 'Parchment manuskrip keemasan (Librera bg3)',
    assetPath: 'assets/textures/paper_3.jpg',
  );

  const PaperTexturePreset({
    required this.label,
    required this.shortLabel,
    required this.description,
    this.assetPath,
  });

  final String label;
  final String shortLabel;
  final String description;
  final String? assetPath;

  static PaperTexturePreset fromString(String? raw) {
    if (raw == null) return PaperTexturePreset.none;
    for (final v in PaperTexturePreset.values) {
      if (v.name == raw) return v;
    }
    return PaperTexturePreset.none;
  }
}

class AppTheme {
  static ThemeData darkLibraryTheme() {
    const surface = Color(0xFF15161A);
    const card = Color(0xFF1E2027);
    const accent = Color(0xFFD99B52);
    const divider = Color(0xFF2B2E38);

    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: surface,
      dividerColor: divider,
      dividerTheme: const DividerThemeData(color: divider),
      colorScheme: ColorScheme.dark(
        primary: accent,
        secondary: const Color(0xFF8FB8DE),
        surface: card,
        onSurface: const Color(0xFFECEEF2),
        onSurfaceVariant: const Color(0xFF9EA5B5),
        surfaceContainerHighest: const Color(0xFF282B34),
        outlineVariant: const Color(0xFF333745),
      ),
      cardColor: card,
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF121317),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: const Color(0xFF242731),
        selectedColor: accent.withValues(alpha: 0.24),
        labelStyle: const TextStyle(fontSize: 12),
        side: const BorderSide(color: Color(0xFF333745)),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: card,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
      ),
    );
  }

  static ThemeData lightLibraryTheme() {
    const surface = Color(0xFFF5F6F8);
    const card = Color(0xFFFFFFFF);
    const accent = Color(0xFFB67122);
    const divider = Color(0xFFE2E6EE);

    final base = ThemeData.light(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: surface,
      dividerColor: divider,
      dividerTheme: const DividerThemeData(color: divider),
      colorScheme: ColorScheme.light(
        primary: accent,
        onPrimary: Colors.white,
        secondary: const Color(0xFF356799),
        surface: card,
        onSurface: const Color(0xFF1A1D24),
        onSurfaceVariant: const Color(0xFF5D6472),
        surfaceContainerHighest: const Color(0xFFE9ECF2),
        outlineVariant: const Color(0xFFD5DBE6),
      ),
      cardColor: card,
      appBarTheme: const AppBarTheme(
        backgroundColor: card,
        foregroundColor: Color(0xFF1A1D24),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: const Color(0xFFECEFF4),
        selectedColor: accent.withValues(alpha: 0.16),
        labelStyle: const TextStyle(fontSize: 12, color: Color(0xFF1E222B)),
        side: const BorderSide(color: Color(0xFFD5DBE6)),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: card,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
      ),
    );
  }
}

