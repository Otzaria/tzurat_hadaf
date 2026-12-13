import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

/// Drops nikud and ta'amim (U+0591–U+05C7 except maqaf and sof pasuq) and punctuation.
String plain(String cluster) {
  final out = StringBuffer();
  for (final c in cluster.runes) {
    final mark = c >= 0x0591 && c <= 0x05C7 && c != 0x05BE && c != 0x05C3;
    if (mark || c == 0x2E || c == 0x3A || c == 0x2C) continue;
    out.writeCharCode(c);
  }
  return out.toString();
}

Map<String, dynamic> run(String text, [List<String> flags = const [], List<int>? src]) => {
  't': text,
  'f': flags,
  's': src,
};

DafPage pageOf(List<(String, int, List<Map<String, dynamic>>)> lines, {List<Map<String, Object>> srcs = const []}) =>
    DafPage.fromJson({
      'v': 1,
      'tract': 'test',
      'page': '2a',
      'w': 1000,
      'h': 1400,
      'boldEm': 1,
      'leadEm': 1,
      'srcs': srcs,
      'els': [
        for (final (stream, order, runs) in lines)
          {
            'c': ['line', stream == 'g' ? 'g' : 'r'],
            'si': stream,
            'so': order,
            'runs': [
              for (final r in runs) [r['t'], r['f'], if (r['s'] != null) r['s']],
            ],
          },
      ],
    });

void main() {
  group('find', () {
    test('a match wraps from line to line in stream order', () {
      final page = pageOf([
        ('g', 1, [run('ואמר רבי')]),
        ('r', 0, [run('רבי יוחנן')]),
        ('g', 0, [run('תנו רבנן אמר')]),
        ('g', 2, [run('יוחנן אמר')]),
      ]);
      final index = DafTextIndex(page);
      final m = index.find('אמר רבי יוחנן');
      expect(m.length, 1);
      expect(m.single.stream, 'g');
      // a substring match, as in a find bar: inside ואמר
      expect(m.single.ranges, [const DafTextRange(0, 1, 8), const DafTextRange(3, 0, 5)]);
      final wrapped = index.find('אמר ואמר');
      expect(wrapped.single.ranges, [const DafTextRange(2, 9, 12), const DafTextRange(0, 0, 4)]);
      // the commentary stream is searched on its own
      expect(index.find('רבי יוחנן', stream: 'r').single.ranges, [const DafTextRange(1, 0, 9)]);
      expect(index.find('רבי').map((m) => m.stream), ['g', 'r']);
      expect(index.find('  '), isEmpty);
    });

    test('a normalizer ignores nikud, ta\'amim and punctuation; offsets stay in the original text', () {
      final page = pageOf([
        ('g', 0, [run('בְּרֵאשִׁ֖ית בָּרָ֣א.')]),
        ('g', 1, [run('אֱלֹהִ֑ים, אֵ֥ת')]),
      ]);
      final index = DafTextIndex(page);
      expect(index.find('בראשית'), isEmpty);
      final m = index.find('ברא אלהים את', normalize: plain);
      final text0 = page.elements[0].text;
      expect(m.single.ranges.first.element, 0);
      expect(text0.substring(m.single.ranges.first.start, m.single.ranges.first.end), 'בָּרָ֣א');
      final r1 = m.single.ranges.last;
      expect(page.elements[1].text.substring(r1.start, r1.end), 'אֱלֹהִ֑ים, אֵ֥ת');
      // the query is normalized too
      expect(index.find('בְּרֵאשִׁית', normalize: plain).single.ranges.single, const DafTextRange(0, 0, 12));
    });

    test('reference marks and extra white space do not break a match', () {
      final page = pageOf([
        (
          'g',
          0,
          [
            run('אמר  רב'),
            run('א', ['mk']),
            run(' הונא'),
          ],
        ),
      ]);
      final m = DafTextIndex(page).find('אמר רב הונא');
      // the mark (offset 7) is not covered
      expect(m.single.ranges, [const DafTextRange(0, 0, 7), const DafTextRange(0, 9, 13)]);
    });

    test('rangesBetween follows the stream order', () {
      final page = pageOf([
        ('g', 1, [run('שני')]),
        ('g', 0, [run('ראשון')]),
        ('g', 2, [run('שלישי')]),
      ]);
      final index = DafTextIndex(page);
      expect(index.rangesBetween(const DafTextPosition(0, 2, 3), const DafTextPosition(0, 1, 2)), [
        const DafTextRange(1, 2, 5),
        const DafTextRange(0, 0, 3),
        const DafTextRange(2, 0, 3),
      ]);
    });
  });

  group('sources', () {
    final srcs = [
      {'ref': 'גמרא, ב., א', 'title': 'גמרא', 'lineIndex': 10},
      {'ref': 'גמרא, ב., ב', 'title': 'גמרא', 'lineIndex': 11},
      {'ref': 'רש״י, ב., א', 'title': 'רש״י', 'lineIndex': 41},
    ];
    final page = pageOf([
      (
        'g',
        0,
        [
          run('אבג דהו', [], [0, 3]),
          run('א', ['mk']),
          run(' זחט טיכ', [], [0, 5]),
        ],
      ),
      (
        'g',
        1,
        [
          run('למנ סעפ', [], [0, 7]),
          run(' צקר שתא', ['b'], [1, 0]),
        ],
      ),
      (
        'r',
        0,
        [
          run('פירוש המלה', [], [2, 4]),
        ],
      ),
    ], srcs: srcs);
    final index = DafTextIndex(page);

    test('a source anchor maps to its words on the page, across lines', () {
      expect(index.rangesForSource(ref: 'גמרא, ב., א'), [
        const DafTextRange(0, 0, 7),
        const DafTextRange(0, 9, 16),
        const DafTextRange(1, 0, 7),
      ]);
      expect(index.rangesForSource(ref: 'גמרא, ב., א', wordStart: 4, wordEnd: 8), [
        const DafTextRange(0, 4, 7),
        const DafTextRange(0, 9, 16),
        const DafTextRange(1, 0, 3),
      ]);
      expect(index.rangesForSource(title: 'גמרא', lineIndex: 11, wordStart: 1), [const DafTextRange(1, 12, 15)]);
      expect(index.rangesForSource(sourceIndex: 2, wordStart: 5, wordEnd: 6), [const DafTextRange(2, 6, 10)]);
      expect(index.rangesForSource(ref: 'אחר'), isEmpty);
    });

    test('a page range maps back to source words', () {
      // דהו ... זחט: word 4 of the first span, word 5 of the second
      expect(index.sourcesForRange(const DafTextRange(0, 5, 11)), [DafSourceRange(page.sourceDetails[0], 0, 4, 6)]);
      // a caret inside word 6 (טיכ)
      expect(index.sourcesForRange(const DafTextRange(0, 14, 14)), [DafSourceRange(page.sourceDetails[0], 0, 6, 7)]);
      // a caret at the end of the line is on its last word, as a hit test there answers
      expect(index.sourcesForRange(const DafTextRange(1, 15, 15)), [DafSourceRange(page.sourceDetails[1], 1, 1, 2)]);
      expect(index.sourcesForRange(const DafTextRange(1, 0, 0)), [DafSourceRange(page.sourceDetails[0], 0, 7, 8)]);
      // white space alone touches no word; the mark has no source
      expect(index.sourcesForRange(const DafTextRange(0, 3, 4)), isEmpty);
      expect(index.sourcesForRange(const DafTextRange(0, 7, 8)), isEmpty);
      // two sources in one line
      expect(index.sourcesForRange(const DafTextRange(1, 4, 11)), [
        DafSourceRange(page.sourceDetails[0], 0, 8, 9),
        DafSourceRange(page.sourceDetails[1], 1, 0, 1),
      ]);
      // round trip: the ranges of a source's words map back to them
      for (final r in index.rangesForSource(sourceIndex: 0, wordStart: 4, wordEnd: 7)) {
        for (final s in index.sourcesForRange(r)) {
          expect(s.sourceIndex, 0);
          expect(s.wordStart, greaterThanOrEqualTo(4));
          expect(s.wordEnd, lessThanOrEqualTo(7));
        }
      }
    });
  });
}
