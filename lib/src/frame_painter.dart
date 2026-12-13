import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'engine.dart';
import 'layout_export.dart';

/// The tractate-opening frame, drawn in tiles (corner size 30, whole tiles on the edges),
/// drawn on a Canvas as a 9-slice with whole tiles on the edges.
class FramePainter {
  const FramePainter(this.color);
  final Color color;

  /// Paints the header frames; with [visible] (page coordinates) only the tiles
  /// that overlap it.
  void paintFrames(Canvas canvas, PageLayout l, {Rect? visible}) {
    for (final it in l.items) {
      final r = it.frame;
      if (r == null) continue;
      final bw = (it.el.borderWidth ?? 0) / 100 * l.width;
      if (bw <= 0) continue;
      if (visible != null && !r.overlaps(visible)) continue;
      _visible = visible;
      _paintFrame(canvas, r, bw);
      _visible = null;
    }
  }

  static Rect? _visible;

  /// Draws the region [sx0,sy0,sx1,sy1] of the 90x90 frame art into [dst].
  void _tile(Canvas c, Rect dst, double sx0, double sy0, double sx1, double sy1) {
    final v = _visible;
    if (v != null && !dst.overlaps(v)) return;
    c.save();
    c.clipRect(dst);
    c.translate(dst.left, dst.top);
    c.scale(dst.width / (sx1 - sx0), dst.height / (sy1 - sy0));
    c.translate(-sx0, -sy0);
    _art(c);
    c.restore();
  }

  /// The tiles of a frame [r] with border width [bw], in drawing order: corners, then the edges in
  /// whole tiles ("round"). Empty for a border thinner than a hundredth of a logical pixel.
  static List<DafFrameTile> tiles(Rect r, double bw) {
    const s = 30.0;
    // a border thinner than a hundredth of a logical pixel is invisible; skipping it also
    // keeps a malformed width from asking for millions of tiles
    if (!(bw >= 0.01)) return const [];
    final out = <DafFrameTile>[];
    void tile(Rect dst, double sx0, double sy0, double sx1, double sy1) =>
        out.add(DafFrameTile(dst, Rect.fromLTRB(sx0, sy0, sx1, sy1)));
    // corners
    tile(Rect.fromLTWH(r.left, r.top, bw, bw), 0, 0, s, s);
    tile(Rect.fromLTWH(r.right - bw, r.top, bw, bw), 90 - s, 0, 90, s);
    tile(Rect.fromLTWH(r.left, r.bottom - bw, bw, bw), 0, 90 - s, s, 90);
    tile(Rect.fromLTWH(r.right - bw, r.bottom - bw, bw, bw), 90 - s, 90 - s, 90, 90);
    // edges, "round": a whole number of tiles, scaled to fit
    final hw = r.width - 2 * bw, vh = r.height - 2 * bw;
    if (hw > 0) {
      final n = math.max(1, (hw / bw).round());
      final tw = hw / n;
      for (var i = 0; i < n; i++) {
        final x = r.left + bw + i * tw;
        tile(Rect.fromLTWH(x, r.top, tw, bw), s, 0, 90 - s, s);
        tile(Rect.fromLTWH(x, r.bottom - bw, tw, bw), s, 90 - s, 90 - s, 90);
      }
    }
    if (vh > 0) {
      final n = math.max(1, (vh / bw).round());
      final th = vh / n;
      for (var i = 0; i < n; i++) {
        final y = r.top + bw + i * th;
        tile(Rect.fromLTWH(r.left, y, bw, th), 0, s, s, 90 - s);
        tile(Rect.fromLTWH(r.right - bw, y, bw, th), 90 - s, s, 90, 90 - s);
      }
    }
    return out;
  }

  void _paintFrame(Canvas c, Rect r, double bw) {
    for (final t in tiles(r, bw)) {
      _tile(c, t.destination, t.source.left, t.source.top, t.source.right, t.source.bottom);
    }
  }

  static final _artPaths = [for (final shape in kDafFrameArt) shape is DafFramePath ? shape.toPath() : null];

  /// Draws the 90×90 frame art ([kDafFrameArt]) in [color].
  void paintArt(Canvas c) => _art(c);

  void _art(Canvas c) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..color = color;
    final fill = Paint()..color = color;
    for (var i = 0; i < kDafFrameArt.length; i++) {
      final shape = kDafFrameArt[i];
      final w = shape.strokeWidth;
      final paint = w == null ? fill : (stroke..strokeWidth = w);
      switch (shape) {
        case DafFrameRect(:final rect):
          c.drawRect(rect, paint);
        case DafFrameCircle(:final center, :final radius):
          c.drawCircle(center, radius, paint);
        case DafFramePath():
          c.drawPath(_artPaths[i]!, paint);
      }
    }
  }
}
