import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

DafElement line(String text, String stream, int order, {List<DafRun>? runs}) => DafElement(
  classes: ['line', stream == 'g' ? 'g' : 'r'],
  streamId: stream,
  streamOrder: order,
  runs: runs ?? [DafRun(text, const [])],
);

DafPage page(List<DafElement> els, {String name = '2a', List<DafTextSource> sources = const []}) => DafPage(
  tract: 'test',
  page: name,
  width: 1000,
  height: 1400,
  boldEm: 1,
  leadEm: 1,
  elements: els,
  sourceDetails: sources,
);

void main() {
  final p0 = page([
    line('תנו רבנן', 'g', 0),
    line('פירוש', 'r', 0),
    line('מאימתי קורין', 'g', 1),
    line('את שמע', 'g', 2),
  ]);
  final p1 = page([line('בערבין משעה', 'g', 0)], name: '2b');

  DafSelectionController controller() {
    final c = DafSelectionController(length: 2, loader: (i) async => i == 0 ? p0 : p1);
    c.register(0, p0);
    c.register(1, p1);
    addTearDown(c.dispose);
    return c;
  }

  String sel(DafSelectionController c) => '${c.start!.element}:${c.start!.offset}-${c.end!.element}:${c.end!.offset}';

  test('word, line and paragraph at a point', () async {
    final c = controller();
    c.selectWordAt(0, 2, 2);
    expect(await c.selectedText(), 'מאימתי');
    c.selectLineAt(0, 2);
    expect(await c.selectedText(), 'מאימתי קורין');
    expect(c.stream, 'g');

    const a = DafTextSource(ref: 'א', lineIndex: 1), b = DafTextSource(ref: 'ב', lineIndex: 2);
    final sourced = page(
      [
        line(
          '',
          'g',
          0,
          runs: [const DafRun('אחת שתים', [], DafRunSource(0, 0)), const DafRun(' שלש', [], DafRunSource(1, 0))],
        ),
        line('', 'g', 1, runs: [const DafRun('ארבע חמש', [], DafRunSource(1, 1))]),
        line('', 'g', 2, runs: [const DafRun('שש', [])]),
      ],
      sources: [a, b],
    );
    final s = DafSelectionController(length: 1, loader: (_) async => sourced)..register(0, sourced);
    addTearDown(s.dispose);
    s.selectParagraphAt(0, 1, 2);
    expect(await s.selectedText(), 'שלש ארבע חמש');
    expect((await s.selectedSources()).single.ref, 'ב');
    s.selectParagraphAt(0, 0, 12); // at the line end: its last character's paragraph
    expect(await s.selectedText(), 'שלש ארבע חמש');
    s.selectParagraphAt(0, 2, 0); // no source: the line
    expect(await s.selectedText(), 'שש');
  });

  test('select all in a stream and the whole page', () async {
    final c = controller();
    c.selectAll(0);
    expect(c.stream, 'g');
    expect(await c.selectedText(), 'תנו רבנן מאימתי קורין את שמע');
    c.selectAll(0, stream: 'r');
    expect(await c.selectedText(), 'פירוש');
    c.selectPage(0);
    expect(c.selectedPage, 0);
    expect(c.stream, isNull);
    expect(c.hasSelection, isTrue);
    expect(c.ranges(0).keys.toSet(), {0, 1, 2, 3});
    expect(c.ranges(1), isEmpty);
    expect(await c.selectedText(), 'תנו רבנן מאימתי קורין את שמע\nפירוש');
    expect(c.moveFocus(DafTextGranularity.character, forward: true), isFalse);
    c.begin(0, 0, 0);
    expect(c.selectedPage, isNull);
    c.selectPage(0);
    c.clear();
    expect(c.selectedPage, isNull);
    expect(c.hasSelection, isFalse);
  });

  test('moveFocus by character, word, line and boundaries in reading order', () async {
    final c = controller();
    c.begin(0, 0, 0);
    expect(c.moveFocus(DafTextGranularity.character, forward: true), isTrue);
    expect(sel(c), '0:0-0:1');
    expect(c.moveFocus(DafTextGranularity.word, forward: true), isTrue);
    expect(sel(c), '0:0-0:3');
    c.moveFocus(DafTextGranularity.word, forward: true);
    expect(sel(c), '0:0-0:8');
    // the end of a line goes on to the next line of the stream, skipping the commentary
    c.moveFocus(DafTextGranularity.word, forward: true);
    expect(sel(c), '0:0-2:6');
    c.moveFocus(DafTextGranularity.word, forward: false);
    expect(sel(c), '0:0-2:0');
    c.moveFocus(DafTextGranularity.character, forward: false);
    expect(sel(c), '0:0-0:8');
    expect(await c.selectedText(), 'תנו רבנן');
    c.moveFocus(DafTextGranularity.line, forward: true);
    expect(sel(c), '0:0-2:8');
    c.moveFocus(DafTextGranularity.lineBoundary, forward: true);
    expect(sel(c), '0:0-2:12');
    c.moveFocus(DafTextGranularity.stream, forward: true);
    expect(sel(c), '0:0-3:6');
    // to the next registered page
    expect(c.moveFocus(DafTextGranularity.character, forward: true), isTrue);
    expect(c.extent!.page, 1);
    expect(await c.selectedText(), 'תנו רבנן מאימתי קורין את שמע');
    c.moveFocus(DafTextGranularity.word, forward: true);
    expect(await c.selectedText(), 'תנו רבנן מאימתי קורין את שמע בערבין');
    // backward past the anchor; start/end stay ordered
    c.begin(0, 2, 7);
    c.moveFocus(DafTextGranularity.word, forward: false);
    c.moveFocus(DafTextGranularity.word, forward: false);
    expect(sel(c), '0:4-2:7');
    expect(c.anchor!.offset, 7);
    // a move without extend collapses the selection
    c.moveFocus(DafTextGranularity.lineBoundary, forward: false, extend: false);
    expect(c.hasSelection, isFalse);
    expect(sel(c), '0:0-0:0');
    expect(c.moveFocus(DafTextGranularity.character, forward: false), isFalse);
    // nikud stays with its letter
    final n = page([line('שָׁלוֹם', 'g', 0)]);
    final d = DafSelectionController(length: 1, loader: (_) async => n)..register(0, n);
    addTearDown(d.dispose);
    d.begin(0, 0, 0);
    d.moveFocus(DafTextGranularity.character, forward: true);
    expect(await d.selectedText(), 'שָׁ');
  });

  test('selectedTextNow and selectedSourcesNow answer from registered pages, like the async ones', () async {
    const a = DafTextSource(ref: 'א'), b = DafTextSource(ref: 'ב');
    final sourced = page(
      [
        line('', 'g', 0, runs: [const DafRun('תנו רבנן', [], DafRunSource(0, 0))]),
        line('', 'r', 0, runs: [const DafRun('פירוש', [], DafRunSource(1, 0))]),
      ],
      sources: [a, b],
    );
    final next = page([line('בערבין', 'g', 0)], name: '2b');
    final c = DafSelectionController(length: 3, loader: (i) async => i == 0 ? sourced : next);
    addTearDown(c.dispose);
    c.register(0, sourced);
    expect(c.selectedTextNow(), '');
    expect(c.selectedSourcesNow(), isEmpty);

    c.begin(0, 0, 0);
    c.extend(0, 0, 3);
    expect(c.selectedTextNow(), 'תנו');
    expect(c.selectedSourcesNow()!.map((s) => s.ref), ['א']);

    // the whole page: every stream, every source
    c.selectPage(0);
    expect(c.selectedTextNow(), 'תנו רבנן\nפירוש');
    expect(c.selectedTextNow(), await c.selectedText());
    expect(c.selectedSourcesNow()!.map((s) => s.ref), ['א', 'ב']);
    expect((await c.selectedSources()).map((s) => s.ref), ['א', 'ב']);

    // across page 1, which is not registered: null now, loaded by the async ones
    c.register(2, next);
    c.begin(0, 0, 4);
    c.extend(2, 0, 6);
    expect(c.selectedTextNow(), isNull);
    expect(c.selectedSourcesNow(), isNull);
    expect(await c.selectedText(), 'רבנן בערבין בערבין');
    expect((await c.selectedSources()).map((s) => s.ref), ['א']);
  });

  test('a selection ending at a line\'s start leaves that line\'s source out; a caret at a line end has it', () async {
    const a = DafTextSource(ref: 'א'), b = DafTextSource(ref: 'ב');
    final two = page(
      [
        line('', 'g', 0, runs: [const DafRun('תנו רבנן', [], DafRunSource(0, 0))]),
        line('', 'g', 1, runs: [const DafRun('מאימתי', [], DafRunSource(1, 0))]),
      ],
      sources: [a, b],
    );
    final c = DafSelectionController(length: 1, loader: (_) async => two)..register(0, two);
    addTearDown(c.dispose);
    List<String> refs(List<DafTextSource>? s) => [for (final x in s!) x.ref];

    c.begin(0, 0, 0);
    c.extend(0, 1, 0);
    expect(refs(c.selectedSourcesNow()), ['א']);
    expect(refs(await c.selectedSources()), ['א']);
    c.begin(0, 0, 0);
    expect(c.moveFocus(DafTextGranularity.lineBoundary, forward: true), isTrue);
    expect(c.moveFocus(DafTextGranularity.character, forward: true), isTrue);
    expect(refs(c.selectedSourcesNow()), ['א']);

    // a caret at the end of a line stands on its last character, as sourcesForRange answers
    c.begin(0, 0, 8);
    expect(c.hasSelection, isFalse);
    expect(refs(c.selectedSourcesNow()), ['א']);
    expect(c.indexOf(0)!.sourcesForRange(const DafTextRange(0, 8, 8)).map((r) => r.source.ref), ['א']);
  });

  test('the async answers are for the selection at the call', () async {
    final c = DafSelectionController(length: 2, loader: (i) async => i == 0 ? p0 : p1)..register(0, p0);
    addTearDown(c.dispose);
    c.begin(0, 0, 0);
    c.extend(0, 0, 3);
    final text = c.selectedText();
    c.clear();
    expect(await text, 'תנו');
  });

  test('an arrow without Shift collapses a page selection into the main text, not a margin note', () {
    final data = fixture('ברכות__ב-א');
    final c = DafSelectionController(length: 1, loader: (_) async => data)..register(0, data);
    addTearDown(c.dispose);
    c.selectPage(0);
    expect(c.moveFocus(DafTextGranularity.character, forward: true, extend: false), isTrue);
    expect(c.stream, 'g');
    final g = c.indexOf(0)!.streams['g']!;
    expect((c.extent!.element, c.extent!.offset), (g.last.element, g.last.text.length));
  });
}
