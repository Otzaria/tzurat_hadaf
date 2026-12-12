import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/src/engine.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

const _text = 'שָׁלוֹם רש"י תלמוד־תורה סוף';

Map<String, dynamic> _json({Object? local, double pageTrack = 0, List<String>? classes, String? align}) => {
  'v': 1,
  'tract': 'T',
  'page': 'P',
  'w': 1000,
  'h': 1500,
  'boldEm': 1.3,
  'leadEm': 1.82,
  'track': pageTrack,
  'stretch': 1.0,
  'els': [
    <String, dynamic>{
      'c': classes ?? ['line', 'g'],
      'r': 10.0,
      't': 20.0,
      'w': 80.0,
      'dw': 80.0,
      'fs': 1.5,
      'h': 1.0,
      'track': ?local,
      'ta': ?align,
      'runs': [
        [_text, <String>[]],
      ],
    },
  ],
};

DafPage _page(Map<String, dynamic> j) => DafPage.fromJson(jsonDecode(jsonEncode(j)) as Map<String, dynamic>);
Item _item(DafPage page) => Engine(page, 1000, const DafFonts()).layout().items.single;
List<Object> _geometry(Item i) => [i.boxW, i.contentW, i.wordSpacing, i.scaleX, i.track, i.align, i.top, i.height];

void main() {
  test('element tracking rejects nonnumeric and nonfinite values', () {
    for (final value in ['0.24', true, <Object>[], <String, Object>{}, double.nan, double.infinity, -double.infinity]) {
      expect(() => DafPage.fromJson(_json(local: value)), throwsA(isA<DafFormatException>()), reason: '$value');
    }
  });

  testWidgets('a serialized local budget overrides the unchanged page cap', (tester) async {
    await tester.runAsync(loadFonts);
    expect(_item(_page(_json(local: 0.24))).track, 0.24);
    expect(_item(_page(_json(local: 0.24, pageTrack: 0.04))).track, 0.24);
    expect(_item(_page(_json(pageTrack: 0.5))).track, kDafMaxTrack);
    expect(_item(_page(_json(local: 0, pageTrack: 0.08))).track, 0);
    expect(_item(_page(_json(local: -1, pageTrack: 0.08))).track, 0);
    expect(_item(_page(_json(local: 0.5))).track, 0.5);
    expect(_geometry(_item(_page(_json(local: 2)))), _geometry(_item(_page(_json(local: 0.5)))));
    expect(_item(_page(_json(local: 0.24))).scaleX, 1);
    expect(_item(_page(_json(local: 0.24))).wordSpacing, greaterThan(0));
  }, skip: !fontsAvailable);

  testWidgets('absent and null preserve legacy items; local zero preserves untracked geometry', (tester) async {
    await tester.runAsync(loadFonts);
    for (final budget in [0.0, 0.04, 0.5]) {
      final absent = _json(pageTrack: budget);
      final nullValue = _json(pageTrack: budget);
      (nullValue['els'] as List).single['track'] = null;
      expect(_geometry(_item(_page(absent))), _geometry(_item(_page(nullValue))));
    }
    expect(_geometry(_item(_page(_json(local: 0, pageTrack: 0.08)))), _geometry(_item(_page(_json()))));
  }, skip: !fontsAvailable);

  testWidgets('local tracking keeps existing nonjustified and heading paths', (tester) async {
    await tester.runAsync(loadFonts);
    for (final classes in [
      ['line', 'g', 'center'],
      ['line', 'g', 'ragged'],
      ['line', 'g', 'single'],
      ['head'],
      ['header'],
    ]) {
      expect(
        _geometry(_item(_page(_json(local: 0.24, classes: classes)))),
        _geometry(_item(_page(_json(classes: classes)))),
        reason: '$classes',
      );
    }
    final explicit = _item(_page(_json(local: 0.24, classes: ['line', 'g', 'ragged'], align: 'justify')));
    expect(explicit.track, 0.24);
  }, skip: !fontsAvailable);

  testWidgets('marked RTL text keeps graphemes, paragraph offsets and selection copy', (tester) async {
    await tester.runAsync(loadFonts);
    final page = _page(_json(local: 0.24));
    final item = _item(page);
    expect(item.track, 0.24);
    expect(item.el.text, _text);
    expect(trackSegments(item.pieces).expand((s) => s.map((t) => t.$1)).join(), _text);
    expect(DafTextIndex.boundary(_text, 1), 0);
    final paragraph = buildLineParagraph(item.pieces, item.wordSpacing, width: item.contentW + 2, track: item.track);
    expect(paragraph.getBoxesForRange(0, _text.length), isNotEmpty);
    paragraph.dispose();
    final selection = DafSelectionController(length: 1, loader: (_) async => page);
    addTearDown(selection.dispose);
    selection.register(0, page);
    selection.begin(0, 0, 0);
    selection.extend(0, 0, _text.length);
    expect(await selection.selectedText(), _text);
  }, skip: !fontsAvailable);
}
