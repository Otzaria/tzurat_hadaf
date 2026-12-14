import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

DafPage sourcedPage() => DafPage.fromJson({
  'v': 1,
  'tract': 'test',
  'page': '2a',
  'w': 1000,
  'h': 1400,
  'boldEm': 1,
  'leadEm': 1,
  'srcs': [
    {'ref': 'גמרא, ב., א', 'title': 'גמרא', 'lineIndex': 10},
  ],
  'els': [
    {
      'c': ['line', 'g'],
      'r': 10,
      't': 10,
      'w': 70,
      'h': 3,
      'fs': 2,
      'si': 'g',
      'so': 0,
      'runs': [
        [
          'אבג דהו',
          <String>[],
          [0, 5],
        ],
        [
          'א',
          ['mk'],
        ],
        [' זחט', <String>[]],
      ],
    },
  ],
});

void main() {
  testWidgets('a hit tells the run, its source word, marks and whether it is over text', (tester) async {
    final data = sourcedPage();
    final page = DafPreparedPage.prepare(data);
    addTearDown(page.dispose);

    final second = page.boxesForRange(0, 5, 6).single.center; // ה, the second word of the run
    final hit = page.hitTest(second)!;
    expect(hit.run, 0);
    expect(hit.runText, 'אבג דהו');
    expect(hit.isMark, isFalse);
    expect(hit.isOverText, isTrue);
    expect(hit.runSource!.firstWord, 5);
    expect(hit.source!.ref, 'גמרא, ב., א');
    expect(hit.source!.lineIndex, 10);
    expect(hit.sourceWord, 6);

    final first = page.hitTest(page.boxesForRange(0, 1, 2).single.center)!;
    expect(first.sourceWord, 5);

    final mark = page.hitTest(page.boxesForRange(0, 7, 8).single.center)!;
    expect(mark.isMark, isTrue);
    expect(mark.runText, 'א');
    expect(mark.offset, 7);
    expect(mark.isOverText, isTrue);
    expect(mark.source, isNull);
    expect(mark.sourceWord, isNull);

    final unsourced = page.hitTest(page.boxesForRange(0, 9, 10).single.center)!;
    expect(unsourced.run, 2);
    expect(unsourced.source, isNull);

    // the line is right-aligned in a wider box: its left part is empty room
    final box = page.elementRect(0)!;
    final empty = page.hitTest(Offset(box.left + 2, box.center.dy))!;
    expect(empty.element, 0);
    expect(empty.isOverText, isFalse);
  });

  testWidgets('DafSelectablePage passes its page label and handle labels to screen readers', (tester) async {
    final data = sourcedPage();
    final page = DafPreparedPage.prepare(data);
    final selection = DafSelectionController(length: 1, loader: (_) async => data)..register(0, data);
    addTearDown(page.dispose);
    addTearDown(selection.dispose);
    selection.begin(0, 0, 0);
    selection.extend(0, 0, 3);
    Widget host({String? label, String? anchor, String? extent}) => Directionality(
      textDirection: TextDirection.rtl,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 500,
          height: 700,
          child: anchor == null
              ? DafSelectablePage(page: page, index: 0, selection: selection, onHandleDrag: (_, _) {})
              : DafSelectablePage(
                  page: page,
                  index: 0,
                  selection: selection,
                  onHandleDrag: (_, _) {},
                  semanticsLabel: label,
                  anchorHandleLabel: anchor,
                  extentHandleLabel: extent!,
                ),
        ),
      ),
    );

    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host());
    expect(find.bySemanticsLabel('תחילת הבחירה'), findsOneWidget);
    expect(find.bySemanticsLabel('סוף הבחירה'), findsOneWidget);

    await tester.pumpWidget(host(label: 'ברכות ב ע"א', anchor: 'Selection start', extent: 'Selection end'));
    expect(find.bySemanticsLabel('Selection start'), findsOneWidget);
    expect(find.bySemanticsLabel('Selection end'), findsOneWidget);
    expect(find.bySemanticsLabel('תחילת הבחירה'), findsNothing);
    expect(find.bySemanticsLabel('ברכות ב ע"א'), findsOneWidget);
    expect(tester.renderObject<RenderDafPage>(find.byType(DafPageView)).semanticsLabel, 'ברכות ב ע"א');

    // a whole-page selection has no single end to drag: no handles
    selection.selectPage(0);
    await tester.pump();
    expect(selection.hasSelection, isTrue);
    expect(find.bySemanticsLabel('Selection start'), findsNothing);
    expect(find.bySemanticsLabel('Selection end'), findsNothing);
    final before = (selection.anchor, selection.extent);
    selection.extend(0, 0, 2);
    selection.extendGlyph(0, 0, 2);
    expect(selection.moveFocus(DafTextGranularity.word, forward: true), isFalse);
    expect((selection.anchor, selection.extent), before);
    // without Shift an arrow collapses it to the end (forward) or the start of the page's first stream
    expect(selection.moveFocus(DafTextGranularity.word, forward: true, extend: false), isTrue);
    expect(selection.selectedPage, isNull);
    final main = selection.indexOf(0)!.streams.values.first;
    (int, int, int) at(DafTextPosition? p) => (p!.page, p.element, p.offset);
    expect(selection.stream, main.first.stream);
    final end = (0, main.last.element, main.last.text.length);
    expect((at(selection.anchor), at(selection.extent)), (end, end));
    selection.selectPage(0);
    expect(selection.moveFocus(DafTextGranularity.character, forward: false, extend: false), isTrue);
    expect((at(selection.anchor), at(selection.extent)), ((0, main.first.element, 0), (0, main.first.element, 0)));
    handle.dispose();
  });

  testWidgets('the handles take the given color, else the ambient cursor color', (tester) async {
    final data = sourcedPage();
    final page = DafPreparedPage.prepare(data);
    final selection = DafSelectionController(length: 1, loader: (_) async => data)..register(0, data);
    addTearDown(page.dispose);
    addTearDown(selection.dispose);
    selection.begin(0, 0, 0);
    selection.extend(0, 0, 3);
    Future<Set<Color?>> colors(Widget child) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.rtl,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 500, height: 700, child: child),
          ),
        ),
      );
      return {
        for (final c in tester.widgetList<Container>(find.byType(Container))) (c.decoration as BoxDecoration?)?.color,
      };
    }

    const green = Color(0xFF00FF00), blue = Color(0xFF0000FF);
    expect(
      await colors(
        DafSelectablePage(page: page, index: 0, selection: selection, onHandleDrag: (_, _) {}, color: green),
      ),
      {green},
    );
    // the selection is painted at 28% of the color's own alpha
    await colors(
      DafSelectablePage(
        page: page,
        index: 0,
        selection: selection,
        onHandleDrag: (_, _) {},
        color: const Color(0x8000FF00),
      ),
    );
    final painter = tester.widgetList<CustomPaint>(find.byType(CustomPaint)).map((w) => w.painter).nonNulls.single;
    expect(((painter as dynamic).color as Color).a, closeTo(0x80 / 255 * .28, 1e-6));
    expect(
      await colors(
        DefaultSelectionStyle(
          cursorColor: blue,
          child: DafSelectablePage(page: page, index: 0, selection: selection, onHandleDrag: (_, _) {}),
        ),
      ),
      {blue},
    );
  });

  testWidgets('the text under the point wins over another element\'s empty box, also outside its own box', (
    tester,
  ) async {
    DafElement line(double top, double width, String text, String stream) => DafElement(
      classes: const ['line', 'g'],
      right: 10,
      top: top,
      width: width,
      height: 3,
      fontSize: 2,
      streamId: stream,
      runs: [DafRun(text, const [])],
    );
    final data = DafPage(
      tract: 'test',
      page: '2a',
      width: 1000,
      height: 1400,
      boldEm: 1,
      leadEm: 1,
      elements: [
        line(10, 70, 'אב', 'a'), // short text, right-aligned in a wide box
        line(10.2, 70, 'גדהוז חטיכל מנסעפ צקרשת אבגדה', 'b'),
        line(30, 5, 'אבגדה וזחטי כלמנס עפצקר', 'c'), // text wider than its box
      ],
    );
    final page = DafPreparedPage.prepare(data);
    addTearDown(page.dispose);
    final a = page.elementRect(0)!, b = page.elementRect(1)!;
    final last = page.boxesForRange(1, 28, 29).single;
    final p = Offset(last.center.dx, a.center.dy.clamp(last.top + 0.5, last.bottom - 0.5));
    expect(a.contains(p) && (a.center.dy - p.dy).abs() < (b.center.dy - p.dy).abs(), isTrue);
    final hit = page.hitTest(p)!;
    expect(hit.element, 1);
    expect(hit.offset, 28);
    expect(hit.isOverText, isTrue);
    // the short line still answers on its own text
    expect(page.hitTest(page.boxesForRange(0, 0, 1).single.center)!.element, 0);

    final c = page.elementRect(2)!;
    final outside = page.boxesForRange(2, 20, 21).single;
    expect(c.contains(outside.center), isFalse);
    final overflow = page.hitTest(outside.center)!;
    expect(overflow.element, 2);
    expect(overflow.offset, 20);
    expect(overflow.isOverText, isTrue);
  });

  test('a tall run raises no line over the blank room of the element above', () {
    final page = DafPreparedPage.prepare(fixture('ברכות__ב-ב'));
    addTearDown(page.dispose);
    // off every glyph, in the header's box: answered as before the text priority
    expect(page.hitTest(const Offset(507.5, 36.5))?.element, 178);
  });

  group('text priority', () {
    DafElement line(double top, double width, List<DafRun> runs, {String stream = 'g'}) => DafElement(
      classes: const ['line', 'g'],
      right: 10,
      top: top,
      width: width,
      height: 3,
      fontSize: 2,
      streamId: stream,
      runs: runs,
    );
    DafPreparedPage prepare(List<DafElement> els) {
      final page = DafPreparedPage.prepare(
        DafPage(tract: 't', page: 'p', width: 1000, height: 1400, boldEm: 1, leadEm: 1, elements: els),
      );
      addTearDown(page.dispose);
      return page;
    }

    test('a tall run does not raise the rest of its line over the element above', () {
      final page = prepare([
        line(10, 70, [const DafRun('אב', [])], stream: 'a'),
        line(13, 70, [
          const DafRun('א', ['cap']),
          const DafRun('בגדהו זחטיכ למנסע', []),
        ]),
      ]);
      final cap = page.boxesForRange(1, 0, 1).single, rest = page.boxesForRange(1, 10, 11).single;
      final above = page.elementRect(0)!;
      final p = Offset(rest.center.dx, (cap.top + rest.top) / 2);
      // in the cap's height, above the rest of the line, inside the box of the line above
      expect(cap.top < p.dy && p.dy < rest.top && above.contains(p) && !page.elementRect(1)!.contains(p), isTrue);
      expect(page.hitTest(p)?.element, 0);
      expect(page.hitTest(p)?.isOverText, isFalse);
    });

    test('a line whose text is wider than its box paints only where that text is', () {
      final page = prepare([
        line(30, 5, [const DafRun('אבגדה וזחטי כלמנס עפצקר', [])]),
      ]);
      final text = page.boxesForRange(0, 0, 23).reduce((a, b) => a.expandToInclude(b));
      expect(text.left, lessThan(page.elementRect(0)!.left - 50));
      void paint(Rect visible) {
        final rec = ui.PictureRecorder();
        page.paintPage(Canvas(rec), Offset.zero & page.size, visible: visible);
        rec.endRecording().dispose();
      }

      // just left of the text, outside the box: nothing there to paint
      paint(Rect.fromLTRB(text.left - 12, text.top, text.left - 2, text.bottom));
      expect(page.lastPaintedCount, 0);
      paint(Rect.fromLTRB(text.left, text.top + 2, text.left + 20, text.top + 4));
      expect(page.lastPaintedCount, 1);
    });

    test('a raised mark wins over the text of the line it reaches into', () {
      final page = prepare([
        line(10, 70, [const DafRun('אבגדהו זחטיכל מנסעפצ קרשתאב גדהוזח', [])], stream: 'a'),
        line(11.15, 70, [
          const DafRun('א', ['mk']),
          const DafRun('בגדהו זחטיכ', []),
        ]),
      ]);
      final mark = page.boxesForRange(1, 0, 1).single;
      final hits = [
        for (final r in page.boxesForRange(0, 0, 34))
          if (r.overlaps(mark)) r.intersect(mark),
      ];
      expect(hits, isNotEmpty, reason: 'the mark must reach into the text above');
      final p = hits.first.center;
      // nearer the line above, whose glyphs are under the point too
      expect((page.elementRect(0)!.center.dy - p.dy).abs() < (page.elementRect(1)!.center.dy - p.dy).abs(), isTrue);
      final hit = page.hitTest(p)!;
      expect((hit.element, hit.isMark), (1, true));
    });
  });
}
