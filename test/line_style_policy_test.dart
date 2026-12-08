import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/src/engine.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

DafPage sample(List<String> classes, {String? align, List<String> flags = const []}) => DafPage.fromJson({
  'v': 1,
  'tract': 'T',
  'page': 'P',
  'w': 1000,
  'h': 1500,
  'boldEm': 1.3,
  'leadEm': 1.82,
  'els': [
    {
      'c': classes,
      'r': 10,
      't': 20,
      'w': 30,
      'dw': 30,
      'fs': 1.5,
      'h': 1,
      'ta': ?align,
      'runs': [
        ['Book 1:2', flags],
      ],
    },
  ],
});

void main() {
  test('chapter endings use the Gemara family while opening words keep display face', () {
    final special = sample(['line', 'g', 'center', 'special']);
    expect(Engine(special, 1000, const DafFonts()).baseFont(special.elements.single).$1, DafFontRole.square);
    final opening = sample(['line', 't', 'dropword']);
    expect(Engine(opening, 1000, const DafFonts()).baseFont(opening.elements.single).$1, DafFontRole.title);
  });

  test('ordinary commentary bold and leading runs keep their weight', () {
    for (final flag in ['b', 'lead']) {
      final page = sample(['line', 't'], flags: [flag]);
      final engine = Engine(page, 1000, const DafFonts());
      final piece = engine.pieces(page.elements.single, 15).single;
      expect(piece.role, DafFontRole.square);
      expect(piece.weight, FontWeight.w700);
    }
  });

  test('a rashi run in a square line uses Rashi script at the line size', () {
    final page = sample(['line', 'g'], flags: ['rashi']);
    final piece = Engine(page, 1000, const DafFonts()).pieces(page.elements.single, 15).single;
    expect(piece.role, DafFontRole.rashi);
    expect(piece.emSize, 15);
    expect(piece.weight, FontWeight.w400);
  });

  test('a bold rashi run keeps Rashi script and gains weight', () {
    final page = sample(['line', 'g'], flags: ['rashi', 'b']);
    final piece = Engine(page, 1000, const DafFonts()).pieces(page.elements.single, 15).single;
    expect(piece.role, DafFontRole.rashi);
    expect(piece.weight, FontWeight.w700);
  });

  test('in a commentary line the innermost of b and rashi sets the script', () {
    DafFontRole role(List<String> flags) {
      final page = sample(['line', 't'], flags: flags);
      return Engine(page, 1000, const DafFonts()).pieces(page.elements.single, 15).single.role;
    }

    expect(role(['b', 'rashi']), DafFontRole.rashi);
    expect(role(['rashi', 'b']), DafFontRole.square);
  });

  test('chapter endings retain body size despite commentary bold or lead flags', () {
    final page = sample(['line', 't', 'special'], flags: ['b', 'lead']);
    final piece = Engine(page, 1000, const DafFonts()).pieces(page.elements.single, 15).single;
    expect(piece.role, DafFontRole.square);
    expect(piece.emSize, 15);
    expect(piece.weight, FontWeight.w700);
  });

  testWidgets('explicit left alignment takes precedence over short-line classes', (tester) async {
    await tester.runAsync(loadFonts);
    final page = sample(['line', 'mg', 'sq', 'ragged', 'center'], align: 'left');
    final layout = Engine(page, 1000, const DafFonts()).layout();
    final item = layout.items.single;
    expect(item.align, Place.left);
    expect(item.wordSpacing, 0);
    expect(item.scaleX, 1);
  }, skip: !fontsAvailable);

  testWidgets('explicit justification keeps a running margin across its full width', (tester) async {
    await tester.runAsync(loadFonts);
    final page = sample(['line', 'mg', 'sq'], align: 'justify');
    final layout = Engine(page, 1000, const DafFonts()).layout();
    final item = layout.items.single;
    expect(item.contentW, closeTo(item.boxW, 1e-9));
    expect(item.wordSpacing, greaterThan(1.25 * item.baseSize));
    expect(layout.stats['mgLoose'], 0);
  }, skip: !fontsAvailable);
}
