import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

void main() {
  final skip = !fontsAvailable; // fonts not found: set TZURAT_FONTS

  testWidgets('prepare every fixture', (tester) async {
    await tester.runAsync(loadFonts);
    for (final s in fixtureStems()) {
      final page = fixture(s);
      final p = DafPreparedPage.prepare(page);
      final withRuns = page.elements.where((e) => e.runs.isNotEmpty && (e.isLine || e.isHead || e.isHeader)).length;
      expect(p.paragraphCount, withRuns, reason: s);
      expect(p.size.width, kDafLayoutWidth);
      expect(p.size.height, closeTo(kDafLayoutWidth * page.aspect, 1e-9));
      p.dispose();
      expect(p.isDisposed, isTrue);
      expect(p.paragraphCount, 0);
    }
  }, skip: skip);

  testWidgets('a blank page (no elements) prepares and paints', (tester) async {
    await tester.runAsync(loadFonts);
    final j = jsonDecode(utf8.decode(fixtureBytes('ברכות__ב-ב'))) as Map<String, dynamic>;
    j['els'] = [];
    final p = DafPreparedPage.prepare(DafPage.fromJson(j));
    expect(p.paragraphCount, 0);
    expect(p.hitTest(const Offset(500, 500)), isNull);
    expect(p.boxesForRange(0, 0, 1), isEmpty);
    await tester.pumpWidget(
      Center(
        child: SizedBox(width: 300, child: DafPageView(page: p)),
      ),
    );
    expect(tester.takeException(), isNull);
    p.dispose();
  }, skip: skip);

  testWidgets('hit test and range boxes agree', (tester) async {
    await tester.runAsync(loadFonts);
    final page = fixture('ברכות__ב-ב');
    final p = DafPreparedPage.prepare(page);
    addTearDown(p.dispose);

    var lines = 0, chars = 0, exact = 0;
    for (final i in p.drawnElements) {
      final el = page.elements[i];
      final r = p.elementRect(i)!;
      expect(r.width, greaterThan(0));
      // whole-text boxes stay inside (about) the element box
      final all = p.boxesForRange(i, 0, el.text.length);
      expect(all, isNotEmpty, reason: 'element $i');
      for (final b in all) {
        expect(b.left, greaterThanOrEqualTo(r.left - 0.5 - (el.isLine ? 0 : r.width)), reason: 'element $i');
        expect(b.right, lessThanOrEqualTo(r.right + 0.5 + (el.isLine ? 0 : r.width)), reason: 'element $i');
      }
      if (!el.isLine || el.kind != 'g') continue;
      lines++;
      // every non-space character: the centre of its box hits that character
      final t = el.text;
      for (var k = 0; k < t.length; k++) {
        if (t[k] == ' ') continue;
        final bs = p.boxesForRange(i, k, k + 1);
        if (bs.isEmpty) continue;
        final h = p.hitTest(bs.first.center);
        chars++;
        expect(h, isNotNull);
        expect(h!.element, i);
        if (h.offset == k) exact++;
      }
      // a point on the line resolves to a run that holds the hit offset
      final h = p.hitTest(r.center)!;
      expect(h.element, i);
      var start = 0;
      for (var k = 0; k < h.run; k++) {
        start += el.runs[k].text.length;
      }
      expect(h.offset - start, h.runOffset);
      expect(h.runOffset, lessThan(el.runs[h.run].text.length.clamp(1, 1 << 30)));
    }
    expect(lines, greaterThan(20));
    // combining marks (nikud/te'amim) share a grapheme with their letter
    expect(exact / chars, greaterThan(0.95), reason: '$exact of $chars');
    // outside the page or between columns there is nothing
    expect(p.hitTest(const Offset(-10, -10)), isNull);
    expect(p.toPage(const Offset(50, 100), const Size(500, 700)), const Offset(100, 200));
  }, skip: skip);

  testWidgets('DafPageView fits the width, works in InteractiveViewer and survives dispose', (tester) async {
    await tester.runAsync(loadFonts);
    final p = DafPreparedPage.prepare(fixture('ברכות__ב-א'));
    await tester.binding.setSurfaceSize(const Size(600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: InteractiveViewer(
          maxScale: 8,
          child: Align(
            alignment: Alignment.topCenter,
            child: DafPageView(page: p),
          ),
        ),
      ),
    );
    final box = tester.renderObject<RenderDafPage>(find.byType(DafPageView));
    expect(box.size.width, 600);
    expect(box.size.height, closeTo(600 * p.size.height / p.size.width, 0.01).or(900));
    expect(box.toPage(const Offset(300, 0)), const Offset(500, 0));
    p.dispose();
    box.markNeedsPaint();
    await tester.pump();
    expect(tester.takeException(), isNull);
  }, skip: skip);

  testWidgets('cache prepares neighbours and frees what leaves the window', (tester) async {
    await tester.runAsync(loadFonts);
    final stems = fixtureStems();
    final cache = DafPageCache(length: stems.length, loader: (i) async => fixture(stems[i]), radius: 1);
    addTearDown(cache.dispose);

    // the cache's work runs on real timers: drive it inside runAsync, pump for frames
    Future<void> settle(bool Function() done) => tester.runAsync(() async {
      for (var k = 0; k < 300 && !done(); k++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });

    await tester.runAsync(() async {
      cache.focus(3);
      await cache.get(3);
    });
    await settle(() => cache.peek(2) != null && cache.peek(4) != null);
    final p3 = cache.peek(3)!, p2 = cache.peek(2)!, p4 = cache.peek(4)!;
    expect(cache.peek(0), isNull);
    expect(p3.page.page, fixture(stems[3]).page);

    await tester.runAsync(() async => cache.focus(5));
    expect(cache.peek(2), isNull);
    expect(cache.peek(4), same(p4));
    await tester.pump();
    expect(p2.isDisposed, isTrue);
    expect(p3.isDisposed, isTrue);
    expect(p4.isDisposed, isFalse);
    await settle(() => cache.peek(5) != null && cache.peek(6) != null);

    // a style change rebuilds with the new colours
    final n5 = await tester.runAsync(() {
      cache.style = const DafStyle(paper: Color(0xFF000000), ink: Color(0xFFFFFFFF));
      return cache.get(5);
    });
    expect(n5!.style.ink, const Color(0xFFFFFFFF));
    // the old page 4 is shown until its new version is ready, then freed
    expect(cache.peek(4), same(p4));
    expect(cache.isStale(4), isTrue);
    await tester.pump();
    expect(p4.isDisposed, isFalse);
    await settle(() => !cache.isStale(4) && !cache.isStale(6));
    expect(cache.peek(4)!.style.ink, const Color(0xFFFFFFFF));
    await tester.pump();
    expect(p4.isDisposed, isTrue);
  }, skip: skip);
}

extension on Matcher {
  Matcher or(num v) => anyOf(this, equals(v));
}
