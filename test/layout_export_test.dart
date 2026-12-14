import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'diagram_test.dart' show diagramPage;
import 'helpers.dart';

String describe(DafLayoutExport e) {
  final b = StringBuffer('${e.size} ${e.paper} ${e.ink}\n');
  for (final f in e.frames) {
    b.writeln('frame ${f.element} ${f.rect} ${f.borderWidth} ${f.tiles.map((t) => '${t.destination}${t.source}')}');
  }
  for (final d in e.diagrams) {
    b.writeln('diagram ${d.element} ${d.rect} ${d.altText} ${d.alphaMask()}');
  }
  for (final l in e.lines) {
    b.writeln('line ${l.element} ${l.bounds} ${l.baseline} ${l.scaleX} ${l.anchorRight} ${l.origin} ${l.wordSpacing}');
    for (final r in l.runs) {
      b.writeln(
        ' run ${r.run} ${r.start}-${r.end} ${r.text} ${r.role} ${r.fontFamily} ${r.fontWeight} ${r.fontSize} '
        '${r.letterSpacing} ${r.wordSpacing} ${r.isMark} ${r.baseline}',
      );
      for (final c in [...r.clusters, ...r.words]) {
        b.writeln('  ${c.text} ${c.start} ${c.end} ${c.rect} ${c.spacing}');
      }
    }
  }
  return b.toString();
}

Rect union(Iterable<Rect> rects) => rects.reduce((a, b) => a.expandToInclude(b));

Future<Uint8List> pixels(WidgetTester tester, void Function(Canvas) paint, int w, int h) async {
  final recorder = ui.PictureRecorder();
  paint(Canvas(recorder));
  final picture = recorder.endRecording();
  final bytes = await tester.runAsync(() async {
    final image = await picture.toImage(w, h);
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    image.dispose();
    return data.buffer.asUint8List();
  });
  picture.dispose();
  return bytes!;
}

void main() {
  for (final stem in ['ברכות__ב-א', 'הוריות__ד-א', 'זבחים__ב-א']) {
    testWidgets('$stem: the export matches what is painted and is deterministic', (tester) async {
      final data = fixture(stem);
      final page = DafPreparedPage.prepare(data);
      addTearDown(page.dispose);
      final export = page.exportLayout();
      expect(identical(export, page.exportLayout()), isTrue, reason: 'computed once');
      expect(export.size, page.size);
      expect(export.lines.map((l) => l.element), page.drawnElements);

      var checkedWords = 0, checkedMarks = 0;
      for (final line in export.lines) {
        expect(line.bounds, page.elementRect(line.element));
        expect(line.toPage(Offset.zero).dx, closeTo(line.anchorRight + line.origin.dx * line.scaleX, 1e-9));
        final text = data.elements[line.element].text;
        expect(line.runs.map((r) => r.text).join(), text);
        for (final run in line.runs) {
          expect(text.substring(run.start, run.end), run.text);
          expect(run.clusters.map((c) => c.text).join(), run.text);
          if (run.text.isEmpty) continue;
          final boxes = page.boxesForRange(line.element, run.start, run.end);
          if (run.isMark) {
            final marked = union(run.clusters.map((c) => c.rect));
            expect(marked.left, closeTo(boxes.single.left, 1e-6));
            expect(marked.right, closeTo(boxes.single.right, 1e-6));
            expect(run.baseline, lessThan(line.baseline));
            expect(run.rise, greaterThan(0));
            expect(line.baseline - run.rise, run.baseline);
            checkedMarks++;
            continue;
          }
          expect(run.baseline, line.baseline);
          expect(run.rise, 0);
          for (final w in run.words) {
            expect(w.text.trim(), w.text);
            final painted = union(page.boxesForRange(line.element, w.start, w.end));
            expect((w.rect.left - painted.left).abs() + (w.rect.right - painted.right).abs(), lessThan(1e-6));
            checkedWords++;
          }
          // the clusters tile the run: their widths add up to its width
          final widths = run.clusters.fold<double>(0, (s, c) => s + c.rect.width);
          expect(widths, closeTo(union(boxes).width, 0.01), reason: '${line.element} ${run.text}');
        }
      }
      expect(checkedWords, greaterThan(500));
      expect(checkedMarks, greaterThan(0));

      // the kept export is counted in estimatedBytes until it is released
      final boxes = export.lines.expand((l) => l.runs).fold<int>(0, (n, r) => n + r.clusters.length + r.words.length);
      final withExport = page.estimatedBytes;
      page.releaseLayoutExport();
      expect(withExport - page.estimatedBytes, boxes * kDafBytesPerExportBox);
      expect(identical(page.exportLayout(), export), isFalse);
      expect(page.estimatedBytes, withExport);

      final again = DafPreparedPage.prepare(data);
      addTearDown(again.dispose);
      expect(describe(again.exportLayout()), describe(export));
    });
  }

  testWidgets('a tracked line reports its letter spacing per cluster', (tester) async {
    final data = DafPage.fromJson({
      'v': 1,
      'tract': 'test',
      'page': '2a',
      'w': 1000,
      'h': 1400,
      'boldEm': 1,
      'leadEm': 1,
      'track': 0.05,
      'els': [
        {
          'c': ['line', 'g'],
          'r': 10,
          't': 10,
          'h': 3,
          'fs': 2,
          'dw': 60,
          'runs': [
            ['אבג דהו זחט', <String>[]],
          ],
        },
      ],
    });
    final page = DafPreparedPage.prepare(data);
    addTearDown(page.dispose);
    final line = page.exportLayout().lines.single;
    expect(line.track, closeTo(0.05, 1e-9));
    final run = line.runs.single;
    expect(run.letterSpacing, closeTo(0.05 * run.emSize, 1e-9));
    // the first letter of a word is not spaced, the others are; spaces get the word spacing
    expect(
      run.clusters.map((c) => c.spacing == 0 ? '0' : (c.text == ' ' ? 'w' : 't')).join(),
      '0tt'
      'w0tt'
      'w0tt',
    );
    expect(run.clusters[1].spacing, run.letterSpacing);
    expect(run.clusters[3].spacing, line.wordSpacing);
    expect(line.wordSpacing, greaterThan(0));
    expect(run.words.first.spacing, closeTo(2 * run.letterSpacing, 1e-9));
  });

  testWidgets('header frames export the tiles painted with the frame art', (tester) async {
    final page = DafPreparedPage.prepare(fixture('ברכות__ב-א'));
    addTearDown(page.dispose);
    final frame = page.exportLayout().frames.single;
    final header = page.page.elements[frame.element];
    expect(header.isHeader, isTrue);
    expect(frame.borderWidth, closeTo(header.borderWidth! / 100 * page.layoutWidth, 1e-9));
    expect(frame.tiles.length, greaterThan(8));
    expect(frame.tiles.first.destination.topLeft, frame.rect.topLeft);
    expect(frame.tiles.first.source, const Rect.fromLTRB(0, 0, 30, 30));
    expect(union(frame.tiles.map((t) => t.destination)), frame.rect);
    expect(DafExportFrame.art, isNotEmpty);
    final path = DafExportFrame.art.whereType<DafFramePath>().first;
    expect(() => DafExportFrame.art.add(path), throwsUnsupportedError);
    expect(() => path.subpaths.add(const []), throwsUnsupportedError);
    expect(() => path.subpaths.first.add(Offset.zero), throwsUnsupportedError);
    expect(DafExportFrame.artSize, 90);

    // the exported shapes paint exactly what the 0.9 frame painter drew
    const color = Color(0xFF111111);
    final old = await pixels(tester, (c) => oldArt(c, color), 90, 90);
    final now = await pixels(
      tester,
      (c) {
        for (final shape in DafExportFrame.art) {
          final w = shape.strokeWidth;
          final paint = Paint()..color = color;
          if (w != null) {
            paint
              ..style = PaintingStyle.stroke
              ..strokeWidth = w;
          }
          switch (shape) {
            case DafFrameRect(:final rect):
              c.drawRect(rect, paint);
            case DafFrameCircle(:final center, :final radius):
              c.drawCircle(center, radius, paint);
            case DafFramePath():
              c.drawPath(shape.toPath(), paint);
          }
        }
      },
      90,
      90,
    );
    expect(now, old);
    expect(old.any((b) => b != 0), isTrue);
  });

  testWidgets('diagrams export their rectangle, mask and alternative text', (tester) async {
    final page = DafPreparedPage.prepare(DafPage.fromJson(diagramPage()));
    addTearDown(page.dispose);
    final diagram = page.exportLayout().diagrams.single;
    expect(diagram.element, 0);
    expect(diagram.rect, const Rect.fromLTWH(100, 100, 300, 200));
    expect(diagram.mask.width, 3);
    expect(diagram.alphaMask(), [255, 0, 255, 255, 255, 255]);
    expect(diagram.altText, page.page.elements.single.text);
  });

  testWidgets('paintTransform is the transform paintPage applies', (tester) async {
    final page = DafPreparedPage.prepare(fixture('נדרים__פה-א'));
    addTearDown(page.dispose);
    const dst = Rect.fromLTWH(7, 11, 300, 420);
    final m = page.paintTransform(dst);
    expect(MatrixUtils.transformPoint(m, Offset.zero), dst.topLeft);
    expect(MatrixUtils.transformPoint(m, Offset(page.size.width, page.size.height)).dx, closeTo(dst.right, 1e-9));
    final viaPage = await pixels(tester, (c) => page.paintPage(c, dst), 320, 440);
    final viaTransform = await pixels(
      tester,
      (c) {
        c.drawRect(dst, Paint()..color = page.style.paper);
        c.save();
        c.transform(m.storage);
        page.paintContent(c);
        c.restore();
      },
      320,
      440,
    );
    expect(viaTransform, viaPage);
    expect(() => (DafPreparedPage.prepare(fixture('נדרים__פה-א'))..dispose()).exportLayout(), throwsStateError);
  });
}

/// The frame art as tzurat_hadaf 0.9.0 drew it.
void oldArt(Canvas c, Color color) {
  final stroke = Paint()
    ..style = PaintingStyle.stroke
    ..color = color;
  final fill = Paint()..color = color;
  void rect(double x, double y, double w, double h, double sw) =>
      c.drawRect(Rect.fromLTWH(x, y, w, h), stroke..strokeWidth = sw);
  rect(1.5, 1.5, 87, 87, 2.2);
  rect(4.5, 4.5, 81, 81, .8);
  rect(28.5, 28.5, 33, 33, 2.2);
  void band(bool horizontal, double cc) {
    Offset p(double u, double v) => horizontal ? Offset(u, v) : Offset(v, u);
    for (final amp in const [12.0, -12.0]) {
      final path = Path();
      final o = p(30, cc);
      path.moveTo(o.dx, o.dy);
      for (var k = 0; k < 2; k++) {
        final u0 = 30 + 15.0 * k;
        final c1 = p(u0 + 3.75, cc - amp), e1 = p(u0 + 7.5, cc);
        path.quadraticBezierTo(c1.dx, c1.dy, e1.dx, e1.dy);
        final c2 = p(u0 + 11.25, cc + amp), e2 = p(u0 + 15, cc);
        path.quadraticBezierTo(c2.dx, c2.dy, e2.dx, e2.dy);
      }
      c.drawPath(path, stroke..strokeWidth = 2.2);
    }
    for (var k = 0; k < 2; k++) {
      for (final (u, dv) in [(33.75 + 15 * k, -5.5), (41.25 + 15 * k, 5.5)]) {
        c.drawCircle(p(u, cc + dv), 2.6, stroke..strokeWidth = 1.3);
      }
      c.drawCircle(p(30 + 15.0 * k, cc), 1.1, fill);
      c.drawCircle(p(30 + 15.0 * k, cc), 1.1, stroke..strokeWidth = 1);
    }
  }

  band(true, 15);
  band(true, 75);
  band(false, 15);
  band(false, 75);
  for (final (x, y) in const [(15.0, 15.0), (75.0, 15.0), (15.0, 75.0), (75.0, 75.0)]) {
    final path = Path()
      ..moveTo(x - 9, y)
      ..quadraticBezierTo(x, y - 9, x + 9, y)
      ..quadraticBezierTo(x, y + 9, x - 9, y)
      ..moveTo(x, y - 9)
      ..quadraticBezierTo(x + 9, y, x, y + 9)
      ..quadraticBezierTo(x - 9, y, x, y - 9);
    c.drawPath(path, stroke..strokeWidth = 1.4);
    c.drawCircle(Offset(x, y), 1.6, fill);
    c.drawCircle(Offset(x, y), 1.6, stroke..strokeWidth = 1);
  }
}
