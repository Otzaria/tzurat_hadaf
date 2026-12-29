// How the cache spends its work: the current page in short slices, the measuring paragraphs reused,
// and a color change that keeps the layout.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/src/prepared_page.dart' show LayoutJob, PrepareJob;
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

/// Every cluster and word box of [x], with its element.
List<(int, DafExportBox)> _boxes(DafLayoutExport x) => [
  for (final l in x.lines)
    for (final r in l.runs)
      for (final b in [...r.clusters, ...r.words]) (l.element, b),
];

/// [a] and [b] hold the same boxes in the same places, up to [kFilledLineError].
void _expectSameBoxes(DafPreparedPage a, DafPreparedPage b, String reason) {
  final x = _boxes(a.exportLayout()), y = _boxes(b.exportLayout());
  expect(
    [for (final (e, c) in x) (e, c.text, c.start)],
    [for (final (e, c) in y) (e, c.text, c.start)],
    reason: reason,
  );
  for (final (i, (e, c)) in x.indexed) {
    final (_, d) = y[i];
    final off = [
      c.rect.left - d.rect.left,
      c.rect.top - d.rect.top,
      c.rect.right - d.rect.right,
      c.rect.bottom - d.rect.bottom,
      c.spacing - d.spacing,
    ].map((v) => v.abs()).reduce((m, v) => v > m ? v : m);
    expect(off, lessThan(kFilledLineError), reason: '$reason: element $e, "${c.text}" at ${c.start}');
  }
}

void main() {
  final skip = !fontsAvailable;

  group('measuring paragraphs', () {
    testWidgets('a page that reuses them paints and exports as one built from scratch', (tester) async {
      await tester.runAsync(loadFonts);
      for (final style in [const DafStyle(), DafStyle.dark]) {
        for (final stem in fixtureStems()) {
          final page = fixture(stem);
          final job = LayoutJob(page, style, kDafLayoutWidth)..decideSome(null);
          final pj = PrepareJob(job.layout);
          final kept = pj.page.layout.items.expand((it) => it.rows).where((r) => r.hasMeasured).length;
          expect(kept, greaterThan(0), reason: stem);
          pj.buildSome(null);
          final a = pj.page;
          expect(a.layout.items.expand((it) => it.rows).any((r) => r.hasMeasured), isFalse, reason: stem);
          final b = DafPreparedPage.fromLayout(DafLayout.decide(page, style: style));
          final h = (1000 * a.size.height / a.size.width).ceil();
          final dst = Rect.fromLTWH(0, 0, 1000, 1000 * a.size.height / a.size.width);
          final pa = await pixels(tester, 1000, h, (c) => a.paintPage(c, dst));
          final pb = await pixels(tester, 1000, h, (c) => b.paintPage(c, dst));
          expect(diffCount(pa, pb), lessThanOrEqualTo(kFilledLinePixels), reason: stem);
          _expectSameBoxes(a, b, stem);
          a.dispose();
          b.dispose();
        }
      }
    }, skip: skip);

    testWidgets('a layout dropped before it is prepared frees them', (tester) async {
      await tester.runAsync(loadFonts);
      final job = LayoutJob(fixture(fixtureStems().first), const DafStyle(), kDafLayoutWidth)..decideSome(null);
      final pj = PrepareJob(job.layout);
      pj.buildSome(0); // one element
      pj.page.dispose();
      expect(pj.page.layout.items.expand((it) => it.rows).any((r) => r.hasMeasured), isFalse);
      // DafLayout.decide keeps none: a host may decide many pages and prepare none
      final l = DafLayout.decide(fixture(fixtureStems().first));
      final p = PrepareJob(l).page;
      expect(p.layout.items.expand((it) => it.rows).any((r) => r.hasMeasured), isFalse);
    }, skip: skip);
  });

  group('the cache', () {
    testWidgets('prepares the current page in slices that let the event loop run', (tester) async {
      await tester.runAsync(loadFonts);
      final stems = fixtureStems();
      final cache = DafPageCache(
        length: stems.length,
        loader: (i) async => fixture(stems[i]),
        radius: 0,
        urgentSliceMicros: 2000,
        recordDrawing: false,
      );
      addTearDown(cache.dispose);
      await tester.runAsync(() async {
        var done = false, turns = 0, maxGap = 0;
        final total = Stopwatch()..start();
        final ready = cache.get(4).then((_) => done = true);
        final sw = Stopwatch()..start();
        while (!done) {
          await Future<void>(() {});
          turns++;
          if (sw.elapsedMicroseconds > maxGap) maxGap = sw.elapsedMicroseconds;
          sw.reset();
        }
        await ready;
        // ignore: avoid_print
        print('urgent: ${total.elapsedMicroseconds} us in $turns turns, longest $maxGap us');
        expect(turns, greaterThanOrEqualTo(4));
        expect(maxGap, lessThan(total.elapsedMicroseconds / 2));
      });
      expect(cache.peek(4), isNotNull);
    }, skip: skip);

    testWidgets('the neighbours wait while the current page is prepared', (tester) async {
      await tester.runAsync(loadFonts);
      final stems = fixtureStems();
      final order = <int>[];
      final cache = DafPageCache(
        length: stems.length,
        loader: (i) async => fixture(stems[i]),
        radius: 1,
        recordDrawing: false,
      );
      addTearDown(cache.dispose);
      cache.addListener(() {
        for (final i in [2, 3, 4]) {
          if (cache.peek(i) != null && !order.contains(i)) order.add(i);
        }
      });
      await tester.runAsync(() async {
        cache.focus(3);
        for (var k = 0; k < 300 && order.length < 3; k++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      expect(order.first, 3);
      expect(order.toSet(), {2, 3, 4});
    }, skip: skip);

    testWidgets('a neighbour waiting behind the current page is ready at once when it becomes current', (tester) async {
      await tester.runAsync(loadFonts);
      final stems = fixtureStems();
      final cache = DafPageCache(
        length: stems.length,
        loader: (i) async => fixture(stems[i]),
        radius: 1,
        recordDrawing: false,
      );
      addTearDown(cache.dispose);
      await tester.runAsync(() async {
        cache.focus(3);
        // page 4 is loaded and waits while 3 is prepared; then it is the current page
        await Future<void>.delayed(Duration.zero);
        cache.focus(4);
        await cache.get(4).timeout(const Duration(seconds: 20));
      });
      expect(cache.peek(4), isNotNull);
    }, skip: skip);

    testWidgets('a color change keeps each page layout; a font change lays it out again', (tester) async {
      await tester.runAsync(loadFonts);
      final stems = fixtureStems();
      var loads = 0;
      final cache = DafPageCache(
        length: stems.length,
        loader: (i) async {
          loads++;
          return fixture(stems[i]);
        },
        radius: 0,
        recordDrawing: false,
      );
      addTearDown(cache.dispose);
      final before = (await tester.runAsync(() {
        cache.focus(2);
        return cache.get(2);
      }))!;
      expect(loads, 1);
      final dark = (await tester.runAsync(() {
        cache.style = DafStyle.dark.copyWith(showPageBorder: false);
        return cache.get(2);
      }))!;
      expect(loads, 1);
      expect(dark, isNot(same(before)));
      expect(dark.layout, same(before.layout));
      expect(dark.style.ink, DafStyle.dark.ink);
      // drawn as a page prepared in the new style from scratch
      final fresh = DafPreparedPage.prepare(fixture(stems[2]), style: dark.style);
      final h = (1000 * dark.size.height / dark.size.width).ceil();
      final dst = Rect.fromLTWH(0, 0, 1000, 1000 * dark.size.height / dark.size.width);
      final pa = await pixels(tester, 1000, h, (c) => dark.paintPage(c, dst));
      final pb = await pixels(tester, 1000, h, (c) => fresh.paintPage(c, dst));
      expect(diffCount(pa, pb), lessThanOrEqualTo(kFilledLinePixels));
      _expectSameBoxes(dark, fresh, stems[2]);
      fresh.dispose();
      final other = (await tester.runAsync(() {
        cache.style = DafStyle(fonts: const DafFonts().copyWith(rashi: 'Other'));
        return cache.get(2);
      }))!;
      expect(loads, 2);
      expect(other.layout, isNot(same(before.layout)));
      await tester.pump();
    }, skip: skip);
  });
}
