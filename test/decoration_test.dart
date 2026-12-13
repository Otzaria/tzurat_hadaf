import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

const fonts = DafFonts(square: 'Ahem', rashi: 'Ahem', title: 'Ahem', fallback: []);
const paper = Color(0xFFFFFFFF), ink = Color(0xFF000000);
const yellow = Color(0xFFFFFF00), red = Color(0xFFFF0000);

DafPage twoLines() => DafPage(
  tract: 'test',
  page: '2a',
  width: 400,
  height: 560,
  boldEm: 1,
  leadEm: 1,
  elements: [
    for (final (top, text) in [(10.0, 'אבג דהו זחט'), (20.0, 'טיכ למנ')])
      DafElement(
        classes: const ['line', 'g'],
        right: 10,
        top: top,
        width: 70,
        height: 4,
        fontSize: 4,
        streamId: 'g',
        streamOrder: top.toInt(),
        runs: [DafRun(text, const [])],
      ),
  ],
);

DafPreparedPage prepare() => DafPreparedPage.prepare(
  twoLines(),
  style: const DafStyle(fonts: fonts, paper: paper, ink: ink),
  layoutWidth: 400,
);

Future<ByteData> render(WidgetTester tester, DafPreparedPage page, {List<DafDecoration>? decorations}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const dst = Rect.fromLTWH(0, 0, 400, 560);
  if (decorations == null) {
    page.paintPage(canvas, dst);
  } else {
    page.paintPage(canvas, dst, decorations: decorations);
  }
  final picture = recorder.endRecording();
  final data = await tester.runAsync(() async {
    final image = await picture.toImage(400, 560);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    image.dispose();
    return bytes;
  });
  picture.dispose();
  return data!;
}

Color pixel(ByteData data, Offset p) {
  final i = (p.dy.floor() * 400 + p.dx.floor()) * 4;
  return Color.fromARGB(data.getUint8(i + 3), data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
}

void main() {
  testWidgets('decoration rects: fill boxes, underline bars and outlined stretches', (tester) async {
    final page = prepare();
    addTearDown(page.dispose);
    const range = DafTextRange(0, 2, 9);
    final boxes = page.boxesForRange(0, 2, 9);
    expect(page.decorationRects(const DafDecoration(range: range, color: yellow)), boxes);

    final outline = page.decorationRects(
      const DafDecoration(range: range, color: red, style: DafDecorationStyle.outline),
    );
    final union = boxes.reduce((a, b) => a.expandToInclude(b));
    expect(outline, [union]);

    final under = page.decorationRects(
      const DafDecoration(range: range, color: red, style: DafDecorationStyle.underline),
    );
    expect(under.length, 1);
    expect(under.single.left, closeTo(union.left, 1e-6));
    expect(under.single.right, closeTo(union.right, 1e-6));
    expect(under.single.height, lessThan(union.height / 4));
    expect(under.single.top, greaterThan(union.center.dy));
    expect(under.single.bottom, lessThanOrEqualTo(union.bottom + 1e-6));

    expect(page.decorationRects(const DafDecoration(range: DafTextRange(5, 0, 1), color: red)), isEmpty);
  });

  testWidgets('decorations paint under or over the ink; none paint exactly as before', (tester) async {
    final page = prepare();
    addTearDown(page.dispose);
    final plain = await render(tester, page);
    final empty = await render(tester, page, decorations: const []);
    expect(empty.buffer.asUint8List(), plain.buffer.asUint8List());

    // the space between the first two words is paper; a glyph is ink
    final space = page.boxesForRange(0, 3, 4).single.center;
    final box = page.boxesForRange(0, 1, 2).single;
    Offset? glyph;
    for (var y = box.top.ceil(); y < box.bottom && glyph == null; y++) {
      for (var x = box.left.ceil(); x < box.right && glyph == null; x++) {
        if (pixel(plain, Offset(x + .5, y + .5)) == ink) glyph = Offset(x + .5, y + .5);
      }
    }
    expect(pixel(plain, space), paper);
    expect(glyph, isNotNull, reason: 'no ink in the glyph box');

    const range = DafTextRange(0, 0, 7);
    final below = await render(
      tester,
      page,
      decorations: const [DafDecoration(range: range, color: yellow)],
    );
    expect(pixel(below, space), yellow);
    expect(pixel(below, glyph!), ink);

    final above = await render(
      tester,
      page,
      decorations: const [DafDecoration(range: range, color: red, aboveText: true)],
    );
    expect(pixel(above, glyph), red);

    // the other line is untouched
    final other = page.boxesForRange(1, 0, 1).single.center;
    expect(pixel(below, other), pixel(plain, other));
  });

  testWidgets('DafSelectablePage forwards decorations; an equal list does not repaint', (tester) async {
    final data = twoLines();
    final page = prepare();
    final selection = DafSelectionController(length: 1, loader: (_) async => data)..register(0, data);
    addTearDown(page.dispose);
    addTearDown(selection.dispose);
    final matches = DafTextIndex(data).find('דהו זחט טיכ');
    expect(matches.single.ranges, [const DafTextRange(0, 4, 11), const DafTextRange(1, 0, 3)]);
    List<DafDecoration> decorations() => [
      for (final r in matches.single.ranges) DafDecoration(range: r, color: yellow),
    ];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.rtl,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 560,
            child: DafSelectablePage(page: page, index: 0, selection: selection, decorations: decorations()),
          ),
        ),
      ),
    );
    final render = tester.renderObject<RenderDafPage>(find.byType(DafPageView));
    expect(render.decorations, decorations());
    render.decorations = decorations();
    expect(render.debugNeedsPaint, isFalse);
    render.decorations = const [];
    expect(render.debugNeedsPaint, isTrue);
  });
}
