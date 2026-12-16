import 'dart:ui';

import 'model.dart';

/// Draws the separator lines of a page (the class `rule`): each element's box, filled with ink.
class RulePainter {
  RulePainter(DafPage page, Size size)
    : rects = [
        for (final (i, el) in page.elements.indexed)
          if (el.isRule)
            if (_rect(el, size) case final rect?) (i, rect),
      ];

  /// The elements' indices in [DafPage.elements] and their rectangles in page coordinates.
  final List<(int, Rect)> rects;

  static Rect? _rect(DafElement el, Size size) {
    final DafElement(:right, :left, :top, :width, :height) = el;
    if (top == null || width == null || height == null || (right == null && left == null)) return null;
    return Rect.fromLTWH(
      (right == null ? left! : 100 - right - width) / 100 * size.width,
      top / 100 * size.height,
      width / 100 * size.width,
      height / 100 * size.height,
    );
  }

  void paint(Canvas canvas, Color ink, {Rect? visible}) {
    final paint = Paint()..color = ink;
    for (final (_, rect) in rects) {
      if (visible == null || rect.overlaps(visible)) canvas.drawRect(rect, paint);
    }
  }
}
