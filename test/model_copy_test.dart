import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'diagram_test.dart' show diagramPage;
import 'helpers.dart';

/// A page that sets every key of the format (doc/DAF-FORMAT.md). A key added to the format goes here, so
/// toJson and copyWith must carry it.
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
      'ta': 'center',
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
      ],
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
    final e = page.elements.single;
    final changed = page.copyWith(
      elements: [
        e.copyWith(runs: [for (final r in e.runs) r.copyWith(text: r.text.replaceAll('א', 'ה'))]),
      ],
    );
    expect(changed.elements.single.text, 'מהימתיה קורין');
    expect(changed.elements.single.runs.first.source?.firstWord, 0);
    expect(changed.elements.single.streamOrder, 7);
    expect(changed.sourceDetails.first.lineIndex, 3);
    expect(changed.track, 0.04);
  });
}
