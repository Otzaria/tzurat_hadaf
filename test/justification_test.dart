import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/src/engine.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

const _text = 'אמר רבי יוחנן משום רבי שמעון';
const _fs = 1.5; // % of the page width

const _on = kDafMaxLetterStretch;

DafPage _page(
  List<String> classes, {
  required double dw,
  String text = _text,
  List<List<Object>>? runs,
  String? align,
  double? df,
  double? stretch,
}) => DafPage.fromJson({
  'v': 1,
  'tract': 'T',
  'page': 'P',
  'w': 1000,
  'h': 1500,
  'boldEm': 1.3,
  'leadEm': 1.82,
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
      'ta': ?align,
      'df': ?df,
      'runs':
          runs ??
          [
            [text, <String>[]],
          ],
    },
  ],
});

/// The natural width (page px at 1000) of the single line of a page built with [classes].
double _natural(List<String> classes, {String text = _text, List<List<Object>>? runs}) {
  final page = _page(classes, dw: 50, text: text, runs: runs);
  final e = Engine(page, 1000, const DafFonts());
  return e.natural(e.pieces(page.elements.single, _fs / 100 * 1000));
}

/// A page whose single line has a target of [factor] times its natural width.
DafPage _fitted(
  List<String> classes,
  double factor, {
  String text = _text,
  List<List<Object>>? runs,
  String? align,
  double? df,
  double? stretch,
}) {
  final nat = _natural(classes, text: text, runs: runs);
  return _page(classes, dw: nat * factor / 1000 * 100, text: text, runs: runs, align: align, df: df, stretch: stretch);
}

PageLayout _layout(DafPage page) => Engine(page, 1000, const DafFonts()).layout();

Item _item(DafPage page) => _layout(page).items.single;

double _target(DafPage page) => page.elements.single.dataW! / 100 * 1000;

int _spaces(String s) => ' '.allMatches(s).length;

void main() {
  final skip = !fontsAvailable; // fonts not found: set TZURAT_FONTS

  group('stretch before word spacing', () {
    testWidgets('a short justified line stretches its letters up to the limit', (tester) async {
      await tester.runAsync(loadFonts);
      final nat = _natural(['line', 'g']);
      final page = _fitted(['line', 'g'], 1.3, stretch: _on);
      final it = _item(page);
      expect(it.scaleX, greaterThan(1));
      expect(it.scaleX, kDafMaxLetterStretch);
      // the drawn box still covers the target exactly
      expect(it.boxW * it.scaleX, closeTo(_target(page), 1e-6));
      expect(it.contentW, closeTo(it.boxW, 1e-9));
      // the word spaces get the rest
      expect(it.wordSpacing, closeTo((it.boxW - nat) / _spaces(_text), 1e-6));
      expect(it.wordSpacing, greaterThan(0));
    }, skip: skip);

    testWidgets('a line within the limit is filled by the stretch alone', (tester) async {
      await tester.runAsync(loadFonts);
      final page = _fitted(['line', 'g'], 1.02, stretch: _on);
      final layout = _layout(page);
      final it = layout.items.single;
      expect(it.scaleX, closeTo(1.02, 1e-9));
      expect(it.wordSpacing, 0);
      expect(layout.stats['stretched'], 1);
    }, skip: skip);

    testWidgets('the stretch is relative to the per-kind squeeze', (tester) async {
      await tester.runAsync(loadFonts);
      final page = _fitted(['line', 'r'], 1.3, df: 0.9, stretch: _on);
      final it = _item(page);
      expect(it.scaleX, closeTo(0.9 * kDafMaxLetterStretch, 1e-9));
      expect(it.boxW * it.scaleX, closeTo(_target(page), 1e-6));
    }, skip: skip);

    testWidgets('scaleX never exceeds max(df squeeze, stretch)', (tester) async {
      await tester.runAsync(loadFonts);
      // 1.02 * 1.05 would be 1.071
      expect(_item(_fitted(['line', 'r'], 1.3, df: 1.02, stretch: _on)).scaleX, closeTo(_on, 1e-9));
      // a df already above the stretch is not stretched further
      final layout = _layout(_fitted(['line', 'r'], 1.3, df: 1.08, stretch: _on));
      expect(layout.items.single.scaleX, closeTo(1.08, 1e-9));
      expect(layout.stats['stretched'], 0);
    }, skip: skip);

    testWidgets('the page stretch sets the limit, capped at kDafMaxLetterStretch', (tester) async {
      await tester.runAsync(loadFonts);
      expect(_item(_fitted(['line', 'g'], 1.3, stretch: 1.03)).scaleX, closeTo(1.03, 1e-9));
      expect(_item(_fitted(['line', 'g'], 1.3, stretch: 1.5)).scaleX, closeTo(_on, 1e-9));
      expect(_item(_fitted(['line', 'g'], 1.3, stretch: 0.8)).scaleX, 1);
    }, skip: skip);

    testWidgets('a negligible stretch is not applied', (tester) async {
      await tester.runAsync(loadFonts);
      final layout = _layout(_fitted(['line', 'g'], 1.0005, stretch: _on));
      expect(layout.items.single.scaleX, 1);
      expect(layout.stats['stretched'], 0);
    }, skip: skip);

    testWidgets('a justified margin line that is not loose stretches', (tester) async {
      await tester.runAsync(loadFonts);
      final layout = _layout(_fitted(['line', 'mg'], 1.1, stretch: _on));
      expect(layout.stats['mgLoose'], 0);
      expect(layout.stats['stretched'], 1);
      expect(layout.items.single.scaleX, closeTo(_on, 1e-9));
    }, skip: skip);

    testWidgets('a line that fits exactly is left alone', (tester) async {
      await tester.runAsync(loadFonts);
      final page = _fitted(['line', 'g'], 1, stretch: _on);
      final layout = _layout(page);
      expect(layout.items.single.scaleX, closeTo(1, 1e-9));
      expect(layout.stats['overflow'], 0);
    }, skip: skip);
  });

  group('opt-in', () {
    testWidgets('without a page stretch a short justified line only widens its spaces', (tester) async {
      await tester.runAsync(loadFonts);
      final nat = _natural(['line', 'g']);
      final page = _fitted(['line', 'g'], 1.3);
      expect(page.stretch, 1);
      final layout = _layout(page);
      final it = layout.items.single;
      expect(it.scaleX, 1);
      expect(it.boxW, closeTo(_target(page), 1e-9));
      expect(it.wordSpacing, closeTo((_target(page) - nat) / _spaces(_text), 1e-9));
      expect(layout.stats['stretched'], 0);
    }, skip: skip);

    testWidgets('without a page stretch every fixture lays out as with stretch 1', (tester) async {
      await tester.runAsync(loadFonts);
      for (final stem in fixtureStems()) {
        final j = jsonDecode(utf8.decode(fixtureBytes(stem))) as Map<String, dynamic>;
        expect(j.containsKey('stretch'), isFalse);
        final a = _layout(DafPage.fromJson(j));
        final b = _layout(DafPage.fromJson({...j, 'stretch': 1.0}));
        final c = _layout(DafPage.fromJson({...j, 'stretch': _on}));
        expect(a.stats['stretched'], 0, reason: stem);
        expect(c.stats['stretched'], greaterThan(0), reason: stem);
        String sig(Item it) => '${it.index} ${it.boxW} ${it.contentW} ${it.wordSpacing} ${it.scaleX} ${it.align}';
        expect(a.items.map(sig).toList(), b.items.map(sig).toList(), reason: stem);
      }
    }, skip: skip);

    test('the page stretch is parsed', () {
      expect(_page(['line', 'g'], dw: 10).stretch, 1);
      expect(_page(['line', 'g'], dw: 10, stretch: 1.04).stretch, 1.04);
      expect(
        () => DafPage.fromJson({
          'v': 1,
          'tract': 'T',
          'page': 'P',
          'w': 1000,
          'h': 1500,
          'boldEm': 1.3,
          'leadEm': 1.82,
          'stretch': 'x',
          'els': <Object>[],
        }),
        throwsA(isA<DafFormatException>()),
      );
    });
  });

  group('unjustified lines do not change', () {
    for (final (name, classes, align) in [
      ('ragged (last line of a paragraph)', ['line', 'g', 'ragged'], null),
      ('single', ['line', 'g', 'single'], null),
      ('centered', ['line', 'g', 'center'], null),
      ('explicit right', ['line', 'g'], 'right'),
      ('explicit left', ['line', 'g'], 'left'),
      ('drop word', ['line', 'g', 'dropword'], null),
    ]) {
      testWidgets(name, (tester) async {
        await tester.runAsync(loadFonts);
        final layout = _layout(_fitted(classes, 1.3, align: align, stretch: _on));
        final it = layout.items.single;
        expect(it.scaleX, 1);
        expect(it.wordSpacing, 0);
        expect(layout.stats['stretched'], 0);
      }, skip: skip);
    }

    testWidgets('a justified line without spaces', (tester) async {
      await tester.runAsync(loadFonts);
      final it = _item(_fitted(['line', 'g'], 1.3, text: 'בראשית', stretch: _on));
      expect(it.scaleX, 1);
      expect(it.wordSpacing, 0);
    }, skip: skip);

    testWidgets('a loose margin line', (tester) async {
      await tester.runAsync(loadFonts);
      final layout = _layout(_fitted(['line', 'mg'], 2, stretch: _on));
      expect(layout.stats['mgLoose'], 1);
      expect(layout.items.single.scaleX, 1);
      expect(layout.stats['stretched'], 0);
    }, skip: skip);

    testWidgets('a heading', (tester) async {
      await tester.runAsync(loadFonts);
      final page = DafPage.fromJson({
        'v': 1,
        'tract': 'T',
        'page': 'P',
        'w': 1000,
        'h': 1500,
        'boldEm': 1.3,
        'leadEm': 1.82,
        'stretch': _on,
        'els': [
          {
            'c': ['head'],
            'r': 10.0,
            't': 20.0,
            'w': 60.0,
            'fs': _fs,
            'h': 1.0,
            'runs': [
              [_text, <String>[]],
            ],
          },
        ],
      });
      final it = _item(page);
      expect(it.scaleX, 1);
      expect(it.wordSpacing, 0);
    }, skip: skip);
  });

  group('squeeze floor', () {
    testWidgets('a line squeezed below the floor still fits and is reported', (tester) async {
      await tester.runAsync(loadFonts);
      final page = _fitted(['line', 'g'], 0.85);
      final layout = DafLayout.decide(page);
      expect(layout.stats['overflow'], 1);
      expect(layout.stats['belowFloor'], 1);
      final s = layout.squeezedLines.single;
      expect(s.element, 0);
      expect(s.scaleX, closeTo(0.85, 1e-9));
      expect(s.squeeze, closeTo(0.85, 1e-9));
      // no overflow: the drawn box is the target
      final p = DafPreparedPage.fromLayout(layout);
      addTearDown(p.dispose);
      expect(p.elementRect(0)!.width, closeTo(_target(page), 1e-6));
    }, skip: skip);

    testWidgets('a line squeezed within the floor is not reported', (tester) async {
      await tester.runAsync(loadFonts);
      final layout = DafLayout.decide(_fitted(['line', 'g'], 0.95));
      expect(layout.stats['overflow'], 1);
      expect(layout.stats['belowFloor'], 0);
      expect(layout.squeezedLines, isEmpty);
    }, skip: skip);

    testWidgets('the floor is relative to the per-kind squeeze', (tester) async {
      await tester.runAsync(loadFonts);
      // the kind's usual squeeze is 0.9; 0.9 * 0.95 is a 5% squeeze of that
      final ok = DafLayout.decide(_fitted(['line', 'r', 'sq'], 0.9 * 0.95, df: 0.9));
      expect(ok.squeezedLines, isEmpty);
      final bad = DafLayout.decide(_fitted(['line', 'r', 'sq'], 0.9 * 0.85, df: 0.9));
      expect(bad.squeezedLines.single.squeeze, closeTo(0.85, 1e-9));
    }, skip: skip);

    testWidgets('an unjustified line that does not fit is reported too', (tester) async {
      await tester.runAsync(loadFonts);
      final layout = DafLayout.decide(_fitted(['line', 'g', 'ragged'], 0.8));
      expect(layout.squeezedLines.single.squeeze, closeTo(0.8, 1e-9));
    }, skip: skip);
  });

  testWidgets('hit tests and range boxes of a stretched line', (tester) async {
    await tester.runAsync(loadFonts);
    final page = _fitted(['line', 'g'], 1.3, stretch: _on);
    final p = DafPreparedPage.prepare(page);
    addTearDown(p.dispose);
    expect(p.layout.items.single.scaleX, kDafMaxLetterStretch);
    final r = p.elementRect(0)!;
    expect(r.width, closeTo(_target(page), 1e-6));
    expect(r.right, closeTo(1000 - 10 / 100 * 1000, 1e-6));

    final all = p.boxesForRange(0, 0, _text.length);
    expect(all, isNotEmpty);
    var left = double.infinity, right = -double.infinity;
    for (final b in all) {
      expect(b.left, greaterThanOrEqualTo(r.left - 0.5));
      expect(b.right, lessThanOrEqualTo(r.right + 0.5));
      if (b.left < left) left = b.left;
      if (b.right > right) right = b.right;
    }
    // justified: the text reaches both edges of the box
    expect(right, closeTo(r.right, 1));
    expect(left, closeTo(r.left, 1));

    // the centre of each letter's box hits that letter (RTL: the first letter is at the right)
    var prevCenter = double.infinity;
    for (var k = 0; k < _text.length; k++) {
      if (_text[k] == ' ') continue;
      final b = p.boxesForRange(0, k, k + 1).single;
      expect(b.center.dx, lessThan(prevCenter));
      prevCenter = b.center.dx;
      final h = p.hitTest(b.center);
      expect(h, isNotNull);
      expect(h!.offset, k, reason: 'letter $k');
      // the caret of the letter is on its box's right edge
      final c = p.caretRect(0, k)!;
      expect(c.left, closeTo(b.right, 0.5), reason: 'caret $k');
    }
  }, skip: skip);

  testWidgets('a stretched line with a Rashi run and a raised mark', (tester) async {
    await tester.runAsync(loadFonts);
    const runs = [
      ['אמר רבי ', <String>[]],
      [
        'יוחנן משום',
        ['rashi'],
      ],
      [
        'א',
        ['mk'],
      ],
      [' רבי שמעון', <String>[]],
    ];
    final page = _fitted(['line', 'g'], 1.3, runs: runs, stretch: _on);
    final p = DafPreparedPage.prepare(page);
    addTearDown(p.dispose);
    expect(p.layout.items.single.scaleX, closeTo(_on, 1e-9));
    final r = p.elementRect(0)!;
    expect(r.width, closeTo(_target(page), 1e-6));
    final text = page.elements.single.text;
    for (var k = 0; k < text.length; k++) {
      if (text[k] == ' ') continue;
      final bs = p.boxesForRange(0, k, k + 1);
      expect(bs, isNotEmpty, reason: 'char $k');
      final b = bs.first;
      expect(b.left, greaterThanOrEqualTo(r.left - 0.5), reason: 'char $k');
      expect(b.right, lessThanOrEqualTo(r.right + 0.5), reason: 'char $k');
      final h = p.hitTest(b.center)!;
      expect(h.offset, k, reason: 'char $k');
    }
    // the mark is the fourth run; its hit says so
    final markAt = 'אמר רבי יוחנן משום'.length;
    final h = p.hitTest(p.boxesForRange(0, markAt, markAt + 1).single.center)!;
    expect(h.isMark, isTrue);
    expect(h.run, 2);
  }, skip: skip);

  testWidgets('a stretched line paints inside its box', (tester) async {
    await tester.runAsync(loadFonts);
    final p = DafPreparedPage.prepare(_fitted(['line', 'g'], 1.3, stretch: _on));
    addTearDown(p.dispose);
    await tester.pumpWidget(
      Center(
        child: SizedBox(width: 400, child: DafPageView(page: p)),
      ),
    );
    expect(tester.takeException(), isNull);
  }, skip: skip);
}
