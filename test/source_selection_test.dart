import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

void main() {
  final data = DafPage.fromJson({
    'v': 1,
    'tract': 'test',
    'page': '2a',
    'w': 1000,
    'h': 1400,
    'boldEm': 1,
    'leadEm': 1,
    'srcs': [
      {'ref': 'גמרא, ב., א', 'title': 'גמרא', 'lineIndex': 10},
      {'ref': 'גמרא, ב., ב', 'title': 'גמרא', 'lineIndex': 11},
      {'ref': 'רש״י, ב., א', 'title': 'רש״י', 'lineIndex': 41},
    ],
    'els': [
      {
        'c': ['line', 'g'],
        'si': 'g',
        'so': 0,
        'runs': [
          [
            'אבג',
            [],
            [0, 3],
          ],
          [' הוספה ', []],
          [
            'דהו',
            ['b'],
            [1, 0],
          ],
        ],
      },
      {
        'c': ['line', 'r'],
        'si': 'r',
        'so': 0,
        'runs': [
          [
            'פירוש',
            [],
            [2, 4],
          ],
        ],
      },
    ],
  });
  test('source metadata preserves exact book and zero-based line', () {
    expect(data.sourceDetails[2].title, 'רש״י');
    expect(data.sourceDetails[2].lineIndex, 41);
    expect(data.elements[1].runs.single.source!.firstWord, 4);
  });
  test('click and partial selection return only intersecting source refs; unsourced words stay unsourced', () async {
    final c = DafSelectionController(length: 1, loader: (_) async => data);
    addTearDown(c.dispose);
    c.register(0, data);
    c.begin(0, 0, 1);
    expect((await c.selectedSources()).single.ref, 'גמרא, ב., א');
    c.begin(0, 0, 4);
    c.extend(0, 0, 6);
    expect(await c.selectedSources(), isEmpty);
    c.begin(0, 0, 1);
    c.extend(0, 0, 13);
    expect((await c.selectedSources()).map((s) => s.lineIndex), [10, 11]);
    c.begin(0, 1, 1);
    c.extend(0, 1, 4);
    final sources = await c.selectedSources();
    expect(sources.single.title, 'רש״י');
    expect(sources.single.lineIndex, 41);
  });
  test('ref-only metadata stays ambiguous rather than inventing a book', () {
    final p = DafPage.fromJson({
      'v': 1,
      'tract': 'test',
      'page': '2a',
      'w': 1000,
      'h': 1400,
      'boldEm': 1,
      'leadEm': 1,
      'srcs': [
        {'ref': 'ambiguous'},
      ],
      'els': [],
    });
    expect(p.sourceDetails.single.title, isNull);
    expect(p.sourceDetails.single.lineIndex, isNull);
  });
}
