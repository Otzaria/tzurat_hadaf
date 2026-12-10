import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sq;
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

void main() {
  final dir = tempDir('database_test');
  final z = TestZstd.instance;

  test('zstd codec of the tests (${z.isReal ? 'real zstd library' : 'raw-block frames'})', () async {
    final b = fixtureBytes('ברכות__ב-א');
    final f = z.compress(b);
    if (z.isReal) expect(f.length, lessThan(b.length ~/ 3));
    expect(await z.decompress(f), b);
    // raw-block frames are always readable by the fallback reader
    expect(TestZstd.readRawFrame(TestZstd.rawFrame(b)), b);
  });

  test('round trip: build a v1 database from the fixtures and read it back', () async {
    final path = '${dir.path}/round.db';
    buildFixtureDb(path);
    final db = DafDatabase.open(path, decompressor: z.decompress);
    addTearDown(db.close);

    expect(db.meta['format'], 'tzurat-hadaf-page');
    expect(db.meta['version'], '1');
    expect(db.meta['pages'], '8');

    final tracts = db.tracts;
    expect(tracts.map((t) => t.ord), [for (var i = 0; i < tracts.length; i++) i]);
    expect(tracts.fold<int>(0, (a, t) => a + t.pages), 8);
    final ber = tracts.firstWhere((t) => t.name == 'ברכות');
    expect(ber.pages, 3);
    expect(db.pages('ברכות').map((r) => r.page), ['ב-א', 'ב-ב', 'יד-ב']);
    expect(db.pages('ברכות').map((r) => r.ord), [0, 1, 2]);
    expect(db.pages('no such tract'), isEmpty);

    final all = db.allPages();
    expect(all, hasLength(8));
    var k = 0;
    for (final t in tracts) {
      for (final r in db.pages(t.name)) {
        expect(all[k++], r);
      }
    }

    for (final r in all) {
      final p = await db.load(r);
      final want = jsonDecode(utf8.decode(fixtureBytes('${r.tract}__${r.page}'))) as Map<String, dynamic>;
      expect(p.tract, r.tract);
      expect(p.page, r.page);
      expect(p.elements.length, (want['els'] as List).length);
      expect(
        p.elements.map((e) => e.text).join('\n'),
        (want['els'] as List).map((e) => ((e as Map)['runs'] as List).map((x) => (x as List)[0]).join()).join('\n'),
      );
    }
    expect(db.pageBlob('ברכות', 'קכ-א'), isNull);
    expect(() => db.loadPage('ברכות', 'קכ-א'), throwsArgumentError);

    final blob = db.pageBlob('ברכות', 'ב-א')!;
    final p = await decodePageBlob(blob, decompressor: z.decompress);
    expect(p.page, 'ב-א');
  });

  test('a database of an unknown version is refused', () {
    final path = '${dir.path}/v2.db';
    buildFixtureDb(path, metaOverride: {'version': '3'}, stems: ['ברכות__ב-א']);
    expect(() => DafDatabase.open(path), throwsA(isA<DafVersionException>()));
  });

  test('a database of another format or compression is refused', () {
    final p1 = '${dir.path}/fmt.db';
    buildFixtureDb(p1, metaOverride: {'format': 'something-else'}, stems: ['ברכות__ב-א']);
    expect(() => DafDatabase.open(p1), throwsA(isA<DafFormatException>()));
    final p2 = '${dir.path}/gz.db';
    buildFixtureDb(p2, metaOverride: {'compression': 'gzip'}, stems: ['ברכות__ב-א']);
    expect(() => DafDatabase.open(p2), throwsA(isA<DafFormatException>()));
  });

  test('a database without meta.compression, or without the page table, is refused', () {
    final p1 = '${dir.path}/nocomp.db';
    buildFixtureDb(p1, stems: ['ברכות__ב-א']);
    final raw = sq.sqlite3.open(p1);
    raw.execute("DELETE FROM meta WHERE key = 'compression'");
    raw.close();
    expect(() => DafDatabase.open(p1), throwsA(isA<DafFormatException>()));
    final p2 = '${dir.path}/nopage.db';
    buildFixtureDb(p2, stems: ['ברכות__ב-א']);
    final raw2 = sq.sqlite3.open(p2);
    raw2.execute('DROP TABLE page');
    raw2.close();
    expect(() => DafDatabase.open(p2), throwsA(isA<DafFormatException>()));
  });

  test('a file that is not a page database is refused', () {
    final path = '${dir.path}/empty.db';
    final f = File(path);
    if (f.existsSync()) f.deleteSync();
    // an empty file is a valid empty SQLite database without the tables
    f.writeAsBytesSync([]);
    expect(() => DafDatabase.open(path), throwsA(isA<DafFormatException>()));
  });

  test('a page with an unknown page version is refused on load', () async {
    final path = '${dir.path}/pagev2.db';
    buildFixtureDb(
      path,
      stems: ['ברכות__ב-א'],
      compress: (b) {
        final j = jsonDecode(utf8.decode(b)) as Map<String, dynamic>;
        j['v'] = 3;
        return z.compress(utf8.encode(jsonEncode(j)));
      },
    );
    final db = DafDatabase.open(path, decompressor: z.decompress);
    addTearDown(db.close);
    await expectLater(db.loadPage('ברכות', 'ב-א'), throwsA(isA<DafVersionException>()));
  });
}
