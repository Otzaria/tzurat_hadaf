import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

void main() {
  for (final reverse in [false, true]) {
    for (final numbers in [false, true]) {
      testWidgets('handles follow ${reverse ? "reverse" : "forward"} ${numbers ? "numeric" : "RTL"} boundaries', (
        t,
      ) async {
        final text = numbers ? 'אבג 1234 דה' : 'אבגדהוזח';
        final lo = numbers ? 4 : 3;
        const hi = 7;
        final data = DafPage(
          tract: 'test',
          page: '2a',
          width: 1000,
          height: 1400,
          boldEm: 1,
          leadEm: 1,
          elements: [
            DafElement(
              classes: ['line', 'g'],
              right: 10,
              top: 10,
              width: 70,
              height: 3,
              fontSize: 2,
              runs: [DafRun(text, const [])],
            ),
          ],
        );
        final page = DafPreparedPage.prepare(data);
        final selection = DafSelectionController(length: 1, loader: (_) async => data);
        selection.register(0, data);
        selection.begin(0, 0, reverse ? hi : lo);
        selection.extend(0, 0, reverse ? lo : hi);
        addTearDown(page.dispose);
        addTearDown(selection.dispose);
        await t.pumpWidget(
          testApp(
            Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 500,
                height: 700,
                child: DafSelectablePage(page: page, index: 0, selection: selection, onHandleDrag: (_, _) {}),
              ),
            ),
          ),
        );
        double handleX(String label) =>
            t
                .widgetList<Positioned>(find.byType(Positioned))
                .singleWhere((p) => p.child is Semantics && (p.child as Semantics).properties.label == label)
                .left! +
            12;
        final first = page.boxesForRange(0, lo, lo + 1).single;
        final last = page.boxesForRange(0, hi - 1, hi).single;
        final startX = (numbers ? first.left : first.right) * .5;
        final endX = (numbers ? last.right : last.left) * .5;
        expect(handleX(reverse ? 'סוף הבחירה' : 'תחילת הבחירה'), closeTo(startX, .01));
        expect(handleX(reverse ? 'תחילת הבחירה' : 'סוף הבחירה'), closeTo(endX, .01));
      });
    }
  }

  testWidgets('caret preserves niqqud clusters and the terminal RTL boundary', (t) async {
    const text = 'שָׁלוֹם';
    final data = DafPage(
      tract: 'test',
      page: '2a',
      width: 1000,
      height: 1400,
      boldEm: 1,
      leadEm: 1,
      elements: [
        DafElement(
          classes: ['line', 'g'],
          right: 10,
          top: 10,
          width: 70,
          height: 3,
          fontSize: 2,
          runs: [DafRun(text, const [])],
        ),
      ],
    );
    final page = DafPreparedPage.prepare(data);
    addTearDown(page.dispose);
    expect(page.caretRect(0, 1), page.caretRect(0, 0));
    final last = page.boxesForRange(0, text.length - 1, text.length).last;
    expect(page.caretRect(0, text.length)!.left, closeTo(last.left, .01));
  });
}
