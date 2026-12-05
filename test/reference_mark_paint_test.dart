import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/src/engine.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

const fonts = DafFonts(square: 'Ahem', rashi: 'Ahem', title: 'Ahem', fallback: []);

Future<int> paintedPixels(ui.Picture picture, {Rect? inside}) async {
  final image = await picture.toImage(400, 560);
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  var count = 0;
  for (var y = 0; y < 560; y++) {
    for (var x = 0; x < 400; x++) {
      if ((inside == null || inside.contains(Offset(x + .5, y + .5))) && data!.getUint8((y * 400 + x) * 4 + 3) != 0) {
        count++;
      }
    }
  }
  image.dispose();
  return count;
}

void main() {
  testWidgets('reference mark paragraphs have finite bounds and visible glyphs', (tester) async {
    for (final role in DafFontRole.values) {
      for (final text in ['א', 'אב', 'דה', 'א\u05b0']) {
        final piece = Piece(text, role, FontWeight.w400, 24, fonts, mark: true);
        final paragraph = markParagraph(piece);
        expect(paragraph.width.isFinite, isTrue, reason: '$role $text');
        expect(paragraph.width, closeTo(paragraph.maxIntrinsicWidth, .001));
        expect(paragraph.getBoxesForRange(0, text.length), isNotEmpty);
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawParagraph(paragraph, const Offset(40, 80));
        final picture = recorder.endRecording();
        expect(await tester.runAsync(() => paintedPixels(picture)), greaterThan(0));
        picture.dispose();
        paragraph.dispose();
      }
    }
  });

  for (final classes in [
    const ['line', 'g'],
    const ['header'],
    const ['line', 'g', 'dropword'],
  ]) {
    for (final recorded in [false, true]) {
      testWidgets('${classes.join(' ')} paints raised marks ${recorded ? 'recorded' : 'direct'}', (tester) async {
        final element = DafElement(
          classes: classes,
          right: 10,
          top: 30,
          width: 70,
          height: 14,
          fontSize: 8,
          runs: const [
            DafRun('א', ['mk']),
            DafRun('מאימתי', []),
          ],
        );
        final page = DafPreparedPage.prepare(
          DafPage(tract: 'test', page: '2a', width: 400, height: 560, boldEm: 1, leadEm: 1, elements: [element]),
          style: const DafStyle(fonts: fonts),
          layoutWidth: 400,
        );
        addTearDown(page.dispose);
        final mark = page.boxesForRange(0, 0, 1).single;
        final body = page.boxesForRange(0, 1, element.text.length).first;
        expect(mark.isFinite, isTrue);
        expect(mark.width, greaterThan(0));
        expect(mark.center.dy, lessThan(body.center.dy));
        final hit = page.hitTest(mark.center);
        expect(hit?.isMark, isTrue);
        expect(hit?.run, 0);
        expect(hit?.offset, 0);
        if (recorded) page.prepareDrawing();
        final recorder = ui.PictureRecorder();
        page.paintContent(Canvas(recorder));
        expect(page.lastPaintUsedRecording, recorded);
        final picture = recorder.endRecording();
        expect(await tester.runAsync(() => paintedPixels(picture, inside: mark.inflate(1))), greaterThan(0));
        picture.dispose();
      });
    }
  }
}
