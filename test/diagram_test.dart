import 'dart:ui' as ui;
import 'dart:convert';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

final diagramWhitespace = [
  for (var c = 9; c <= 13; c++) c,
  0x20,
  0x85,
  0xA0,
  0x1680,
  for (var c = 0x2000; c <= 0x200A; c++) c,
  0x2028,
  0x2029,
  0x202F,
  0x205F,
  0x3000,
  0xFEFF,
];

Map<String, dynamic> diagramPage() => {
  'v': 2,
  'tract': 'T',
  'page': 'P',
  'w': 100,
  'h': 100,
  'boldEm': 1,
  'leadEm': 1,
  'srcs': [
    {'ref': 'באר הגולה שס״ה י', 'title': 'באר הגולה', 'lineIndex': 4884},
  ],
  'els': [
    {
      'c': ['diagram'],
      'l': 10,
      't': 10,
      'w': 30,
      'h': 20,
      'si': 'bg',
      'diagram': {'w': 3, 'h': 2, 'bits': 'oOA=', 'source': 'https://hebrewbooks.org/pdfpager.aspx?req=40448&pgnum=67'},
      'runs': [
        [
          'י כזה מבוי ר״ה []חצר[]',
          <String>[],
          [0, 0],
        ],
      ],
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('diagram text retains source and semantics without entering text selection', () {
    final page = DafPage.fromJson(diagramPage());
    final element = page.elements.single;
    expect(element.diagram!.bits, [160, 224]);
    expect(element.runs.single.source!.sourceIndex, 0);
    expect(element.selectionStream, isNull);
    expect(DafTextIndex(page).fragments, isEmpty);
    final prepared = DafPreparedPage.prepare(page, layoutWidth: 100);
    addTearDown(prepared.dispose);
    expect(prepared.paragraphCount, 0);
    expect(prepared.hitTest(const Offset(15, 15)), isNull);
    expect(prepared.semanticsText, element.text);
    prepared.dispose();
    expect(prepared.semanticsText, isEmpty);
  });

  test('source reference uses UTF-16 boundaries and explicit whitespace', () {
    final cases = <(String, bool)>[
      ('x' * 2048, true),
      ('x' * 2049, false),
      ('🖼' * 1024, true),
      ('${'🖼' * 1024}x', false),
      ('https://example.com/${'🖼' * 1014}', true),
      ('https://example.com/${'🖼' * 1014}x', false),
      ('https://example.com/${'🖼' * 1100}', false),
      ('', false),
      (jsonDecode(r'"\ud800"') as String, false),
      (jsonDecode(r'"\udfff"') as String, false),
      (jsonDecode(r'"\ud83d\uddbc"') as String, true),
      (jsonDecode('"${r'\ud83d\uddbc' * 1024}"') as String, true),
      (jsonDecode('"${r'\ud83d\uddbc' * 1024}x"') as String, false),
      for (final cp in diagramWhitespace) (String.fromCharCode(cp), false),
      for (final cp in diagramWhitespace) ('${String.fromCharCode(cp)}x${String.fromCharCode(cp)}', true),
      for (final cp in [0x1C, 0x1D, 0x1E, 0x1F, 0x180E, 0x200B]) (String.fromCharCode(cp), true),
    ];
    for (final (source, accepted) in cases) {
      final payload = diagramPage();
      payload['els'][0]['diagram']['source'] = source;
      if (accepted) {
        expect(DafPage.fromJson(payload).elements.single.diagram!.source, source);
      } else {
        expect(() => DafPage.fromJson(payload), throwsA(isA<DafFormatException>()));
      }
    }
  });

  test('alternative text uses the source whitespace contract across runs', () {
    final allWhite = String.fromCharCodes(diagramWhitespace);
    final cases = <(List<String>, bool)>[
      ([], false),
      for (final cp in [0x1C, 0x1D, 0x1E, 0x1F]) ([String.fromCharCode(cp)], true),
      (['', allWhite, ''], false),
      for (final cp in diagramWhitespace) ([String.fromCharCode(cp)], false),
      for (final cp in diagramWhitespace) (['', String.fromCharCode(cp), 'א', allWhite], true),
      for (final cp in [0x1C, 0x1D, 0x1E, 0x1F, 0x180E, 0x200B]) (['', allWhite, String.fromCharCode(cp), ''], true),
    ];
    for (final (texts, accepted) in cases) {
      final payload = diagramPage();
      payload['els'][0]['runs'] = [
        for (final text in texts) [text, <String>[]],
      ];
      if (accepted) {
        expect(DafPage.fromJson(payload).elements.single.runs.map((r) => r.text), texts);
      } else {
        expect(() => DafPage.fromJson(payload), throwsA(isA<DafFormatException>()));
      }
    }
  });

  test('bounded masks reject corrupt data, missing alt and legacy page versions', () {
    final mutations = <void Function(Map<String, dynamic>, Map<String, dynamic>)>[
      (p, e) => p['v'] = 1,
      (p, e) => e['c'] = ['line', 'diagram'],
      (p, e) => e['runs'] = [],
      (p, e) => e['l'] = 99,
      (p, e) => e['w'] = 0,
      (p, e) => e['diagram']['w'] = 1025,
      (p, e) => e['diagram']['h'] = 0,
      (p, e) => e['diagram']['bits'] = '????',
      (p, e) => e['diagram']['bits'] = 'oOE=',
      (p, e) => e['diagram']['bits'] = 'oA==',
      (p, e) => e['diagram']['source'] = '',
    ];
    for (final mutate in mutations) {
      final p = diagramPage();
      mutate(p, (p['els'] as List).single as Map<String, dynamic>);
      expect(() => DafPage.fromJson(p), throwsA(isA<DafFormatException>()));
    }
    final p = diagramPage();
    p['els'] = List.filled(17, (p['els'] as List).single);
    expect(() => DafPage.fromJson(p), throwsA(isA<DafFormatException>()));
  });

  test('high-complexity masks and cumulative pixel budgets are refused', () {
    final complex = diagramPage();
    final e = (complex['els'] as List).single as Map<String, dynamic>;
    e['diagram'] = {'w': 200, 'h': 200, 'bits': base64Encode(List.filled(5000, 170)), 'source': 'scan'};
    expect(() => DafPage.fromJson(complex), throwsA(isA<DafFormatException>()));
    final large = diagramPage();
    final f = (large['els'] as List).single as Map<String, dynamic>;
    f['diagram'] = {'w': 512, 'h': 512, 'bits': base64Encode(List.filled(32768, 255)), 'source': 'scan'};
    large['els'] = List.filled(5, f);
    expect(() => DafPage.fromJson(large), throwsA(isA<DafFormatException>()));
  });

  test('transparent masks follow host ink on light and dark paper, also after recording', () async {
    for (final dark in [false, true]) {
      final ink = dark ? const Color(0xffffffff) : const Color(0xff000000);
      final paper = dark ? const Color(0xff000000) : const Color(0xffffffff);
      final prepared = DafPreparedPage.prepare(
        DafPage.fromJson(diagramPage()),
        layoutWidth: 100,
        style: DafStyle(ink: ink, paper: paper),
      );
      for (final recorded in [false, true]) {
        if (recorded) prepared.prepareDrawing();
        final recorder = ui.PictureRecorder();
        prepared.paintPage(Canvas(recorder), const Rect.fromLTWH(0, 0, 100, 100));
        final picture = recorder.endRecording();
        final image = await picture.toImage(100, 100);
        final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        int red(int x, int y) => bytes.getUint8((y * 100 + x) * 4);
        expect(red(15, 15), dark ? 255 : 0);
        expect(red(25, 15), dark ? 0 : 255);
        expect(red(35, 15), dark ? 255 : 0);
        expect(red(25, 25), dark ? 255 : 0);
        expect(red(5, 5), dark ? 0 : 255);
        image.dispose();
        picture.dispose();
      }
      prepared.dispose();
    }
  });
}
