import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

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
    handle.dispose();
  });
}
