import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'engine.dart';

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

  void _paintFrame(Canvas c, Rect r, double bw) {
    const s = 30.0;
    // a border thinner than a hundredth of a logical pixel is invisible; skipping it also
    // keeps a malformed width from asking for millions of tiles
    if (!(bw >= 0.01)) return;
    // corners
    _tile(c, Rect.fromLTWH(r.left, r.top, bw, bw), 0, 0, s, s);
    _tile(c, Rect.fromLTWH(r.right - bw, r.top, bw, bw), 90 - s, 0, 90, s);
    _tile(c, Rect.fromLTWH(r.left, r.bottom - bw, bw, bw), 0, 90 - s, s, 90);
    _tile(c, Rect.fromLTWH(r.right - bw, r.bottom - bw, bw, bw), 90 - s, 90 - s, 90, 90);
    // edges, "round": a whole number of tiles, scaled to fit
    final hw = r.width - 2 * bw, vh = r.height - 2 * bw;
    if (hw > 0) {
      final n = math.max(1, (hw / bw).round());
      final tw = hw / n;
      for (var i = 0; i < n; i++) {
        final x = r.left + bw + i * tw;
        _tile(c, Rect.fromLTWH(x, r.top, tw, bw), s, 0, 90 - s, s);
        _tile(c, Rect.fromLTWH(x, r.bottom - bw, tw, bw), s, 90 - s, 90 - s, 90);
      }
    }
    if (vh > 0) {
      final n = math.max(1, (vh / bw).round());
      final th = vh / n;
      for (var i = 0; i < n; i++) {
        final y = r.top + bw + i * th;
        _tile(c, Rect.fromLTWH(r.left, y, bw, th), 0, s, s, 90 - s);
        _tile(c, Rect.fromLTWH(r.right - bw, y, bw, th), 90 - s, s, 90, 90 - s);
      }
    }
  }

  void _art(Canvas c) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..color = color;
    final fill = Paint()..color = color;
    void rect(double x, double y, double w, double h, double sw) =>
        c.drawRect(Rect.fromLTWH(x, y, w, h), stroke..strokeWidth = sw);
    rect(1.5, 1.5, 87, 87, 2.2);
    rect(4.5, 4.5, 81, 81, .8);
    rect(28.5, 28.5, 33, 33, 2.2);
    void band(bool horizontal, double cc) {
      Offset p(double u, double v) => horizontal ? Offset(u, v) : Offset(v, u);
      for (final amp in const [12.0, -12.0]) {
        final path = Path();
        final o = p(30, cc);
        path.moveTo(o.dx, o.dy);
        for (var k = 0; k < 2; k++) {
          final u0 = 30 + 15.0 * k;
          final c1 = p(u0 + 3.75, cc - amp), e1 = p(u0 + 7.5, cc);
          path.quadraticBezierTo(c1.dx, c1.dy, e1.dx, e1.dy);
          final c2 = p(u0 + 11.25, cc + amp), e2 = p(u0 + 15, cc); // smooth continuation
          path.quadraticBezierTo(c2.dx, c2.dy, e2.dx, e2.dy);
        }
        c.drawPath(path, stroke..strokeWidth = 2.2);
      }
      for (var k = 0; k < 2; k++) {
        for (final (u, dv) in [(33.75 + 15 * k, -5.5), (41.25 + 15 * k, 5.5)]) {
          c.drawCircle(p(u, cc + dv), 2.6, stroke..strokeWidth = 1.3);
        }
        c.drawCircle(p(30 + 15.0 * k, cc), 1.1, fill);
        c.drawCircle(p(30 + 15.0 * k, cc), 1.1, stroke..strokeWidth = 1);
      }
    }

    band(true, 15);
    band(true, 75);
    band(false, 15);
    band(false, 75);
    for (final (x, y) in const [(15.0, 15.0), (75.0, 15.0), (15.0, 75.0), (75.0, 75.0)]) {
      final path = Path()
        ..moveTo(x - 9, y)
        ..quadraticBezierTo(x, y - 9, x + 9, y)
        ..quadraticBezierTo(x, y + 9, x - 9, y)
        ..moveTo(x, y - 9)
        ..quadraticBezierTo(x + 9, y, x, y + 9)
        ..quadraticBezierTo(x - 9, y, x, y - 9);
      c.drawPath(path, stroke..strokeWidth = 1.4);
      c.drawCircle(Offset(x, y), 1.6, fill);
      c.drawCircle(Offset(x, y), 1.6, stroke..strokeWidth = 1);
    }
  }
}
