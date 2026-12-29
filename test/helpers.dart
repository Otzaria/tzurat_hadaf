// Test helpers: fixtures, fonts, a zstd codec and a format-v1 database builder.
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sq;
import 'package:tzurat_hadaf/tzurat_hadaf.dart';
import 'package:zstandard_native/zstandard_native.dart';

final String pkgDir = () {
  var d = Directory.current;
  while (!File('${d.path}/pubspec.yaml').existsSync() ||
      !File('${d.path}/pubspec.yaml').readAsStringSync().contains('name: tzurat_hadaf')) {
    d = d.parent;
  }
  return d.path;
}();

String get fixturesDir => '$pkgDir/test/fixtures';

/// Fixture file stems (`<tract>__<page>`), sorted.
List<String> fixtureStems() =>
    (Directory(fixturesDir)
          .listSync()
          .whereType<File>()
          .map((f) => f.uri.pathSegments.last)
          .where((n) => n.endsWith('.json'))
          .map((n) => n.substring(0, n.length - 5))
          .toList())
      ..sort();

Uint8List fixtureBytes(String stem) => File('$fixturesDir/$stem.json').readAsBytesSync();
DafPage fixture(String stem) => DafPage.fromJsonBytes(fixtureBytes(stem));

// ---------------------------------------------------------------------------------
// fonts

/// The folder with the font files (TZURAT_FONTS; default `fonts/` in the package folder,
/// which git ignores).
String get fontsDir => Platform.environment['TZURAT_FONTS'] ?? '$pkgDir/fonts';

bool get fontsAvailable => File('$fontsDir/OTVilna-Regular.otf').existsSync();

/// Whether [file] is in [fontsDir]. CI has no public copy of RommVilna-Title.otf: the title role then
/// falls back to Romm Vilna, and the tests that read the file itself skip.
bool hasFont(String file) => File('$fontsDir/$file').existsSync();

bool _fontsLoaded = false;

/// Registers the fonts under the default [DafFonts] family names.
Future<void> loadFonts() async {
  if (_fontsLoaded) return;
  Future<void> fam(String name, List<String> files) async {
    final have = files.where(hasFont).toList();
    if (have.isEmpty) return;
    final l = FontLoader(name);
    for (final f in have) {
      l.addFont(Future.value(ByteData.sublistView(File('$fontsDir/$f').readAsBytesSync())));
    }
    await l.load();
  }

  const f = DafFonts();
  await fam(f.square, ['OTVilna-Regular.otf', 'OTVilna-Bold.otf']);
  await fam(f.title, ['RommVilna-Title.otf']);
  await fam(f.rashi, ['Mekorot-Rashi.ttf']);
  await fam(f.fallback[0], ['RommVilna-Regular.ttf']);
  await fam(f.fallback[1], ['FrankRuhlLibre.ttf']);
  _fontsLoaded = true;
}

// ---------------------------------------------------------------------------------
// zstd

/// Compress/decompress for tests. Uses the real zstd library when its DLL is found
/// (TZURAT_ZSTD_DLL, or the example's Windows build); otherwise writes frames of raw
/// blocks (valid zstd, RFC 8878) and reads frames of raw/RLE blocks.
class TestZstd {
  TestZstd._(this.codec, this.dll);

  static final TestZstd instance = () {
    final cands = [
      Platform.environment['TZURAT_ZSTD_DLL'],
      for (final m in ['Profile', 'Release', 'Debug'])
        '$pkgDir/example/build/windows/x64/runner/$m/zstandard_windows.dll',
    ];
    for (final c in cands) {
      if (c != null && File(c).existsSync()) {
        return TestZstd._(ZstandardNativeCodec(ZstandardNativeBindings(ffi.DynamicLibrary.open(c))), c);
      }
    }
    return TestZstd._(null, null);
  }();

  final ZstandardNativeCodec? codec;
  final String? dll;

  bool get isReal => codec != null;

  Uint8List compress(Uint8List data) => codec != null ? codec!.compress(data, 19)! : rawFrame(data);

  Future<Uint8List> decompress(Uint8List frame) async => decompressSync(frame);

  Uint8List decompressSync(Uint8List frame) {
    if (codec != null) {
      final out = codec!.decompress(frame);
      if (out == null) throw const FormatException('zstd decode failed');
      return out;
    }
    return readRawFrame(frame);
  }

  static Uint8List rawFrame(Uint8List data) {
    final b = BytesBuilder();
    b.add([0x28, 0xB5, 0x2F, 0xFD]); // magic
    b.addByte(0xA0); // FCS 4 bytes, single segment, no checksum, no dictionary
    b.add([data.length & 0xFF, (data.length >> 8) & 0xFF, (data.length >> 16) & 0xFF, (data.length >> 24) & 0xFF]);
    const max = 128 * 1024;
    var i = 0;
    do {
      final n = (data.length - i).clamp(0, max);
      final last = i + n >= data.length ? 1 : 0;
      final h = last | (0 << 1) | (n << 3);
      b.add([h & 0xFF, (h >> 8) & 0xFF, (h >> 16) & 0xFF]);
      b.add(Uint8List.sublistView(data, i, i + n));
      i += n;
    } while (i < data.length);
    return b.takeBytes();
  }

  static Uint8List readRawFrame(Uint8List f) {
    if (f.length < 5 || f[0] != 0x28 || f[1] != 0xB5 || f[2] != 0x2F || f[3] != 0xFD) {
      throw const FormatException('not a zstd frame');
    }
    final fhd = f[4];
    final fcsFlag = fhd >> 6, single = (fhd >> 5) & 1, dictFlag = fhd & 3, checksum = (fhd >> 2) & 1;
    var p = 5;
    if (single == 0) p++;
    p += const [0, 1, 2, 4][dictFlag];
    p += fcsFlag == 0 ? single : const [0, 2, 4, 8][fcsFlag];
    final out = BytesBuilder();
    while (true) {
      final h = f[p] | (f[p + 1] << 8) | (f[p + 2] << 16);
      p += 3;
      final last = h & 1, type = (h >> 1) & 3, size = h >> 3;
      if (type == 0) {
        out.add(Uint8List.sublistView(f, p, p + size));
        p += size;
      } else if (type == 1) {
        out.add(Uint8List(size)..fillRange(0, size, f[p]));
        p += 1;
      } else {
        throw const FormatException('compressed zstd blocks need the real zstd library (set TZURAT_ZSTD_DLL)');
      }
      if (last == 1) break;
    }
    if (checksum == 1) p += 4;
    return out.takeBytes();
  }
}

// ---------------------------------------------------------------------------------
// database

int _gematria(String s) {
  const v = {
    'א': 1,
    'ב': 2,
    'ג': 3,
    'ד': 4,
    'ה': 5,
    'ו': 6,
    'ז': 7,
    'ח': 8,
    'ט': 9,
    'י': 10,
    'כ': 20,
    'ל': 30,
    'מ': 40,
    'נ': 50,
    'ס': 60,
    'ע': 70,
    'פ': 80,
    'צ': 90,
    'ק': 100,
    'ר': 200,
    'ש': 300,
    'ת': 400,
  };
  return s.split('').fold(0, (a, c) => a + (v[c] ?? 0));
}

/// Sort key of a page stem like `יד-ב`.
int pageKey(String stem) {
  final i = stem.lastIndexOf('-');
  return _gematria(stem.substring(0, i)) * 2 + (stem.substring(i + 1) == 'ב' ? 1 : 0);
}

/// Builds a format-v1 database at [path] from the fixtures, exactly as DAF-FORMAT.md says.
/// Tracts get `ord` in the order of [tractOrder] (default: sorted names).
void buildFixtureDb(
  String path, {
  Map<String, String>? metaOverride,
  List<String>? stems,
  Uint8List Function(Uint8List)? compress,
}) {
  final f = File(path);
  if (f.existsSync()) f.deleteSync();
  final db = sq.sqlite3.open(path);
  try {
    db.execute('''
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE tract(name TEXT PRIMARY KEY, ord INTEGER NOT NULL UNIQUE, pages INTEGER NOT NULL);
CREATE TABLE page(
  tract TEXT NOT NULL,
  page  TEXT NOT NULL,
  ord   INTEGER NOT NULL,
  data  BLOB NOT NULL,
  PRIMARY KEY(tract, page)
) WITHOUT ROWID;
CREATE UNIQUE INDEX page_ord ON page(tract, ord);
''');
    final byTract = <String, List<String>>{};
    for (final s in stems ?? fixtureStems()) {
      final i = s.indexOf('__');
      (byTract[s.substring(0, i)] ??= []).add(s.substring(i + 2));
    }
    final tracts = byTract.keys.toList()..sort();
    var total = 0;
    final insT = db.prepare('INSERT INTO tract VALUES (?, ?, ?)');
    final insP = db.prepare('INSERT INTO page VALUES (?, ?, ?, ?)');
    final z = compress ?? TestZstd.instance.compress;
    for (var t = 0; t < tracts.length; t++) {
      final pages = byTract[tracts[t]]!..sort((a, b) => pageKey(a).compareTo(pageKey(b)));
      insT.execute([tracts[t], t, pages.length]);
      for (var o = 0; o < pages.length; o++) {
        insP.execute([tracts[t], pages[o], o, z(fixtureBytes('${tracts[t]}__${pages[o]}'))]);
        total++;
      }
    }
    insT.close();
    insP.close();
    final meta = {
      'format': 'tzurat-hadaf-page',
      'version': '1',
      'compression': 'zstd',
      'pages': '$total',
      'release': 'test',
      'created': DateTime.now().toUtc().toIso8601String(),
      ...?metaOverride,
    };
    final insM = db.prepare('INSERT INTO meta VALUES (?, ?)');
    for (final e in meta.entries) {
      insM.execute([e.key, e.value]);
    }
    insM.close();
  } finally {
    db.close();
  }
}

/// A fresh temp folder for one test file.
Directory tempDir(String name) {
  final base = Platform.environment['TZURAT_TEST_TMP'] ?? '$pkgDir/build/test_tmp';
  return Directory('$base/$name')..createSync(recursive: true);
}

String prettyJson(Object o) => const JsonEncoder.withIndent(' ').convert(o);

/// A test app without the Material library: the left-to-right [Directionality] a `MaterialApp` gives.
Widget testApp(Widget home) => Directionality(textDirection: TextDirection.ltr, child: home);

/// Keeps a ticker running (a stand-in for a progress indicator).
class Spinner extends StatefulWidget {
  const Spinner({super.key});

  @override
  State<Spinner> createState() => _SpinnerState();
}

class _SpinnerState extends State<Spinner> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(turns: _c, child: const SizedBox.square(dimension: 20));
}

// ---------------------------------------------------------------------------------
// pixels

/// Paints [paint] into a [w]x[h] image and returns its RGBA bytes.
Future<Uint8List> pixels(WidgetTester tester, int w, int h, void Function(Canvas) paint) async {
  final rec = ui.PictureRecorder();
  paint(Canvas(rec));
  final pic = rec.endRecording();
  final bytes = await tester.runAsync(() async {
    final img = await pic.toImage(w, h);
    final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    img.dispose();
    return bd!.buffer.asUint8List();
  });
  pic.dispose();
  return bytes!;
}

/// The most pixels of a page (of about 1.5 million) that may differ between lines the engine fills and lines
/// with word spacing. They stand within [kFilledLineError] px of each other, and a glyph on the edge between two
/// subpixel positions falls to either side.
const kFilledLinePixels = 300;

/// The most px between a character's edges in the two ([kFilledLinePixels]).
const kFilledLineError = 0.01;

int diffCount(Uint8List a, Uint8List b) {
  var n = 0;
  for (var i = 0; i < a.length; i += 4) {
    if (a[i] != b[i] || a[i + 1] != b[i + 1] || a[i + 2] != b[i + 2] || a[i + 3] != b[i + 3]) n++;
  }
  return n;
}
