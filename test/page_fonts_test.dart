import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/src/engine.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

Map<String, dynamic> _json({Object? fonts}) => {
  'v': 1,
  'tract': 'T',
  'page': 'P',
  'w': 1000,
  'h': 1500,
  'boldEm': 1.3,
  'leadEm': 1.82,
  'fonts': ?fonts,
  'els': [
    {
      'c': ['line', 'g'],
      'r': 10.0,
      't': 20.0,
      'w': 60.0,
      'dw': 60.0,
      'fs': 1.5,
      'h': 1.0,
      'runs': [
        ['אמר רבי ', []],
        [
          'יוחנן',
          ['b'],
        ],
      ],
    },
    {
      'c': ['line', 'r'],
      'r': 10.0,
      't': 30.0,
      'w': 60.0,
      'dw': 60.0,
      'fs': 1.2,
      'h': 1.0,
      'runs': [
        ['משום רבי שמעון', []],
      ],
    },
  ],
};

DafPage _page({Object? fonts}) => DafPage.fromJson(_json(fonts: fonts));

const _square = DafFace('HostSquare', baseline: 0.79, sizeAdjust: 0.9);
const _rashi = DafFace('HostRashi', baseline: 0.81);

void main() {
  group('page fonts in the format', () {
    test('a page without fonts names none', () {
      expect(_page().fonts, isEmpty);
    });

    test('fonts maps role names to font names', () {
      final page = _page(fonts: {'square': 'Romm Vilna', 'rashi': 'Mekorot-Regular'});
      expect(page.fonts, {'square': 'Romm Vilna', 'rashi': 'Mekorot-Regular'});
      expect(() => (page.fonts as Map)['title'] = 'x', throwsUnsupportedError);
    });

    test('an unknown role name is skipped, like an unknown page key', () {
      expect(_page(fonts: {'title': 'A', 'margin': 'B'}).fonts, {'title': 'A'});
    });

    test('malformed fonts are refused', () {
      expect(() => _page(fonts: 'Romm Vilna'), throwsA(isA<DafFormatException>()));
      expect(() => _page(fonts: ['Romm Vilna']), throwsA(isA<DafFormatException>()));
      expect(() => _page(fonts: {'square': 3}), throwsA(isA<DafFormatException>()));
      expect(() => _page(fonts: {'square': ''}), throwsA(isA<DafFormatException>()));
      // a malformed value is refused even under a role this reader does not know
      expect(() => _page(fonts: {'margin': null}), throwsA(isA<DafFormatException>()));
    });
  });

  group('DafStyle.fontsFor', () {
    const style = DafStyle(faces: {'Romm Vilna': _square, 'Mekorot-Regular': _rashi});

    test('a page without fonts keeps the style fonts themselves', () {
      expect(identical(style.fontsFor(_page()), style.fonts), isTrue);
      expect(style.missingFaces(_page()), isEmpty);
    });

    test('a named font the host has replaces that role only', () {
      final fonts = style.fontsFor(_page(fonts: {'square': 'Romm Vilna'}));
      expect(fonts.square, 'HostSquare');
      expect(fonts.squareBaseline, 0.79);
      expect(fonts.squareSizeAdjust, 0.9);
      expect(fonts.rashi, const DafFonts().rashi);
      expect(fonts.rashiBaseline, const DafFonts().rashiBaseline);
      expect(fonts.title, const DafFonts().title);
      expect(fonts.fallback, const DafFonts().fallback);
    });

    test('one face may serve several roles', () {
      final fonts = style.fontsFor(_page(fonts: {'square': 'Romm Vilna', 'title': 'Romm Vilna'}));
      expect(fonts.title, 'HostSquare');
      expect(fonts.titleBaseline, 0.79);
      expect(fonts.titleSizeAdjust, 0.9);
    });

    test('a named font the host lacks keeps the host font and is reported', () {
      final page = _page(fonts: {'square': 'Frank Ruehl', 'rashi': 'Mekorot-Regular'});
      final fonts = style.fontsFor(page);
      expect(fonts.square, const DafFonts().square);
      expect(fonts.squareBaseline, const DafFonts().squareBaseline);
      expect(fonts.rashi, 'HostRashi');
      expect(style.missingFaces(page), {'Frank Ruehl'});
    });

    test('faces take part in style equality', () {
      expect(style, const DafStyle(faces: {'Mekorot-Regular': _rashi, 'Romm Vilna': _square}));
      expect(style == const DafStyle(faces: {'Romm Vilna': _square}), isFalse);
      expect(style.copyWith(faces: const {}), const DafStyle());
      expect(DafFace.fromMetrics('F', const DafFontMetrics(ascent: 0.8, descent: 0.2)).baseline, 0.8);
    });
  });

  group('layout', () {
    testWidgets('the engine draws each role with the face the page names', (tester) async {
      const style = DafStyle(faces: {'Romm Vilna': _square, 'Mekorot-Regular': _rashi});
      final page = _page(fonts: {'square': 'Romm Vilna', 'rashi': 'Mekorot-Regular'});
      final items = Engine(page, kDafLayoutWidth, style.fontsFor(page)).layout().items;
      final families = {
        for (final item in items)
          for (final piece in item.pieces) piece.role: piece.family,
      };
      expect(families[DafFontRole.square], 'HostSquare');
      expect(families[DafFontRole.rashi], 'HostRashi');
    });

    testWidgets('a page without fonts lays out exactly as before', (tester) async {
      const style = DafStyle(faces: {'Romm Vilna': _square});
      final page = _page();
      final before = DafLayout.decide(page);
      final after = DafLayout.decide(page, style: style);
      expect(Map.of(after.stats)..remove('decideUs'), Map.of(before.stats)..remove('decideUs'));
      final a = Engine(page, kDafLayoutWidth, const DafFonts()).layout().items;
      final b = Engine(page, kDafLayoutWidth, style.fontsFor(page)).layout().items;
      expect(
        [for (final i in b) (i.scaleX, i.wordSpacing, i.contentW)],
        [for (final i in a) (i.scaleX, i.wordSpacing, i.contentW)],
      );
    });
  });
}
