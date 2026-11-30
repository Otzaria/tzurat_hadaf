// Checks the reader against a real tzurat_hadaf.db. Runs when the file exists:
// TZURAT_REAL_DB (skipped when unset). Needs the real zstd
// library (TZURAT_ZSTD_DLL or the example's Windows build).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

void main() {
  final path = Platform.environment['TZURAT_REAL_DB'] ?? '';
  final z = TestZstd.instance;
  final skip = !File(path).existsSync() || !z.isReal;

  test(
    'every page of the real database decodes',
    () async {
      final db = DafDatabase.open(path, decompressor: z.decompress);
      addTearDown(db.close);
      final all = db.allPages();
      expect(all.length, int.parse(db.meta['pages']!));
      expect(db.tracts.fold<int>(0, (a, t) => a + t.pages), all.length);
      var els = 0, blank = 0, dk = 0, maxUs = 0;
      final sw = Stopwatch()..start();
      for (final r in all) {
        final t0 = sw.elapsedMicroseconds;
        final p = DafPage.fromJsonBytes(await z.decompress(db.pageBlob(r.tract, r.page)!));
        final us = sw.elapsedMicroseconds - t0;
        if (us > maxUs) maxUs = us;
        expect(p.tract, r.tract);
        expect(p.page, r.page);
        els += p.elements.length;
        if (p.elements.isEmpty) blank++;
        dk += p.elements.where((e) => e.commentaryKind != null).length;
      }
      final meanUs = sw.elapsedMicroseconds / all.length;
      // ignore: avoid_print
      print(
        'real db: ${db.tracts.length} tracts, ${all.length} pages, $els elements, $blank blank, '
        '$dk with dk; load+decode mean ${meanUs.toStringAsFixed(0)} us, max $maxUs us',
      );
      expect(blank, 2);
      expect(dk, greaterThan(300000));

      // the fixtures are the same pages as in the database
      for (final s in fixtureStems()) {
        final i = s.indexOf('__');
        final blob = db.pageBlob(s.substring(0, i), s.substring(i + 2))!;
        expect(jsonDecode(utf8.decode(await z.decompress(blob))), jsonDecode(utf8.decode(fixtureBytes(s))), reason: s);
      }
      // and the async path (zstd + parse off the UI isolate) gives the same page
      final p = await decodePageBlob(db.pageBlob(all.first.tract, all.first.page)!, decompressor: z.decompress);
      expect(p.page, all.first.page);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  testWidgets(
    'a sample of real pages prepares (every 25th, plus the blank pages)',
    (tester) async {
      await tester.runAsync(loadFonts);
      final db = DafDatabase.open(path, decompressor: z.decompress);
      addTearDown(db.close);
      final all = db.allPages();
      var n = 0, paras = 0;
      for (var i = 0; i < all.length; i++) {
        final r = all[i];
        final p = DafPage.fromJsonBytes(z.decompressSync(db.pageBlob(r.tract, r.page)!));
        if (i % 25 != 0 && p.elements.isNotEmpty) continue;
        final pp = DafPreparedPage.prepare(p);
        paras += pp.paragraphCount;
        expect(pp.size.height, greaterThan(0));
        pp.dispose();
        n++;
      }
      // ignore: avoid_print
      print('prepared $n real pages, $paras paragraphs');
      expect(n, greaterThan(200));
    },
    skip: skip || !fontsAvailable,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
