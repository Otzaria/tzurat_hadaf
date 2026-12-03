import 'dart:math';
import 'dart:ui';

double pageTurnDragProgress({required double dragDx, required double directionSign, required double pageWidth}) {
  return (directionSign * dragDx / (2 * max(1.0, pageWidth))).clamp(0.0, 1.0).toDouble();
}

bool shouldCommitPageTurn({required double velocity, required double progress, double flingVelocity = 600}) {
  return velocity > flingVelocity || (velocity > -flingVelocity && progress >= 0.5);
}

({double inset, bool fitsBesideSpread}) bookViewTurnButtonPlacement({
  required double gutter,
  required double buttonSize,
  required double edgePadding,
  required double dragZoneWidth,
}) {
  final freeWidth = gutter - dragZoneWidth / 2;
  final fits = freeWidth >= buttonSize + edgePadding;
  return (inset: fits ? (freeWidth - buttonSize) / 2 : edgePadding, fitsBesideSpread: fits);
}

double pageTurnDecorationFade(double progress) => sin(progress.clamp(0.0, 1.0) * pi).clamp(0.0, 1.0).toDouble();

({Rect dest, Rect source})? clampStripToSnapshotCoverage({
  required Rect dest,
  required Rect source,
  required Rect coverage,
}) {
  if (dest.width <= 0 || dest.height <= 0) return null;
  final visible = dest.intersect(coverage);
  if (visible.width <= 0 || visible.height <= 0) return null;
  if (visible == dest) return (dest: dest, source: source);

  double fx(double x) => (x - dest.left) / dest.width;
  double fy(double y) => (y - dest.top) / dest.height;
  return (
    dest: visible,
    source: Rect.fromLTRB(
      source.left + fx(visible.left) * source.width,
      source.top + fy(visible.top) * source.height,
      source.left + fx(visible.right) * source.width,
      source.top + fy(visible.bottom) * source.height,
    ),
  );
}

class PageTurnStrip {
  final double left;
  final double width;
  final double top;
  final double height;
  final double u0;
  final double u1;
  final bool showsFront;

  final double tilt;

  final double distance;

  const PageTurnStrip({
    required this.left,
    required this.width,
    required this.top,
    required this.height,
    required this.u0,
    required this.u1,
    required this.showsFront,
    required this.tilt,
    required this.distance,
  });
}

class PageTurnGeometry {
  static const int stripCount = 42;

  static const double _maxBend = 0.8;

  static const double _perspectiveLift = 0.16;

  final List<PageTurnStrip> strips;
  final double minX;
  final double maxX;
  final double freeEdgeX;
  final double freeEdgeTop;
  final double freeEdgeBottom;
  final double shadeStrength;
  final bool hasBackStrips;

  const PageTurnGeometry._({
    required this.strips,
    required this.minX,
    required this.maxX,
    required this.freeEdgeX,
    required this.freeEdgeTop,
    required this.freeEdgeBottom,
    required this.shadeStrength,
    required this.hasBackStrips,
  });

  factory PageTurnGeometry.compute({
    required double spineX,
    required double pageWidth,
    required double height,
    required double progress,
    required bool turnLeftPage,
  }) {
    final theta = progress.clamp(0.0, 1.0) * pi;
    final bend = min(_maxBend * sin(theta), pi - theta);
    final sideSign = turnLeftPage ? 1.0 : -1.0;
    final centerY = height / 2;

    double x3d(double u) {
      if (bend < 1e-4) return pageWidth * u * cos(theta);
      return pageWidth / bend * (sin(theta + bend * u) - sin(theta));
    }

    double z3d(double u) {
      if (bend < 1e-4) return pageWidth * u * sin(theta);
      return pageWidth / bend * (cos(theta) - cos(theta + bend * u));
    }

    double kOf(double u) => 1.0 / (1.0 - _perspectiveLift * (z3d(u) / pageWidth).clamp(0.0, 1.0));

    double screenX(double u, double k) => spineX - sideSign * x3d(u) * k;

    final strips = <PageTurnStrip>[];
    var minX = spineX;
    var maxX = spineX;
    var hasBackStrips = false;

    for (var i = 0; i < stripCount; i++) {
      final u0 = i / stripCount;
      final u1 = (i + 1) / stripCount;
      final uMid = (u0 + u1) / 2;
      final x0 = screenX(u0, kOf(u0));
      final x1 = screenX(u1, kOf(u1));
      final alphaMid = theta + bend * uMid;
      final kMid = kOf(uMid);
      final halfHeight = centerY * kMid;
      final showsFront = alphaMid <= pi / 2;
      if (!showsFront) hasBackStrips = true;

      strips.add(
        PageTurnStrip(
          left: min(x0, x1),
          width: (x1 - x0).abs(),
          top: centerY - halfHeight,
          height: halfHeight * 2,
          u0: u0,
          u1: u1,
          showsFront: showsFront,
          tilt: sin(alphaMid).clamp(0.0, 1.0),
          distance: uMid,
        ),
      );
      minX = min(minX, min(x0, x1));
      maxX = max(maxX, max(x0, x1));
    }

    final edgeK = kOf(1);
    final edgeHalfHeight = centerY * edgeK;
    return PageTurnGeometry._(
      strips: strips,
      minX: minX,
      maxX: maxX,
      freeEdgeX: screenX(1, edgeK),
      freeEdgeTop: centerY - edgeHalfHeight,
      freeEdgeBottom: centerY + edgeHalfHeight,
      shadeStrength: pageTurnDecorationFade(progress),
      hasBackStrips: hasBackStrips,
    );
  }

  double trailingX(bool turnLeftPage) => turnLeftPage ? minX : maxX;

  double leadingX(bool turnLeftPage) => turnLeftPage ? maxX : minX;
}

enum DafPageTurnDirection { next, previous }
