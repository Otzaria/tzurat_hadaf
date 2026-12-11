import 'dart:ui';

import 'model.dart';

/// Converts adjacent ink pixels to spans once; painting replays paths in the host ink.
class DiagramPainter {
  DiagramPainter(DafPage page, Size size) {
    for (final el in page.elements) {
      final mask = el.diagram;
      if (mask == null) continue;
      final bounds = Rect.fromLTWH(
        el.left! * size.width / 100,
        el.top! * size.height / 100,
        el.width! * size.width / 100,
        el.height! * size.height / 100,
      );
      final path = Path();
      final stride = (mask.width + 7) ~/ 8;
      final sx = bounds.width / mask.width, sy = bounds.height / mask.height;
      for (var y = 0; y < mask.height; y++) {
        var start = -1;
        for (var x = 0; x <= mask.width; x++) {
          final ink = x < mask.width && (mask.bits[y * stride + x ~/ 8] & (128 >> (x % 8))) != 0;
          if (ink && start < 0) start = x;
          if (!ink && start >= 0) {
            path.addRect(Rect.fromLTWH(bounds.left + start * sx, bounds.top + y * sy, (x - start) * sx, sy));
            start = -1;
          }
        }
      }
      _figures.add((bounds, path));
    }
  }

  final _figures = <(Rect, Path)>[];

  void paint(Canvas canvas, Color ink, {Rect? visible}) {
    final paint = Paint()..color = ink;
    for (final (bounds, path) in _figures) {
      if (visible == null || bounds.overlaps(visible)) canvas.drawPath(path, paint);
    }
  }
}
