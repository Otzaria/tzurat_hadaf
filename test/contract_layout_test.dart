import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/src/engine.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

const _plain = <String>[];

/// A page 1000 px wide and 1400 px high at the default layout width, so 1% is 10 px and 14 px.
DafPage _page(List<Map<String, dynamic>> els, [Map<String, dynamic> extra = const {}]) => DafPage.fromJson({
  'v': 1,
  'tract': 'T',
  'page': 'P',
  'w': 1000,
  'h': 1400,
  'boldEm': 1.3,
  'leadEm': 1.8,
  'srcs': [
    {'title': 'A', 'ref': 'A 1', 'lineIndex': 3},
    {'title': 'B', 'ref': 'B 2'},
  ],
  ...extra,
  'els': els,
});

Map<String, dynamic> _line(List<Object?> runs, [Map<String, dynamic> more = const {}]) => {
  'c': ['line', 'g'],
  'r': 10.0,
  't': 10.0,
  'w': 60.0,
  'h': 2.0,
  'dw': 60.0,
  'fs': 2.0,
  'runs': runs,
  ...more,
};

Map<String, dynamic> _head(List<Object?> runs, [Map<String, dynamic> more = const {}]) => {
  'c': ['head'],
  'r': 20.0,
  't': 10.0,
  'w': 40.0,
  'h': 6.0,
  'fs': 2.0,
  'runs': runs,
  ...more,
};

List<Object?> _mark(String text, {int? target, List<String> flags = const ['mk']}) => [text, flags, null, ?target];

DafPreparedPage _prepare(DafPage page, [DafStyle style = const DafStyle()]) {
  final p = DafPreparedPage.prepare(page, style: style);
  addTearDown(p.dispose);
  return p;
}

Rect _span(DafPreparedPage p, int start, int end, [int element = 0]) =>
    p.boxesForRange(element, start, end).reduce((a, b) => a.expandToInclude(b));

Item _item(DafPreparedPage p) => p.layout.items.single;

/// The bounds of the pixels of [p] darker than the paper, in page coordinates.
Future<Rect?> _inkBounds(WidgetTester tester, DafPreparedPage p, {bool recorded = false}) async {
  if (recorded) p.prepareDrawing();
  final bytes = await tester.runAsync(() async {
    final rec = ui.PictureRecorder();
    p.paintPage(Canvas(rec), Offset.zero & p.size);
    final picture = rec.endRecording();
    final image = await picture.toImage(p.size.width.round(), p.size.height.round());
    final data = (await image.toByteData())!.buffer.asUint8List();
    picture.dispose();
    image.dispose();
    return data;
  });
  final w = p.size.width.round();
  Rect? out;
  for (var i = 0; i < bytes!.length; i += 4) {
    if (bytes[i] > 150) continue;
    final pixel = Rect.fromLTWH((i ~/ 4 % w).toDouble(), (i ~/ 4 ~/ w).toDouble(), 1, 1);
    out = out?.expandToInclude(pixel) ?? pixel;
  }
  return out;
}

void main() {
  final skip = !fontsAvailable; // fonts not found: set TZURAT_FONTS

  void layoutTest(String name, Future<void> Function(WidgetTester tester) body) => testWidgets(name, (tester) async {
    await tester.runAsync(loadFonts);
    await body(tester);
  }, skip: skip);

  group('page faces', () {
    const host = DafFace('HostSquare', baseline: 0.8, sizeAdjust: 0.8, features: [FontFeature('liga', 0)]);
    const style = DafStyle(faces: {'Square': host, 'label': DafFace('Other', baseline: 0.7)});
    final line = _line([
      ['אב', _plain],
    ]);
    DafFonts fonts(Map<String, dynamic> face) => style.fontsFor(
      _page(
        [line],
        {
          'fonts': {'title': 'label'},
          'faces': {'label': face},
        },
      ),
    );

    test('a page face comes before a host face of that name, and replaces its size', () {
      final sized = fonts({'font': 'Square', 'size': 1.2});
      expect(sized.title, 'HostSquare');
      expect(sized.titleSizeAdjust, 1.2);
      expect(sized.titleBaseline, closeTo(0.5 + 0.3 * 1.2 / 0.8, 1e-12));
      expect(sized.titleFeatures, host.features);
      expect(sized.square, const DafFonts().square);
      final unsized = fonts({'font': 'Square'});
      expect(unsized.titleSizeAdjust, 0.8);
      expect(unsized.titleBaseline, 0.8);
      // without a page face the name is the host's
      final page = _page(
        [line],
        {
          'fonts': {'title': 'label'},
        },
      );
      expect(style.fontsFor(page).title, 'Other');
    });

    test('the baseline is the one the font file gives at that size', () {
      const metrics = DafFontMetrics(ascent: 0.95, descent: 0.31);
      final style = DafStyle(faces: {'F': DafFace.fromMetrics('Host', metrics, sizeAdjust: 0.862)});
      final page = _page(
        [line],
        {
          'fonts': {'square': 'f'},
          'faces': {
            'f': {'font': 'F', 'size': 1.31},
          },
        },
      );
      expect(style.fontsFor(page).squareBaseline, closeTo(metrics.baseline(sizeAdjust: 1.31), 1e-12));
    });

    test('features join the host features, the page winning, and reach the text style', () {
      final f = fonts({
        'font': 'Square',
        'features': {'ss01': 1, 'liga': 1},
      });
      expect(f.titleFeatures, [const FontFeature('ss01', 1), const FontFeature('liga', 1)]);
      Piece piece(DafFontRole role) => Piece('א', role, FontWeight.w400, 10, f);
      expect(piece(DafFontRole.title).style().fontFeatures, f.titleFeatures);
      expect(piece(DafFontRole.square).style().fontFeatures, isNull);
      expect(
        f,
        isNot(
          fonts({
            'font': 'Square',
            'features': {'ss01': 2, 'liga': 1},
          }),
        ),
      );
    });

    test('a missing font is reported by its own name and its face is not applied', () {
      final page = _page(
        [
          {
            ...line,
            'fonts': {'rashi': 'big'},
          },
        ],
        {
          'fonts': {'square': 'label', 'rashi': 'ok'},
          'faces': {
            'label': {'font': 'Absent', 'size': 2},
            'big': {'font': 'Gone', 'size': 2},
            'ok': {'font': 'Square', 'size': 1},
          },
        },
      );
      expect(style.missingFaces(page), {'Absent', 'Gone'});
      final f = style.fontsFor(page, page.elements.single);
      expect(f.square, const DafFonts().square);
      expect(f.squareSizeAdjust, const DafFonts().squareSizeAdjust);
      expect(f.rashi, 'HostSquare'); // the page's face for the role
      expect(f.rashiSizeAdjust, 1);
    });

    layoutTest('the size scales the measured and drawn text', (tester) async {
      const style = DafStyle(faces: {'V': DafFace('OTVilna', baseline: 0.8, sizeAdjust: 0.5)});
      double width(double? size) {
        final p = _prepare(
          _page(
            [
              _line([
                ['אבגד הוז', _plain],
              ]),
            ],
            {
              'fonts': {'square': 'f'},
              'faces': {
                'f': {'font': 'V', 'size': ?size},
              },
            },
          ),
          style,
        );
        final run = p.exportLayout().lines.single.runs.single;
        expect(run.fontSize, closeTo(20 * (size ?? 0.5), 1e-9));
        return run.clusters.where((c) => c.text != ' ').fold(0.0, (a, c) => a + c.rect.width);
      }

      expect(width(1), closeTo(width(null) * 2, 0.5));
    });

    layoutTest('features are measured, drawn and exported', (tester) async {
      const style = DafStyle(faces: {'V': DafFace('OTVilna', baseline: 0.8)});
      DafPreparedPage page(int value) => _prepare(
        _page(
          [
            _line(
              [
                [
                  String.fromCharCodes([for (var c = 0x5D0; c <= 0x5EA; c++) c]),
                  _plain,
                ],
              ],
              {'dw': null},
            ),
          ],
          {
            'fonts': {'square': 'f'},
            'faces': {
              'f': {
                'font': 'V',
                'features': {'ss01': value},
              },
            },
          },
        ),
        style,
      );
      final off = page(0), on = page(1);
      expect(on.exportLayout().lines.single.runs.single.fontFeatures, const [FontFeature('ss01')]);
      expect(_item(on).contentW, isNot(closeTo(_item(off).contentW, 1e-3)));
      expect(_span(on, 0, 27).width, closeTo(_item(on).contentW, 0.01));
    });
  });

  group('run flags', () {
    List<(DafFontRole, int, double)> styles(List<List<String>> flags, {String kind = 'g', List<String> more = _plain}) {
      final page = _page(
        [
          _line(
            [
              for (final f in flags) ['אב', f],
            ],
            {
              'c': ['line', kind, ...more],
            },
          ),
        ],
        {'rashiEm': 0.8},
      );
      final e = Engine(page, 1000, const DafFonts());
      return [for (final p in e.pieces(page.elements.single, 10)) (p.role, p.weight.value, p.emSize)];
    }

    test('square and title set the font at regular weight and keep the size', () {
      for (final kind in ['g', 'r', 'mg']) {
        expect(
          styles([
            ['square'],
            ['title'],
          ], kind: kind),
          [(DafFontRole.square, 400, 10.0), (DafFontRole.title, 400, 10.0)],
        );
      }
    });

    test('the innermost flag that sets the font wins', () {
      expect(
        styles([
          ['rashi', 'square'],
          ['title', 'rashi'],
          ['b', 'title'],
          ['title', 'mk'],
        ]),
        [
          (DafFontRole.square, 400, 10.0), // not a Rashi-script gloss any more
          (DafFontRole.rashi, 400, 8.0),
          (DafFontRole.title, 400, 10.0),
          (DafFontRole.title, 400, 5.0),
        ],
      );
      expect(
        styles([
          ['b', 'square'],
          ['square', 'b'],
        ], kind: 'r'),
        [(DafFontRole.square, 400, 13.0), (DafFontRole.square, 700, 13.0)],
      );
      expect(
        styles(
          [
            ['square', 'small'],
            ['small'],
          ],
          kind: 'mg',
          more: ['sq'],
        ),
        [(DafFontRole.square, 400, 7.6), (DafFontRole.rashi, 400, 7.6)],
      );
    });
  });

  group('marks', () {
    for (final (name, high, element) in [
      (
        'header',
        true,
        (List<Object?> runs) => _head(runs, {
          'c': ['header'],
        }),
      ),
      (
        'drop word at the start of its box',
        true,
        (List<Object?> runs) => _line(runs, {
          'c': ['line', 'g', 'dropword'],
          'jc': 'flex-start',
          'fs': 2.6,
        }),
      ),
      (
        'drop word',
        false,
        (List<Object?> runs) => _line(runs, {
          'c': ['line', 'g', 'dropword'],
        }),
      ),
    ]) {
      DafPreparedPage page(List<Object?> before, [DafStyle style = const DafStyle()]) => _prepare(
        _page([
          element([
            ...before,
            ['מאימתי', _plain],
          ]),
        ]),
        style,
      );
      const hang = ['mk', 'hang'];

      layoutTest('a hanging mark in a $name takes no width', (tester) async {
        final bare = page(const []);
        final hung = page([_mark('א', flags: hang, target: 1)]);
        final usual = page([_mark('א')]);
        expect(_item(hung).contentW, closeTo(_item(bare).contentW, 0.01));
        expect(_item(hung).baseSize, _item(bare).baseSize);
        expect(_item(usual).contentW, greaterThan(_item(bare).contentW + 3));
        final word = _span(bare, 0, 6), mark = _span(hung, 0, 1);
        expect(_span(hung, 1, 7), word);
        // drawn over the word's first letters, from its right edge
        expect(mark.right, closeTo(word.right, 0.05));
        expect(mark.width, greaterThan(3));
        final hit = hung.hitTest(Offset(mark.center.dx, mark.top + 2))!;
        expect((hit.isMark, hit.target?.ref), (true, 'B 2'));
        final run = hung.exportLayout().lines.single.runs.first;
        expect(run.clusters.single.rect.right, closeTo(mark.right, 0.05));
      });

      layoutTest('the height of a hanging mark in a $name', (tester) async {
        // the title font, a page's other font for it, and a mark with a font of its own
        const other = DafStyle(fonts: DafFonts(titleBaseline: 0.9, rashiBaseline: 0.7));
        for (final (style, flags, markBaseline) in [
          (const DafStyle(), hang, const DafFonts().titleBaseline),
          (other, hang, 0.9),
          (other, [...hang, 'rashi'], 0.7),
        ]) {
          final p = page([_mark('א', flags: flags)], style), usual = page([_mark('א')], style);
          final line = p.exportLayout().lines.single, run = line.runs.first;
          final size = _item(p).baseSize, em = run.emSize;
          expect(em, size / 2);
          final centered = (style.fonts.titleBaseline - 0.5) * size - (markBaseline - 0.5) * em;
          final rise = 0.85 * em + (high ? centered : 0);
          expect(run.rise, closeTo(rise, 0.01), reason: '$flags');
          expect(run.baseline, closeTo(line.baseline - rise, 0.01));
          // the boxes, the hit test and the caret are where the mark is drawn
          final mark = _span(p, 0, 1);
          expect(run.clusters.single.rect.center.dy, closeTo(mark.center.dy, 0.5));
          final caret = p.caretRect(0, 0)!;
          expect(caret.left, closeTo(mark.right, 0.05));
          expect(caret.center.dy, closeTo(mark.center.dy, 0.5));
          expect(p.hitTest(mark.topCenter + const Offset(0, 1))!.isMark, isTrue);
          // a usual mark does not move
          final low = usual.exportLayout().lines.single.runs.first;
          expect(low.rise, closeTo(0.85 * em, 0.5));
          if (high) expect(run.rise, greaterThan(low.rise + 1));
        }
      });

      layoutTest('a hanging mark in a $name is painted whole', (tester) async {
        final p = page([_mark('א', flags: hang)]), bare = page(const []);
        final full = (await _inkBounds(tester, p))!, word = (await _inkBounds(tester, bare))!;
        final mark = _span(p, 0, 1);
        if (high) {
          expect(full.top, lessThan(word.top - 2));
          expect(full.top, greaterThan(mark.top - 1));
        }
        // an area that only the top of the mark reaches still paints its element, recorded or not
        final tip = Rect.fromLTRB(mark.left, 0, mark.right, mark.top + 2);
        for (final recorded in [false, true]) {
          if (recorded) p.prepareDrawing();
          final rec = ui.PictureRecorder();
          p.paintContent(Canvas(rec), visible: tip);
          rec.endRecording().dispose();
          expect(p.lastPaintedCount, 1);
        }
        expect(await _inkBounds(tester, p, recorded: true), full);
      });
    }

    layoutTest('a hanging mark after the word starts at its end; two of them do not cover each other', (tester) async {
      final p = _prepare(
        _page([
          _head(
            [
              ['אמר', _plain],
              _mark('א', flags: ['mk', 'hang'], target: 0),
              _mark('ב', flags: ['mk', 'hang'], target: 1),
            ],
            {
              'c': ['header'],
            },
          ),
        ]),
      );
      final word = _span(p, 0, 3), first = _span(p, 3, 4), second = _span(p, 4, 5);
      expect(first.right, closeTo(word.left, 0.05));
      expect(second.right, closeTo(first.left, 0.05));
    });

    layoutTest('a usual mark after a hanging one stands beside it and keeps its own width', (tester) async {
      DafPreparedPage page(List<Object?> marks) => _prepare(
        _page([
          _head(
            [
              ...marks,
              ['מאימתי', _plain],
            ],
            {
              'c': ['header'],
            },
          ),
        ]),
      );
      const hang = ['mk', 'hang'];
      final p = page([_mark('א', flags: hang, target: 0), _mark('ב'), _mark('ג')]);
      final usual = page([_mark('ב'), _mark('ג')]);
      expect(_item(p).contentW, closeTo(_item(usual).contentW, 0.01));
      expect(_span(p, 3, 9), _span(usual, 2, 8));
      final marks = [for (var i = 0; i < 3; i++) _span(p, i, i + 1)];
      expect(marks[0].right, closeTo(_span(usual, 0, 1).right, 0.05));
      expect(marks[1].right, closeTo(marks[0].left, 0.05)); // joined to the mark before it, which has a target
      expect(marks[2].right, closeTo(marks[1].left - 0.08 * 10, 0.05));
      for (final (i, mark) in marks.indexed) {
        expect(p.hitTest(Offset(mark.center.dx, mark.top + 2))!.offset, i);
        expect(p.caretRect(0, i)!.left, closeTo(mark.right, 0.05));
        expect(p.exportLayout().lines.single.runs[i].clusters.single.rect.right, closeTo(mark.right, 0.05));
      }
      // text between the marks: the second one stays in its place
      final between = page([
        _mark('א', flags: hang),
        ['אמר', _plain],
        _mark('ב'),
      ]);
      expect(_span(between, 4, 5).right, closeTo(_span(between, 1, 4).left, 0.05));
    });

    layoutTest('hang has no effect elsewhere', (tester) async {
      final p = [
        for (final flags in [
          ['mk'],
          ['mk', 'hang'],
        ])
          _prepare(
            _page([
              _line([
                _mark('א', flags: flags),
                ['אמר רבי', _plain],
              ]),
            ]),
          ),
      ];
      expect(p[1].boxesForRange(0, 0, 8), p[0].boxesForRange(0, 0, 8));
    });

    layoutTest('two adjacent marks join when either has a target', (tester) async {
      DafPreparedPage page(List<Object?> marks) => _prepare(
        _page([
          _line(
            [
              ...marks,
              ['רבי', _plain],
            ],
            {
              'c': ['line', 'g', 'single'],
            },
          ),
        ]),
      );
      final gap = 0.08 * 0.5 * 20;
      final one = page([_mark('אב', target: 0)]);
      final apart = page([_mark('א'), _mark('ב')]);
      for (final (first, second) in [(0, 1), (0, null), (null, 1)]) {
        final joined = page([_mark('א', target: first), _mark('ב', target: second)]);
        final reason = '$first $second';
        expect(_item(apart).contentW - _item(joined).contentW, closeTo(gap, 0.01), reason: reason);
        // as wide as one run, up to the kerning of the pair
        expect(_item(joined).contentW, closeTo(_item(one).contentW, 0.3), reason: reason);
        expect(_span(joined, 1, 2).right, closeTo(_span(joined, 0, 1).left, 0.05), reason: reason);
        for (final (at, target) in [(0, first), (1, second)]) {
          final ref = target == null ? null : ['A 1', 'B 2'][target];
          expect(joined.hitTest(_span(joined, at, at + 1).center)!.target?.ref, ref, reason: reason);
        }
      }
      // without a target the gap stays
      expect(_span(apart, 1, 2).right, closeTo(_span(apart, 0, 1).left - gap, 0.05));
      // a target alone, before text, changes nothing
      expect(_item(page([_mark('א', target: 0)])).contentW, _item(page([_mark('א')])).contentW);
      // a mark after text does not join it
      final after = [
        for (final target in [null, 1])
          page([
            ['רב', _plain],
            _mark('א', target: target),
          ]),
      ];
      expect(_item(after[1]).contentW, _item(after[0]).contentW);
    });

    layoutTest('hanging marks join by the same rule', (tester) async {
      const hang = ['mk', 'hang'];
      for (final (first, second, gap) in [(null, null, 0.8), (0, null, 0.0), (null, 1, 0.0), (0, 1, 0.0)]) {
        final p = _prepare(
          _page([
            _head(
              [
                _mark('א', flags: hang, target: first),
                _mark('ב', flags: hang, target: second),
                ['מאימתי', _plain],
              ],
              {
                'c': ['header'],
              },
            ),
          ]),
        );
        expect(_span(p, 1, 2).right, closeTo(_span(p, 0, 1).left - gap, 0.05), reason: '$first $second');
      }
    });
  });

  group('natural', () {
    const long = 'אמר רבי יוחנן משום רבי שמעון בן יוחאי אין הקדוש ברוך הוא מקפח שכר כל בריה אפילו שכר שיחה נאה';

    layoutTest('a justified line fills the word spaces only', (tester) async {
      final p = _prepare(
        _page(
          [
            _line(
              [
                ['אמר רבי יוחנן', _plain],
              ],
              {'ta': 'justify', 'natural': true, 'df': 0.9, 'track': 0.2},
            ),
          ],
          {'stretch': 1.05, 'track': 0.05},
        ),
      );
      final it = _item(p);
      expect((it.scaleX, it.track, it.contentW), (1, 0, 600));
      expect(it.wordSpacing, greaterThan(100));
      expect(_span(p, 0, 13).left, closeTo(300, 0.1));
      expect(_span(p, 0, 13).right, closeTo(900, 0.1));
      expect(DafLayout.decide(p.page).overflowLines, isEmpty);
    });

    layoutTest('otherwise it is aligned, to the right by default, whatever its kind', (tester) async {
      for (final (ta, expected) in [(null, 900.0), ('right', 900.0), ('left', null), ('center', null)]) {
        for (final c in [
          ['line', 'g'],
          ['line', 'g', 'center'],
          ['line', 'mg'],
        ]) {
          final p = _prepare(
            _page([
              _line(
                [
                  ['אמר רבי', _plain],
                ],
                {'c': c, 'natural': true, 'ta': ta},
              ),
            ]),
          );
          final it = _item(p), box = _span(p, 0, 7);
          expect((it.scaleX, it.wordSpacing), (1, 0));
          if (expected != null) expect(box.right, closeTo(expected, 0.1), reason: '$ta $c');
          if (ta == 'left') expect(box.left, closeTo(300, 0.1));
          if (ta == 'center') expect(box.center.dx, closeTo(600, 0.1));
        }
      }
    });

    layoutTest('a line wider than its target keeps its width and is reported', (tester) async {
      for (final ta in ['justify', 'center', null]) {
        final page = _page([
          _line(
            [
              [long, _plain],
            ],
            {'ta': ta, 'fs': 2.4},
          ),
          _line(
            [
              [long, _plain],
            ],
            {'ta': ta, 'fs': 2.4, 'natural': true},
          ),
        ]);
        final layout = DafLayout.decide(page);
        final p = DafPreparedPage.fromLayout(layout);
        addTearDown(p.dispose);
        final o = layout.overflowLines.single;
        expect((o.element, o.target), (1, 600));
        expect(o.width, greaterThan(650));
        expect(p.layout.items[1].scaleX, 1);
        expect(_span(p, 0, long.length, 1).right, closeTo(900, 0.1));
        expect(_span(p, 0, long.length, 1).width, closeTo(o.width, 0.1));
      }
    });

    layoutTest('a heading and a header keep their size; a wide one is reported', (tester) async {
      for (final c in [
        ['head', 'fit'],
        ['header'],
      ]) {
        final wide = _page([
          _head(
            [
              [long, _plain],
            ],
            {'c': c, 'natural': true},
          ),
        ]);
        final layout = DafLayout.decide(wide);
        expect(layout.overflowLines.single.target, 400);
        final p = DafPreparedPage.fromLayout(layout);
        addTearDown(p.dispose);
        expect(_item(p).baseSize, 20);
        expect(_span(p, 0, long.length).right, closeTo(800, 0.1));
        final short = _prepare(
          _page([
            _head(
              [
                ['אמר', _plain],
              ],
              {'c': c, 'natural': true},
            ),
          ]),
        );
        expect(_span(short, 0, 3).right, closeTo(800, 0.1));
      }
    });
  });

  group('a justified natural heading', () {
    // three rows: two spaces, one word, one space
    const text = 'הדרן עלך מאימתי וסליקא מסכת ברכות';
    const justify = {'natural': true, 'ta': 'justify'};
    DafPage page(Map<String, dynamic> more) => _page([
      _head([
        ['הדרן עלך ', _plain],
        [
          'מאימתי וסליקא מסכת',
          ['b'],
        ],
        [' ברכות', _plain],
      ], more),
    ]);
    const rows = {
      'rows': [15, 22],
    };
    const spans = [(0, 15), (16, 22), (23, 33)];

    layoutTest('every row with a space fills the width, in the boxes, hits, carets and the export', (tester) async {
      final p = _prepare(page({...justify, ...rows, 'si': 'head'}));
      final free = _prepare(page({...rows, 'natural': true, 'si': 'head'}));
      expect(DafLayout.decide(p.page).overflowLines, isEmpty);
      for (final (i, (start, end)) in spans.indexed) {
        final row = _span(p, start, end), usual = _span(free, start, end);
        expect(row.right, closeTo(800, 0.1));
        expect(row.left, closeTo(i == 1 ? usual.left : 400, 0.1), reason: 'row $i');
      }
      final lines = p.exportLayout().lines;
      final added = [for (final (start, end) in spans) 400 - _span(free, start, end).width];
      final expected = {4: added[0] / 2, 8: added[0] / 2, 27: added[2]};
      expect([for (final l in lines) l.wordSpacing], [closeTo(expected[4]!, 0.1), 0, closeTo(expected[27]!, 0.1)]);
      expect([for (final l in lines) l.gaps], everyElement(isEmpty));
      for (var i = 0; i < text.length; i++) {
        final box = _span(p, i, i + 1), usual = _span(free, i, i + 1);
        expect(box.width - usual.width, closeTo(expected[i] ?? 0, 0.3), reason: 'offset $i');
        expect(p.caretRect(0, i)!.left, closeTo(box.right, 0.1), reason: 'caret $i');
        final line = lines.firstWhere((l) => l.runs.any((r) => i >= r.start && i < r.end));
        final cluster = line.runs.expand((r) => r.clusters).singleWhere((c) => c.start == i);
        expect(cluster.rect, box);
        expect(cluster.spacing, i == 15 || i == 22 ? 0 : (expected.containsKey(i) ? line.wordSpacing : 0));
        if (i == 15 || i == 22) continue; // the spaces the rows break at have no width
        final hit = p.hitTest(box.center)!;
        expect((hit.offset, hit.isOverText), (i, true));
      }
    });

    layoutTest('one row and one word; without natural or a width nothing is filled', (tester) async {
      expect(_span(_prepare(page(justify)), 0, text.length).width, closeTo(400, 0.1));
      DafPage word(Map<String, dynamic> more) => _page([
        _head([
          ['הדרן', _plain],
        ], more),
      ]);
      final one = _span(_prepare(word(justify)), 0, 4);
      expect(one.right, closeTo(800, 0.1));
      expect(one.width, lessThan(60));
      for (final more in [
        {'ta': 'justify'},
        {...justify, 'w': null},
      ]) {
        final p = _prepare(page(more));
        expect((_item(p).rows.single.wordSpacing, _item(p).rows.single.gaps), (0, null));
        expect(_span(p, 0, text.length).width, lessThan(350));
      }
    });

    layoutTest('only the gaps widen, and a row without one is not filled', (tester) async {
      final free = _prepare(page({...rows, 'natural': true}));
      final p = _prepare(
        page({
          ...justify,
          ...rows,
          'gaps': [8, 22],
        }),
      );
      expect(_span(p, 0, 15).left, closeTo(400, 0.1));
      expect(_span(p, 4, 5).width, closeTo(_span(free, 4, 5).width, 0.3));
      expect(_span(p, 23, 33).left, closeTo(_span(free, 23, 33).left, 0.1));
      final lines = p.exportLayout().lines;
      expect(
        [for (final l in lines) l.gaps],
        [
          [8],
          isEmpty,
          isEmpty,
        ],
      );
      expect(lines[0].wordSpacing, closeTo(400 - _span(free, 0, 15).width, 0.1));
      expect([lines[1].wordSpacing, lines[2].wordSpacing], [0, 0]);
      expect([for (final r in lines[0].runs) r.wordSpacing], [lines[0].wordSpacing, 0]);
    });

    layoutTest('a header fills the width inside its border', (tester) async {
      final header = {
        ...justify,
        'c': ['header'],
        'bw': 3.0,
      };
      final row = _span(_prepare(page(header)), 0, text.length);
      expect(row.left, closeTo(430, 0.1));
      expect(row.right, closeTo(770, 0.1));
      expect(_span(_prepare(page({...header, 'ta': 'right'})), 0, text.length).right, closeTo(770, 0.1));
      expect(_span(_prepare(page({...header, 'ta': 'left'})), 0, text.length).left, closeTo(430, 0.1));
      // too wide: reported, and not filled
      final narrow = page({...header, 'w': 20.0});
      final overflow = DafLayout.decide(narrow).overflowLines.single;
      expect(overflow.target, closeTo(140, 1e-9));
      final p = _prepare(narrow);
      expect(_span(p, 0, text.length).right, closeTo(770, 0.1));
      expect(_span(p, 0, text.length).width, closeTo(overflow.width, 0.1));
      expect(p.layout.items.single.frame!.width, closeTo(200, 1e-9));
    });

    layoutTest('a row too wide is reported; the other rows still fill', (tester) async {
      final free = _prepare(page({...rows, 'natural': true}));
      final width = _span(free, 23, 33).width + 10;
      final narrow = page({...justify, ...rows, 'w': width / 10});
      final overflow = DafLayout.decide(narrow).overflowLines.single;
      final p = _prepare(narrow);
      expect(overflow.target, closeTo(width, 1e-9));
      expect(overflow.width, closeTo(_span(p, 0, 15).width, 0.1));
      expect(_span(p, 0, 15).right, closeTo(800, 0.1));
      expect(_span(p, 0, 15).width, closeTo(_span(free, 0, 15).width, 0.1));
      expect(_span(p, 23, 33).right, closeTo(800, 0.1));
      expect(_span(p, 23, 33).width, closeTo(width, 0.1));
    });

    layoutTest('it is painted as laid out, directly and from a recording', (tester) async {
      for (final recorded in [false, true]) {
        final ink = (await _inkBounds(tester, _prepare(page({...justify, ...rows})), recorded: recorded))!;
        expect(ink.left, closeTo(400, 4));
        expect(ink.right, closeTo(800, 4));
      }
    });
  });

  group('gaps', () {
    const text = 'אמר רבי יוחנן אמר רבי';
    DafPage page(List<int> gaps) => _page([
      _line(
        [
          ['אמר רבי ', _plain],
          ['יוחנן אמר רבי', _plain],
        ],
        {'ta': 'justify', 'natural': true, 'gaps': gaps},
      ),
    ]);

    layoutTest('only those spaces widen, in the boxes, hits, carets and the export', (tester) async {
      final p = _prepare(page([7]));
      final natural = _prepare(
        _page([
          _line(
            [
              [text, _plain],
            ],
            {'natural': true},
          ),
        ]),
      );
      final extra = 600 - _item(natural).contentW;
      for (var i = 0; i < text.length; i++) {
        expect(
          _span(p, i, i + 1).width - _span(natural, i, i + 1).width,
          closeTo(i == 7 ? extra : 0, 0.3),
          reason: 'offset $i',
        );
      }
      expect(_span(p, 0, text.length).left, closeTo(300, 0.1));
      final gap = _span(p, 7, 8);
      expect(p.hitTest(gap.center)!.offset, 7);
      expect(p.caretRect(0, 7)!.left, closeTo(gap.right, 0.1));
      expect(p.caretRect(0, 8)!.left, closeTo(gap.left, 0.1));
      final line = p.exportLayout().lines.single;
      expect(line.gaps, [7]);
      expect(line.wordSpacing, closeTo(extra, 0.1));
      expect(line.runs.map((r) => r.wordSpacing), [line.wordSpacing, 0]);
      expect(
        {
          for (final r in line.runs)
            for (final c in r.clusters)
              if (c.spacing != 0) c.start: c.spacing,
        },
        {7: line.wordSpacing},
      );
    });

    layoutTest('offsets left over from a replaced text are ignored', (tester) async {
      DafPreparedPage replaced(List<int> gaps) {
        final source = page(const [3]);
        return _prepare(
          source.copyWith(
            elements: [
              source.elements.single.copyWith(runs: [const DafRun('אב גד הו', _plain)], gaps: gaps),
            ],
          ),
        );
      }

      expect(_item(replaced([0, 5, 90])).rows.single.gaps, {5});
      final all = replaced([0, 3, 90]);
      expect(_item(all).rows.single.gaps, isNull);
      expect(_span(all, 2, 3).width, closeTo(_span(all, 5, 6).width, 0.1));
      expect(_span(all, 0, 8).left, closeTo(300, 0.1));
    });
  });

  group('rows', () {
    // two rows, the break inside the second run
    const text = 'הדרן עלך מאימתי קורין';
    DafPage page([Map<String, dynamic> more = const {}]) => _page([
      _head(
        [
          ['הדרן ', _plain],
          [
            'עלך מאימתי קורין',
            ['b'],
            [0, 4],
          ],
        ],
        {
          'rows': [8],
          'si': 'head',
          ...more,
        },
      ),
    ]);

    layoutTest('each row is centered, a pitch below the one before', (tester) async {
      final p = _prepare(page());
      final one = _prepare(page({'rows': null}));
      final it = _item(p);
      expect(it.rows.map((r) => r.baseline - _item(one).baseline), [0, closeTo(1.15 * 20, 1e-9)]);
      final first = _span(p, 0, 8), second = _span(p, 9, text.length);
      expect(first.center.dx, closeTo(600, 0.1));
      expect(second.center.dx, closeTo(600, 0.1));
      expect(second.top - first.top, closeTo(23, 0.1));
      expect(second.width, greaterThan(first.width));
      expect(_item(_prepare(page({'pitch': 2}))).rows[1].baseline - it.baseline, closeTo(40, 1e-9));
      final left = _prepare(page({'ta': 'left'}));
      expect(_span(left, 0, 8).left, closeTo(400, 0.1));
      expect(_span(left, 9, text.length).left, closeTo(400, 0.1));
    });

    layoutTest('it stays one element with the text offsets', (tester) async {
      final p = _prepare(page());
      expect(p.drawnElements, [0]);
      expect(p.semanticsText, text);
      expect(p.elementRect(0), const Rect.fromLTWH(400, 140, 400, 84));
      for (var i = 0; i < text.length; i++) {
        final box = _span(p, i, i + 1), caret = p.caretRect(0, i)!;
        expect(caret.left, closeTo(box.right, 0.1), reason: 'caret $i');
        if (i == 8) {
          expect(box.width, lessThan(0.01));
          expect(box.right, closeTo(_span(p, 0, 8).left, 0.1));
          continue;
        }
        final hit = p.hitTest(box.center)!;
        expect((hit.offset, hit.isOverText), (i, true));
        expect((hit.run, hit.runOffset), i < 5 ? (0, i) : (1, i - 5));
        expect(hit.sourceWord, i < 5 ? null : 4 + (i >= 9 ? 1 : 0) + (i >= 16 ? 1 : 0));
      }
      expect(p.caretRect(0, text.length)!.top, closeTo(_span(p, 9, 10).top, 0.1));
      // beside a row, its own end
      expect(p.hitTest(Offset(405, _span(p, 0, 8).center.dy))!.offset, inInclusiveRange(7, 8));
      expect(p.hitTest(Offset(405, _span(p, 9, 12).center.dy))!.offset, text.length - 1);
      // an underline goes under each row
      final bars = p.decorationRects(
        const DafDecoration(
          range: DafTextRange(0, 0, text.length),
          color: Color(0xFF000000),
          style: DafDecorationStyle.underline,
        ),
      );
      expect(bars, hasLength(2));
      expect(bars[1].top - bars[0].top, closeTo(23, 0.1));
    });

    layoutTest('the export has a line per row with the whole text', (tester) async {
      final p = _prepare(page());
      final lines = p.exportLayout().lines;
      expect([for (final l in lines) (l.element, l.row)], [(0, 0), (0, 1)]);
      expect([for (final l in lines) l.baseline], [for (final r in _item(p).rows) r.baseline]);
      expect(
        [
          for (final l in lines)
            for (final r in l.runs) (r.run, r.start, r.end),
        ],
        [(0, 0, 5), (1, 5, 9), (1, 9, text.length)],
      );
      expect(
        [
          for (final l in lines)
            for (final r in l.runs) r.text,
        ].join(),
        text,
      );
      for (final l in lines) {
        for (final r in l.runs) {
          for (final b in [...r.clusters, ...r.words]) {
            expect(b.text, text.substring(b.start, b.end));
          }
        }
      }
      expect(lines.first.runs.last.words.map((w) => w.text), ['עלך']);
    });

    layoutTest('fit shrinks by the widest row', (tester) async {
      Map<String, dynamic> fit(double w, List<int>? rows) => {
        'c': ['head', 'fit'],
        'w': w,
        'rows': rows,
      };
      final wide = _prepare(page()).layout.items.single.contentW;
      final roomy = _prepare(page(fit(wide / 10 + 1, [8])));
      expect(_item(roomy).baseSize, 20);
      expect(_item(_prepare(page(fit(wide / 10 + 1, null)))).baseSize, lessThan(20));
      final tight = _item(_prepare(page(fit(wide / 12, [8]))));
      expect(tight.baseSize, lessThan(20));
      expect(tight.contentW, lessThanOrEqualTo(wide / 1.2 + 1));
      expect(tight.rows[1].baseline - tight.rows[0].baseline, closeTo(1.15 * tight.baseSize, 1e-9));
    });

    layoutTest('a natural heading is right aligned and reports its widest row', (tester) async {
      final narrow = page({'natural': true, 'w': 5.0});
      final layout = DafLayout.decide(narrow);
      final p = DafPreparedPage.fromLayout(layout);
      addTearDown(p.dispose);
      expect(layout.overflowLines.single.width, _item(p).rows[1].contentW);
      expect(_span(p, 0, 8).right, closeTo(800, 0.1));
      expect(_span(p, 9, text.length).right, closeTo(800, 0.1));
    });

    layoutTest('offsets that are no longer inner spaces are ignored', (tester) async {
      final source = page();
      DafPreparedPage replaced(List<int> rows) => _prepare(
        source.copyWith(
          elements: [
            source.elements.single.copyWith(runs: [const DafRun(' אב גד ', _plain)], rows: rows),
          ],
        ),
      );
      expect(_item(replaced([0, 2, 6, 40])).rows, hasLength(1));
      expect(_item(replaced([0, 3])).rows, hasLength(2));
    });

    layoutTest('both rows are painted, directly and from a recording', (tester) async {
      for (final recorded in [false, true]) {
        final ink = (await _inkBounds(tester, _prepare(page()), recorded: recorded))!;
        final it = _item(_prepare(page()));
        expect(ink.top, lessThan(it.rows[0].baseline - 8));
        expect(ink.bottom, greaterThan(it.rows[1].baseline - 3));
        expect(ink.center.dx, closeTo(600, 4));
      }
    });
  });

  group('rule', () {
    final rule = {
      'c': ['rule'],
      'r': 10.0,
      't': 50.0,
      'w': 30.0,
      'h': 0.5,
      'runs': <Object>[],
    };

    testWidgets('it is filled with ink, exported, and neither hit nor read', (tester) async {
      final p = _prepare(_page([rule]));
      const rect = Rect.fromLTWH(600, 700, 300, 7);
      expect(await _inkBounds(tester, p), rect);
      final exported = p.exportLayout().rules.single;
      expect(exported.element, 0);
      expect(exported.rect.topLeft.dx, closeTo(600, 1e-6));
      expect(exported.rect.width, closeTo(300, 1e-6));
      expect(p.hitTest(rect.center), isNull);
      expect(p.semanticsText, '');
      expect(p.drawnElements, isEmpty);
      final left = {...rule, 'l': 20.0}..remove('r');
      expect(_prepare(_page([left])).exportLayout().rules.single.rect.left, closeTo(200, 1e-6));
    });

    test('a rule outside the visible area is not drawn', () {
      final p = _prepare(_page([rule]));
      void content(Canvas canvas, Rect visible) => p.paintContent(canvas, visible: visible);
      expect((Canvas c) => content(c, const Rect.fromLTWH(0, 0, 1000, 600)), paintsNothing);
      expect((Canvas c) => content(c, const Rect.fromLTWH(0, 600, 1000, 200)), paints..rect(color: p.style.ink));
    });
  });

  layoutTest('a hit gives the source words and the target', (tester) async {
    final p = _prepare(
      _page([
        _line([
          [
            'אמר רבי ',
            _plain,
            [0, 4],
          ],
          [
            'שנים שלשה ',
            _plain,
            [0, 6, 3, 2],
            1,
          ],
          [
            'נוסף ',
            _plain,
            [0, 9, 0, 1],
          ],
          ['קישור ', _plain, null, 1],
          [
            'חסר',
            _plain,
            [7, 0],
            9,
          ],
        ]),
      ]),
    );
    (int?, int?, String?) at(int offset) {
      final h = p.hitTest(_span(p, offset, offset + 1).center)!;
      expect(h.offset, offset);
      return (h.sourceWord, h.sourceWordEnd, h.target?.ref);
    }

    expect(at(0), (4, 5, null));
    expect(at(5), (5, 6, null));
    expect(at(9), (6, 9, 'B 2'));
    expect(at(14), (6, 9, 'B 2'));
    expect(at(19), (9, 9, null));
    expect(at(24), (null, null, 'B 2'));
    expect(at(30), (null, null, null));
  });

  layoutTest('a source built with printed words but no source words matches word by word', (tester) async {
    const source = DafRunSource(0, 4, textWords: 2);
    expect(source.differs, isFalse);
    expect(source.toJson(), [0, 4]);
    final base = _page([
      _line([
        ['אמר רבי', _plain],
      ]),
    ]);
    final page = base.copyWith(
      elements: [
        base.elements.single.copyWith(runs: [const DafRun('אמר רבי', _plain, source)]),
      ],
    );
    final p = _prepare(page);
    final hit = p.hitTest(_span(p, 5, 6).center)!;
    expect((hit.sourceWord, hit.sourceWordEnd), (5, 6));
    final index = DafTextIndex(page);
    expect(index.rangesForSource(sourceIndex: 0, wordStart: 5, wordEnd: 6), [const DafTextRange(0, 4, 7)]);
    final covered = index.sourcesForRange(const DafTextRange(0, 4, 7)).single;
    expect((covered.wordStart, covered.wordEnd), (5, 6));
  });
}
