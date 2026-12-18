import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'layout_export_test.dart' show describe;

/// A page in the shape of the Mikraot Gedolot data, with the marker tokens or without them.
Map<String, Object?> markedPage({required bool markers}) {
  List<String> tokens(List<String> base, String marker) => [...base, if (markers) marker];
  return {
    'v': 1,
    'tract': 'T',
    'page': 'P',
    'w': 900,
    'h': 1273,
    'boldEm': 1.3,
    'leadEm': 1.82,
    'srcs': [
      {'ref': 'R 1:1', 'title': 'R', 'lineIndex': 1},
    ],
    'els': [
      {
        'c': tokens(['line', 'g', 'center'], 'short-translation'),
        'r': 27,
        'l': 27,
        't': 10,
        'w': 46,
        'h': 2,
        'fs': 2.2,
        'ta': 'center',
        'runs': [
          [
            'Alpha',
            <String>[],
            [0, 0, 1],
          ],
          ['', <String>[]],
          [
            ' beta',
            <String>[],
            [0, 1, 1],
          ],
        ],
      },
      {
        'c': ['line', 't'],
        'r': 10,
        't': 20,
        'w': 40,
        'dw': 40,
        'fs': 1.5,
        'h': 1,
        'runs': [
          [
            'A',
            tokens(['cap', 'b'], 'chapter'),
            null,
          ],
          [
            ' (b)',
            tokens(['small', 'cap'], 'commentary-verse'),
            null,
          ],
          [
            ' gamma delta',
            <String>[],
            [0, 0, 2],
          ],
        ],
      },
    ],
  };
}

void main() {
  test('the marker tokens are kept on the model', () {
    final page = DafPage.fromJson(markedPage(markers: true));
    expect(page.elements.first.classes, contains('short-translation'));
    expect(page.elements.last.runs[0].flags, ['cap', 'b', 'chapter']);
    expect(page.elements.last.runs[1].flags, ['small', 'cap', 'commentary-verse']);
  });

  testWidgets('short-translation, chapter and commentary-verse do not change the drawn page', (tester) async {
    final marked = DafPreparedPage.prepare(DafPage.fromJson(markedPage(markers: true)));
    final plain = DafPreparedPage.prepare(DafPage.fromJson(markedPage(markers: false)));
    addTearDown(marked.dispose);
    addTearDown(plain.dispose);
    expect(describe(marked.exportLayout()), describe(plain.exportLayout()));
  });
}
