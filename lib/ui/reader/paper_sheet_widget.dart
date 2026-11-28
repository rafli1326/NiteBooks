import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'page_curl_widget.dart';

/// Renders a physical paper sheet with realistic paper elevation,
/// soft curvature lighting, and deterministic micro-fiber grain texture.
class PaperSheet extends StatelessWidget {
  const PaperSheet({
    super.key,
    required this.child,
    required this.paperColor,
    required this.gutterColor,
    required this.slot,
    this.isDark = false,
    this.texture = PaperTexturePreset.none,
    this.textureOpacity = 0.78,
    this.header,
    this.footer,
    this.margin,
  });

  final Widget child;
  final Color paperColor;
  final Color gutterColor;
  final PageSpreadSlot slot;
  final bool isDark;
  final PaperTexturePreset texture;
  final double textureOpacity;
  final Widget? header;
  final Widget? footer;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    // Physical book margins over reading desk:
    // When dual-facing spread, outer edges leave space for desk drop shadow,
    // and inner edges join seamlessly at the spine.
    final sheetMargin = margin ??
        switch (slot) {
          PageSpreadSlot.left => const EdgeInsets.fromLTRB(4, 0, 0, 0),
          PageSpreadSlot.right => const EdgeInsets.fromLTRB(0, 0, 4, 0),
          PageSpreadSlot.single => EdgeInsets.zero,
        };

    final borderRadius = switch (slot) {
      PageSpreadSlot.left => const BorderRadius.horizontal(
          left: Radius.circular(3.0),
        ),
      PageSpreadSlot.right => const BorderRadius.horizontal(
          right: Radius.circular(3.0),
        ),
      PageSpreadSlot.single => BorderRadius.circular(3.0),
    };

    final elevationShadow = BoxShadow(
      color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.16),
      blurRadius: 10,
      offset: switch (slot) {
        PageSpreadSlot.left => const Offset(-3, 3),
        PageSpreadSlot.right => const Offset(3, 3),
        PageSpreadSlot.single => const Offset(0, 4),
      },
    );

    return Padding(
      padding: sheetMargin,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: paperColor,
          borderRadius: borderRadius,
          boxShadow: [elevationShadow],
        ),
        child: ClipRRect(
          borderRadius: borderRadius,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Physical paper texture (Librera-style full page fit)
              if (texture.assetPath != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: borderRadius,
                        image: DecorationImage(
                          image: AssetImage(texture.assetPath!),
                          fit: BoxFit.fill,
                          opacity: isDark
                              ? (textureOpacity * 0.35).clamp(0.05, 0.6)
                              : textureOpacity.clamp(0.05, 1.0),
                          colorFilter: isDark
                              ? ColorFilter.mode(
                                  paperColor,
                                  BlendMode.colorBurn,
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),

              // 2. Soft paper curvature lighting (ambient gradient across sheet)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _PaperAmbientLightingPainter(
                      slot: slot,
                      isDark: isDark,
                      gutterColor: gutterColor,
                    ),
                  ),
                ),
              ),

              // 3. Procedural bookpaper micro-fiber grain texture (if no bitmap texture)
              if (texture == PaperTexturePreset.none)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _ProceduralPaperGrainPainter(
                        isDark: isDark,
                        paperColor: paperColor,
                      ),
                    ),
                  ),
                ),

              // 3. Page layout: Running Header + Text Body + Running Footer
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ?header,
                  Expanded(child: child),
                  ?footer,
                ],
              ),

              // 4. Paper rim highlight (0.5px edge highlight)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: borderRadius,
                      border: Border.all(
                        color: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: isDark ? 0.06 : 0.035),
                        width: 0.5,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Paints ambient lighting on the paper leaf: subtle diffuse reflection in center,
/// soft gutter shade at spine, and gentle corner vignette.
class _PaperAmbientLightingPainter extends CustomPainter {
  const _PaperAmbientLightingPainter({
    required this.slot,
    required this.isDark,
    required this.gutterColor,
  });

  final PageSpreadSlot slot;
  final bool isDark;
  final Color gutterColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final isLeft = slot == PageSpreadSlot.left;
    final isRight = slot == PageSpreadSlot.right;

    // Linear curvature gradient across the spread leaf
    final gradient = LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: isLeft
          ? [
              // Left page: slight outer vignette -> bright diffuse center -> gutter crease
              Colors.black.withValues(alpha: isDark ? 0.04 : 0.015),
              Colors.white.withValues(alpha: isDark ? 0.02 : 0.03),
              gutterColor.withValues(alpha: isDark ? 0.12 : 0.08),
            ]
          : isRight
              ? [
                  // Right page: gutter crease -> bright diffuse center -> outer vignette
                  gutterColor.withValues(alpha: isDark ? 0.12 : 0.08),
                  Colors.white.withValues(alpha: isDark ? 0.02 : 0.03),
                  Colors.black.withValues(alpha: isDark ? 0.04 : 0.015),
                ]
              : [
                  // Single page (portrait): soft bilateral vignette
                  Colors.black.withValues(alpha: isDark ? 0.04 : 0.02),
                  Colors.white.withValues(alpha: isDark ? 0.02 : 0.04),
                  Colors.black.withValues(alpha: isDark ? 0.04 : 0.02),
                ],
      stops: isLeft
          ? const [0.0, 0.45, 1.0]
          : isRight
              ? const [0.0, 0.55, 1.0]
              : const [0.0, 0.50, 1.0],
    );

    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = gradient.createShader(Offset.zero & size)
        ..blendMode = isDark ? BlendMode.plus : BlendMode.multiply,
    );
  }

  @override
  bool shouldRepaint(covariant _PaperAmbientLightingPainter old) =>
      old.slot != slot ||
      old.isDark != isDark ||
      old.gutterColor != gutterColor;
}

/// Ultra-lightweight deterministic procedural bookpaper grain & micro-fiber stipple.
/// Operates in < 0.05ms GPU time per frame without external bitmap images.
class _ProceduralPaperGrainPainter extends CustomPainter {
  const _ProceduralPaperGrainPainter({
    required this.isDark,
    required this.paperColor,
  });

  final bool isDark;
  final Color paperColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final paintDark = Paint()
      ..color = (isDark ? Colors.white : Colors.black)
          .withValues(alpha: isDark ? 0.016 : 0.024)
      ..strokeWidth = 1.0;

    final paintLight = Paint()
      ..color = (isDark ? Colors.black : Colors.white)
          .withValues(alpha: isDark ? 0.038 : 0.032)
      ..strokeWidth = 1.0;

    const step = 26.0;
    final cols = (size.width / step).ceil();
    final rows = (size.height / step).ceil();

    final darkPoints = <Offset>[];
    final lightPoints = <Offset>[];

    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        // Deterministic LCG hash based on row and column coordinates
        final seed = (r * 1973 + c * 9277) & 0x7FFFFFFF;
        final hash1 = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
        final hash2 = (hash1 * 1103515245 + 12345) & 0x7FFFFFFF;
        final hash3 = (hash2 * 1103515245 + 12345) & 0x7FFFFFFF;

        final dx = ((hash1 % 1000) / 1000.0) * step;
        final dy = ((hash2 % 1000) / 1000.0) * step;
        final isFiber = (hash3 % 5) == 0;

        final x = c * step + dx;
        final y = r * step + dy;
        if (x >= size.width || y >= size.height) continue;

        if (isFiber) {
          // Micro paper fiber stroke (1.4 - 2.8px)
          final angle = (hash2 % 360) * math.pi / 180.0;
          final len = 1.4 + (hash1 % 100) / 70.0;
          final p1 = Offset(x, y);
          final p2 = Offset(x + math.cos(angle) * len, y + math.sin(angle) * len);
          canvas.drawLine(p1, p2, (hash3 % 2 == 0) ? paintDark : paintLight);
        } else {
          if (hash3 % 2 == 0) {
            darkPoints.add(Offset(x, y));
          } else {
            lightPoints.add(Offset(x, y));
          }
        }
      }
    }

    if (darkPoints.isNotEmpty) {
      canvas.drawPoints(ui.PointMode.points, darkPoints, paintDark);
    }
    if (lightPoints.isNotEmpty) {
      canvas.drawPoints(ui.PointMode.points, lightPoints, paintLight);
    }
  }

  @override
  bool shouldRepaint(covariant _ProceduralPaperGrainPainter old) =>
      old.isDark != isDark || old.paperColor != paperColor;
}
