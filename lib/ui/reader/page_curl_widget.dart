import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/book.dart';

typedef PageWidgetBuilder = Widget Function(BuildContext context, int pageIndex);

/// Slot position of a rendered page inside a spread.
enum PageSpreadSlot {
  single,
  left,
  right;

  /// Returns the spread slot ancestor for [context], defaulting to [single].
  static PageSpreadSlot of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<_PageSpreadSlotScope>()
            ?.slot ??
        PageSpreadSlot.single;
  }
}

class _PageSpreadSlotScope extends InheritedWidget {
  const _PageSpreadSlotScope({
    required this.slot,
    required super.child,
  });

  final PageSpreadSlot slot;

  @override
  bool updateShouldNotify(covariant _PageSpreadSlotScope old) =>
      old.slot != slot;
}

class PageCurlReader extends StatefulWidget {
  const PageCurlReader({
    super.key,
    required this.pageCount,
    required this.currentPage,
    required this.readingDirection,
    required this.paperColor,
    required this.gutterColor,
    required this.pageBuilder,
    required this.onPageChanged,
    required this.onToggleHud,
    this.deskColor,
    this.haveCover = true,
    this.spineInterval = 0.0,
  });

  final int pageCount;
  final int currentPage;
  final ReadingDirection readingDirection;
  final Color paperColor;
  final Color gutterColor;
  final PageWidgetBuilder pageBuilder;
  final ValueChanged<int> onPageChanged;
  final VoidCallback onToggleHud;
  final Color? deskColor;
  final bool haveCover;
  final double spineInterval;

  @override
  State<PageCurlReader> createState() => _PageCurlReaderState();
}

class _PageCurlReaderState extends State<PageCurlReader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animCtrl;

  bool _isDragging = false;
  double _curlProgress = 0.0; // 0..1
  bool _curlingFromRight = true;
  int _targetDelta = 0; // +step or -step
  double _dragTipY = 0.5; // normalized 0..1
  double _startLocalX = 0.0;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    )..addListener(() {
        setState(() {
          _curlProgress = _animCtrl.value;
        });
      });
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  bool _isDualSpread(BoxConstraints constraints) =>
      constraints.maxWidth > constraints.maxHeight &&
      constraints.maxWidth >= 680;

  int _alignSpreadStart(int page, bool isDual) {
    final maxPage = math.max(0, widget.pageCount - 1);
    final int clamped = page.clamp(0, maxPage).toInt();
    if (!isDual) return clamped;
    if (widget.haveCover) {
      if (clamped == 0) return 0;
      // Cover (0) stays solo; content spreads start on odd indices (1&2, 3&4, ...).
      return clamped.isOdd ? clamped : clamped - 1;
    } else {
      // Non-cover mode: spreads pair evenly (0&1, 2&3, 4&5, ...)
      return (clamped ~/ 2) * 2;
    }
  }

  bool _canStep(int currentStart, int delta) {
    final target = currentStart + delta;
    return target >= 0 && target < widget.pageCount;
  }

  /// Resolves logical spread delta from curl side using cover-first or continuous pairing.
  int _deltaForSide({
    required int currentStart,
    required bool fromRight,
    required bool isDual,
  }) {
    final isRtl = widget.readingDirection == ReadingDirection.rtl;
    final forward = fromRight ? !isRtl : isRtl;
    if (!isDual) return forward ? 1 : -1;
    if (widget.haveCover) {
      if (forward) return currentStart == 0 ? 1 : 2;
      return currentStart <= 1 ? -1 : -2;
    } else {
      return forward ? 2 : -2;
    }
  }

  Future<void> _animateFlip({
    required int currentStart,
    required bool fromRight,
    required int delta,
    double startProgress = 0.0,
    double tipY = 0.6,
  }) async {
    if (_animCtrl.isAnimating) return;
    if (!_canStep(currentStart, delta)) return;

    setState(() {
      _curlingFromRight = fromRight;
      _targetDelta = delta;
      _dragTipY = tipY;
    });

    _animCtrl.value = startProgress;
    await _animCtrl.animateTo(1.0, curve: Curves.easeOutCubic);
    if (!mounted) return;

    final nextPage = (currentStart + delta).clamp(0, widget.pageCount - 1);
    setState(() {
      _curlProgress = 0.0;
      _targetDelta = 0;
    });
    widget.onPageChanged(nextPage);
  }

  Future<void> _animateCancel(double startProgress) async {
    _animCtrl.value = startProgress;
    await _animCtrl.animateBack(0.0, curve: Curves.easeOutCubic);
    if (!mounted) return;
    setState(() {
      _curlProgress = 0.0;
      _targetDelta = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.pageCount <= 0) {
      return const Center(child: Text('Halaman tidak tersedia'));
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDual = _isDualSpread(constraints);
        final currentStart = _alignSpreadStart(widget.currentPage, isDual);
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;

        final hasActiveCurl = _targetDelta != 0 && _curlProgress > 0.001;
        final nextStart = hasActiveCurl
            ? (currentStart + _targetDelta).clamp(0, widget.pageCount - 1)
            : currentStart;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) {
            if (_animCtrl.isAnimating) return;
            final x = details.localPosition.dx;
            final yNorm = (details.localPosition.dy / height).clamp(0.15, 0.85);
            final isRtl = widget.readingDirection == ReadingDirection.rtl;

            final isTurnLeftZone = isRtl
                ? (x < width * 0.2 ||
                    (isDual &&
                        widget.haveCover &&
                        currentStart == 0 &&
                        x < width * 0.32))
                : (x < width * 0.2);
            final isTurnRightZone = !isRtl
                ? (x > width * 0.8 ||
                    (isDual &&
                        widget.haveCover &&
                        currentStart == 0 &&
                        x > width * 0.68))
                : (x > width * 0.8);

            if (isTurnLeftZone) {
              final delta = _deltaForSide(
                currentStart: currentStart,
                fromRight: false,
                isDual: isDual,
              );
              if (_canStep(currentStart, delta)) {
                _animateFlip(
                  currentStart: currentStart,
                  fromRight: false,
                  delta: delta,
                  tipY: yNorm,
                );
                return;
              }
            } else if (isTurnRightZone) {
              final delta = _deltaForSide(
                currentStart: currentStart,
                fromRight: true,
                isDual: isDual,
              );
              if (_canStep(currentStart, delta)) {
                _animateFlip(
                  currentStart: currentStart,
                  fromRight: true,
                  delta: delta,
                  tipY: yNorm,
                );
                return;
              }
            }
            widget.onToggleHud();
          },
          onHorizontalDragStart: (details) {
            if (_animCtrl.isAnimating) return;
            _startLocalX = details.localPosition.dx;
            _isDragging = true;
            _dragTipY = (details.localPosition.dy / height).clamp(0.1, 0.9);
            _targetDelta = 0;
          },
          onHorizontalDragUpdate: (details) {
            if (!_isDragging || _animCtrl.isAnimating) return;
            final dx = details.localPosition.dx - _startLocalX;
            _dragTipY = (details.localPosition.dy / height).clamp(0.1, 0.9);

            final fromRight = dx < 0;
            final delta = _deltaForSide(
              currentStart: currentStart,
              fromRight: fromRight,
              isDual: isDual,
            );
            if (!_canStep(currentStart, delta)) {
              setState(() {
                _targetDelta = 0;
                _curlProgress = 0.0;
              });
              return;
            }

            final dragSpan = isDual ? (width * 0.45) : (width * 0.72);
            final progress = (dx.abs() / dragSpan).clamp(0.0, 0.99);
            setState(() {
              _curlingFromRight = fromRight;
              _targetDelta = delta;
              _curlProgress = progress;
            });
          },
          onHorizontalDragEnd: (details) {
            if (!_isDragging) return;
            _isDragging = false;
            if (_targetDelta == 0 || _curlProgress <= 0.001) return;

            final vx = details.velocity.pixelsPerSecond.dx;
            final fastFling = (_curlingFromRight && vx < -320) ||
                (!_curlingFromRight && vx > 320);

            if (_curlProgress > 0.28 || fastFling) {
              _animateFlip(
                currentStart: currentStart,
                fromRight: _curlingFromRight,
                delta: _targetDelta,
                startProgress: _curlProgress,
                tipY: _dragTipY,
              );
            } else {
              _animateCancel(_curlProgress);
            }
          },
          child: hasActiveCurl
              ? (isDual
                  ? _buildDualSpreadCurl(
                      width: width,
                      height: height,
                      currentStart: currentStart,
                      nextStart: nextStart,
                      fromRight: _curlingFromRight,
                      progress: _curlProgress,
                      tipY: _dragTipY,
                    )
                  : _buildSinglePageCurl(
                      width: width,
                      height: height,
                      currentStart: currentStart,
                      nextStart: nextStart,
                      fromRight: _curlingFromRight,
                      progress: _curlProgress,
                      tipY: _dragTipY,
                    ))
              : _SpreadSurface(
                  startPage: currentStart,
                  pageCount: widget.pageCount,
                  isDual: isDual,
                  readingDirection: widget.readingDirection,
                  paperColor: widget.paperColor,
                  gutterColor: widget.gutterColor,
                  deskColor: widget.deskColor,
                  pageBuilder: widget.pageBuilder,
                  haveCover: widget.haveCover,
                  spineInterval: widget.spineInterval,
                ),
        );
      },
    );
  }

  Widget _buildSlotPage(PageSpreadSlot slot, int? pageIndex) {
    final bg = widget.deskColor ?? widget.paperColor;
    if (pageIndex == null || pageIndex < 0 || pageIndex >= widget.pageCount) {
      return ColoredBox(
        color: bg,
        child: const SizedBox.expand(),
      );
    }
    return ColoredBox(
      color: bg,
      child: _PageSpreadSlotScope(
        slot: slot,
        child: Builder(
          builder: (slotContext) => widget.pageBuilder(slotContext, pageIndex),
        ),
      ),
    );
  }

  Widget _buildSpineCrease(double height) {
    return IgnorePointer(
      child: Center(
        child: Container(
          width: 36,
          height: height,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              stops: const [0.0, 0.22, 0.42, 0.50, 0.58, 0.78, 1.0],
              colors: [
                Colors.transparent,
                Colors.black.withValues(alpha: 0.015),
                widget.gutterColor.withValues(alpha: 0.06),
                Colors.black.withValues(alpha: 0.14),
                widget.gutterColor.withValues(alpha: 0.06),
                Colors.black.withValues(alpha: 0.015),
                Colors.transparent,
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSinglePageCurl({
    required double width,
    required double height,
    required int currentStart,
    required int nextStart,
    required bool fromRight,
    required double progress,
    required double tipY,
  }) {
    final g = _LeafCurlGeometry(
      leafSize: Size(width, height),
      progress: progress,
      curlingFromRight: fromRight,
      tipY: tipY,
    );

    final leftRatio = (currentStart / math.max(1, widget.pageCount - 1)).clamp(0.0, 1.0);
    final leftThickness = (2.0 + leftRatio * 5.0).clamp(2.0, 7.0);
    final rightThickness = (2.0 + (1.0 - leftRatio) * 5.0).clamp(2.0, 7.0);

    return Stack(
      fit: StackFit.expand,
      children: [
        _buildSlotPage(PageSpreadSlot.single, nextStart),
        ClipPath(
          clipper: _LeafClipper(
            topX: g.topX,
            midX: g.midX,
            bottomX: g.bottomX,
            keepLeft: fromRight,
          ),
          child: _buildSlotPage(PageSpreadSlot.single, currentStart),
        ),
        IgnorePointer(
          child: CustomPaint(
            size: Size(width, height),
            painter: _LeafCurlOverlayPainter(
              progress: progress,
              curlingFromRight: fromRight,
              tipY: tipY,
              paperColor: widget.paperColor,
            ),
          ),
        ),
        // FlipHTML5 Fore-edge page thickness (outer borders)
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 8,
          child: IgnorePointer(
            child: CustomPaint(
              painter: _BookForeEdgePainter(
                isLeft: true,
                paperColor: widget.paperColor,
                thickness: leftThickness,
              ),
            ),
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: 8,
          child: IgnorePointer(
            child: CustomPaint(
              painter: _BookForeEdgePainter(
                isLeft: false,
                paperColor: widget.paperColor,
                thickness: rightThickness,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDualSpreadCurl({
    required double width,
    required double height,
    required int currentStart,
    required int nextStart,
    required bool fromRight,
    required double progress,
    required double tipY,
  }) {
    final halfWidth = width / 2;
    final isRtl = widget.readingDirection == ReadingDirection.rtl;
    final forward = fromRight ? !isRtl : isRtl;

    final leftRatio = (currentStart / math.max(1, widget.pageCount - 1)).clamp(0.0, 1.0);
    final leftThickness = (2.0 + leftRatio * 5.0).clamp(2.0, 7.0);
    final rightThickness = (2.0 + (1.0 - leftRatio) * 5.0).clamp(2.0, 7.0);

    // Solo Cover forward turn: page 0 opening to spread 1 & 2
    if (widget.haveCover && currentStart == 0) {
      return _buildCoverForwardCurl(
        width: width,
        height: height,
        currentStart: currentStart,
        nextStart: nextStart,
        progress: progress,
        tipY: tipY,
        isRtl: isRtl,
      );
    }

    // Returning backward to solo cover: spread closing back to cover 0
    if (widget.haveCover && nextStart == 0) {
      return _buildCoverBackwardCurl(
        width: width,
        height: height,
        currentStart: currentStart,
        nextStart: nextStart,
        progress: progress,
        tipY: tipY,
        isRtl: isRtl,
      );
    }

    // Standard Dual Facing Pages: turning ONE leaf over the center spine
    final hasCurrentSecond = currentStart + 1 < widget.pageCount;
    final currentLeftIndex =
        isRtl ? (hasCurrentSecond ? currentStart + 1 : null) : currentStart;
    final currentRightIndex =
        isRtl ? currentStart : (hasCurrentSecond ? currentStart + 1 : null);

    final hasNextSecond = nextStart + 1 < widget.pageCount;
    final nextLeftIndex =
        isRtl ? (hasNextSecond ? nextStart + 1 : null) : nextStart;
    final nextRightIndex =
        isRtl ? nextStart : (hasNextSecond ? nextStart + 1 : null);

    final turningRightLeaf = isRtl ? !forward : forward;

    Widget leftSpreadContent;
    Widget rightSpreadContent;

    if (turningRightLeaf) {
      // Right leaf turns forward toward spine (Phase 1), then lands onto left (Phase 2)
      if (progress <= 0.5) {
        final p = (progress / 0.5).clamp(0.0, 1.0);
        final g = _LeafCurlGeometry(
          leafSize: Size(halfWidth, height),
          progress: p,
          curlingFromRight: true,
          tipY: tipY,
        );

        // Left half: COMPLETELY STATIC currentLeftIndex + gutter curvature
        leftSpreadContent = Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.left, currentLeftIndex),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: true),
                ),
              ),
            ),
          ],
        );

        // Right half: Underneath is nextRightIndex, Top is curling currentRightIndex
        rightSpreadContent = Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.right, nextRightIndex),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: false),
                ),
              ),
            ),
            ClipPath(
              clipper: _LeafClipper(
                topX: g.topX,
                midX: g.midX,
                bottomX: g.bottomX,
                keepLeft: true,
              ),
              child: _buildSlotPage(
                  PageSpreadSlot.right, currentRightIndex),
            ),
            IgnorePointer(
              child: CustomPaint(
                size: Size(halfWidth, height),
                painter: _LeafCurlOverlayPainter(
                  progress: p,
                  curlingFromRight: true,
                  tipY: tipY,
                  paperColor: widget.paperColor,
                ),
              ),
            ),
          ],
        );
      } else {
        // Phase 2: Leaf crossed spine, lands onto left half
        final p = ((progress - 0.5) / 0.5).clamp(0.0, 1.0);
        final g = _LeafCurlGeometry(
          leafSize: Size(halfWidth, height),
          progress: p,
          curlingFromRight: true,
          tipY: tipY,
        );

        leftSpreadContent = Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.left, currentLeftIndex),
            ClipPath(
              clipper: _LeafClipper(
                topX: g.topX,
                midX: g.midX,
                bottomX: g.bottomX,
                keepLeft: false,
              ),
              child:
                  _buildSlotPage(PageSpreadSlot.left, nextLeftIndex),
            ),
            IgnorePointer(
              child: CustomPaint(
                size: Size(halfWidth, height),
                painter: _LeafCurlOverlayPainter(
                  progress: p,
                  curlingFromRight: true,
                  tipY: tipY,
                  paperColor: widget.paperColor,
                ),
              ),
            ),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: true),
                ),
              ),
            ),
          ],
        );

        rightSpreadContent = Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.right, nextRightIndex),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: false),
                ),
              ),
            ),
          ],
        );
      }
    } else {
      // Left leaf turns backward toward spine (Phase 1), then lands onto right (Phase 2)
      if (progress <= 0.5) {
        final p = (progress / 0.5).clamp(0.0, 1.0);
        final g = _LeafCurlGeometry(
          leafSize: Size(halfWidth, height),
          progress: p,
          curlingFromRight: false,
          tipY: tipY,
        );

        leftSpreadContent = Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.left, nextLeftIndex),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: true),
                ),
              ),
            ),
            ClipPath(
              clipper: _LeafClipper(
                topX: g.topX,
                midX: g.midX,
                bottomX: g.bottomX,
                keepLeft: false,
              ),
              child:
                  _buildSlotPage(PageSpreadSlot.left, currentLeftIndex),
            ),
            IgnorePointer(
              child: CustomPaint(
                size: Size(halfWidth, height),
                painter: _LeafCurlOverlayPainter(
                  progress: p,
                  curlingFromRight: false,
                  tipY: tipY,
                  paperColor: widget.paperColor,
                ),
              ),
            ),
          ],
        );

        rightSpreadContent = Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.right, currentRightIndex),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: false),
                ),
              ),
            ),
          ],
        );
      } else {
        // Phase 2: Leaf crossed spine, lands onto right half
        final p = ((progress - 0.5) / 0.5).clamp(0.0, 1.0);
        final g = _LeafCurlGeometry(
          leafSize: Size(halfWidth, height),
          progress: p,
          curlingFromRight: false,
          tipY: tipY,
        );

        leftSpreadContent = Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.left, nextLeftIndex),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: true),
                ),
              ),
            ),
          ],
        );

        rightSpreadContent = Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.right, currentRightIndex),
            ClipPath(
              clipper: _LeafClipper(
                topX: g.topX,
                midX: g.midX,
                bottomX: g.bottomX,
                keepLeft: true,
              ),
              child: _buildSlotPage(
                  PageSpreadSlot.right, nextRightIndex),
            ),
            IgnorePointer(
              child: CustomPaint(
                size: Size(halfWidth, height),
                painter: _LeafCurlOverlayPainter(
                  progress: p,
                  curlingFromRight: false,
                  tipY: tipY,
                  paperColor: widget.paperColor,
                ),
              ),
            ),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: false),
                ),
              ),
            ),
          ],
        );
      }
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        Row(
          children: [
            Expanded(child: leftSpreadContent),
            if (widget.spineInterval > 0) SizedBox(width: widget.spineInterval),
            Expanded(child: rightSpreadContent),
          ],
        ),
        if (widget.spineInterval <= 0) _buildSpineCrease(height),
        // FlipHTML5 Fore-edge stacked page thickness
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 8,
          child: IgnorePointer(
            child: CustomPaint(
              painter: _BookForeEdgePainter(
                isLeft: true,
                paperColor: widget.paperColor,
                thickness: leftThickness,
              ),
            ),
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: 8,
          child: IgnorePointer(
            child: CustomPaint(
              painter: _BookForeEdgePainter(
                isLeft: false,
                paperColor: widget.paperColor,
                thickness: rightThickness,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCoverForwardCurl({
    required double width,
    required double height,
    required int currentStart,
    required int nextStart,
    required double progress,
    required double tipY,
    required bool isRtl,
  }) {
    final halfWidth = width / 2;

    if (!isRtl) {
      // LTR: Closed cover starts centered [width/4 .. 3*width/4].
      // Spine moves from width/4 to width/2 as progress goes 0.0 -> 1.0.
      final spineX = width / 4 + (width / 4) * progress;
      final rightPageWidth = halfWidth;

      final hasNextSecond = nextStart + 1 < widget.pageCount;
      final nextRightIndex = hasNextSecond ? nextStart + 1 : null;
      final nextLeftIndex = nextStart;

      Widget leftContent;
      Widget rightContent;

      if (progress <= 0.5) {
        // Phase 1: Cover 0 curls from right toward spineX uncovering Page 2
        final p = (progress / 0.5).clamp(0.0, 1.0);
        final g = _LeafCurlGeometry(
          leafSize: Size(rightPageWidth, height),
          progress: p,
          curlingFromRight: true,
          tipY: tipY,
        );

        leftContent = const SizedBox.shrink();

        rightContent = Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.right, nextRightIndex),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: false),
                ),
              ),
            ),
            ClipPath(
              clipper: _LeafClipper(
                topX: g.topX,
                midX: g.midX,
                bottomX: g.bottomX,
                keepLeft: true,
              ),
              child: _buildSlotPage(PageSpreadSlot.single, 0),
            ),
            IgnorePointer(
              child: CustomPaint(
                size: Size(rightPageWidth, height),
                painter: _LeafCurlOverlayPainter(
                  progress: p,
                  curlingFromRight: true,
                  tipY: tipY,
                  paperColor: widget.paperColor,
                ),
              ),
            ),
          ],
        );
      } else {
        // Phase 2: Leaf crossed spineX, unfolding Page 1 onto the left
        final p = ((progress - 0.5) / 0.5).clamp(0.0, 1.0);
        final g = _LeafCurlGeometry(
          leafSize: Size(rightPageWidth, height),
          progress: p,
          curlingFromRight: true,
          tipY: tipY,
        );

        leftContent = Stack(
          fit: StackFit.expand,
          children: [
            ClipPath(
              clipper: _LeafClipper(
                topX: g.topX,
                midX: g.midX,
                bottomX: g.bottomX,
                keepLeft: false,
              ),
              child: _buildSlotPage(PageSpreadSlot.left, nextLeftIndex),
            ),
            IgnorePointer(
              child: CustomPaint(
                size: Size(rightPageWidth, height),
                painter: _LeafCurlOverlayPainter(
                  progress: p,
                  curlingFromRight: true,
                  tipY: tipY,
                  paperColor: widget.paperColor,
                ),
              ),
            ),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: true),
                ),
              ),
            ),
          ],
        );

        rightContent = Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.right, nextRightIndex),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: false),
                ),
              ),
            ),
          ],
        );
      }

      final leftRatio = progress.clamp(0.0, 1.0);
      final leftThickness = (2.0 + leftRatio * 5.0).clamp(2.0, 7.0);
      final rightThickness = (2.0 + (1.0 - leftRatio) * 5.0).clamp(2.0, 7.0);

      return Stack(
        fit: StackFit.expand,
        children: [
          // Left page slot (unfolding from spineX to left)
          if (progress > 0.5)
            Positioned(
              left: (spineX - halfWidth).clamp(0.0, width),
              top: 0,
              width: halfWidth,
              height: height,
              child: leftContent,
            ),
          // Right page slot (gliding with spineX)
          Positioned(
            left: spineX,
            top: 0,
            width: halfWidth,
            height: height,
            child: rightContent,
          ),
          // Moving spine crease
          if (widget.spineInterval <= 0)
            Positioned(
              left: spineX - 18,
              top: 0,
              width: 36,
              height: height,
              child: _buildSpineCrease(height),
            ),
          // Fore-edge on outer right
          Positioned(
            left: spineX + halfWidth - 8,
            top: 0,
            bottom: 0,
            width: 8,
            child: IgnorePointer(
              child: CustomPaint(
                painter: _BookForeEdgePainter(
                  isLeft: false,
                  paperColor: widget.paperColor,
                  thickness: rightThickness,
                ),
              ),
            ),
          ),
          // Fore-edge on outer left (when unfolding left page)
          if (progress > 0.5)
            Positioned(
              left: (spineX - halfWidth).clamp(0.0, width),
              top: 0,
              bottom: 0,
              width: 8,
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _BookForeEdgePainter(
                    isLeft: true,
                    paperColor: widget.paperColor,
                    thickness: leftThickness,
                  ),
                ),
              ),
            ),
        ],
      );
    } else {
      // RTL: Closed cover starts centered [width/4 .. 3*width/4].
      // Spine moves from 3*width/4 to width/2 as progress goes 0.0 -> 1.0.
      final spineX = (3 * width / 4) - (width / 4) * progress;
      final leftPageLeft = spineX - halfWidth;
      final leftPageWidth = halfWidth;

      final hasNextSecond = nextStart + 1 < widget.pageCount;
      final nextLeftIndex = hasNextSecond ? nextStart + 1 : null;
      final nextRightIndex = nextStart;

      Widget leftContent;
      Widget rightContent;

      if (progress <= 0.5) {
        // Phase 1: Cover 0 curls from left toward spineX uncovering Page 2 on left
        final p = (progress / 0.5).clamp(0.0, 1.0);
        final g = _LeafCurlGeometry(
          leafSize: Size(leftPageWidth, height),
          progress: p,
          curlingFromRight: false,
          tipY: tipY,
        );

        leftContent = Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.left, nextLeftIndex),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: true),
                ),
              ),
            ),
            ClipPath(
              clipper: _LeafClipper(
                topX: g.topX,
                midX: g.midX,
                bottomX: g.bottomX,
                keepLeft: false,
              ),
              child: _buildSlotPage(PageSpreadSlot.single, 0),
            ),
            IgnorePointer(
              child: CustomPaint(
                size: Size(leftPageWidth, height),
                painter: _LeafCurlOverlayPainter(
                  progress: p,
                  curlingFromRight: false,
                  tipY: tipY,
                  paperColor: widget.paperColor,
                ),
              ),
            ),
          ],
        );

        rightContent = const SizedBox.shrink();
      } else {
        // Phase 2: Leaf crossed spineX, unfolding Page 1 onto the right
        final p = ((progress - 0.5) / 0.5).clamp(0.0, 1.0);
        final g = _LeafCurlGeometry(
          leafSize: Size(leftPageWidth, height),
          progress: p,
          curlingFromRight: false,
          tipY: tipY,
        );

        leftContent = Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.left, nextLeftIndex),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: true),
                ),
              ),
            ),
          ],
        );

        rightContent = Stack(
          fit: StackFit.expand,
          children: [
            ClipPath(
              clipper: _LeafClipper(
                topX: g.topX,
                midX: g.midX,
                bottomX: g.bottomX,
                keepLeft: true,
              ),
              child: _buildSlotPage(PageSpreadSlot.right, nextRightIndex),
            ),
            IgnorePointer(
              child: CustomPaint(
                size: Size(leftPageWidth, height),
                painter: _LeafCurlOverlayPainter(
                  progress: p,
                  curlingFromRight: false,
                  tipY: tipY,
                  paperColor: widget.paperColor,
                ),
              ),
            ),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: false),
                ),
              ),
            ),
          ],
        );
      }

      final leftRatio = (1.0 - progress).clamp(0.0, 1.0);
      final leftThickness = (2.0 + leftRatio * 5.0).clamp(2.0, 7.0);
      final rightThickness = (2.0 + (1.0 - leftRatio) * 5.0).clamp(2.0, 7.0);

      return Stack(
        fit: StackFit.expand,
        children: [
          // Left page slot (gliding with spineX)
          Positioned(
            left: leftPageLeft,
            top: 0,
            width: halfWidth,
            height: height,
            child: leftContent,
          ),
          // Right page slot (unfolding from spineX to right)
          if (progress > 0.5)
            Positioned(
              left: spineX,
              top: 0,
              width: halfWidth,
              height: height,
              child: rightContent,
            ),
          // Moving spine crease
          if (widget.spineInterval <= 0)
            Positioned(
              left: spineX - 18,
              top: 0,
              width: 36,
              height: height,
              child: _buildSpineCrease(height),
            ),
          // Fore-edge on outer left
          Positioned(
            left: leftPageLeft,
            top: 0,
            bottom: 0,
            width: 8,
            child: IgnorePointer(
              child: CustomPaint(
                painter: _BookForeEdgePainter(
                  isLeft: true,
                  paperColor: widget.paperColor,
                  thickness: leftThickness,
                ),
              ),
            ),
          ),
          // Fore-edge on outer right (when unfolding right page)
          if (progress > 0.5)
            Positioned(
              left: (spineX + halfWidth - 8).clamp(0.0, width),
              top: 0,
              bottom: 0,
              width: 8,
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _BookForeEdgePainter(
                    isLeft: false,
                    paperColor: widget.paperColor,
                    thickness: rightThickness,
                  ),
                ),
              ),
            ),
        ],
      );
    }
  }

  Widget _buildCoverBackwardCurl({
    required double width,
    required double height,
    required int currentStart,
    required int nextStart,
    required double progress,
    required double tipY,
    required bool isRtl,
  }) {
    final halfWidth = width / 2;

    if (!isRtl) {
      // LTR: Spread 1 & 2 closes back to centered Cover 0 [width/4 .. 3*width/4].
      // Spine moves from width/2 back to width/4 as progress goes 0.0 -> 1.0.
      final spineX = width / 2 - (width / 4) * progress;
      final rightPageWidth = halfWidth;

      final hasCurrentSecond = currentStart + 1 < widget.pageCount;
      final currentRightIndex = hasCurrentSecond ? currentStart + 1 : null;
      final currentLeftIndex = currentStart;

      Widget leftContent;
      Widget rightContent;

      if (progress <= 0.5) {
        // Phase 1: Left page (Page 1) curls from outer left toward spineX
        final p = (progress / 0.5).clamp(0.0, 1.0);
        final g = _LeafCurlGeometry(
          leafSize: Size(rightPageWidth, height),
          progress: p,
          curlingFromRight: false,
          tipY: tipY,
        );

        leftContent = Stack(
          fit: StackFit.expand,
          children: [
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: true),
                ),
              ),
            ),
            ClipPath(
              clipper: _LeafClipper(
                topX: g.topX,
                midX: g.midX,
                bottomX: g.bottomX,
                keepLeft: false,
              ),
              child: _buildSlotPage(PageSpreadSlot.left, currentLeftIndex),
            ),
            IgnorePointer(
              child: CustomPaint(
                size: Size(rightPageWidth, height),
                painter: _LeafCurlOverlayPainter(
                  progress: p,
                  curlingFromRight: false,
                  tipY: tipY,
                  paperColor: widget.paperColor,
                ),
              ),
            ),
          ],
        );

        rightContent = Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.right, currentRightIndex),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: false),
                ),
              ),
            ),
          ],
        );
      } else {
        // Phase 2: Leaf crossed spineX, unfolding Cover 0 over Page 2 onto the right
        final p = ((progress - 0.5) / 0.5).clamp(0.0, 1.0);
        final g = _LeafCurlGeometry(
          leafSize: Size(rightPageWidth, height),
          progress: p,
          curlingFromRight: false,
          tipY: tipY,
        );

        leftContent = const SizedBox.shrink();

        rightContent = Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.right, currentRightIndex),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: false),
                ),
              ),
            ),
            ClipPath(
              clipper: _LeafClipper(
                topX: g.topX,
                midX: g.midX,
                bottomX: g.bottomX,
                keepLeft: true,
              ),
              child: _buildSlotPage(PageSpreadSlot.single, 0),
            ),
            IgnorePointer(
              child: CustomPaint(
                size: Size(rightPageWidth, height),
                painter: _LeafCurlOverlayPainter(
                  progress: p,
                  curlingFromRight: false,
                  tipY: tipY,
                  paperColor: widget.paperColor,
                ),
              ),
            ),
          ],
        );
      }

      final leftRatio = (1.0 - progress).clamp(0.0, 1.0);
      final leftThickness = (2.0 + leftRatio * 5.0).clamp(2.0, 7.0);
      final rightThickness = (2.0 + (1.0 - leftRatio) * 5.0).clamp(2.0, 7.0);

      return Stack(
        fit: StackFit.expand,
        children: [
          // Left page slot (curling away toward spineX)
          if (progress <= 0.5)
            Positioned(
              left: (spineX - halfWidth).clamp(0.0, width),
              top: 0,
              width: halfWidth,
              height: height,
              child: leftContent,
            ),
          // Right page slot (gliding with spineX)
          Positioned(
            left: spineX,
            top: 0,
            width: halfWidth,
            height: height,
            child: rightContent,
          ),
          // Moving spine crease
          if (widget.spineInterval <= 0)
            Positioned(
              left: spineX - 18,
              top: 0,
              width: 36,
              height: height,
              child: _buildSpineCrease(height),
            ),
          // Fore-edge on outer right
          Positioned(
            left: spineX + halfWidth - 8,
            top: 0,
            bottom: 0,
            width: 8,
            child: IgnorePointer(
              child: CustomPaint(
                painter: _BookForeEdgePainter(
                  isLeft: false,
                  paperColor: widget.paperColor,
                  thickness: rightThickness,
                ),
              ),
            ),
          ),
          // Fore-edge on outer left (while left page is curling away)
          if (progress <= 0.5)
            Positioned(
              left: (spineX - halfWidth).clamp(0.0, width),
              top: 0,
              bottom: 0,
              width: 8,
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _BookForeEdgePainter(
                    isLeft: true,
                    paperColor: widget.paperColor,
                    thickness: leftThickness,
                  ),
                ),
              ),
            ),
        ],
      );
    } else {
      // RTL: Spread 1 & 2 closes back to centered Cover 0 [width/4 .. 3*width/4].
      // Spine moves from width/2 back to 3*width/4 as progress goes 0.0 -> 1.0.
      final spineX = width / 2 + (width / 4) * progress;
      final leftPageLeft = spineX - halfWidth;
      final leftPageWidth = halfWidth;

      final hasCurrentSecond = currentStart + 1 < widget.pageCount;
      final currentLeftIndex = hasCurrentSecond ? currentStart + 1 : null;
      final currentRightIndex = currentStart;

      Widget leftContent;
      Widget rightContent;

      if (progress <= 0.5) {
        // Phase 1: Right page (Page 1) curls from outer right toward spineX
        final p = (progress / 0.5).clamp(0.0, 1.0);
        final g = _LeafCurlGeometry(
          leafSize: Size(leftPageWidth, height),
          progress: p,
          curlingFromRight: true,
          tipY: tipY,
        );

        leftContent = Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.left, currentLeftIndex),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: true),
                ),
              ),
            ),
          ],
        );

        rightContent = Stack(
          fit: StackFit.expand,
          children: [
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: false),
                ),
              ),
            ),
            ClipPath(
              clipper: _LeafClipper(
                topX: g.topX,
                midX: g.midX,
                bottomX: g.bottomX,
                keepLeft: true,
              ),
              child: _buildSlotPage(PageSpreadSlot.right, currentRightIndex),
            ),
            IgnorePointer(
              child: CustomPaint(
                size: Size(leftPageWidth, height),
                painter: _LeafCurlOverlayPainter(
                  progress: p,
                  curlingFromRight: true,
                  tipY: tipY,
                  paperColor: widget.paperColor,
                ),
              ),
            ),
          ],
        );
      } else {
        // Phase 2: Leaf crossed spineX, unfolding Cover 0 over Page 2 onto the left
        final p = ((progress - 0.5) / 0.5).clamp(0.0, 1.0);
        final g = _LeafCurlGeometry(
          leafSize: Size(leftPageWidth, height),
          progress: p,
          curlingFromRight: true,
          tipY: tipY,
        );

        leftContent = Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.left, currentLeftIndex),
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GutterCurvaturePainter(isLeftPage: true),
                ),
              ),
            ),
            ClipPath(
              clipper: _LeafClipper(
                topX: g.topX,
                midX: g.midX,
                bottomX: g.bottomX,
                keepLeft: false,
              ),
              child: _buildSlotPage(PageSpreadSlot.single, 0),
            ),
            IgnorePointer(
              child: CustomPaint(
                size: Size(leftPageWidth, height),
                painter: _LeafCurlOverlayPainter(
                  progress: p,
                  curlingFromRight: true,
                  tipY: tipY,
                  paperColor: widget.paperColor,
                ),
              ),
            ),
          ],
        );

        rightContent = const SizedBox.shrink();
      }

      final leftRatio = progress.clamp(0.0, 1.0);
      final leftThickness = (2.0 + leftRatio * 5.0).clamp(2.0, 7.0);
      final rightThickness = (2.0 + (1.0 - leftRatio) * 5.0).clamp(2.0, 7.0);

      return Stack(
        fit: StackFit.expand,
        children: [
          // Left page slot (gliding with spineX)
          Positioned(
            left: leftPageLeft,
            top: 0,
            width: halfWidth,
            height: height,
            child: leftContent,
          ),
          // Right page slot (curling away toward spineX)
          if (progress <= 0.5)
            Positioned(
              left: spineX,
              top: 0,
              width: halfWidth,
              height: height,
              child: rightContent,
            ),
          // Moving spine crease
          if (widget.spineInterval <= 0)
            Positioned(
              left: spineX - 18,
              top: 0,
              width: 36,
              height: height,
              child: _buildSpineCrease(height),
            ),
          // Fore-edge on outer left
          Positioned(
            left: leftPageLeft,
            top: 0,
            bottom: 0,
            width: 8,
            child: IgnorePointer(
              child: CustomPaint(
                painter: _BookForeEdgePainter(
                  isLeft: true,
                  paperColor: widget.paperColor,
                  thickness: leftThickness,
                ),
              ),
            ),
          ),
          // Fore-edge on outer right (while right page is curling away)
          if (progress <= 0.5)
            Positioned(
              left: (spineX + halfWidth - 8).clamp(0.0, width),
              top: 0,
              bottom: 0,
              width: 8,
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _BookForeEdgePainter(
                    isLeft: false,
                    paperColor: widget.paperColor,
                    thickness: rightThickness,
                  ),
                ),
              ),
            ),
        ],
      );
    }
  }
}

class _SpreadSurface extends StatelessWidget {
  const _SpreadSurface({
    required this.startPage,
    required this.pageCount,
    required this.isDual,
    required this.readingDirection,
    required this.paperColor,
    required this.gutterColor,
    required this.pageBuilder,
    this.deskColor,
    this.haveCover = true,
    this.spineInterval = 0.0,
  });

  final int startPage;
  final int pageCount;
  final bool isDual;
  final ReadingDirection readingDirection;
  final Color paperColor;
  final Color gutterColor;
  final Color? deskColor;
  final PageWidgetBuilder pageBuilder;
  final bool haveCover;
  final double spineInterval;

  Widget _buildSlotPage(PageSpreadSlot slot, int pageIndex) {
    return _PageSpreadSlotScope(
      slot: slot,
      child: Builder(
        builder: (slotContext) => pageBuilder(slotContext, pageIndex),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!isDual) {
      final leftRatio = (startPage / math.max(1, pageCount - 1)).clamp(0.0, 1.0);
      final leftThickness = (2.0 + leftRatio * 5.0).clamp(2.0, 7.0);
      final rightThickness = (2.0 + (1.0 - leftRatio) * 5.0).clamp(2.0, 7.0);

      return ColoredBox(
        color: deskColor ?? paperColor,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _buildSlotPage(PageSpreadSlot.single, startPage),
            if (deskColor == null || deskColor == paperColor) ...[
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: 8,
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _BookForeEdgePainter(
                      isLeft: true,
                      paperColor: paperColor,
                      thickness: leftThickness,
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: 8,
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _BookForeEdgePainter(
                      isLeft: false,
                      paperColor: paperColor,
                      thickness: rightThickness,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    // Display page 1 (cover, index 0) as a single centered page when haveCover is true.
    if (startPage == 0 && haveCover) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final halfW = constraints.maxWidth / 2;
          final isRtl = readingDirection == ReadingDirection.rtl;

          return Center(
            child: SizedBox(
              width: halfW,
              height: constraints.maxHeight,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _buildSlotPage(PageSpreadSlot.single, 0),
                  // Fore-edge stacked pages on outer edge of cover
                  Positioned(
                    left: isRtl ? 0 : null,
                    right: isRtl ? null : 0,
                    top: 0,
                    bottom: 0,
                    width: 8,
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _BookForeEdgePainter(
                          isLeft: isRtl,
                          paperColor: paperColor,
                          thickness: 7.0,
                        ),
                      ),
                    ),
                  ),
                  // Subtle spine shadow on the spine edge
                  Positioned(
                    left: isRtl ? null : 0,
                    right: isRtl ? 0 : null,
                    top: 0,
                    bottom: 0,
                    width: 14,
                    child: IgnorePointer(
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: isRtl
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            end: isRtl
                                ? Alignment.centerLeft
                                : Alignment.centerRight,
                            colors: [
                              gutterColor.withValues(alpha: 0.35),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    final hasSecond = startPage + 1 < pageCount;
    final leftIndex = readingDirection == ReadingDirection.ltr
        ? startPage
        : (hasSecond ? startPage + 1 : null);
    final rightIndex = readingDirection == ReadingDirection.ltr
        ? (hasSecond ? startPage + 1 : null)
        : startPage;

    final leftRatio = (startPage / math.max(1, pageCount - 1)).clamp(0.0, 1.0);
    final leftThickness = (2.0 + leftRatio * 5.0).clamp(2.0, 7.0);
    final rightThickness = (2.0 + (1.0 - leftRatio) * 5.0).clamp(2.0, 7.0);

    return ColoredBox(
      color: deskColor ?? paperColor,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Row(
            children: [
              Expanded(
                child: leftIndex != null
                    ? Stack(
                        fit: StackFit.expand,
                        children: [
                          _buildSlotPage(PageSpreadSlot.left, leftIndex),
                          const Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter:
                                    _GutterCurvaturePainter(isLeftPage: true),
                              ),
                            ),
                          ),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
              if (spineInterval > 0) SizedBox(width: spineInterval),
              Expanded(
                child: rightIndex != null
                    ? Stack(
                        fit: StackFit.expand,
                        children: [
                          _buildSlotPage(PageSpreadSlot.right, rightIndex),
                          const Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter:
                                    _GutterCurvaturePainter(isLeftPage: false),
                              ),
                            ),
                          ),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
          // Subtle book spine crease where facing pages meet (when flush)
          if (spineInterval <= 0)
            Center(
              child: IgnorePointer(
                child: Container(
                  width: 36,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      stops: const [0.0, 0.22, 0.42, 0.50, 0.58, 0.78, 1.0],
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.015),
                        gutterColor.withValues(alpha: 0.06),
                        Colors.black.withValues(alpha: 0.14),
                        gutterColor.withValues(alpha: 0.06),
                        Colors.black.withValues(alpha: 0.015),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          // Fore-edge stacked pages (outer thickness)
          if (deskColor == null || deskColor == paperColor) ...[
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 8,
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _BookForeEdgePainter(
                    isLeft: true,
                    paperColor: paperColor,
                    thickness: leftThickness,
                  ),
                ),
              ),
            ),
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: 8,
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _BookForeEdgePainter(
                    isLeft: false,
                    paperColor: paperColor,
                    thickness: rightThickness,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Computes FlipHTML5 / StPageFlip diagonal corner peel & roll geometry.
class _LeafCurlGeometry {
  _LeafCurlGeometry({
    required Size leafSize,
    required double progress,
    required bool curlingFromRight,
    required double tipY,
  }) {
    final w = leafSize.width;
    final h = leafSize.height;
    final p = progress.clamp(0.0, 1.0);
    final foldX = curlingFromRight ? w * (1.0 - p) : w * p;

    // Smooth bell curve: 0.0 at edges, 1.0 at apex (p = 0.5)
    final curve = math.sin(p * math.pi);

    // FlipHTML5 diagonal corner peel tilt:
    // When dragged from corners (tipY near 0.1 or 0.9), corner leads the curl.
    final cornerBias = (tipY - 0.5) * 2.0; // -1.0 to +1.0
    final maxTilt = math.min(w * 0.40, h * 0.35);
    final tilt = cornerBias * maxTilt * curve;

    if (curlingFromRight) {
      topX = (foldX + tilt).clamp(0.0, w);
      bottomX = (foldX - tilt).clamp(0.0, w);
    } else {
      topX = (foldX - tilt).clamp(0.0, w);
      bottomX = (foldX + tilt).clamp(0.0, w);
    }

    // Midpoint arch (paper bows outward under bending tension)
    final dir = curlingFromRight ? -1.0 : 1.0;
    midX = (((topX + bottomX) / 2) + dir * (12.0 * curve)).clamp(0.0, w);

    // Dynamic 3D cylindrical flap width
    double calculatedFlap = math.min(w * 0.36, math.max(18.0, w * 0.32 * curve)) *
        (p < 0.08 ? (p / 0.08) : 1.0);
    if (p > 0.92) {
      calculatedFlap *= ((1.0 - p) / 0.08).clamp(0.0, 1.0);
    }
    flapWidth = calculatedFlap;

    width = w;
    height = h;
  }

  late final double topX;
  late final double midX;
  late final double bottomX;
  late final double flapWidth;
  late final double width;
  late final double height;
}

class _LeafClipper extends CustomClipper<Path> {
  _LeafClipper({
    required this.topX,
    required this.midX,
    required this.bottomX,
    required this.keepLeft,
  });

  final double topX;
  final double midX;
  final double bottomX;
  final bool keepLeft;

  @override
  Path getClip(Size size) {
    final path = Path();
    final clampedTop = topX.clamp(0.0, size.width);
    final clampedMid = midX.clamp(0.0, size.width);
    final clampedBottom = bottomX.clamp(0.0, size.width);

    if (keepLeft) {
      path
        ..moveTo(0, 0)
        ..lineTo(clampedTop, 0)
        ..quadraticBezierTo(
            clampedMid, size.height / 2, clampedBottom, size.height)
        ..lineTo(0, size.height)
        ..close();
    } else {
      path
        ..moveTo(clampedTop, 0)
        ..lineTo(size.width, 0)
        ..lineTo(size.width, size.height)
        ..lineTo(clampedBottom, size.height)
        ..quadraticBezierTo(
            clampedMid, size.height / 2, clampedTop, 0)
        ..close();
    }
    return path;
  }

  @override
  bool shouldReclip(covariant _LeafClipper old) =>
      old.topX != topX ||
      old.midX != midX ||
      old.bottomX != bottomX ||
      old.keepLeft != keepLeft;
}

class _LeafCurlOverlayPainter extends CustomPainter {
  _LeafCurlOverlayPainter({
    required this.progress,
    required this.curlingFromRight,
    required this.tipY,
    required this.paperColor,
  });

  final double progress;
  final bool curlingFromRight;
  final double tipY;
  final Color paperColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.001 || progress >= 0.999) return;
    final g = _LeafCurlGeometry(
      leafSize: size,
      progress: progress,
      curlingFromRight: curlingFromRight,
      tipY: tipY,
    );

    final dir = curlingFromRight ? -1.0 : 1.0;
    final curve = math.sin(progress * math.pi);

    // 1. FlipHTML5 Dynamic Drop Shadow onto revealed underlying page
    final underShadowWidth =
        math.min(size.width * 0.28, 48.0 * curve).clamp(8.0, 60.0);
    final underPath = Path()
      ..moveTo(g.topX, 0)
      ..quadraticBezierTo(g.midX, size.height / 2, g.bottomX, size.height)
      ..lineTo((g.bottomX - dir * underShadowWidth).clamp(0.0, size.width),
          size.height)
      ..quadraticBezierTo(
        (g.midX - dir * underShadowWidth).clamp(0.0, size.width),
        size.height / 2,
        (g.topX - dir * underShadowWidth).clamp(0.0, size.width),
        0,
      )
      ..close();

    final underBounds = underPath.getBounds();
    final safeUnderBounds = underBounds.isEmpty
        ? Rect.fromLTWH(0, 0, size.width, size.height)
        : underBounds;

    final underShader = LinearGradient(
      begin: curlingFromRight ? Alignment.centerRight : Alignment.centerLeft,
      end: curlingFromRight ? Alignment.centerLeft : Alignment.centerRight,
      colors: [
        Colors.black.withValues(alpha: 0.36 * curve),
        Colors.black.withValues(alpha: 0.14 * curve),
        Colors.transparent,
      ],
      stops: const [0.0, 0.40, 1.0],
    ).createShader(safeUnderBounds);

    canvas.drawPath(underPath, Paint()..shader = underShader);

    // 2. FlipHTML5 Front-leaf ambient crease shadow
    final frontShadowWidth = 14.0 * curve;
    final frontPath = Path()
      ..moveTo(g.topX, 0)
      ..quadraticBezierTo(g.midX, size.height / 2, g.bottomX, size.height)
      ..lineTo((g.bottomX + dir * frontShadowWidth).clamp(0.0, size.width),
          size.height)
      ..quadraticBezierTo(
        (g.midX + dir * frontShadowWidth).clamp(0.0, size.width),
        size.height / 2,
        (g.topX + dir * frontShadowWidth).clamp(0.0, size.width),
        0,
      )
      ..close();

    final frontBounds = frontPath.getBounds();
    final safeFrontBounds = frontBounds.isEmpty
        ? Rect.fromLTWH(0, 0, size.width, size.height)
        : frontBounds;

    final frontShader = LinearGradient(
      begin: curlingFromRight ? Alignment.centerLeft : Alignment.centerRight,
      end: curlingFromRight ? Alignment.centerRight : Alignment.centerLeft,
      colors: [
        Colors.black.withValues(alpha: 0.20 * curve),
        Colors.transparent,
      ],
    ).createShader(safeFrontBounds);
    canvas.drawPath(frontPath, Paint()..shader = frontShader);

    // 3. FlipHTML5 Curled back-of-leaf 3D cylindrical roll
    final flapTopX = (g.topX + dir * g.flapWidth).clamp(0.0, size.width);
    final flapMidX =
        (g.midX + dir * g.flapWidth * 1.12).clamp(0.0, size.width);
    final flapBottomX =
        (g.bottomX + dir * g.flapWidth).clamp(0.0, size.width);

    final flapPath = Path()
      ..moveTo(g.topX, 0)
      ..quadraticBezierTo(g.midX, size.height / 2, g.bottomX, size.height)
      ..lineTo(flapBottomX, size.height)
      ..quadraticBezierTo(flapMidX, size.height / 2, flapTopX, 0)
      ..close();

    final deepCrease = Color.lerp(paperColor, Colors.black, 0.32)!;
    final crestHighlight = Color.lerp(paperColor, Colors.white, 0.46)!;
    final bodyPaper = Color.lerp(paperColor, Colors.grey.shade400, 0.12)!;
    final rollShadow = Color.lerp(paperColor, Colors.black, 0.22)!;

    final flapBounds = flapPath.getBounds();
    final safeFlapBounds = flapBounds.isEmpty
        ? Rect.fromLTWH(0, 0, size.width, size.height)
        : flapBounds;

    final flapShader = LinearGradient(
      begin: curlingFromRight ? Alignment.centerRight : Alignment.centerLeft,
      end: curlingFromRight ? Alignment.centerLeft : Alignment.centerRight,
      colors: [
        deepCrease,
        crestHighlight,
        bodyPaper,
        rollShadow,
      ],
      stops: const [0.0, 0.32, 0.72, 1.0],
    ).createShader(safeFlapBounds);

    canvas.drawPath(flapPath, Paint()..shader = flapShader);

    // 4. Physical paper thickness rim (outer edge highlight + hairline shadow)
    final rimEdgePath = Path()
      ..moveTo(flapTopX, 0)
      ..quadraticBezierTo(flapMidX, size.height / 2, flapBottomX, size.height);

    canvas.drawPath(
      rimEdgePath,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.24)
        ..strokeWidth = 1.0
        ..style = PaintingStyle.stroke,
    );

    canvas.drawPath(
      rimEdgePath,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.38)
        ..strokeWidth = 0.5
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _LeafCurlOverlayPainter old) =>
      old.progress != progress ||
      old.curlingFromRight != curlingFromRight ||
      old.tipY != tipY ||
      old.paperColor != paperColor;
}

/// Renders inner gutter curvature shading towards the spine.
class _GutterCurvaturePainter extends CustomPainter {
  const _GutterCurvaturePainter({
    required this.isLeftPage,
  });

  final bool isLeftPage;

  @override
  void paint(Canvas canvas, Size size) {
    const gutterWidth = 36.0;
    final rect = isLeftPage
        ? Rect.fromLTWH(size.width - gutterWidth, 0, gutterWidth, size.height)
        : Rect.fromLTWH(0, 0, gutterWidth, size.height);

    final shader = LinearGradient(
      begin: isLeftPage ? Alignment.centerLeft : Alignment.centerRight,
      end: isLeftPage ? Alignment.centerRight : Alignment.centerLeft,
      colors: [
        Colors.transparent,
        Colors.black.withValues(alpha: 0.015),
        Colors.black.withValues(alpha: 0.05),
      ],
      stops: const [0.0, 0.55, 1.0],
    ).createShader(rect);

    canvas.drawRect(rect, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _GutterCurvaturePainter old) =>
      old.isLeftPage != isLeftPage;
}

/// Renders FlipHTML5-style stacked page edges on the outer borders.
class _BookForeEdgePainter extends CustomPainter {
  const _BookForeEdgePainter({
    required this.isLeft,
    required this.paperColor,
    required this.thickness,
  });

  final bool isLeft;
  final Color paperColor;
  final double thickness;

  @override
  void paint(Canvas canvas, Size size) {
    if (thickness < 1.0) return;
    final w = thickness.clamp(2.0, 8.0);
    final rect = isLeft
        ? Rect.fromLTWH(0, 0, w, size.height)
        : Rect.fromLTWH(size.width - w, 0, w, size.height);

    // Base paper block background
    final baseColor = Color.lerp(paperColor, Colors.black, 0.08)!;
    canvas.drawRect(rect, Paint()..color = baseColor);

    // Fore-edge stacked page hairlines (representing individual paper leaves)
    final linePaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.12)
      ..strokeWidth = 0.8;

    final step = (w / 3.0).clamp(1.5, 3.0);
    for (double x = 1.0; x < w; x += step) {
      final lineX = isLeft ? x : size.width - x;
      canvas.drawLine(
        Offset(lineX, 0),
        Offset(lineX, size.height),
        linePaint,
      );
    }

    // Outer border edge shadow
    final edgeX = isLeft ? 0.0 : size.width;
    canvas.drawLine(
      Offset(edgeX, 0),
      Offset(edgeX, size.height),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.20)
        ..strokeWidth = 1.0,
    );
  }

  @override
  bool shouldRepaint(covariant _BookForeEdgePainter old) =>
      old.isLeft != isLeft ||
      old.paperColor != paperColor ||
      old.thickness != thickness;
}

