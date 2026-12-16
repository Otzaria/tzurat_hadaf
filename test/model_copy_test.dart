import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'diagram_test.dart' show diagramPage;
import 'helpers.dart';

/// A page that sets every key of the format (doc/DAF-FORMAT.md) except `styles` and `s`, which toJson expands.
/// A key added to the format goes here, so toJson and copyWith must carry it.
Map<String, dynamic> everyKeyPage() => {
  'v': 1,
  'tract': 'ברכות',
  'page': 'ב-א',
  'w': 1000,
  'h': 1400,
  'boldEm': 1.1,
  'leadEm': 1.2,
  'stretch': 1.05,
  'rashiEm': 0.9,
  'track': 0.04,
  'fonts': {'square': 'A', 'rashi': 'B', 'title': 'C'},
  'faces': {
    'A': {
      'font': 'F',
      'size': 0.96544,
      'features': {'ss01': 1, 'liga': 0},
    },
    'C': {'font': 'G'},
  },
  'srcs': [
    {'ref': 'ברכות ב א', 'title': 'ברכות', 'lineIndex': 3},
    {'ref': 'רש"י ברכות ב א'},
  ],
  'els': [
    {
      'c': ['line', 'r'],
      'r': 1.5,
      'l': 2.5,
      't': 3.5,
      'w': 40,
      'h': 1.2,
      'fs': 1.1,
      'bw': 0.2,
      'ta': 'justify',
      'jc': 'flex-start',
      'dw': 39.5,
      'df': 0.95,
      'track': 0.02,
      'ink': 38,
      'short': 'x',
      'dk': 'rc',
      'db': 2,
      'si': 'r',
      'so': 7,
      'fonts': {'rashi': 'D'},
      'natural': true,
      'gaps': [7],
      'runs': [
        [
          'מאימתי',
          ['b'],
          [0, 0],
        ],
        [
          'א',
          ['mk'],
        ],
        [
          ' קורין',
          <String>[],
          [1, 1],
        ],
        [
          ' תא שמע',
          <String>[],
          [0, 2, 2],
        ],
        [
          ' ת"ש',
          <String>[],
          [0, 4, 2, 1],
          1,
        ],
        [' נוסף', <String>[], null],
        [
          'ב',
          ['mk', 'hang'],
          null,
          0,
        ],
      ],
    },
    {
      'c': ['head'],
      't': 1,
      'rows': [4],
      'pitch': 1.3,
      'runs': [
        [
          'הדרן עלך',
          ['title'],
        ],
      ],
    },
    {
      'c': ['rule'],
      'r': 10,
      't': 80,
      'w': 30,
      'h': 0.05,
      'runs': <Object>[],
    },
  ],
};

/// JSON equality where an int and a double of the same value are equal.
bool same(Object? a, Object? b) {
  if (a is num && b is num) return a == b;
  if (a is List && b is List) {
    return a.length == b.length && [for (var i = 0; i < a.length; i++) same(a[i], b[i])].every((x) => x);
  }
  if (a is Map && b is Map) {
    return a.length == b.length && a.keys.every((k) => b.containsKey(k) && same(a[k], b[k]));
  }
  return a == b;
}

void main() {
  final pages = <String, Map<String, dynamic> Function()>{
    'every key': everyKeyPage,
    'diagram': diagramPage,
    for (final stem in fixtureStems()) stem: () => jsonDecode(utf8.decode(fixtureBytes(stem))) as Map<String, dynamic>,
  };

  for (final MapEntry(key: name, value: json) in pages.entries) {
    test('$name: toJson reads back, and copyWith() with no arguments keeps every field', () {
      final j = json();
      final page = DafPage.fromJson(j);
      expect(same(page.toJson(), j), isTrue, reason: 'toJson drops or changes a key fromJson reads');
      final copy = page.copyWith(
        elements: [
          for (final e in page.elements) e.copyWith(runs: [for (final r in e.runs) r.copyWith()]),
        ],
      );
      expect(same(copy.toJson(), j), isTrue, reason: 'copyWith drops a field');
      expect(same(page.copyWith().toJson(), j), isTrue);
    });
  }

  test('copyWith replaces what it is given', () {
    final page = DafPage.fromJson(everyKeyPage());
    final e = page.elements.first;
    final changed = page.copyWith(
      elements: [
        e.copyWith(runs: [for (final r in e.runs) r.copyWith(text: r.text.replaceAll('א', 'ה'))]),
      ],
    );
    expect(changed.elements.single.text, 'מהימתיה קורין תה שמע ת"ש נוסףב');
    expect(changed.elements.single.runs.first.source?.firstWord, 0);
    expect(changed.elements.single.streamOrder, 7);
    expect(changed.sourceDetails.first.lineIndex, 3);
    expect(changed.track, 0.04);
  });

  test('every copyWith parameter replaces its field', () {
    final page = DafPage.fromJson(everyKeyPage());
    final o = DafPage.fromJson(diagramPage());
    final e = page.elements.first, d = o.elements.single;
    final r = e.runs.first;
    final copy = page.copyWith(
      tract: o.tract,
      page: o.page,
      width: o.width,
      height: o.height,
      boldEm: 2,
      leadEm: 3,
      stretch: 1.5,
      rashiEm: 0.8,
      track: 0.1,
      fonts: const {'square': 'Z'},
      faces: const {'Z': DafPageFace(font: 'H', size: 2)},
      sourceDetails: o.sourceDetails,
      elements: [
        e.copyWith(
          classes: d.classes,
          right: 9,
          left: d.left,
          top: d.top,
          width: d.width,
          height: d.height,
          fontSize: 2.5,
          borderWidth: 0.5,
          textAlign: 'right',
          justifyContent: 'center',
          dataW: 30,
          dataF: 0.5,
          track: 0.07,
          ink: 20,
          short: 'y',
          commentaryKind: 'to',
          marginBlock: 5,
          streamId: d.streamId,
          streamOrder: 9,
          fonts: const {'title': 'Q'},
          natural: false,
          gaps: const [1],
          rows: const [2],
          pitch: 1.5,
          diagram: d.diagram,
          runs: [
            r.copyWith(text: 'שמע', flags: const ['lead'], source: const DafRunSource(0, 4), target: 1),
            r.copyWith(text: 'ג', unsourced: true),
          ],
        ),
      ],
    );
    expect(
      same(copy.toJson(), {
        'v': 2,
        'tract': 'T',
        'page': 'P',
        'w': 100,
        'h': 100,
        'boldEm': 2,
        'leadEm': 3,
        'stretch': 1.5,
        'rashiEm': 0.8,
        'track': 0.1,
        'fonts': {'square': 'Z'},
        'faces': {
          'Z': {'font': 'H', 'size': 2},
        },
        'srcs': diagramPage()['srcs'],
        'els': [
          {
            'c': ['diagram'],
            'r': 9,
            'l': 10,
            't': 10,
            'w': 30,
            'h': 20,
            'fs': 2.5,
            'bw': 0.5,
            'ta': 'right',
            'jc': 'center',
            'dw': 30,
            'df': 0.5,
            'track': 0.07,
            'ink': 20,
            'short': 'y',
            'dk': 'to',
            'db': 5,
            'si': 'bg',
            'so': 9,
            'fonts': {'title': 'Q'},
            'gaps': [1],
            'rows': [2],
            'pitch': 1.5,
            'diagram': (diagramPage()['els'] as List).single['diagram'],
            'runs': [
              [
                'שמע',
                ['lead'],
                [0, 4],
                1,
              ],
              [
                'ג',
                ['b'],
                null,
              ],
            ],
          },
        ],
      }),
      isTrue,
    );
    expect(copy.sources, ['באר הגולה שס״ה י']);
  });

  test('sources are the refs of sourceDetails; a page built with sources alone keeps them', () {
    final page = DafPage(
      tract: 't',
      page: 'p',
      width: 1,
      height: 1,
      boldEm: 1,
      leadEm: 1,
      elements: const [],
      sources: const ['א', 'ב'],
    );
    expect(page.sourceDetails.map((s) => s.ref), ['א', 'ב']);
    expect(page.toJson()['srcs'], [
      {'ref': 'א'},
      {'ref': 'ב'},
    ]);
    final copy = page.copyWith(sourceDetails: const [DafTextSource(ref: 'ג')]);
    expect(copy.sources, ['ג']);
  });
}
