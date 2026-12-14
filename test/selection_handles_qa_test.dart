import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

void main() {
  testWidgets('selection start handle follows a nonzero RTL text boundary', (t) async {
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
          runs: [DafRun('אבגדהוזח', const [])],
        ),
      ],
    );
    final page = DafPreparedPage.prepare(data);
    final selection = DafSelectionController(length: 1, loader: (_) async => data);
    selection.register(0, data);
    selection.begin(0, 0, 3);
    selection.extend(0, 0, 7);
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
    final handle = t
        .widgetList<Positioned>(find.byType(Positioned))
        .where((p) => p.child is Semantics && (p.child as Semantics).properties.label == 'תחילת הבחירה')
        .single;
    final nextGlyph = page.boxesForRange(0, 3, 4).single;
    expect(handle.left! + 12, closeTo(nextGlyph.right * .5, .01));
  });
}
