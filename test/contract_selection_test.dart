import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

/// A page of main-text lines (one list of runs each), then [more] elements.
DafPage _page(List<List<Object?>> lines, {List<Map<String, Object?>> more = const []}) => DafPage.fromJson({
  'v': 1,
  'tract': 'test',
  'page': '2a',
  'w': 1000,
  'h': 1400,
  'boldEm': 1,
  'leadEm': 1,
  'srcs': [
    {'ref': 'a', 'title': 'A', 'lineIndex': 10},
    {'ref': 'b', 'title': 'A', 'lineIndex': 11},
    {'ref': 'note', 'title': 'N', 'lineIndex': 3},
    {'ref': 'verse', 'title': 'V'},
  ],
  'els': [
    for (final (i, runs) in lines.indexed)
      {
        'c': ['line', 'g'],
        'si': 'g',
        'so': i,
        'runs': runs,
      },
    ...more,
  ],
});

List<Object?> _run(String text, [List<int>? anchor, int? target]) => [text, <String>[], anchor, ?target];

List<(int, int, int)> _words(DafTextIndex index, int element, int start, int end) => [
  for (final r in index.sourcesForRange(DafTextRange(element, start, end))) (r.sourceIndex, r.wordStart, r.wordEnd),
];

List<(int, int, int)> _ranges(DafTextIndex index, {int? from, int? to, int source = 0}) => [
  for (final r in index.rangesForSource(sourceIndex: source, wordStart: from, wordEnd: to)) (r.element, r.start, r.end),
];

DafSelectionController _controller(DafPage page) {
  final c = DafSelectionController(length: 1, loader: (_) async => page)..register(0, page);
  addTearDown(c.dispose);
  return c;
}

void main() {
  group('an abbreviation that replaces two words', () {
    // words 0 1 | 2-3 as one printed word | 4 5
    final page = _page([
      [
        _run('aa bb ', [0, 0, 2]),
        _run('c"d', [0, 2, 2, 1]),
        _run(' ee ff', [0, 4, 2]),
      ],
    ]);
    final index = DafTextIndex(page);

    test('any touch of it, or a caret on it, covers its whole source range', () {
      for (final (a, b) in const [(6, 7), (7, 8), (8, 9), (6, 9), (5, 7), (8, 10), (7, 7), (6, 6)]) {
        expect(_words(index, 0, a, b), [(0, 2, 4)], reason: '$a-$b');
      }
      expect(_words(index, 0, 0, 5), [(0, 0, 2)]);
      expect(_words(index, 0, 4, 7), [(0, 1, 4)]);
      expect(_words(index, 0, 8, 12), [(0, 2, 5)]);
      expect(_words(index, 0, 0, 15), [(0, 0, 6)]);
    });
    test('it matches as a whole when any of its source words is asked for', () {
      const whole = [(0, 6, 9)];
      expect(_ranges(index, from: 2, to: 3), whole);
      expect(_ranges(index, from: 3, to: 4), whole);
      expect(_ranges(index, from: 2, to: 4), whole);
      expect(_ranges(index, from: 1, to: 2), [(0, 3, 5)]);
      expect(_ranges(index, from: 4, to: 5), [(0, 10, 12)]);
      expect(_ranges(index, from: 3, to: 3), isEmpty);
      expect(_ranges(index, from: 3, to: 5), [(0, 6, 12)], reason: 'joined across the space');
      expect(_ranges(index, from: 3), [(0, 6, 15)]);
      expect(_ranges(index, to: 3), [(0, 0, 9)]);
      expect(_ranges(index), [(0, 0, 15)]);
    });
    test('a selection that starts inside it has its source; the copied text is the print', () async {
      final two = _page([
        [
          _run('aa ', [1, 7, 1]),
          _run('c"d', [0, 2, 2, 1]),
          _run(' ee', [0, 4, 1]),
        ],
      ]);
      final c = _controller(two);
      c.begin(0, 0, 4);
      expect((await c.selectedSources()).map((s) => s.ref), ['a']);
      c.extend(0, 0, 9);
      expect(await c.selectedText(), '"d ee');
      expect((await c.selectedSources()).map((s) => s.ref), ['a']);
      expect(_words(DafTextIndex(two), 0, 4, 9), [(0, 2, 5)]);
      c.selectLineAt(0, 0);
      expect(c.selectedTextNow(), 'aa c"d ee');
      expect(c.selectedSourcesNow()!.map((s) => s.ref), ['b', 'a'], reason: 'the order of appearance');
    });
  });

  test('equal word counts in a four-number anchor are still not matched word by word', () {
    final index = DafTextIndex(
      _page([
        [
          _run(' xx yy ', [0, 5, 2, 2]),
        ],
      ]),
    );
    expect(_words(index, 0, 1, 2), [(0, 5, 7)]);
    expect(_words(index, 0, 0, 1), isEmpty, reason: 'white space touches nothing');
    expect(_ranges(index, from: 6, to: 7), [(0, 1, 6)]);
  });

  test('a replaced phrase broken over two lines: both runs carry and return the same range', () {
    final index = DafTextIndex(
      _page([
        [
          _run('aa ', [0, 0, 1]),
          _run('xx', [0, 1, 3, 2]),
        ],
        [
          _run('yy', [0, 1, 3, 2]),
          _run(' bb', [0, 4, 1]),
        ],
      ]),
    );
    expect(_words(index, 0, 4, 5), [(0, 1, 4)]);
    expect(_words(index, 1, 0, 1), [(0, 1, 4)]);
    for (var w = 1; w < 4; w++) {
      expect(_ranges(index, from: w, to: w + 1), [(0, 3, 5), (1, 0, 2)]);
    }
  });

  test('runs that overlap on a source word are both returned', () {
    final index = DafTextIndex(
      _page([
        [
          _run('aa xx', [0, 0, 2]),
          _run('-', []),
          _run('y"y', [0, 1, 2, 1]),
        ],
      ]),
    );
    expect(_ranges(index, from: 1, to: 2), [(0, 3, 5), (0, 6, 9)]);
    expect(_words(index, 0, 4, 7), [(0, 1, 3)]);
  });

  group('insertions at the start, middle and end of a source line', () {
    // words 0 1 with an added word before 0, before 1 and after the last one
    final page = _page([
      [
        _run('xx ', [0, 0, 0, 1]),
        _run('aa ', [0, 0, 1]),
        _run('yy ', [0, 1, 0, 1]),
        _run('bb ', [0, 1, 1]),
        _run('zz', [0, 2, 0, 1]),
      ],
    ]);
    final index = DafTextIndex(page);

    test('alone, each is an empty range at its place and its source is known', () async {
      final c = _controller(page);
      for (final (offset, word) in const [(0, 0), (6, 1), (12, 2)]) {
        expect(_words(index, 0, offset, offset + 2), [(0, word, word)]);
        expect(_words(index, 0, offset + 1, offset + 1), [(0, word, word)]);
        c.begin(0, 0, offset);
        expect((await c.selectedSources()).single.lineIndex, 10, reason: 'a caret');
        c.selectWordAt(0, 0, offset);
        expect((await c.selectedSources()).single.lineIndex, 10);
        expect(c.selectedSourcesNow()!.single.ref, 'a');
      }
      c.selectLineAt(0, 0);
      expect(c.selectedTextNow(), 'xx aa yy bb zz');
    });
    test('merged with its neighbours it adds no word', () {
      expect(_words(index, 0, 0, 5), [(0, 0, 1)]);
      expect(_words(index, 0, 3, 8), [(0, 0, 1)]);
      expect(_words(index, 0, 6, 11), [(0, 1, 2)]);
      expect(_words(index, 0, 9, 14), [(0, 1, 2)]);
      expect(_words(index, 0, 0, 14), [(0, 0, 2)]);
    });
    test('it matches only between two asked words, or with an open bound', () {
      expect(_ranges(index, from: 0, to: 1), [(0, 3, 5)]);
      expect(_ranges(index, from: 1, to: 2), [(0, 9, 11)]);
      expect(_ranges(index, from: 0, to: 2), [(0, 3, 11)]);
      expect(_ranges(index, from: 1, to: 1), isEmpty);
      expect(_ranges(index, to: 2), [(0, 0, 11)]);
      expect(_ranges(index, from: 0), [(0, 3, 14)]);
      expect(_ranges(index), [(0, 0, 14)]);
    });
  });

  test('anchors of two and three numbers still match word by word', () {
    for (final tail in const [
      <int>[],
      [3],
    ]) {
      final index = DafTextIndex(
        _page([
          [
            _run('aa bb cc', [0, 5, ...tail]),
          ],
        ]),
      );
      expect(_words(index, 0, 3, 5), [(0, 6, 7)]);
      expect(_words(index, 0, 4, 4), [(0, 6, 7)]);
      expect(_ranges(index, from: 6, to: 7), [(0, 3, 5)]);
    }
  });

  test('targetsForRange: marks, unsourced and sourced runs, in order and once', () {
    final page = _page([
      [
        _run('aa', [0, 0, 1]),
        [
          'x',
          ['mk'],
          null,
          2,
        ],
        [
          'x',
          ['mk'],
          null,
          3,
        ],
        _run(' bb ', [0, 1, 1], 3),
        _run('cc', null, 2),
        _run(' dd', null, 9),
      ],
    ]);
    final index = DafTextIndex(page);
    List<String> refs(int a, int b) => [for (final s in index.targetsForRange(DafTextRange(0, a, b))) s.ref];
    expect(refs(0, 2), isEmpty);
    expect(refs(2, 3), ['note']);
    expect(refs(3, 3), ['verse'], reason: 'a caret');
    expect(refs(0, 13), ['note', 'verse']);
    expect(refs(5, 10), ['verse', 'note']);
    expect(refs(7, 8), isEmpty, reason: 'white space touches nothing');
    expect(refs(10, 13), isEmpty, reason: 'no such entry');
    expect(index.targetsForRange(const DafTextRange(7, 0, 1)), isEmpty);
    // a target is not a source
    expect(_words(index, 0, 2, 4), isEmpty);
    expect(_words(index, 0, 8, 13), isEmpty);
    expect(index.rangesForSource(ref: 'note'), isEmpty);
  });

  test('a rule is in no stream; a heading with rows is one fragment', () {
    final page = _page(
      [
        [
          _run('aa', [0, 0, 1]),
        ],
      ],
      more: [
        {
          'c': ['rule'],
          'si': 'g',
          'so': 1,
          'r': 10,
          't': 10,
          'w': 20,
          'h': 1,
        },
        {
          'c': ['head'],
          'si': 'title',
          'rows': [2],
          'runs': [
            _run('bb', [1, 0, 1]),
            _run(' c"d', [1, 1, 2, 1]),
          ],
        },
      ],
    );
    final index = DafTextIndex(page);
    expect(page.elements[1].isRule, isTrue);
    expect(index.fragments.keys, [0, 2]);
    expect(index.streams['g']!.map((f) => f.element), [0]);
    expect(index.fragments[2]!.text, 'bb c"d');
    expect(_ranges(index, source: 1, from: 0, to: 2), [(2, 0, 6)]);
    expect(_words(index, 2, 1, 4), [(1, 0, 3)]);
  });
}
