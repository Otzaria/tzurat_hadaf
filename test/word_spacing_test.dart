// Plain justification shapes a stretch of text with wordSpacing; it must place every character where a
// letterSpacing on each space does. A set of gaps naming every space takes that second path.
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/src/engine.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

/// The line's width and the edges of each of its characters.
List<double> _edges(ItemRow row, double width, {Set<int>? gaps}) {
  final p = buildLineParagraph(row.pieces, row.wordSpacing, width: width, gaps: gaps);
  final length = row.pieces.fold<int>(0, (n, x) => n + (x.apart ? 1 : x.text.length));
  final edges = [
    p.maxIntrinsicWidth,
    for (var i = 0; i < length; i++)
      for (final ui.TextBox b in p.getBoxesForRange(i, i + 1)) ...[b.left, b.right],
  ];
  p.dispose();
  return edges;
}

void main() {
  testWidgets('justified lines match a letterSpacing on each space', (tester) async {
    await tester.runAsync(loadFonts);
    var lines = 0;
    for (final stem in fixtureStems()) {
      final engine = Engine.forStyle(fixture(stem), 1000, const DafStyle());
      for (final item in engine.layout().items) {
        for (final row in item.rows) {
          if (row.wordSpacing == 0 || item.track != 0 || row.gaps != null || row.spaces != null) continue;
          final everySpace = {
            for (final p in row.pieces)
              for (var i = 0; i < p.text.length; i++)
                if (p.text[i] == ' ') p.start + i,
          };
          final actual = _edges(row, item.boxW + 200);
          final expected = _edges(row, item.boxW + 200, gaps: everySpace);
          expect(actual.length, expected.length, reason: '$stem ${item.index}');
          for (var i = 0; i < actual.length; i++) {
            expect(actual[i], closeTo(expected[i], 0.01), reason: '$stem ${item.index}: edge $i');
          }
          lines++;
        }
      }
    }
    expect(lines, greaterThan(1000));
  }, skip: !fontsAvailable);
}
