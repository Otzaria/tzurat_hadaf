import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/src/engine.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

Map<String, dynamic> _line(List<String> c, double top, double fs, Object runs, {Object? fonts}) => {
  'c': c,
  'r': 10.0,
  't': top,
  'w': 60.0,
  'dw': 60.0,
  'fs': fs,
  'h': 1.0,
  'fonts': ?fonts,
  'runs': runs,
};

/// A square-script line, a Rashi line, and a smaller Rashi line (as Shaar HaTziyun is set), which may carry
/// [smallFonts]; the square line may carry [squareFonts].
DafPage _page({Object? pageFonts, Object? smallFonts, Object? squareFonts}) => DafPage.fromJson({
  'v': 1,
  'tract': 'T',
  'page': 'P',
  'w': 1000,
  'h': 1500,
  'boldEm': 1.3,
  'leadEm': 1.82,
  'fonts': ?pageFonts,
  'els': [
    _line(
      ['line', 'g'],
      20.0,
      1.5,
      [
        ['אמר רבי יוחנן ', <String>[]],
        [
          'משום רבי',
          ['rashi'],
        ],
      ],
      fonts: squareFonts,
    ),
    _line(
      ['line', 'r'],
      30.0,
      1.2,
      [
        ['משום רבי שמעון בן יוחאי', <String>[]],
      ],
    ),
    _line(
      ['line', 'r'],
      40.0,
      0.9,
      [
        ['עיין שם בסימן הקודם וכו', <String>[]],
      ],
      fonts: smallFonts,
    ),
  ],
});

const _rashi = DafFace('HostRashi', baseline: 0.81);
const _medium = DafFace('HostRashiMedium', baseline: 0.77, sizeAdjust: 0.95);
const _square = DafFace('HostSquare', baseline: 0.83, sizeAdjust: 1.02);
const _style = DafStyle(faces: {'Mekorot-Regular': _rashi, 'Mekorot-Medium': _medium, 'Frank Ruehl': _square});

List<String> _families(Engine e, DafPage page, int element) => [
  for (final p in e.pieces(page.elements[element], 10)) '${p.role.name} ${p.family} ${p.fontSize}',
];

/// Everything the layout decides for each element of [page] drawn with [style].
List<String> _decided(DafPage page, DafStyle style) => [
  for (final it in Engine.forStyle(page, 1000, style).layout().items)
    '${it.index} ${it.boxW} ${it.contentW} ${it.wordSpacing} ${it.scaleX} ${it.track} ${it.baseline} '
        '${[for (final p in it.pieces) '${p.family} ${p.fontSize} ${p.weight}']}',
];

void main() {
  group('the format', () {
    test('an element may carry fonts of the page shape', () {
      final page = _page(smallFonts: {'rashi': 'Mekorot-Medium', 'cursive': 'X'});
      expect(page.elements[2].fonts, {'rashi': 'Mekorot-Medium'}); // unknown roles are skipped
      expect(page.elements[0].fonts, isEmpty);
      expect(page.fonts, isEmpty);
      expect(() => _page(smallFonts: {'rashi': ''}), throwsA(isA<DafFormatException>()));
      expect(() => _page(smallFonts: {'rashi': 3}), throwsA(isA<DafFormatException>()));
      expect(() => _page(smallFonts: 'Mekorot-Medium'), throwsA(isA<DafFormatException>()));
    });
  });

  group('DafStyle', () {
    test('an element override applies to that element only, role by role', () {
      final page = _page(pageFonts: {'rashi': 'Mekorot-Regular'}, smallFonts: {'rashi': 'Mekorot-Medium'});
      final small = _style.fontsFor(page, page.elements[2]);
      expect(small.rashi, 'HostRashiMedium');
      expect(small.rashiBaseline, _medium.baseline);
      expect(small.rashiSizeAdjust, _medium.sizeAdjust);
      expect(small.square, const DafFonts().square); // not named by the element or the page
      // the other elements keep the page's fonts
      for (final el in [0, 1]) {
        expect(_style.fontsFor(page, page.elements[el]), _style.fontsFor(page));
      }
      expect(_style.fontsFor(page).rashi, 'HostRashi');
    });

    test('an element may override the square role', () {
      final page = _page(pageFonts: {'rashi': 'Mekorot-Regular'}, squareFonts: {'square': 'Frank Ruehl'});
      final fonts = _style.fontsFor(page, page.elements[0]);
      expect(fonts.square, 'HostSquare');
      expect(fonts.squareBaseline, _square.baseline);
      expect(fonts.rashi, 'HostRashi'); // from the page
      expect(_style.fontsFor(page, page.elements[1]).square, const DafFonts().square);
    });

    test('a face the host lacks falls back to the page, then to the host, and is reported', () {
      final page = _page(pageFonts: {'rashi': 'Mekorot-Regular'}, smallFonts: {'rashi': 'Mekorot-Bold'});
      expect(_style.fontsFor(page, page.elements[2]), _style.fontsFor(page));
      expect(_style.missingFaces(page), {'Mekorot-Bold'});
      final bare = _page(smallFonts: {'rashi': 'Mekorot-Bold', 'title': 'Title-X'});
      expect(identical(_style.fontsFor(bare, bare.elements[2]), _style.fonts), isTrue);
      expect(_style.missingFaces(bare), {'Mekorot-Bold', 'Title-X'});
      expect(_style.missingFaces(_page(smallFonts: {'rashi': 'Mekorot-Medium'})), isEmpty);
    });
  });

  group('the engine', () {
    test('measures and draws the element with its own fonts, and the others with the page fonts', () {
      final page = _page(pageFonts: {'rashi': 'Mekorot-Regular'}, smallFonts: {'rashi': 'Mekorot-Medium'});
      final plain = _page(pageFonts: {'rashi': 'Mekorot-Regular'});
      final e = Engine.forStyle(page, 1000, _style);
      final e0 = Engine.forStyle(plain, 1000, _style);
      expect(_families(e, page, 2), ['rashi HostRashiMedium ${10 * 0.95}']);
      expect(_families(e0, plain, 2), ['rashi HostRashi 10.0']);
      for (final el in [0, 1]) {
        expect(_families(e, page, el), _families(e0, plain, el));
      }
      // the baseline comes from the element's face as well
      final items = e.layout().items, items0 = e0.layout().items;
      expect(items[2].baseline, isNot(items0[2].baseline));
      expect(items[2].pieces.single.family, 'HostRashiMedium');
    });

    test('an engine without a resolver ignores element fonts', () {
      final page = _page(smallFonts: {'rashi': 'Mekorot-Medium'});
      expect(_families(Engine(page, 1000, const DafFonts()), page, 2), ['rashi ${const DafFonts().rashi} 10.0']);
    });
  });

  group('layout', () {
    final skip = !fontsAvailable; // fonts not found: set TZURAT_FONTS

    testWidgets('an element with its own face is measured and drawn with it; the others are unchanged', (tester) async {
      await tester.runAsync(() async {
        await loadFonts();
        Future<void> fam(String name, String file) async {
          final l = FontLoader(name);
          l.addFont(Future.value(ByteData.sublistView(File('$fontsDir/$file').readAsBytesSync())));
          await l.load();
        }

        await fam('HostRashi', 'Mekorot-Rashi.ttf');
        await fam('HostRashiMedium', 'Mekorot-Vilna.ttf');
        await fam('HostSquare', 'FrankRuhlLibre.ttf');
      });
      for (final (smallFonts, squareFonts, changed) in [
        ({'rashi': 'Mekorot-Medium'}, null, 2),
        (null, {'square': 'Frank Ruehl'}, 0),
      ]) {
        final page = _page(pageFonts: {'rashi': 'Mekorot-Regular'}, smallFonts: smallFonts, squareFonts: squareFonts);
        final plain = _page(pageFonts: {'rashi': 'Mekorot-Regular'});
        final e = Engine.forStyle(page, 1000, _style), e0 = Engine.forStyle(plain, 1000, _style);
        final el = page.elements[changed];
        expect(
          e.natural(e.pieces(el, 10)),
          isNot(closeTo(e0.natural(e0.pieces(plain.elements[changed], 10)), 0.5)),
          reason: 'element $changed',
        );
        final decided = _decided(page, _style), decided0 = _decided(plain, _style);
        for (var i = 0; i < decided.length; i++) {
          if (i == changed) {
            expect(decided[i], isNot(decided0[i]));
          } else {
            expect(decided[i], decided0[i], reason: 'element $i');
          }
        }
        // drawn with the same face it was measured with
        for (final it in e.layout().items) {
          final para = buildLineParagraph(it.pieces, it.wordSpacing, width: double.infinity, track: it.track);
          expect(para.maxIntrinsicWidth, closeTo(it.contentW, 0.01), reason: 'element ${it.index}');
          para.dispose();
        }
      }
    }, skip: skip);

    testWidgets('a page without element fonts lays out as before', (tester) async {
      if (!skip) await tester.runAsync(loadFonts);
      for (final pageFonts in [
        null,
        {'rashi': 'Mekorot-Regular'},
      ]) {
        final page = _page(pageFonts: pageFonts);
        final before = [
          for (final it in Engine(page, 1000, _style.fontsFor(page)).layout().items)
            '${it.index} ${it.boxW} ${it.contentW} ${it.wordSpacing} ${it.scaleX} ${it.track} ${it.baseline} '
                '${[for (final p in it.pieces) '${p.family} ${p.fontSize} ${p.weight}']}',
        ];
        expect(_decided(page, _style), before);
        // an element whose named face the host lacks lays out as the page without the key
        final missing = _page(pageFonts: pageFonts, smallFonts: {'rashi': 'Mekorot-Bold'});
        expect(_decided(missing, _style), _decided(page, _style));
      }
      // the fixtures (the identity reference) have no element fonts
      for (final stem in fixtureStems()) {
        final page = fixture(stem);
        expect(page.elements.every((e) => e.fonts.isEmpty), isTrue, reason: stem);
      }
    });
  });
}
