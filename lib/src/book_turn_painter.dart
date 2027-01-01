import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'book_turn_geometry.dart';

class DafBookPageTurnBackgroundPainter extends CustomPainter {
  final ui.Image snapshot;
  final ui.Image? targetSnapshot;

  final Rect spreadRect;
  final double progress;
  final DafPageTurnDirection direction;
  final Color shadowColor;
  final Color edgeColor;

  const DafBookPageTurnBackgroundPainter({
    required this.snapshot,
    required this.targetSnapshot,
    required this.spreadRect,
    required this.progress,
    required this.direction,
    required this.shadowColor,
    required this.edgeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final destRect = Offset.zero & size;
    final sourceRect = Rect.fromLTWH(0, 0, snapshot.width.toDouble(), snapshot.height.toDouble());

    final revealedPath = _computeRevealedPath();
    final revealedEdgeX = _computeRevealedEdgeX();

    if (revealedPath == null) {
      canvas.drawImageRect(snapshot, sourceRect, destRect, Paint());
      return;
    }

    canvas.save();
    final clipPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(destRect)
      ..addPath(revealedPath, Offset.zero);
    canvas.clipPath(clipPath);
    canvas.drawImageRect(snapshot, sourceRect, destRect, Paint());
    canvas.restore();

    final target = targetSnapshot;
    if (target != null) {
      canvas.save();
      canvas.clipPath(revealedPath);
      canvas.drawImageRect(
        target,
        Rect.fromLTWH(0, 0, target.width.toDouble(), target.height.toDouble()),
        destRect,
        Paint(),
      );
      canvas.restore();
    }

    if (revealedEdgeX != null) {
      _paintRevealedPageEdge(canvas, revealedEdgeX);
    }
  }

  void _paintRevealedPageEdge(Canvas canvas, double edgeX) {
    final fade = pageTurnDecorationFade(progress);
    if (fade <= 0.01) return;

    final isNext = direction == DafPageTurnDirection.next;
    final shadowWidth = min(spreadRect.width * 0.045, 34.0);
    final shadowRect = isNext
        ? Rect.fromLTWH(edgeX - shadowWidth, spreadRect.top, shadowWidth, spreadRect.height)
        : Rect.fromLTWH(edgeX, spreadRect.top, shadowWidth, spreadRect.height);

    canvas.drawRect(
      shadowRect,
      Paint()
        ..shader = LinearGradient(
          begin: isNext ? Alignment.centerRight : Alignment.centerLeft,
          end: isNext ? Alignment.centerLeft : Alignment.centerRight,
          colors: [
            shadowColor.withValues(alpha: 0.16 * fade),
            shadowColor.withValues(alpha: 0.0),
          ],
        ).createShader(shadowRect),
    );

    canvas.drawLine(
      Offset(edgeX, spreadRect.top),
      Offset(edgeX, spreadRect.bottom),
      Paint()
        ..color = edgeColor.withValues(alpha: 0.52 * fade)
        ..strokeWidth = 1,
    );
  }

  Path? _computeRevealedPath() {
    final edgeX = _computeRevealedEdgeX();
    if (edgeX == null) {
      return null;
    }

    final revealedRect = direction == DafPageTurnDirection.next
        ? Rect.fromLTRB(spreadRect.left, spreadRect.top, edgeX, spreadRect.bottom)
        : Rect.fromLTRB(edgeX, spreadRect.top, spreadRect.right, spreadRect.bottom);

    if (revealedRect.width <= 0) {
      return null;
    }
    return Path()..addRect(revealedRect);
  }

  double? _computeRevealedEdgeX() {
    if (progress <= 0.0 || spreadRect.isEmpty) {
      return null;
    }

    final turnLeftPage = direction == DafPageTurnDirection.next;
    final geometry = PageTurnGeometry.compute(
      spineX: spreadRect.width / 2,
      pageWidth: spreadRect.width / 2,
      height: spreadRect.height,
      progress: progress,
      turnLeftPage: turnLeftPage,
    );

    return (spreadRect.left + geometry.trailingX(turnLeftPage)).clamp(spreadRect.left, spreadRect.right).toDouble();
  }

  @override
  bool shouldRepaint(DafBookPageTurnBackgroundPainter old) =>
      old.progress != progress ||
      old.snapshot != snapshot ||
      old.targetSnapshot != targetSnapshot ||
      old.spreadRect != spreadRect ||
      old.direction != direction ||
      old.shadowColor != shadowColor ||
      old.edgeColor != edgeColor;
}

class DafBookPageTurnPainter extends CustomPainter {
  final ui.Image snapshot;
  final ui.Image? targetSnapshot;
  final Rect snapshotViewportRect;
  final Size viewportLogicalSize;
  final double progress;
  final DafPageTurnDirection direction;
  final Color pageBackColor;
  final Color shadowColor;
  final Color edgeColor;

  const DafBookPageTurnPainter({
    required this.snapshot,
    required this.targetSnapshot,
    required this.snapshotViewportRect,
    required this.viewportLogicalSize,
    required this.progress,
    required this.direction,
    required this.pageBackColor,
    required this.shadowColor,
    required this.edgeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }

    if (progress <= 0.001) {
      return;
    }

    final viewportRect = Offset.zero & size;
    final turnLeftPage = direction == DafPageTurnDirection.next;
    final geometry = PageTurnGeometry.compute(
      spineX: viewportRect.center.dx,
      pageWidth: viewportRect.width / 2,
      height: viewportRect.height,
      progress: progress,
      turnLeftPage: turnLeftPage,
    );
    final shadeStrength = geometry.shadeStrength;

    _paintSilhouetteShadows(canvas: canvas, viewportRect: viewportRect, geometry: geometry, turnLeftPage: turnLeftPage);
    _paintSpineShadow(canvas, viewportRect, shadeStrength);

    final hasTarget = targetSnapshot != null;
    final backImage = targetSnapshot ?? snapshot;
    Rect? backBounds;

    final snapshotCoverage = Rect.fromLTWH(
      -snapshotViewportRect.left,
      -snapshotViewportRect.top,
      viewportLogicalSize.width,
      viewportLogicalSize.height,
    );

    for (final strip in geometry.strips) {
      if (strip.width <= 0.01) {
        continue;
      }
      final destinationRect = Rect.fromLTWH(strip.left, strip.top, strip.width + 0.5, strip.height);
      final sourceImage = strip.showsFront ? snapshot : backImage;
      final clamped = clampStripToSnapshotCoverage(
        dest: destinationRect,
        source: _turningPageSourceStripRect(
          image: sourceImage,
          viewportRect: viewportRect,
          turnLeftPage: turnLeftPage,
          sampleOppositeHalf: !strip.showsFront && hasTarget,
          u0: strip.u0,
          u1: strip.u1,
        ),
        coverage: snapshotCoverage,
      );
      if (clamped == null) {
        continue;
      }

      // The strips are squeezed, and without filtering the letters break up while the page moves.
      final paint = Paint()..filterQuality = FilterQuality.low;
      if (!strip.showsFront) {
        canvas.drawRect(clamped.dest, Paint()..color = pageBackColor);
        if (!hasTarget) {
          paint.colorFilter = ColorFilter.mode(pageBackColor.withValues(alpha: 0.30), BlendMode.srcATop);
        }
        backBounds = backBounds?.expandToInclude(clamped.dest) ?? clamped.dest;
      }
      canvas.drawImageRect(sourceImage, clamped.source, clamped.dest, paint);

      final shadeAlpha = strip.showsFront
          ? strip.tilt * (0.08 + 0.30 * strip.distance)
          : strip.tilt * (0.05 + 0.22 * (1 - strip.distance));
      if (shadeAlpha > 0.01) {
        canvas.drawRect(clamped.dest, Paint()..color = shadowColor.withValues(alpha: shadeAlpha));
      }
    }

    if (backBounds != null && backBounds.width > 24) {
      _paintPaperFibers(canvas, backBounds, shadeStrength);
    }

    _paintFreeEdge(canvas, geometry, shadeStrength);
  }

  void _paintSilhouetteShadows({
    required Canvas canvas,
    required Rect viewportRect,
    required PageTurnGeometry geometry,
    required bool turnLeftPage,
  }) {
    if (geometry.shadeStrength <= 0.01) return;

    final shadowWidth = viewportRect.width * 0.07 * (0.3 + 0.7 * geometry.shadeStrength);

    void paintEdgeShadow(double edgeX, bool fadeLeft, double baseAlpha) {
      final shadowRect = fadeLeft
          ? Rect.fromLTWH(edgeX - shadowWidth, 0, shadowWidth, viewportRect.height)
          : Rect.fromLTWH(edgeX, 0, shadowWidth, viewportRect.height);
      if (shadowRect.width <= 0) return;
      canvas.drawRect(
        shadowRect,
        Paint()
          ..shader = LinearGradient(
            begin: fadeLeft ? Alignment.centerRight : Alignment.centerLeft,
            end: fadeLeft ? Alignment.centerLeft : Alignment.centerRight,
            colors: [
              shadowColor.withValues(alpha: baseAlpha * geometry.shadeStrength),
              shadowColor.withValues(alpha: 0.0),
            ],
          ).createShader(shadowRect),
      );
    }

    final trailing = geometry.trailingX(turnLeftPage);
    final leading = geometry.leadingX(turnLeftPage);
    paintEdgeShadow(trailing, turnLeftPage, 0.28);
    if (geometry.hasBackStrips && (leading - viewportRect.center.dx).abs() > 2) {
      paintEdgeShadow(leading, !turnLeftPage, 0.20);
    }
  }

  void _paintFreeEdge(Canvas canvas, PageTurnGeometry geometry, double shadeStrength) {
    canvas.drawLine(
      Offset(geometry.freeEdgeX, geometry.freeEdgeTop),
      Offset(geometry.freeEdgeX, geometry.freeEdgeBottom),
      Paint()
        ..color = edgeColor.withValues(alpha: shadeStrength * 0.80)
        ..strokeWidth = 1.4,
    );
  }

  void _paintPaperFibers(Canvas canvas, Rect bounds, double shadeStrength) {
    final fiberPaint = Paint()
      ..color = edgeColor.withValues(alpha: shadeStrength * 0.12)
      ..strokeWidth = 0.8;
    final step = max(8.0, bounds.height / 42);
    for (var y = bounds.top + step; y < bounds.bottom; y += step) {
      canvas.drawLine(Offset(bounds.left + 4, y), Offset(bounds.right - 4, y), fiberPaint);
    }
  }

  void _paintSpineShadow(Canvas canvas, Rect viewportRect, double shadeStrength) {
    final spineRect = Rect.fromCenter(center: viewportRect.center, width: 12, height: viewportRect.height);

    canvas.drawRect(
      spineRect,
      Paint()
        ..shader = LinearGradient(
          colors: [
            shadowColor.withValues(alpha: 0.0),
            shadowColor.withValues(alpha: shadeStrength * 0.26),
            shadowColor.withValues(alpha: 0.0),
          ],
        ).createShader(spineRect),
    );
  }

  Rect _turningPageSourceStripRect({
    required ui.Image image,
    required Rect viewportRect,
    required bool turnLeftPage,
    required bool sampleOppositeHalf,
    required double u0,
    required double u1,
  }) {
    final pageWidth = viewportRect.width / 2;
    final effectiveTurnLeftPage = sampleOppositeHalf ? !turnLeftPage : turnLeftPage;
    final localRect = effectiveTurnLeftPage
        ? Rect.fromLTWH(pageWidth - (u1 * pageWidth), 0, (u1 - u0) * pageWidth, viewportRect.height)
        : Rect.fromLTWH(pageWidth + (u0 * pageWidth), 0, (u1 - u0) * pageWidth, viewportRect.height);

    return _sourceRectForLocalRect(image, localRect);
  }

  Rect _sourceRectForLocalRect(ui.Image image, Rect localRect) {
    final pixelRatioX = image.width / viewportLogicalSize.width;
    final pixelRatioY = image.height / viewportLogicalSize.height;

    return Rect.fromLTWH(
      (snapshotViewportRect.left + localRect.left) * pixelRatioX,
      (snapshotViewportRect.top + localRect.top) * pixelRatioY,
      localRect.width * pixelRatioX,
      localRect.height * pixelRatioY,
    );
  }

  @override
  bool shouldRepaint(DafBookPageTurnPainter oldDelegate) =>
      oldDelegate.snapshot != snapshot ||
      oldDelegate.targetSnapshot != targetSnapshot ||
      oldDelegate.snapshotViewportRect != snapshotViewportRect ||
      oldDelegate.viewportLogicalSize != viewportLogicalSize ||
      oldDelegate.progress != progress ||
      oldDelegate.direction != direction ||
      oldDelegate.pageBackColor != pageBackColor ||
      oldDelegate.shadowColor != shadowColor ||
      oldDelegate.edgeColor != edgeColor;
}
