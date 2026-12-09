import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/src/engine.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

const _fs = 2.0; // % of the page width
const _base = _fs / 100 * 1000;

const _runs = [
  ['שולחן ', <String>[]],
  [
    'הגה ',
    ['rashi'],
  ],
  [
    '(א) ',
    ['small', 'rashi'],
  ],
  [
    'ב',
    ['mk'],
  ],
  [
    'ערוך ',
    ['rashi', 'b'],
  ],
  [
    'ו',
    ['cap', 'rashi'],
  ],
];

DafPage _page(List<String> classes, {Object? rashiEm, double dw = 80}) => DafPage.fromJson({
  'v': 1,
  'tract': 'T',
  'page': 'P',
  'w': 1000,
  'h': 1500,
  'boldEm': 1.3,
  'leadEm': 1.82,
  'rashiEm': ?rashiEm,
  'els': [
    {'c': classes, 'r': 10.0, 't': 20.0, 'w': dw, 'dw': dw, 'fs': _fs, 'h': 2.0, 'runs': _runs},
  ],
});

Engine _engine(DafPage page) => Engine(page, 1000, const DafFonts());

List<double> _sizes(DafPage page) => [for (final p in _engine(page).pieces(page.elements.single, _base)) p.emSize];

/// Everything the layout decides for the single line.
List<Object> _decided(DafPage page) {
  final it = _engine(page).layout().items.single;
  return [
    it.boxW,
    it.contentW,
    it.wordSpacing,
    it.scaleX,
    it.baseline,
    for (final p in it.pieces) ...[p.role, p.weight, p.emSize, p.mark],
  ];
}

void main() {
  test('rashiEm defaults to 1 and must be finite', () {
    expect(_page(['line', 'g']).rashiEm, 1);
    expect(_page(['line', 'g'], rashiEm: 0.77).rashiEm, 0.77);
    expect(() => _page(['line', 'g'], rashiEm: double.nan), throwsA(isA<DafFormatException>()));
    expect(() => _page(['line', 'g'], rashiEm: 'x'), throwsA(isA<DafFormatException>()));
  });

  test('rashiEm scales the plain rashi runs of a square-script line only', () {
    expect(_sizes(_page(['line', 'g'])), [_base, _base, _base * 0.62, _base * 0.5, _base, _base * 1.45]);
    expect(_sizes(_page(['line', 'g'], rashiEm: 0.77)), [
      _base,
      _base * 0.77,
      _base * 0.62,
      _base * 0.5,
      _base * 0.77,
      _base * 1.45,
    ]);
  });

  test('rashiEm is clamped to kDafMinRashiEm..1', () {
    expect(_engine(_page(['line', 'g'], rashiEm: 0.2)).rashiScale, kDafMinRashiEm);
    expect(_engine(_page(['line', 'g'], rashiEm: -1.0)).rashiScale, kDafMinRashiEm);
    expect(_engine(_page(['line', 'g'], rashiEm: 1.4)).rashiScale, 1);
    expect(_sizes(_page(['line', 'g'], rashiEm: 1.4)), _sizes(_page(['line', 'g'])));
  });

  test('rashiEm leaves Rashi-script lines alone', () {
    expect(_sizes(_page(['line', 'r'], rashiEm: 0.77)), _sizes(_page(['line', 'r'])));
  });

  testWidgets('a page without rashiEm, or with 1, lays out as before', (tester) async {
    for (final classes in [
      ['line', 'g'],
      ['line', 'g', 'ragged'],
      ['line', 'r'],
    ]) {
      final before = _decided(_page(classes));
      expect(_decided(_page(classes, rashiEm: 1.0)), before);
    }
  });

  testWidgets('the smaller gloss is measured and drawn at the same size', (tester) async {
    final full = _page(['line', 'g'], dw: 10);
    final small = _page(['line', 'g'], rashiEm: 0.7, dw: 10);
    final e = _engine(small);
    final nat = e.natural(e.pieces(small.elements.single, _base));
    expect(nat, lessThan(_engine(full).natural(_engine(full).pieces(full.elements.single, _base))));

    // The painted paragraph is built from the item's pieces: its width at the decided spacing is the box.
    final it = e.layout().items.single;
    final para = buildLineParagraph(it.pieces, it.wordSpacing, width: double.infinity);
    expect(para.maxIntrinsicWidth, closeTo(it.contentW, 0.01));
    expect(para.maxIntrinsicWidth * it.scaleX, lessThanOrEqualTo(small.elements.single.dataW! / 100 * 1000 + 0.01));
    para.dispose();
  });
}
