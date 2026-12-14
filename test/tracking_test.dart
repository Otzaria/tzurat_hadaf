import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/src/engine.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

const _text =
    '\u05d0\u05de\u05e8 \u05e8\u05d1\u05d9 \u05d9\u05d5\u05d7\u05e0\u05df \u05de\u05e9\u05d5\u05dd \u05e8\u05d1\u05d9 \u05e9\u05de\u05e2\u05d5\u05df';
const _fs = 1.5; // % of the page width
const _base = _fs / 100 * 1000;

Map<String, dynamic> _json(List<String> classes, {required double dw, Object? track, double? stretch, Object? runs}) =>
    {
      'v': 1,
      'tract': 'T',
      'page': 'P',
      'w': 1000,
      'h': 1500,
      'boldEm': 1.3,
      'leadEm': 1.82,
      'track': ?track,
      'stretch': ?stretch,
      'els': [
        {
          'c': classes,
          'r': 10.0,
          't': 20.0,
          'w': dw,
          'dw': dw,
          'fs': _fs,
          'h': 1.0,
          'runs':
              runs ??
              [
                [_text, <String>[]],
              ],
        },
      ],
    };

DafPage _page(List<String> classes, {required double dw, Object? track, double? stretch, Object? runs}) =>
    DafPage.fromJson(_json(classes, dw: dw, track: track, stretch: stretch, runs: runs));

Engine _engine(DafPage page) => Engine(page, 1000, const DafFonts());

double _natural(List<String> classes) {
  final page = _page(classes, dw: 50);
  final e = _engine(page);
  return e.natural(e.pieces(page.elements.single, _base));
}

/// A page whose single line has a target of [factor] times its natural width.
DafPage _fitted(List<String> classes, double factor, {Object? track, double? stretch}) =>
    _page(classes, dw: _natural(classes) * factor / 10, track: track, stretch: stretch);

double _target(DafPage page) => page.elements.single.dataW! / 100 * 1000;

/// The width of the paragraph the page paints for [it].
double _drawnWidth(Item it) {
  final para = buildLineParagraph(it.pieces, it.wordSpacing, width: double.infinity, track: it.track);
  final w = para.maxIntrinsicWidth;
  para.dispose();
  return w;
}

/// Everything the layout decides for a page, and the glyph boxes of the paragraphs it paints.
List<String> _decided(DafPage page) => [
  for (final it in _engine(page).layout().items) ...[
    '${it.index} ${it.boxW} ${it.contentW} ${it.wordSpacing} ${it.scaleX} ${it.track} ${it.align}',
    () {
      final para = buildLineParagraph(it.pieces, it.wordSpacing, width: it.contentW + 2, track: it.track);
      final boxes = [for (final b in para.getBoxesForRange(0, 1 << 20)) '${b.left},${b.right}'].join(' ');
      para.dispose();
      return boxes;
    }(),
  ],
];

/// Columns of [para] that hold ink, as runs `(start, end)`.
Future<List<(int, int)>> _inkRuns(ui.Paragraph para, int w, int h) async {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawParagraph(para, Offset.zero);
  final image = await rec.endRecording().toImage(w, h);
  final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  image.dispose();
  final runs = <(int, int)>[];
  int? start;
  for (var x = 0; x <= w; x++) {
    var ink = false;
    for (var y = 0; x < w && y < h && !ink; y++) {
      ink = data.getUint8((y * w + x) * 4 + 3) != 0;
    }
    if (ink) {
      start ??= x;
    } else if (start != null) {
      runs.add((start, x));
      start = null;
    }
  }
  return runs;
}

void main() {
  final skip = !fontsAvailable; // fonts not found: set TZURAT_FONTS

  group('the page key', () {
    test('track defaults to 0 and must be a finite number', () {
      expect(_page(['line', 'g'], dw: 10).track, 0);
      expect(_page(['line', 'g'], dw: 10, track: 0.03).track, 0.03);
      expect(() => _page(['line', 'g'], dw: 10, track: 'x'), throwsA(isA<DafFormatException>()));
      expect(() => _page(['line', 'g'], dw: 10, track: double.infinity), throwsA(isA<DafFormatException>()));
    });

    test('track is clamped to 0..kDafMaxTrack', () {
      expect(_engine(_page(['line', 'g'], dw: 10, track: 0.5)).maxTrack, kDafMaxTrack);
      expect(_engine(_page(['line', 'g'], dw: 10, track: -0.2)).maxTrack, 0);
      expect(_engine(_page(['line', 'g'], dw: 10, track: 0.05)).maxTrack, 0.05);
      expect(_engine(_page(['line', 'g'], dw: 10)).maxTrack, 0);
    });
  });

  group('tracked letters', () {
    List<Piece> pieces(List<List<Object>> runs) {
      final page = _page(['line', 'r'], dw: 50, runs: runs);
      return _engine(page).pieces(page.elements.single, _base);
    }

    test('Hebrew letters without marks that follow a letter of the same word', () {
      final ps = pieces([
        ['\u05e9\u05b8\u05c1\u05dc\u05d5\u05b9\u05dd \u05e2\u05dc', <String>[]],
        [
          '\u05db\u05df',
          ['b'],
        ],
        [
          '\u05d0',
          ['mk'],
        ],
        [' \u05e1\u05d5\u05e3', <String>[]],
      ]);
      final segs = trackSegments(ps);
      // the text is kept whole and in order, so selection offsets do not move
      for (var i = 0; i < ps.length; i++) {
        if (!ps[i].mark) expect(segs[i].map((s) => s.$1).join(), ps[i].text);
      }
      expect(segs[0], [
        ('\u05e9\u05b8\u05c1', false), // the first letter of the word
        ('\u05dc', true),
        ('\u05d5\u05b9', false), // a letter with a mark
        ('\u05dd', true),
        (' ', false),
        ('\u05e2', false),
        ('\u05dc', true),
      ]);
      expect(segs[1], [('\u05db', true), ('\u05df', true)]); // the word goes on in the bold run
      expect(segs[2], isEmpty);
      expect(segs[3], [(' ', false), ('\u05e1', false), ('\u05d5', true), ('\u05e3', true)]);
      expect(trackEm(ps), closeTo(3 * _base + 2 * _base * 1.3 + 2 * _base, 1e-9));
    });

    test('a raised mark, a format character or another script ends the word', () {
      final ps = pieces([
        ['\u05d0\u05d1', <String>[]],
        [
          '\u05d0',
          ['mk'],
        ],
        ['\u05d2\u05d3\u200f\u05d4 12\u05d5 \u05d6\u05be\u05d7:', <String>[]],
      ]);
      final segs = trackSegments(ps);
      expect(segs[0], [('\u05d0', false), ('\u05d1', true)]);
      expect(segs[2], [
        ('\u05d2', false),
        ('\u05d3', true),
        ('\u200f', false),
        ('\u05d4', false),
        (' ', false),
        ('1', false),
        ('2', false),
        ('\u05d5', false),
        (' ', false),
        ('\u05d6', false),
        ('\u05be', false),
        ('\u05d7', false),
        (':', false),
      ]);
    });

    test('a word joiner is not tracked and does not end the word', () {
      final segs = trackSegments(
        pieces([
          ['\u05d0\u2060\u05d1\u05d2', <String>[]],
        ]),
      ).single;
      expect(segs, [('\u05d0', false), ('\u2060', false), ('\u05d1', true), ('\u05d2', true)]);
    });

    test('a space before a word of word joiners only is drawn as a joiner', () {
      final ps = pieces([
        ['\u05d0 \u2060 \u05d1 \u2060', <String>[]],
      ]);
      expect(ps.single.text, '\u05d0\u2060\u2060 \u05d1\u2060\u2060');
      expect(Engine.countSpaces(ps), 1);
    });

    test('a hidden word adds no width to the line', () {
      final page = _page(
        ['line', 'g'],
        dw: 50,
        runs: [
          ['\u05d0\u05d1 \u2060 \u05d2\u05d3', <String>[]],
        ],
      );
      final plain = _page(
        ['line', 'g'],
        dw: 50,
        runs: [
          ['\u05d0\u05d1 \u05d2\u05d3', <String>[]],
        ],
      );
      double natural(DafPage p) => _engine(p).natural(_engine(p).pieces(p.elements.single, _base));
      expect(natural(page), closeTo(natural(plain), 0.01));
    }, skip: !fontsAvailable);

    test('an ASCII quote between two Hebrew letters counts as gershayim or geresh', () {
      List<(String, bool)> segs(String text) => trackSegments(
        pieces([
          [text, <String>[]],
        ]),
      ).single;
      // רש"י and רש״י, ר'י and ר׳י are tracked alike
      expect(segs('רש"י'), [('ר', false), ('ש', true), ('"', true), ('י', true)]);
      expect(segs('רש״י'), [('ר', false), ('ש', true), ('״', true), ('י', true)]);
      expect(segs("ר'י"), [('ר', false), ("'", true), ('י', true)]);
      expect(segs('ר׳י'), [('ר', false), ('׳', true), ('י', true)]);
      // not between two letters: the quote ends the word
      expect(segs('"אב"'), [('"', false), ('א', false), ('ב', true), ('"', false)]);
      expect(segs("ס' א"), [('ס', false), ("'", false), (' ', false), ('א', false)]);
      expect(segs('a"א'), [('a', false), ('"', false), ('א', false)]);
      // the letter after the quote may be in the next run
      final ps = pieces([
        ['רש"', <String>[]],
        [
          'י',
          ['b'],
        ],
      ]);
      expect(trackSegments(ps), [
        [('ר', false), ('ש', true), ('"', true)],
        [('י', true)],
      ]);
    });

    test('of the presentation forms only the wide letters are tracked', () {
      final segs = trackSegments(
        pieces([
          // wide alef, wide lamed; shin with shin dot (FB2A), alef with patah (FB2E), bet with dagesh (FB31),
          // the alef-lamed ligature (FB4F) and yod with hiriq (FB1D)
          ['אﬡﬥ אשׁ אאַ אבּ אﭏ איִב', <String>[]],
        ]),
      ).single;
      expect(segs, [
        ('א', false),
        ('ﬡ', true),
        ('ﬥ', true),
        (' ', false),
        ('א', false),
        ('שׁ', false),
        (' ', false),
        ('א', false),
        ('אַ', false),
        (' ', false),
        ('א', false),
        ('בּ', false),
        (' ', false),
        ('א', false),
        ('ﭏ', false),
        (' ', false),
        ('א', false),
        ('יִ', false),
        ('ב', true), // a marked form is a letter of the word, so the letter after it is tracked
      ]);
    });

    test('a marked presentation form lets the next letter be tracked', () {
      List<(String, bool)> segs(String text) => trackSegments(
        pieces([
          [text, <String>[]],
        ]),
      ).single;
      // shin with shin dot (FB2A), bet with dagesh (FB31), yod with hiriq (FB1D), alef-lamed (FB4F)
      expect(segs('שׁלום'), [('שׁ', false), ('ל', true), ('ו', true), ('ם', true)]);
      expect(segs('אבּג'), [('א', false), ('בּ', false), ('ג', true)]);
      expect(segs('ייִד'), [('י', false), ('יִ', false), ('ד', true)]);
      expect(segs('ﭏה'), [('ﭏ', false), ('ה', true)]);
      // FB29, the alternative plus sign, is not a letter
      expect(segs('א\ufb29ב'), [('א', false), ('\ufb29', false), ('ב', false)]);
    });

    test('the maqaf ends the word', () {
      List<(String, bool)> segs(String text) => trackSegments(
        pieces([
          [text, <String>[]],
        ]),
      ).single;
      expect(segs('תלמוד־תורה'), [
        ('ת', false),
        ('ל', true),
        ('מ', true),
        ('ו', true),
        ('ד', true),
        ('־', false),
        ('ת', false),
        ('ו', true),
        ('ר', true),
        ('ה', true),
      ]);
    });

    testWidgets('marks stay on their letter', (tester) async {
      await tester.runAsync(loadFonts);
      const size = 60.0, track = 1.0, w = 1400, h = 120;
      // nikud, dagesh, shin and sin dots in both orders, ta'amim above, below and at the side
      const words = [
        '\u05d1\u05bc\u05b0\u05e8\u05b5\u05d0\u05e9\u05c1\u05b4\u0596\u05d9\u05ea',
        '\u05d1\u05e8\u05d0\u05e9\u05b4\u05c1\u0596\u05d9\u05ea',
        '\u05e9\u05b8\u05c1\u05dc\u05d5\u05b9\u05dd',
        '\u05d5\u05b7\u05d9\u05bc\u05b9\u05a5\u05d0\u05de\u05b6\u05e8',
        '\u05de\u05b0\u05e8\u05b7\u05d7\u05b6\u0594\u05e4\u05b6\u05ea',
        '\u05d4\u05b8\u05d0\u05b8\u05bd\u05e8\u05b6\u05e5\u0591',
        '\u05d9\u05e9\u05c2\u05e8\u05d0\u05dc',
      ];
      for (final role in [DafFontRole.rashi, DafFontRole.square]) {
        Piece piece(String text) => Piece(text, role, FontWeight.w400, size, const DafFonts());
        Future<List<(int, int)>> ink(String text, double t) async {
          final para = buildLineParagraph([piece(text)], 0, width: w.toDouble(), track: t);
          final runs = (await tester.runAsync(() => _inkRuns(para, w, h)))!;
          para.dispose();
          return runs;
        }

        for (final word in words) {
          // the word cut before each tracked letter; each part is drawn as it is alone
          final chunks = <String>[];
          for (final (g, tracked) in trackSegments([piece(word)]).single) {
            if (tracked || chunks.isEmpty) chunks.add('');
            chunks.last += g;
          }
          final runs = await ink(word, track);
          // 1 em apart: runs closer than a third of it belong to one part
          final parts = <(int, int)>[];
          for (final (a, b) in runs.reversed) {
            if (parts.isNotEmpty && parts.last.$1 - b < size / 3) {
              parts.last = (a, parts.last.$2);
            } else {
              parts.add((a, b));
            }
          }
          final reason = '$role $word';
          expect(parts.length, chunks.length, reason: reason);
          for (var i = 0; i < chunks.length; i++) {
            final alone = await ink(chunks[i], 0);
            expect(parts[i].$2 - parts[i].$1, closeTo(alone.last.$2 - alone.first.$1, 1), reason: '$reason part $i');
          }
        }
      }
    }, skip: skip);
  });

  group('justification', () {
    testWidgets('a line within the cap is filled by tracking alone', (tester) async {
      await tester.runAsync(loadFonts);
      final page = _fitted(['line', 'g'], 1.02, track: kDafMaxTrack, stretch: kDafMaxLetterStretch);
      final layout = _engine(page).layout();
      final it = layout.items.single;
      expect(it.track, greaterThan(0));
      expect(it.track, lessThan(kDafMaxTrack));
      expect(it.scaleX, 1);
      expect(it.wordSpacing, 0);
      expect(layout.stats['tracked'], 1);
      expect(layout.stats['stretched'], 0);
      // measured and drawn alike: the painted paragraph fills the target
      expect(_drawnWidth(it), closeTo(_target(page), 0.05));
    }, skip: skip);

    testWidgets('tracking comes first, then the stretch, then the word spaces', (tester) async {
      await tester.runAsync(loadFonts);
      double gap({Object? track, double? stretch}) =>
          _engine(_fitted(['line', 'g'], 1.3, track: track, stretch: stretch)).layout().items.single.wordSpacing;
      final page = _fitted(['line', 'g'], 1.3, track: kDafMaxTrack, stretch: kDafMaxLetterStretch);
      final it = _engine(page).layout().items.single;
      expect(it.track, kDafMaxTrack);
      expect(it.scaleX, kDafMaxLetterStretch);
      expect(it.boxW * it.scaleX, closeTo(_target(page), 1e-6));
      expect(_drawnWidth(it), closeTo(it.contentW, 0.05));
      expect(_drawnWidth(it) * it.scaleX, closeTo(_target(page), 0.05));
      final both = it.wordSpacing;
      expect(both, greaterThan(0));
      expect(both, lessThan(gap(track: kDafMaxTrack)));
      expect(gap(track: kDafMaxTrack), lessThan(gap()));
      expect(gap(stretch: kDafMaxLetterStretch), lessThan(gap()));
    }, skip: skip);

    testWidgets('a value above the cap tracks as the cap', (tester) async {
      await tester.runAsync(loadFonts);
      final a = _engine(_fitted(['line', 'r'], 1.3, track: 0.3)).layout().items.single;
      final b = _engine(_fitted(['line', 'r'], 1.3, track: kDafMaxTrack)).layout().items.single;
      expect(a.track, kDafMaxTrack);
      expect(a.wordSpacing, b.wordSpacing);
    }, skip: skip);

    testWidgets('lines that are not justified, overflow or have no spaces are not tracked', (tester) async {
      await tester.runAsync(loadFonts);
      for (final classes in [
        ['line', 'g', 'ragged'],
        ['line', 'g', 'center'],
        ['line', 'g', 'single'],
      ]) {
        final layout = _engine(_fitted(classes, 1.3, track: kDafMaxTrack)).layout();
        expect(layout.items.single.track, 0, reason: '$classes');
        expect(layout.stats['tracked'], 0, reason: '$classes');
      }
      expect(_engine(_fitted(['line', 'g'], 0.9, track: kDafMaxTrack)).layout().items.single.track, 0);
      final oneWord = _page(
        ['line', 'g'],
        dw: 40,
        track: kDafMaxTrack,
        runs: [
          ['ירושלים', <String>[]],
        ],
      );
      expect(_engine(oneWord).layout().items.single.track, 0);
    }, skip: skip);

    testWidgets('every fixture line keeps its target with tracking on', (tester) async {
      await tester.runAsync(loadFonts);
      for (final stem in fixtureStems()) {
        final j = jsonDecode(utf8.decode(fixtureBytes(stem))) as Map<String, dynamic>;
        final layout = _engine(DafPage.fromJson({...j, 'track': kDafMaxTrack})).layout();
        expect(layout.stats['tracked'], greaterThan(0), reason: stem);
        for (final it in layout.items.where((i) => i.track > 0)) {
          expect(it.track, lessThanOrEqualTo(kDafMaxTrack));
          expect(_drawnWidth(it), closeTo(it.contentW, 0.05), reason: '$stem ${it.index}');
          expect(it.boxW * it.scaleX, closeTo(it.el.dataW! / 100 * 1000, 1e-6), reason: '$stem ${it.index}');
        }
      }
    }, skip: skip);
  });

  group('opt-in', () {
    testWidgets('a page without track, with 0 or below lays out and draws as before', (tester) async {
      await tester.runAsync(loadFonts);
      for (final stem in fixtureStems()) {
        final j = jsonDecode(utf8.decode(fixtureBytes(stem))) as Map<String, dynamic>;
        expect(j.containsKey('track'), isFalse);
        final before = _decided(DafPage.fromJson(j));
        expect(_decided(DafPage.fromJson({...j, 'track': 0.0})), before, reason: stem);
        expect(_decided(DafPage.fromJson({...j, 'track': -0.1})), before, reason: stem);
        expect(_engine(DafPage.fromJson(j)).layout().stats['tracked'], 0, reason: stem);
      }
    }, skip: skip);
  });
}
