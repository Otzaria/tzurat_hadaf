// What selecting costs and copies: registering a page once, the copied text without reference marks,
// and a selection layer that follows the selection without rebuilding the page.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

DafPage _page() => DafPage.fromJson({
  'v': 1,
  'tract': 'test',
  'page': '2a',
  'w': 1000,
  'h': 1400,
  'boldEm': 1,
  'leadEm': 1,
  'els': [
    {
      'c': ['line', 'g'],
      'si': 'g',
      'so': 0,
      'runs': [
        ['אמר רב', <String>[]],
        [
          'א',
          ['mk'],
        ],
        [' הונא', <String>[]],
      ],
    },
    {
      'c': ['line', 'g'],
      'si': 'g',
      'so': 1,
      'runs': [
        [
          'ב',
          ['mk'],
        ],
        ['מתני׳', <String>[]],
      ],
    },
  ],
});

void main() {
  test('registering the same page again keeps its index', () {
    final page = _page();
    final c = DafSelectionController(length: 1, loader: (_) async => page);
    c.register(0, page);
    final index = c.indexOf(0);
    c.register(0, page);
    expect(c.indexOf(0), same(index));
    // another page object (a reload) is indexed anew
    c.register(0, _page());
    expect(c.indexOf(0), isNot(same(index)));
    expect(page.elements.first.text, same(page.elements.first.text));
  });

  test('the copied text leaves the reference marks out unless asked', () async {
    final page = _page();
    final c = DafSelectionController(length: 1, loader: (_) async => page);
    c.register(0, page);
    c.selectAll(0);
    expect(c.selectedTextNow(), 'אמר רב הונא מתני׳');
    expect(await c.selectedText(), 'אמר רב הונא מתני׳');
    expect(c.selectedTextNow(includeMarks: true), 'אמר רבא הונא במתני׳');
    expect(await c.selectedText(includeMarks: true), 'אמר רבא הונא במתני׳');
    // a selection of a mark alone keeps it
    c.begin(0, 0, 6);
    c.extend(0, 0, 7);
    expect(c.selectedTextNow(), 'א');
    // part of a line: the mark inside it goes
    c.begin(0, 0, 4);
    c.extend(0, 0, 10);
    expect(c.selectedTextNow(), 'רב הו');
  });

  testWidgets('a selection change repaints the selection layer, not the page', (tester) async {
    if (fontsAvailable) await tester.runAsync(loadFonts);
    final prepared = DafPreparedPage.prepare(fixture(fixtureStems().first));
    addTearDown(prepared.dispose);
    final selection = DafSelectionController(length: 1, loader: (_) async => prepared.page);
    addTearDown(selection.dispose);
    selection.register(0, prepared.page);
    await tester.pumpWidget(
      testApp(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 500,
            height: 800,
            child: DafSelectablePage(page: prepared, index: 0, selection: selection, onHandleDrag: (_, _) {}),
          ),
        ),
      ),
    );
    final view = tester.renderObject<RenderDafPage>(find.byType(DafPageView));
    final layer = find.descendant(of: find.byType(IgnorePointer), matching: find.byType(CustomPaint));
    CustomPainter painter() => tester.widget<CustomPaint>(layer.first).painter!;
    final empty = painter();
    final element = selection.indexOf(0)!.streams.values.first.first.element;
    selection.begin(0, element, 0);
    selection.extend(0, element, 4);
    await tester.pump();
    expect(view.debugNeedsPaint, isFalse);
    final first = painter();
    expect(first.shouldRepaint(empty), isTrue);
    // the same ranges again (a pointer move within a letter) need no repaint
    selection.extend(0, element, 4);
    await tester.pump();
    expect(painter().shouldRepaint(first), isFalse);
    selection.extend(0, element, 2);
    await tester.pump();
    expect(painter().shouldRepaint(first), isTrue);
  });
}
