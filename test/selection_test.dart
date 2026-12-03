import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

DafElement line(String text, String stream, int order, {String extra = ''}) => DafElement(
  classes: ['line', stream == 'g' ? 'g' : 'r', if (extra.isNotEmpty) extra],
  streamId: stream,
  streamOrder: order,
  runs: [DafRun(text, const [])],
);
DafPage page(List<DafElement> els) =>
    DafPage(tract: 'test', page: '2a', width: 1000, height: 1400, boldEm: 1, leadEm: 1, elements: els);

void main() {
  test('local heading numbers never join unrelated pages', () {
    final a = page([line('כותרת א', 'head:4', 0)]);
    final b = DafPage(
      tract: a.tract,
      page: '2b',
      width: a.width,
      height: a.height,
      boldEm: a.boldEm,
      leadEm: a.leadEm,
      elements: [line('כותרת ב', 'head:4', 0)],
    );
    final c = DafSelectionController(length: 2, loader: (i) async => i == 0 ? a : b);
    addTearDown(c.dispose);
    c.register(0, a);
    c.register(1, b);
    c.begin(0, 0, 0);
    c.extend(1, 0, 5);
    expect(c.extent!.page, 0);
    expect(DafTextIndex.streamFor(a, a.elements[0]), isNot(DafTextIndex.streamFor(b, b.elements[0])));
  });
  testWidgets('opening word obeys physical alignment and viewport reports sub-unit scale', (tester) async {
    final p = page([
      DafElement(
        classes: ['line', 'r', 'dropword'],
        right: 20,
        top: 20,
        width: 40,
        height: 4,
        fontSize: 2,
        dataW: 40,
        justifyContent: 'flex-start',
        runs: [DafRun('פתיחה', const [])],
      ),
      DafElement(
        classes: ['line', 'g', 'dropword'],
        right: 20,
        top: 40,
        width: 40,
        height: 4,
        fontSize: 2,
        dataW: 40,
        justifyContent: 'center',
        runs: [DafRun('פתיחה', const [])],
      ),
    ]);
    final ready = DafPreparedPage.prepare(p);
    expect(ready.layout.items[0].align.name, 'right');
    expect(ready.layout.items[1].align.name, 'center');
    ready.dispose();
    final transform = TransformationController();
    final viewport = DafViewport(controller: transform)..viewportSize = const Size(800, 500);
    transform.value = Matrix4.diagonal3Values(.4, .4, 1);
    expect(viewport.scale, closeTo(.4, .0001));
    viewport.dispose();
    transform.dispose();
  });
  test('logical order beats geometry/element order and locks commentary stream', () async {
    final p = page([line('סוף', 'r', 3), line('גמרא', 'g', 0), line('התחלה', 'r', 0), line('אמצע', 'r', 2)]);
    final c = DafSelectionController(length: 1, loader: (_) async => p);
    addTearDown(c.dispose);
    c.register(0, p);
    c.begin(0, 2, 0);
    c.extend(0, 1, 4);
    expect(c.extent!.element, 2);
    c.extend(0, 0, 3);
    expect(await c.selectedText(), 'התחלה אמצע סוף');
    expect(c.ranges(0).keys.toSet(), {0, 2, 3});
    c.begin(0, 0, 3);
    c.extend(0, 2, 0);
    expect(await c.selectedText(), 'התחלה אמצע סוף');
  });

  test('copy awaits every intermediate page, excludes catchword and keeps niqqud', () async {
    final pages = [
      page([line('שָׁלוֹם', 'g', 0), line('עוד', 'g', 1, extra: 'catch')]),
      page([line('אמצע', 'g', 0), line('זר', 'r', 0)]),
      page([line('סוף', 'g', 0)]),
    ];
    final wait = Completer<DafPage>();
    final c = DafSelectionController(length: 3, loader: (i) => i == 1 ? wait.future : Future.value(pages[i]));
    addTearDown(c.dispose);
    c.register(0, pages[0]);
    c.register(2, pages[2]);
    c.begin(0, 0, 0);
    c.extend(2, 0, 3);
    var completed = false;
    final copy = c.selectedText().then((s) {
      completed = true;
      return s;
    });
    await Future<void>.delayed(Duration.zero);
    expect(completed, false);
    expect(c.anchor!.page, 0);
    wait.complete(pages[1]);
    expect(await copy, 'שָׁלוֹם אמצע סוף');
  });

  test('failed intermediate loading rejects copy instead of returning a partial selection', () async {
    final p = page([line('מילה', 'g', 0)]);
    final c = DafSelectionController(length: 3, loader: (_) => Future.error(StateError('load failed')));
    addTearDown(c.dispose);
    c.register(0, p);
    c.register(2, p);
    c.begin(0, 0, 0);
    c.extend(2, 0, 4);
    await expectLater(c.selectedText(), throwsStateError);
    expect(c.anchor!.page, 0);
  });

  test('selection endpoints survive text-index eviction and page re-preparation', () async {
    final pages = List.generate(30, (i) => page([line('מילה$i', 'mg:rc', 0)]));
    final c = DafSelectionController(length: 30, loader: (i) async => pages[i]);
    addTearDown(c.dispose);
    c.register(0, pages[0]);
    c.register(29, pages[29]);
    c.begin(0, 0, 0);
    c.extend(29, 0, pages[29].elements[0].text.length);
    for (var i = 1; i < 29; i++) {
      c.register(i, pages[i]);
    }
    c.register(0, pages[0]);
    final text = await c.selectedText();
    expect(text.split(' ').length, 30);
    expect(text, startsWith('מילה0 '));
    expect(text, endsWith('מילה29'));
  });

  test('whole graphemes and words, including niqqud and supplementary characters', () {
    const text = 'שָׁלוֹם 12 😀';
    expect(DafTextIndex.boundary(text, 1), 0);
    expect(DafTextIndex.boundary(text, 1, after: true), 3);
    expect(DafTextIndex.boundary(text, text.length - 1), text.length - 2);
    final p = page([line(text, 'g', 0)]);
    final c = DafSelectionController(length: 1, loader: (_) async => p);
    addTearDown(c.dispose);
    c.register(0, p);
    c.begin(0, 0, 1, word: true);
    expect(c.anchor!.offset, 0);
    expect(c.extent!.offset, 7);
  });

  test('optional stream metadata parses and older files still expose streams', () {
    final p = DafPage.fromJson({
      'v': 1,
      'tract': 'test',
      'page': '2a',
      'w': 1000,
      'h': 1400,
      'boldEm': 1,
      'leadEm': 1,
      'els': [
        {
          'c': ['line', 'r'],
          'si': 'r',
          'so': 9,
          'runs': [
            ['abc', []],
          ],
        },
        {
          'c': ['line', 'mg'],
          'dk': 'rc',
          'runs': [
            ['def', []],
          ],
        },
      ],
    });
    expect(p.elements[0].streamOrder, 9);
    expect(p.elements[1].selectionStream, 'mg:rc');
  });
}
