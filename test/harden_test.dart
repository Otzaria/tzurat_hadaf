// Prefetch in slices, recorded drawing, culling, the viewport and scale snapshots,
// the cache budget and font metrics.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/src/prepared_page.dart' show LayoutJob, PrepareJob;
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

void main() {
  final skip = !fontsAvailable;

  testWidgets('slices give the same layout and paragraphs as one go', (tester) async {
    await tester.runAsync(loadFonts);
    for (final stem in fixtureStems()) {
      final page = fixture(stem);
      final whole = DafPreparedPage.prepare(page);
      final lj = LayoutJob(page, const DafStyle(), kDafLayoutWidth);
      var slices = 0;
      while (!lj.decideSome(1)) {
        slices++;
      }
      final pj = PrepareJob(lj.layout);
      while (!pj.buildSome(1)) {
        slices++;
      }
      final sliced = pj.page;
      expect(slices, greaterThan(page.elements.length ~/ 2), reason: stem);
      expect(sliced.paragraphCount, whole.paragraphCount, reason: stem);
      expect(sliced.drawnElements.toList(), whole.drawnElements.toList(), reason: stem);
      for (final e in whole.drawnElements) {
        expect(sliced.elementRect(e), whole.elementRect(e), reason: '$stem $e');
      }
      expect(sliced.heldParagraphCount, greaterThanOrEqualTo(sliced.paragraphCount));
      expect(sliced.estimatedBytes, sliced.paragraphCount * kDafBytesPerParagraph);
      whole.dispose();
      sliced.dispose();
      expect(sliced.estimatedBytes, 0);
    }
  }, skip: skip);

  testWidgets('the recorded drawing paints the same pixels as direct painting', (tester) async {
    await tester.runAsync(loadFonts);
    for (final stem in ['ברכות__ב-א', 'חולין__צא-ב']) {
      final p = DafPreparedPage.prepare(fixture(stem));
      final w = 500, h = (500 * p.size.height / p.size.width).ceil();
      final dst = Rect.fromLTWH(0, 0, w.toDouble(), w * p.size.height / p.size.width);
      final direct = await pixels(tester, w, h, (c) => p.paintPage(c, dst));
      expect(p.lastPaintUsedRecording, isFalse);
      while (!p.recordSome(1)) {}
      expect(p.isDrawingPrepared, isTrue);
      final recorded = await pixels(tester, w, h, (c) => p.paintPage(c, dst));
      expect(p.lastPaintUsedRecording, isTrue);
      expect(p.lastPaintedCount, p.paragraphCount);
      final dc = diffCount(direct, recorded);
      if (dc > 0) {
        final xs = <String>[];
        for (var i = 0; i < direct.length && xs.length < 10; i += 4) {
          if (direct[i] != recorded[i] || direct[i + 3] != recorded[i + 3]) {
            xs.add('(${(i ~/ 4) % w},${(i ~/ 4) ~/ w}: ${direct[i]} ${recorded[i]})');
          }
        }
        // ignore: avoid_print
        print('recorded vs direct $stem: $xs');
      }
      expect(dc, 0, reason: stem);
      p.dispose();
      expect(p.isDrawingPrepared, isFalse);
    }
  }, skip: skip);

  testWidgets('culling draws only what can reach the visible part, with the same pixels there', (tester) async {
    await tester.runAsync(loadFonts);
    final p = DafPreparedPage.prepare(fixture('ברכות__ב-ב'));
    final w = 1000, h = (1000 * p.size.height / p.size.width).ceil();
    final dst = Rect.fromLTWH(0, 0, w.toDouble(), w * p.size.height / p.size.width);
    const vis = Rect.fromLTWH(300, 400, 200, 120);
    void clipTo(Canvas c) => c.clipRect(vis);
    final all = await pixels(tester, w, h, (c) {
      clipTo(c);
      p.paintPage(c, dst);
    });
    final allCount = p.lastPaintedCount;
    final culled = await pixels(tester, w, h, (c) {
      clipTo(c);
      p.paintPage(c, dst, visible: vis);
    });
    expect(p.lastPaintedCount, lessThan(allCount ~/ 4));
    expect(p.lastPaintedCount, greaterThan(0));
    expect(diffCount(all, culled), 0);
    // most of the page visible: the recorded drawing is replayed (chunks overlapping it)
    p.prepareDrawing();
    p.paintPage(Canvas(ui.PictureRecorder()), dst, visible: const Rect.fromLTWH(0, 0, 1000, 1000));
    expect(p.lastPaintUsedRecording, isTrue);
    p.paintPage(Canvas(ui.PictureRecorder()), dst, visible: vis);
    expect(p.lastPaintUsedRecording, isFalse);
    p.dispose();
  }, skip: skip);

  testWidgets('DafViewport follows the transformation and settles after a scale change', (tester) async {
    final ctl = TransformationController();
    final vp = DafViewport(controller: ctl, scaleSettleDelay: const Duration(milliseconds: 100));
    addTearDown(vp.dispose);
    vp.viewportSize = const Size(400, 300);
    expect(vp.visibleRect, const Rect.fromLTWH(0, 0, 400, 300));
    expect(vp.scaling, isFalse);
    ctl.value = Matrix4.identity()
      ..scaleByDouble(4, 4, 1, 1)
      ..translateByDouble(-100, -50, 0, 1);
    expect(vp.visibleRect, const Rect.fromLTWH(100, 50, 100, 75));
    expect(vp.scale, 4);
    expect(vp.scaling, isTrue);
    // a pan at the same scale keeps it scaling until the delay passes
    ctl.value = Matrix4.identity()
      ..scaleByDouble(4, 4, 1, 1)
      ..translateByDouble(-110, -50, 0, 1);
    await tester.pump(const Duration(milliseconds: 150));
    expect(vp.scaling, isFalse);
    ctl.value = Matrix4.identity()
      ..scaleByDouble(4, 4, 1, 1)
      ..translateByDouble(-120, -50, 0, 1);
    expect(vp.scaling, isFalse);
    vp.childOffset = const Offset(20, 0);
    expect(vp.visibleRect, const Rect.fromLTWH(100, 50, 100, 75));
  });

  testWidgets('the page view culls when zoomed in and shows a snapshot while the scale changes', (tester) async {
    await tester.runAsync(loadFonts);
    final p = DafPreparedPage.prepare(fixture('ברכות__ב-א'))..prepareDrawing();
    final ctl = TransformationController();
    final vp = DafViewport(controller: ctl, scaleSettleDelay: const Duration(milliseconds: 100));
    addTearDown(vp.dispose);
    await tester.binding.setSurfaceSize(const Size(500, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Widget app(DafScaleSnapshot s) => testApp(
      LayoutBuilder(
        builder: (context, c) {
          vp.viewportSize = c.biggest;
          return InteractiveViewer(
            transformationController: ctl,
            constrained: false,
            maxScale: 10,
            child: SizedBox(
              width: 500,
              height: 500 * p.size.height / p.size.width,
              child: DafPageView(page: p, viewport: vp, scaleSnapshot: s),
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(app(DafScaleSnapshot.always));
    final box = tester.renderObject<RenderDafPage>(find.byType(DafPageView));
    expect(box.paintedRect, isNull); // the whole page is on screen
    expect(p.lastPaintUsedRecording, isTrue);

    // a single jump of the scale (a reset) takes no snapshot
    ctl.value = Matrix4.identity()..scaleByDouble(1.5, 1.5, 1, 1);
    await tester.pump();
    expect(vp.scaleChangeCount, 1);
    expect(box.showsSnapshot, isFalse);
    await tester.pump(const Duration(milliseconds: 150));
    expect(vp.scaling, isFalse);

    // zoom to 6x in steps: a snapshot while scaling, then sharp and culled
    ctl.value = Matrix4.identity()
      ..scaleByDouble(3, 3, 1, 1)
      ..translateByDouble(-200, -300, 0, 1);
    await tester.pump();
    ctl.value = Matrix4.identity()
      ..scaleByDouble(4, 4, 1, 1)
      ..translateByDouble(-200, -300, 0, 1);
    await tester.pump();
    expect(box.showsSnapshot, isTrue);
    final n4 = box.snapshotCount;
    expect(n4, greaterThanOrEqualTo(1));
    ctl.value = Matrix4.identity()
      ..scaleByDouble(6, 6, 1, 1)
      ..translateByDouble(-200, -300, 0, 1);
    await tester.pump();
    expect(box.snapshotCount, greaterThan(n4)); // zoomed past the snapshot's resolution
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(box.showsSnapshot, isFalse);
    final cut = box.paintedRect!;
    expect(cut.contains(vp.visibleRect!.center), isTrue);
    expect(cut.width, lessThan(500 / 2));
    expect(p.lastPaintedCount, lessThan(p.paragraphCount ~/ 3));
    expect(p.lastPaintUsedRecording, isFalse);

    // a small pan stays inside the cut: no repaint needed
    ctl.value = Matrix4.identity()
      ..scaleByDouble(6, 6, 1, 1)
      ..translateByDouble(-205, -300, 0, 1);
    await tester.pump();
    expect(box.paintedRect, cut);
    // a long pan leaves it
    ctl.value = Matrix4.identity()
      ..scaleByDouble(6, 6, 1, 1)
      ..translateByDouble(-20, -600, 0, 1);
    await tester.pump();
    expect(box.paintedRect, isNot(cut));
    expect(box.paintedRect!.contains(vp.visibleRect!.center), isTrue);

    // never: no snapshot during a scale change
    await tester.pumpWidget(app(DafScaleSnapshot.never));
    ctl.value = Matrix4.identity()..scaleByDouble(2, 2, 1, 1);
    await tester.pump();
    ctl.value = Matrix4.identity()..scaleByDouble(2.5, 2.5, 1, 1);
    await tester.pump();
    expect(box.showsSnapshot, isFalse);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpWidget(const SizedBox());
    p.dispose();
    expect(tester.takeException(), isNull);
  }, skip: skip);

  testWidgets('zoomed in, the page layer is marked as changing so no raster cache bitmap is kept', (tester) async {
    await tester.runAsync(loadFonts);
    final p = DafPreparedPage.prepare(fixture('ברכות__ב-א'));
    final ctl = TransformationController();
    final vp = DafViewport(controller: ctl, scaleSettleDelay: const Duration(milliseconds: 100));
    addTearDown(vp.dispose);
    await tester.binding.setSurfaceSize(const Size(500, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Widget app(DafViewport? v) => testApp(
      LayoutBuilder(
        builder: (context, c) {
          vp.viewportSize = c.biggest;
          return InteractiveViewer(
            transformationController: ctl,
            constrained: false,
            maxScale: 10,
            child: SizedBox(
              width: 500,
              height: 740,
              child: DafPageView(page: p, viewport: v),
            ),
          );
        },
      ),
    );
    bool willChange(RenderDafPage box) {
      var hint = false;
      void visit(Layer? l) {
        if (l == null) return;
        if (l is PictureLayer) hint = hint || l.willChangeHint;
        if (l is ContainerLayer) {
          for (var c = l.firstChild; c != null; c = c.nextSibling) {
            visit(c);
          }
        }
      }

      visit(box.debugLayer);
      return hint;
    }

    await tester.pumpWidget(app(vp));
    final box = tester.renderObject<RenderDafPage>(find.byType(DafPageView));
    expect(willChange(box), isTrue); // default: always marked
    // with a threshold, fit to width leaves the page to the raster cache
    RenderDafPage.rasterCacheMaxScale = 1.5;
    addTearDown(() => RenderDafPage.rasterCacheMaxScale = 0);
    box.markNeedsPaint();
    await tester.pump();
    expect(willChange(box), isFalse);
    ctl.value = Matrix4.identity()..scaleByDouble(6, 6, 1, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(willChange(box), isTrue);
    ctl.value = Matrix4.identity();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(willChange(box), isFalse);
    // without a viewport the zoom is unknown: always marked
    await tester.pumpWidget(app(null));
    expect(willChange(tester.renderObject<RenderDafPage>(find.byType(DafPageView))), isTrue);
    await tester.pumpWidget(const SizedBox());
    p.dispose();
  }, skip: skip);

  testWidgets('cache budget: maxPages bounds the prepared pages; slices and records in idle time', (tester) async {
    await tester.runAsync(loadFonts);
    final stems = fixtureStems();
    final cache = DafPageCache(
      length: stems.length,
      loader: (i) async => fixture(stems[i]),
      radius: 2,
      maxPages: 3,
      sliceMicros: 500,
      recordDrawing: true,
    );
    addTearDown(cache.dispose);
    expect(cache.budget, 3);
    Future<void> settle(bool Function() done) => tester.runAsync(() async {
      for (var k = 0; k < 400 && !done(); k++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.runAsync(() async {
      cache.focus(3);
      await cache.get(3);
    });
    await settle(
      () => cache.preparedCount == 3 && cache.peek(4)!.isDrawingPrepared && cache.peek(3)!.isDrawingPrepared,
    );
    expect(cache.preparedCount, 3);
    expect(cache.peek(4), isNotNull); // forward first
    expect(cache.peek(2), isNotNull);
    expect(cache.peek(5), isNull);
    expect(cache.peek(1), isNull);
    expect(cache.peek(3)!.isDrawingPrepared, isTrue);
    expect(cache.estimatedBytes, greaterThan(0));
    // a page far away requested explicitly is kept; the farthest neighbour goes
    final p0 = await tester.runAsync(() => cache.get(0));
    expect(p0, isNotNull);
    expect(cache.peek(0), same(p0));
    await tester.pump();
    expect(cache.preparedCount, lessThanOrEqualTo(3));

    // default budget is the window
    final c2 = DafPageCache(length: stems.length, loader: (i) async => fixture(stems[i]), radius: 1);
    expect(c2.budget, 3);
    c2.dispose();
  }, skip: skip);

  testWidgets('prefetch makes progress while an animation runs, without spinning', (tester) async {
    await tester.runAsync(loadFonts);
    // a running animation keeps transient callbacks registered (idle-priority scheduler
    // tasks would wait forever here)
    await tester.pumpWidget(testApp(const Center(child: Spinner())));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    final stems = fixtureStems();
    var runs = 0;
    final cache = DafPageCache(
      length: stems.length,
      loader: (i) async => fixture(stems[i]),
      radius: 1,
      taskRunner: (task) {
        runs++;
        return Future<void>(task);
      },
    );
    addTearDown(cache.dispose);
    cache.focus(3);
    for (var k = 0; k < 400 && (cache.peek(2) == null || cache.peek(4) == null); k++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(cache.peek(3), isNotNull);
    expect(cache.peek(2), isNotNull);
    expect(cache.peek(4), isNotNull);
    expect(runs, greaterThan(2)); // the neighbours went through the runner, in slices
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
  }, skip: skip);

  testWidgets('a style change keeps the old pages until the new ones are ready', (tester) async {
    await tester.runAsync(loadFonts);
    final stems = fixtureStems();
    final cache = DafPageCache(length: stems.length, loader: (i) async => fixture(stems[i]), radius: 1);
    cache.focus(2);
    for (var k = 0; k < 400 && (cache.peek(1) == null || cache.peek(3) == null); k++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final old = [
      for (final i in [1, 2, 3]) cache.peek(i)!,
    ];
    cache.style = DafStyle.dark;
    for (final i in [1, 2, 3]) {
      expect(cache.peek(i), isNotNull, reason: 'page $i shown during the change');
    }
    for (var k = 0; k < 400 && [1, 2, 3].any(cache.isStale); k++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    for (final i in [1, 2, 3]) {
      expect(cache.peek(i)!.style, DafStyle.dark);
    }
    await tester.pump();
    expect(old.every((p) => p.isDisposed), isTrue);
    // a flip during a change frees the old page that left the window
    cache.style = const DafStyle();
    final o1 = cache.peek(1)!;
    cache.focus(5);
    await tester.pump();
    expect(o1.isDisposed, isTrue);
    expect(cache.isStale(1), isFalse);
    cache.dispose();
    for (var k = 0; k < 10; k++) {
      await tester.pump(const Duration(milliseconds: 16)); // let the dropped work end
    }
  }, skip: skip);

  testWidgets('size adjustment for the Rashi and title fonts', (tester) async {
    await tester.runAsync(loadFonts);
    const d = DafFonts();
    expect(d.sizeAdjust(DafFontRole.rashi), 1.0);
    expect(d.sizeAdjust(DafFontRole.title), 1.0);
    expect(const DafFonts(rashiSizeAdjust: 1.0, titleSizeAdjust: 1.0), d);
    final f = d.copyWith(rashiSizeAdjust: 1.1, titleSizeAdjust: 0.9);
    expect(f == d, isFalse);
    expect(f.sizeAdjust(DafFontRole.rashi), 1.1);
    expect(f.sizeAdjust(DafFontRole.title), 0.9);
    const m = DafFontMetrics(ascent: 1.001, descent: 0.366);
    expect(f.withMetrics(rashi: m).rashiBaseline, closeTo(m.baseline(sizeAdjust: 1.1), 1e-12));
    final page = fixture('ברכות__ב-א');
    final a = DafPreparedPage.prepare(page), b = DafPreparedPage.prepare(page, style: DafStyle(fonts: f));
    const dst = Rect.fromLTWH(0, 0, 500, 740);
    final pa = await pixels(tester, 500, 740, (c) => a.paintPage(c, dst));
    final pb = await pixels(tester, 500, 740, (c) => b.paintPage(c, dst));
    expect(diffCount(pa, pb), greaterThan(1000));
    a.dispose();
    b.dispose();
  }, skip: skip);

  testWidgets('the page view exposes a label and, on request, the text to screen readers', (tester) async {
    await tester.runAsync(loadFonts);
    final handle = tester.ensureSemantics();
    final p = DafPreparedPage.prepare(fixture('ברכות__ב-ב'));
    await tester.pumpWidget(testApp(DafPageView(page: p)));
    expect(find.bySemanticsLabel('daf'), findsNothing);
    await tester.pumpWidget(testApp(DafPageView(page: p, semanticsLabel: 'daf', semanticsIncludeText: true)));
    final node = tester.getSemantics(find.byType(DafPageView));
    expect(node.label, 'daf');
    expect(node.textDirection, TextDirection.rtl);
    expect(p.semanticsText.split('\n').length, p.paragraphCount);
    // one node per stream, in the order the page data shows them, each over its lines
    final kids = <SemanticsNode>[];
    node.visitChildren((c) {
      kids.add(c);
      return true;
    });
    final blocks = p.semanticsBlocks;
    expect(blocks.length, greaterThan(2));
    expect(kids.map((c) => c.label), blocks.map((b) => b.text));
    expect(kids.every((c) => c.textDirection == TextDirection.rtl), isTrue);
    final k = tester.getSize(find.byType(DafPageView)).width / p.layoutWidth;
    expect(kids.first.rect.left, closeTo(blocks.first.rect.left * k, 1e-6));
    final words = p.semanticsText.split(RegExp(r'\s+')).toList()..sort();
    final spoken = blocks.expand((b) => b.text.split(RegExp(r'\s+'))).toList()..sort();
    expect(spoken, words); // every line once
    // the same page again keeps the nodes
    final ids = kids.map((c) => c.id).toList();
    await tester.pumpWidget(testApp(DafPageView(page: p, semanticsLabel: 'daf', semanticsIncludeText: true)));
    final again = <int>[];
    tester.getSemantics(find.byType(DafPageView)).visitChildren((c) {
      again.add(c.id);
      return true;
    });
    expect(again, ids);
    await tester.pumpWidget(const SizedBox());
    p.dispose();
    handle.dispose();
  }, skip: skip);

  group('font metrics', () {
    test('baselines from the font files are the defaults', () {
      Uint8List f(String n) => File('$fontsDir/$n').readAsBytesSync();
      final sq = DafFontMetrics.fromFontData(f('OTVilna-Regular.otf'));
      final ra = DafFontMetrics.fromFontData(f('Mekorot-Rashi.ttf'));
      final ti = DafFontMetrics.fromFontData(f('RommVilna-Title.otf'));
      const d = DafFonts();
      final m = d.withMetrics(square: sq, rashi: ra, title: ti);
      expect(m.squareBaseline, closeTo(d.squareBaseline, 1e-6));
      expect(m.rashiBaseline, closeTo(d.rashiBaseline, 1e-6));
      expect(m.titleBaseline, closeTo(d.titleBaseline, 1e-6));
      // OT Vilna Regular sets USE_TYPO_METRICS: its typo descent, not hhea's, counts
      expect(sq.descent, closeTo(0.25, 1e-6));
      expect(DafFontMetrics.fromFontData(f('OTVilna-Bold.otf')), sq);
      expect(m.withMetrics(), m);
      expect(d.copyWith(title: 'X').title, 'X');
      expect(d.copyWith(), d);
    }, skip: skip || !hasFont('RommVilna-Title.otf'));

    test('garbage is not a font', () {
      expect(() => DafFontMetrics.fromFontData(Uint8List.fromList(List.filled(64, 7))), throwsFormatException);
      expect(() => DafFontMetrics.fromFontData(Uint8List(4)), throwsFormatException);
      expect(const DafFontMetrics(ascent: 0.8, descent: 0.2).baseline(), closeTo(0.8, 1e-12));
      expect(const DafFontMetrics(ascent: 0.95, descent: 0.25).baseline(sizeAdjust: 0.862), closeTo(0.8017, 1e-9));
    });

    testWidgets('fonts with metrics from the files render the fixtures pixel for pixel as the defaults', (
      tester,
    ) async {
      await tester.runAsync(loadFonts);
      Uint8List f(String n) => File('$fontsDir/$n').readAsBytesSync();
      final fonts = const DafFonts().withMetrics(
        square: DafFontMetrics.fromFontData(f('OTVilna-Regular.otf')),
        rashi: DafFontMetrics.fromFontData(f('Mekorot-Rashi.ttf')),
        title: DafFontMetrics.fromFontData(f('RommVilna-Title.otf')),
      );
      for (final stem in fixtureStems()) {
        final page = fixture(stem);
        final a = DafPreparedPage.prepare(page);
        final b = DafPreparedPage.prepare(page, style: DafStyle(fonts: fonts));
        final h = (1000 * a.size.height / a.size.width).ceil();
        final dst = Rect.fromLTWH(0, 0, 1000, 1000 * a.size.height / a.size.width);
        final pa = await pixels(tester, 1000, h, (c) => a.paintPage(c, dst));
        final pb = await pixels(tester, 1000, h, (c) => b.paintPage(c, dst));
        expect(diffCount(pa, pb), 0, reason: stem);
        a.dispose();
        b.dispose();
      }
    }, skip: skip || !hasFont('RommVilna-Title.otf'));

    testWidgets('probe measures the registered families', (tester) async {
      await tester.runAsync(loadFonts);
      const d = DafFonts();
      final probed = d.withProbedMetrics();
      // report what the engine says; Rashi and the title font have one set of metrics
      // ignore: avoid_print
      print(
        'probe: square ${DafFontMetrics.probe(d.square)} -> ${probed.squareBaseline}, '
        'rashi ${probed.rashiBaseline}, title ${probed.titleBaseline}',
      );
      expect(probed.rashiBaseline, closeTo(d.rashiBaseline, 0.002));
      if (hasFont('RommVilna-Title.otf')) expect(probed.titleBaseline, closeTo(d.titleBaseline, 0.002));
    }, skip: skip);
  });
}
