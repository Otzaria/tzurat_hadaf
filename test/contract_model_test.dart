import 'package:flutter_test/flutter_test.dart' hide same;
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'model_copy_test.dart' show everyKeyPage, same;

/// A page with the given elements and extra page keys.
Map<String, dynamic> _json(List<Object?> els, [Map<String, dynamic> extra = const {}]) => {
  'v': 1,
  'tract': 'T',
  'page': 'P',
  'w': 100,
  'h': 140,
  'boldEm': 1,
  'leadEm': 1,
  ...extra,
  'els': els,
};

DafPage _page(List<Object?> els, [Map<String, dynamic> extra = const {}]) => DafPage.fromJson(_json(els, extra));

/// A natural justified line, then [change].
Map<String, dynamic> _line(Map<String, dynamic> change) => {
  'c': ['line', 'g'],
  'ta': 'justify',
  'natural': true,
  'runs': [
    ['ab cd', <String>[]],
    [
      'e f',
      ['mk'],
    ],
    [' gh', <String>[]],
  ],
  ...change,
};

Map<String, dynamic> _head(Map<String, dynamic> change) => {
  'c': ['head'],
  'runs': [
    [' ab cd ', <String>[]],
  ],
  ...change,
};

Map<String, dynamic> _rule(Map<String, dynamic> change) => {
  'c': ['rule'],
  'r': 10,
  't': 80,
  'w': 30,
  'h': 0.05,
  'runs': <Object>[],
  ...change,
};

DafRun _run(List<Object?> run) => _page([
  {
    'c': ['line', 'g'],
    'runs': [run],
  },
]).elements.single.runs.single;

void main() {
  final refused = throwsA(isA<DafFormatException>());

  void refusesElement(Map<String, dynamic> e, [Map<String, dynamic> extra = const {}]) =>
      expect(() => _page([e], extra), refused, reason: '$e');

  group('anchors and targets', () {
    test('each anchor form is read and written back', () {
      const flags = <String>[];
      for (final (json, source, unsourced, target) in <(List<Object?>, DafRunSource?, bool, int?)>[
        (['a', flags], null, false, null),
        (['a', flags, null], null, true, null),
        (['a', flags, null, 7], null, true, 7),
        (
          [
            'a',
            flags,
            [0, 12],
          ],
          const DafRunSource(0, 12),
          false,
          null,
        ),
        (
          [
            'a',
            flags,
            [0, 12, 2],
          ],
          const DafRunSource(0, 12, sourceWords: 2),
          false,
          null,
        ),
        (
          [
            'a',
            flags,
            [0, 12, 2, 1],
          ],
          const DafRunSource(0, 12, sourceWords: 2, textWords: 1),
          false,
          null,
        ),
        (
          [
            'a',
            flags,
            [0, 37, 0, 1],
            3,
          ],
          const DafRunSource(0, 37, sourceWords: 0, textWords: 1),
          false,
          3,
        ),
      ]) {
        final run = _run(json);
        expect(run.source, source, reason: '$json');
        expect(run.unsourced, unsourced, reason: '$json');
        expect(run.target, target, reason: '$json');
        expect(run.source?.differs ?? false, source?.textWords != null);
        expect(run.toJson(), json);
        expect(run.copyWith().toJson(), json);
      }
    });

    test('a malformed anchor, count or target is ignored', () {
      DafRunSource? source(Object? anchor) => _run(['a', <String>[], anchor]).source;
      expect(source('x'), isNull);
      expect(source([0]), isNull);
      expect(source([0, 'x', 2]), isNull);
      expect(_run(['a', <String>[], 'x']).unsourced, isFalse);
      expect(source([0, 5, 'x']), const DafRunSource(0, 5));
      expect(source([0, 5, -1, 1]), const DafRunSource(0, 5));
      expect(source([0, 5, 2, 'x']), const DafRunSource(0, 5, sourceWords: 2));
      expect(source([0, 5, 2, 0]), const DafRunSource(0, 5, sourceWords: 2));
      for (final target in ['7', -1, 1.5, null]) {
        final run = _run([
          'a',
          <String>[],
          [0, 5],
          target,
        ]);
        expect(run.target, isNull);
        expect(run.source, const DafRunSource(0, 5));
      }
    });

    test('a run without a source that has a target is unsourced; a source wins over unsourced', () {
      const linked = DafRun.anchored('a', [], target: 7);
      expect(linked.unsourced, isTrue);
      expect(linked.toJson(), ['a', <String>[], null, 7]);
      const source = DafRunSource(0, 1);
      expect(const DafRun.anchored('a', [], source: source, unsourced: true).unsourced, isFalse);
      final anchored = linked.copyWith(source: source);
      expect(anchored.unsourced, isFalse);
      expect(anchored.toJson(), [
        'a',
        <String>[],
        [0, 1],
        7,
      ]);
      expect(anchored.copyWith(unsourced: true).source, isNull);
    });

    test('sources are equal by value', () {
      expect(DafRunSource(0, int.parse('1')), const DafRunSource(0, 1));
      expect(DafRunSource(0, int.parse('1')).hashCode, const DafRunSource(0, 1).hashCode);
      expect(const DafRunSource(0, 1, sourceWords: 1), isNot(const DafRunSource(0, 1)));
      expect(const DafRunSource(0, 1, sourceWords: 1, textWords: 1), isNot(const DafRunSource(0, 1, sourceWords: 1)));
    });
  });

  group('faces', () {
    Map<String, DafPageFace> faces(Object? value) => _page([], {'faces': value}).faces;

    test('are read; unknown keys inside a face are ignored', () {
      expect(_page([]).faces, isEmpty);
      final read = faces({
        'a': {
          'font': 'F',
          'size': 2,
          'features': {'ss01': 1},
          'future': true,
        },
        'b': {'font': 'G'},
      });
      expect(read, {
        'a': const DafPageFace(font: 'F', size: 2, features: {'ss01': 1}),
        'b': const DafPageFace(font: 'G'),
      });
      expect(read['a'].hashCode, const DafPageFace(font: 'F', size: 2, features: {'ss01': 1}).hashCode);
      expect(read['a'], isNot(const DafPageFace(font: 'F', size: 2, features: {'ss02': 1})));
      expect(read['a'], isNot(const DafPageFace(font: 'F', size: 2)));
    });

    test('malformed faces are refused', () {
      expect(() => faces([]), refused);
      for (final face in <Object?>[
        null,
        'F',
        <String, dynamic>{},
        {'font': ''},
        {'font': 1},
        {'font': 'F', 'size': '1'},
        {'font': 'F', 'size': 0.49},
        {'font': 'F', 'size': 2.01},
        {'font': 'F', 'size': double.nan},
        {'font': 'F', 'features': <Object>[]},
        for (final tag in ['ss1', 'ss011', 'ss0א', 'ss0\n'])
          {
            'font': 'F',
            'features': {tag: 1},
          },
        for (final value in [-1, 1.5, '1', null])
          {
            'font': 'F',
            'features': {'ss01': value},
          },
      ]) {
        expect(() => faces({'a': face}), refused, reason: '$face');
      }
    });
  });

  group('styles', () {
    final style = {
      'c': ['line', 'mg'],
      'w': 10,
      'h': 1,
      'dw': 9,
      'fs': 1.14,
      'bw': 0.1,
      'ta': 'justify',
      'jc': 'center',
      'df': 0.9,
      'track': 0.1,
      'fonts': {'square': 'A'},
      'natural': true,
      'pitch': 1.2,
      'dk': 'mh',
      'db': 1,
      'si': 'x',
    };

    test('an element takes its style and its own keys override it', () {
      final own = {
        't': 3,
        'fs': 2,
        'fonts': {'rashi': 'B'},
        'natural': false,
        'gaps': null,
        'runs': [
          ['a b', <String>[]],
        ],
      };
      final page = _page(
        [
          {'s': 0, ...own},
          {'s': 1, 't': 5},
          {
            'c': ['head'],
          },
        ],
        {
          'styles': [
            style,
            {
              'c': ['head'],
              'pitch': 2,
            },
          ],
        },
      );
      final expanded = _page([
        {...style, ...own},
        {
          'c': ['head'],
          'pitch': 2,
          't': 5,
        },
        {
          'c': ['head'],
        },
      ]);
      expect(same(page.toJson(), expanded.toJson()), isTrue);
      expect(page.toJson().containsKey('styles'), isFalse);
      expect(page.elements.first.fontSize, 2);
      expect(page.elements.first.dataW, 9);
      expect(page.elements.first.fonts, {'rashi': 'B'});
      expect(page.elements.first.natural, isFalse);
    });

    test('an unknown key in a style is ignored', () {
      final page = _page(
        [
          {'s': 0},
        ],
        {
          'styles': [
            {
              'c': ['line'],
              'future': 1,
            },
          ],
        },
      );
      expect(page.elements.single.toJson().keys, ['c', 'runs']);
    });

    test('a page written with styles equals the page without them', () {
      final plain = everyKeyPage();
      final shared = everyKeyPage();
      shared['styles'] = [
        for (final e in shared['els'] as List)
          {
            for (final k in style.keys)
              if ((e as Map).containsKey(k)) k: e.remove(k),
          },
      ];
      for (final (i, e) in (shared['els'] as List).indexed) {
        (e as Map)['s'] = i;
      }
      expect(same(DafPage.fromJson(shared).toJson(), plain), isTrue);
    });

    test('a malformed table or index is refused', () {
      final ok = {
        'c': ['line'],
      };
      expect(() => _page([], {'styles': ok}), refused);
      for (final bad in <Object?>[
        null,
        3,
        for (final k in ['r', 'l', 't', 'so', 'ink', 'short', 'gaps', 'rows', 'runs', 'diagram', 's']) {...ok, k: null},
      ]) {
        expect(
          () => _page([], {
            'styles': [bad],
          }),
          refused,
          reason: '$bad',
        );
      }
      for (final s in <Object>[-1, 1, 1.5, '0']) {
        refusesElement(
          {'s': s},
          {
            'styles': [ok],
          },
        );
      }
      refusesElement({...ok, 's': 0});
      refusesElement(
        {'s': 0},
        {
          'styles': [
            {'fs': 1},
          ],
        },
      );
    });
  });

  group('natural, gaps, rows and pitch', () {
    test('are read', () {
      final line = _page([
        _line({
          'gaps': [2, 8],
        }),
      ]).elements.single;
      expect(line.natural, isTrue);
      expect(line.gaps, [2, 8]);
      final head = _page([
        _head({
          'rows': [3],
          'pitch': 2,
        }),
      ]).elements.single;
      expect(head.rows, [3]);
      expect(head.pitch, 2);
      expect(kDafTitlePitch, 1.15);
    });

    test('absent, null, false and empty are the defaults and are not written', () {
      for (final change in <Map<String, dynamic>>[
        {'natural': false, 'gaps': <int>[], 'rows': <int>[]},
        {'natural': null, 'gaps': null, 'rows': null, 'pitch': null},
      ]) {
        final e = _page([_line(change)]).elements.single;
        expect((e.natural, e.gaps, e.rows, e.pitch), (false, const <int>[], const <int>[], null));
        expect(e.toJson().keys, ['c', 'ta', 'runs']);
      }
    });

    test('wrong values are refused', () {
      refusesElement(_line({'natural': 1}));
      for (final pitch in <Object>['1', 0, -1, double.infinity, double.nan]) {
        refusesElement(_head({'pitch': pitch}));
      }
      for (final offsets in <Object>[
        2,
        ['2'],
        [2.0],
        [-1],
        [1],
        [2, 2],
        [8, 2],
        [6], // inside a reference mark
        [11],
      ]) {
        refusesElement(_line({'gaps': offsets}));
      }
      for (final offsets in <Object>[
        3,
        [2],
        [3, 3],
        [0, 3],
        [3, 6],
        [7],
      ]) {
        refusesElement(_head({'rows': offsets}));
      }
    });

    test('gaps need a natural justified line or heading, and rows a heading', () {
      const gaps = {
        'gaps': [2],
      };
      refusesElement(_line({...gaps, 'natural': false}));
      refusesElement(_line({...gaps, 'ta': 'center'}));
      for (final c in ['head', 'header']) {
        final heading = {
          ...gaps,
          'c': [c],
        };
        expect(_page([_line(heading)]).elements.single.gaps, [2]);
        refusesElement(_line({...heading, 'natural': false}));
        refusesElement(_line({...heading, 'ta': 'right'}));
      }
      refusesElement(
        _line({
          ...gaps,
          'c': ['other'],
        }),
      );
      refusesElement(
        _line({
          'rows': [2],
        }),
      );
    });
  });

  group('rule', () {
    test('is read and is in no selection stream', () {
      final rule = _page([_rule({})]).elements.single;
      expect(rule.isRule, isTrue);
      expect(
        _page([
          _rule({'si': 'x'}),
        ]).elements.single.selectionStream,
        isNull,
      );
      expect(
        _page([
          _rule({'r': null, 'l': 5}),
        ]).elements.single.left,
        5,
      );
      expect(_page([_rule({})..remove('runs')]).elements.single.runs, isEmpty);
    });

    test('a malformed rule is refused', () {
      for (final k in ['r', 't', 'w', 'h']) {
        refusesElement(_rule({})..remove(k));
        refusesElement(_rule({k: double.nan}));
      }
      refusesElement(_rule({'w': 0}));
      refusesElement(_rule({'h': -1}));
      refusesElement(
        _rule({
          'runs': [
            ['', <String>[]],
          ],
        }),
      );
      for (final c in ['line', 'head', 'header', 'diagram']) {
        refusesElement(
          _rule({
            'c': ['rule', c],
          }),
        );
      }
    });
  });
}
