import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

Map<String, dynamic> _minimal() => {
  'v': 1,
  'tract': 'T',
  'page': 'P',
  'w': 3751,
  'h': 5543,
  'boldEm': 1.3,
  'leadEm': 1.82,
  'els': [
    {
      'c': ['line', 'g'],
      'r': 10.5,
      't': 20.25,
      'h': 1.2,
      'fs': 2.1,
      'dw': 40,
      'df': 0.97,
      'runs': [
        ['abc ', []],
        [
          'd',
          ['b'],
        ],
      ],
    },
  ],
};

void main() {
  test('all fixtures parse', () {
    final stems = fixtureStems();
    expect(stems, hasLength(8));
    for (final s in stems) {
      final p = fixture(s);
      final i = s.indexOf('__');
      expect(p.tract, s.substring(0, i));
      expect(p.page, s.substring(i + 2));
      expect(p.width, greaterThan(0));
      expect(p.height, greaterThan(0));
      expect(p.elements, isNotEmpty);
      final raw = jsonDecode(utf8.decode(fixtureBytes(s))) as Map<String, dynamic>;
      expect(p.elements.length, (raw['els'] as List).length);
      // every element keeps its classes in order and its runs one to one
      final els = raw['els'] as List;
      for (var k = 0; k < els.length; k++) {
        final e = els[k] as Map<String, dynamic>;
        expect(p.elements[k].classes, e['c']);
        expect(p.elements[k].runs.length, (e['runs'] as List).length);
        expect(p.elements[k].text, (e['runs'] as List).map((r) => (r as List)[0]).join());
        expect(p.elements[k].fontSize, (e['fs'] as num?)?.toDouble());
        expect(p.elements[k].dataW, (e['dw'] as num?)?.toDouble());
        expect(p.elements[k].commentaryKind, e['dk']);
        expect(p.elements[k].marginBlock, e['db']);
      }
      expect(p.elements.where((e) => e.isLine), isNotEmpty);
    }
    // the corrected fixtures carry dk/db on margin lines
    final mg = [for (final s in stems) ...fixture(s).elements.where((e) => e.kind == 'mg')];
    expect(mg.where((e) => e.commentaryKind != null), isNotEmpty);
    expect(mg.where((e) => e.marginBlock != null), isNotEmpty);
  });

  test('a page without elements', () {
    final p = DafPage.fromJson(_minimal()..['els'] = []);
    expect(p.elements, isEmpty);
  });

  test('a non-integer version or a non-positive page size is refused', () {
    expect(() => DafPage.fromJson(_minimal()..['v'] = 1.0), throwsA(isA<DafVersionException>()));
    expect(() => DafPage.fromJson(_minimal()..['w'] = 0), throwsA(isA<DafFormatException>()));
    expect(() => DafPage.fromJson(_minimal()..['h'] = -5), throwsA(isA<DafFormatException>()));
  });

  test('a truncated font file gives a FormatException', () {
    // OpenType header claiming 50 tables in 16 bytes
    final b = Uint8List(16)..buffer.asByteData().setUint32(0, 0x00010000);
    b.buffer.asByteData().setUint16(4, 50);
    expect(() => DafFontMetrics.fromFontData(b), throwsFormatException);
  });

  test('the opening page has a framed header', () {
    final p = fixture('ברכות__ב-א');
    final h = p.elements.where((e) => e.isHeader).toList();
    expect(h, hasLength(1));
    expect(h.first.borderWidth, greaterThan(0));
    expect(p.boldEm, 1.3);
    expect(p.leadEm, 1.82);
  });

  test('values and kinds', () {
    final p = DafPage.fromJson(_minimal());
    final e = p.elements.single;
    expect(e.kind, 'g');
    expect(e.isLine, isTrue);
    expect(e.right, 10.5);
    expect(e.left, isNull);
    expect(e.dataF, 0.97);
    expect(e.text, 'abc d');
    expect(e.runs[1].flags, ['b']);
    expect(p.aspect, closeTo(5543 / 3751, 1e-12));
  });

  test('version is strict', () {
    for (final v in [2, 0, '1', null, 1.5]) {
      final j = _minimal()..['v'] = v;
      expect(() => DafPage.fromJson(j), throwsA(isA<DafVersionException>()), reason: 'v=$v');
    }
    final j = _minimal()..remove('v');
    expect(() => DafPage.fromJson(j), throwsA(isA<DafVersionException>()));
  });

  test('unknown keys, classes and flags are ignored; jc, src and srcs are read', () {
    final j = _minimal();
    j['future'] = {'x': 1};
    j['srcs'] = [
      {'ref': 'ref A'},
      {'ref': 'ref B', 'more': 1},
    ];
    final e = (j['els'] as List).first as Map<String, dynamic>;
    e['c'] = ['line', 'g', 'brand-new-token'];
    e['jc'] = 'flex-start';
    e['zz'] = 5;
    e['runs'] = [
      [
        'x',
        ['newtag'],
        [1, 42],
      ],
      ['y', []],
    ];
    final p = DafPage.fromJson(j);
    final el = p.elements.single;
    expect(el.classes.last, 'brand-new-token');
    expect(el.kind, 'g');
    expect(el.justifyContent, 'flex-start');
    expect(el.runs.first.source!.sourceIndex, 1);
    expect(el.runs.first.source!.firstWord, 42);
    expect(el.runs[1].source, isNull);
    expect(p.sources, ['ref A', 'ref B']);
  });

  test('malformed data is refused', () {
    void bad(void Function(Map<String, dynamic>) f) {
      final j = _minimal();
      f(j);
      expect(() => DafPage.fromJson(j), throwsA(isA<DafFormatException>()));
    }

    bad((j) => j.remove('els'));
    bad((j) => j['w'] = 'wide');
    bad((j) => j.remove('boldEm'));
    bad((j) => ((j['els'] as List).first as Map)['c'] = 'line');
    bad(
      (j) => ((j['els'] as List).first as Map)['runs'] = [
        ['only text'],
      ],
    );
    bad((j) => ((j['els'] as List).first as Map)['fs'] = '2.1');
    bad((j) => ((j['els'] as List).first as Map)['db'] = 1.5);
    expect(() => DafPage.fromJsonBytes(Uint8List.fromList(utf8.encode('[1,2]'))), throwsA(isA<DafFormatException>()));
    expect(() => DafPage.fromJsonBytes(Uint8List.fromList(utf8.encode('{'))), throwsA(isA<DafFormatException>()));
  });
}
