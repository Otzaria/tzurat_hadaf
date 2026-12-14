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
    // without Shift an arrow collapses it to its end (forward) or its start
    expect(selection.moveFocus(DafTextGranularity.word, forward: true, extend: false), isTrue);
    expect(selection.selectedPage, isNull);
    (int, int, int) at(DafTextPosition? p) => (p!.page, p.element, p.offset);
    expect((at(selection.anchor), at(selection.extent)), (at(before.$2), at(before.$2)));
    expect(selection.stream, isNotNull);
    selection.selectPage(0);
    expect(selection.moveFocus(DafTextGranularity.character, forward: false, extend: false), isTrue);
    expect((at(selection.anchor), at(selection.extent)), (at(before.$1), at(before.$1)));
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
}
