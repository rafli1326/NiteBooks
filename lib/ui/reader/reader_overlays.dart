import 'package:flutter/material.dart';

import '../../models/book.dart';
import '../../services/parsers/document_parser.dart';
import '../theme/app_theme.dart';
import 'widgets/physical_bookmark_card.dart';

class ReaderSettingsPanel extends StatelessWidget {
  const ReaderSettingsPanel({
    super.key,
    required this.isEpub,
    required this.palette,
    required this.fontSize,
    required this.lineHeight,
    required this.margin,
    required this.brightness,
    required this.readingDirection,
    required this.onPaletteChanged,
    required this.onFontSizeChanged,
    required this.onLineHeightChanged,
    required this.onMarginChanged,
    required this.onBrightnessChanged,
    required this.onDirectionChanged,
    this.haveCover = true,
    this.spineInterval = 0.0,
    this.onHaveCoverChanged,
    this.onSpineIntervalChanged,
    this.paperSize = EpubPaperSize.book,
    this.onPaperSizeChanged,
    this.texture = PaperTexturePreset.none,
    this.textureOpacity = 0.78,
    this.onTextureChanged,
    this.onTextureOpacityChanged,
  });

  final bool isEpub;
  final ReaderPaletteMode palette;
  final double fontSize;
  final double lineHeight;
  final double margin;
  final double brightness;
  final ReadingDirection readingDirection;
  final ValueChanged<ReaderPaletteMode> onPaletteChanged;
  final ValueChanged<double> onFontSizeChanged;
  final ValueChanged<double> onLineHeightChanged;
  final ValueChanged<double> onMarginChanged;
  final ValueChanged<double> onBrightnessChanged;
  final ValueChanged<ReadingDirection> onDirectionChanged;
  final bool haveCover;
  final double spineInterval;
  final ValueChanged<bool>? onHaveCoverChanged;
  final ValueChanged<double>? onSpineIntervalChanged;
  final EpubPaperSize paperSize;
  final ValueChanged<EpubPaperSize>? onPaperSizeChanged;
  final PaperTexturePreset texture;
  final double textureOpacity;
  final ValueChanged<PaperTexturePreset>? onTextureChanged;
  final ValueChanged<double>? onTextureOpacityChanged;

  @override
  Widget build(BuildContext context) {
    final segmentStyle = SegmentedButton.styleFrom(
      visualDensity: VisualDensity.compact,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: Colors.white70,
      selectedForegroundColor: Colors.white,
      backgroundColor: Colors.white.withValues(alpha: 0.08),
      selectedBackgroundColor: Theme.of(context).colorScheme.primary,
      side: const BorderSide(color: Colors.white24),
    );

    return Theme(
      data: AppTheme.darkLibraryTheme(),
      child: Container(
        width: 370,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFF1D1F26).withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white12),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.48),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: (MediaQuery.sizeOf(context).height -
                    MediaQuery.paddingOf(context).top -
                    MediaQuery.paddingOf(context).bottom -
                    184)
                .clamp(160.0, 620.0),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Tampilan & Kenyamanan Baca',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
          const SizedBox(height: 14),
          // Brightness slider
          Row(
            children: [
              const Icon(Icons.brightness_low, size: 18),
              Expanded(
                child: Slider(
                  value: brightness.clamp(0.05, 1.0),
                  min: 0.05,
                  max: 1.0,
                  onChanged: onBrightnessChanged,
                ),
              ),
              const Icon(Icons.brightness_high, size: 18),
            ],
          ),
          const SizedBox(height: 8),
          // Theme palette swatches
          const Text(
            'Tema Kertas',
            style: TextStyle(fontSize: 12, color: Colors.white60),
          ),
          const SizedBox(height: 8),
          Row(
            children: ReaderPaletteMode.values.map((mode) {
              final selected = mode == palette;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2.5),
                  child: Tooltip(
                    message: mode.label,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => onPaletteChanged(mode),
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: mode.paperColor,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: selected
                                ? Theme.of(context).colorScheme.primary
                                : Colors.white24,
                            width: selected ? 2.2 : 1,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              mode.shortLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                height: 1.15,
                                color: mode.textColor,
                              ),
                            ),
                            if (mode.sublabel != null)
                              Text(
                                mode.sublabel!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w500,
                                  height: 1.15,
                                  color: mode.textColor.withValues(alpha: 0.72),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          // Paper Texture selector (Librera-style presets)
          const Text(
            'Tekstur Kertas (Librera)',
            style: TextStyle(fontSize: 12, color: Colors.white60),
          ),
          const SizedBox(height: 8),
          Row(
            children: PaperTexturePreset.values.map((preset) {
              final selected = preset == texture;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2.5),
                  child: Tooltip(
                    message: preset.description,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => onTextureChanged?.call(preset),
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: selected
                              ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.22)
                              : Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: selected
                                ? Theme.of(context).colorScheme.primary
                                : Colors.white24,
                            width: selected ? 2.0 : 1.0,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            preset.shortLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                              color: selected ? Colors.white : Colors.white70,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          // Reading Direction (LTR / RTL)
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                const Text(
                  'Arah Halaman',
                  style: TextStyle(fontSize: 12.5, color: Colors.white70),
                ),
                SegmentedButton<ReadingDirection>(
                  showSelectedIcon: false,
                  style: segmentStyle,
                  segments: const [
                    ButtonSegment(
                      value: ReadingDirection.ltr,
                      label: Text('LTR', style: TextStyle(fontSize: 12)),
                    ),
                    ButtonSegment(
                      value: ReadingDirection.rtl,
                      label: Text('RTL', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                  selected: {readingDirection},
                  onSelectionChanged: (set) => onDirectionChanged(set.first),
                ),
              ],
            ),
          ),
          if (onHaveCoverChanged != null) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  const Text(
                    'Sampul Halaman 1',
                    style: TextStyle(fontSize: 12.5, color: Colors.white70),
                  ),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: segmentStyle,
                    segments: const [
                      ButtonSegment(
                        value: true,
                        label: Text('Solo', style: TextStyle(fontSize: 11)),
                      ),
                      ButtonSegment(
                        value: false,
                        label: Text('Ganda', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                    selected: {haveCover},
                    onSelectionChanged: (set) => onHaveCoverChanged!(set.first),
                  ),
                ],
              ),
            ),
          ],
          if (onSpineIntervalChanged != null) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  const Text(
                    'Celah Punggung',
                    style: TextStyle(fontSize: 12.5, color: Colors.white70),
                  ),
                  SegmentedButton<double>(
                    showSelectedIcon: false,
                    style: segmentStyle,
                    segments: const [
                      ButtonSegment(
                        value: 0.0,
                        label: Text('Rapat', style: TextStyle(fontSize: 11)),
                      ),
                      ButtonSegment(
                        value: 10.0,
                        label: Text('Kecil', style: TextStyle(fontSize: 11)),
                      ),
                      ButtonSegment(
                        value: 24.0,
                        label: Text('Lebar', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                    selected: {
                      spineInterval <= 0.0
                          ? 0.0
                          : (spineInterval <= 14.0 ? 10.0 : 24.0)
                    },
                    onSelectionChanged: (set) =>
                        onSpineIntervalChanged!(set.first),
                  ),
                ],
              ),
            ),
          ],
          if (isEpub) ...[
            if (onPaperSizeChanged != null) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    const Text(
                      'Ukuran Kertas',
                      style: TextStyle(fontSize: 12.5, color: Colors.white70),
                    ),
                    SegmentedButton<EpubPaperSize>(
                      showSelectedIcon: false,
                      style: segmentStyle,
                      segments: const [
                        ButtonSegment(
                          value: EpubPaperSize.book,
                          label: Text('Buku', style: TextStyle(fontSize: 11)),
                        ),
                        ButtonSegment(
                          value: EpubPaperSize.a5,
                          label: Text('A5', style: TextStyle(fontSize: 11)),
                        ),
                        ButtonSegment(
                          value: EpubPaperSize.pocket,
                          label: Text('Saku', style: TextStyle(fontSize: 11)),
                        ),
                        ButtonSegment(
                          value: EpubPaperSize.full,
                          label: Text('Penuh', style: TextStyle(fontSize: 11)),
                        ),
                      ],
                      selected: {paperSize},
                      onSelectionChanged: (set) =>
                          onPaperSizeChanged!(set.first),
                    ),
                  ],
                ),
              ),
            ],
            const Divider(height: 22),
            _LabeledSlider(
              label: 'Ukuran Font (${fontSize.round()} pt)',
              value: fontSize,
              min: 13,
              max: 28,
              onChanged: onFontSizeChanged,
            ),
            _LabeledSlider(
              label: 'Spasi Baris (${lineHeight.toStringAsFixed(2)})',
              value: lineHeight,
              min: 1.2,
              max: 2.0,
              onChanged: onLineHeightChanged,
            ),
            _LabeledSlider(
              label: 'Margin Tepi (${margin.round()} px)',
              value: margin,
              min: 16,
              max: 56,
              onChanged: onMarginChanged,
            ),
          ],
          if (texture != PaperTexturePreset.none && onTextureOpacityChanged != null) ...[
            const SizedBox(height: 6),
            _LabeledSlider(
              label: 'Kepekatan Tekstur (${(textureOpacity * 100).round()}%)',
              value: textureOpacity.clamp(0.1, 1.0),
              min: 0.1,
              max: 1.0,
              onChanged: onTextureOpacityChanged!,
            ),
          ],
        ],
      ),
    ),
    ),
    ),
    );
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class ReaderNavigationSheet extends StatelessWidget {
  const ReaderNavigationSheet({
    super.key,
    required this.toc,
    required this.bookmarks,
    required this.currentPage,
    required this.onJumpToPage,
    required this.onDeleteBookmark,
    this.book,
  });

  final List<TocEntry> toc;
  final List<Bookmark> bookmarks;
  final int currentPage;
  final ValueChanged<int> onJumpToPage;
  final ValueChanged<String> onDeleteBookmark;
  final Book? book;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Drawer(
        width: 360,
        backgroundColor: const Color(0xFF181A20),
        child: SafeArea(
          child: Column(
            children: [
              const TabBar(
                tabs: [
                  Tab(icon: Icon(Icons.toc), text: 'Daftar Isi'),
                  Tab(icon: Icon(Icons.bookmark), text: 'Bookmark'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    toc.isEmpty
                        ? const Center(
                            child: Text(
                              'Daftar isi tidak tersedia untuk dokumen ini.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white54),
                            ),
                          )
                        : ListView.builder(
                            itemCount: toc.length,
                            itemBuilder: (context, index) {
                              final entry = toc[index];
                              return ListTile(
                                title: Text(
                                  entry.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13.5),
                                ),
                                trailing: Text(
                                  'Hal. ${entry.pageIndex + 1}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.white54,
                                  ),
                                ),
                                onTap: () {
                                  Navigator.pop(context);
                                  onJumpToPage(entry.pageIndex);
                                },
                              );
                            },
                          ),
                    bookmarks.isEmpty
                        ? const Center(
                            child: Text(
                              'Belum ada bookmark.\nKetuk ikon bookmark di sudut kanan atas halaman.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white54),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            itemCount: bookmarks.length,
                            itemBuilder: (context, index) {
                              final bm = bookmarks[index];
                              return MiniBookmarkCard(
                                bookmark: bm,
                                book: book,
                                onTap: () {
                                  Navigator.pop(context);
                                  onJumpToPage(bm.pageNumber);
                                },
                                onDelete: () => onDeleteBookmark(bm.id),
                              );
                            },
                          ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

