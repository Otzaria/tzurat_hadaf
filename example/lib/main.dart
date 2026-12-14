// Example: shows tzurat-hadaf pages fit to width, with zoom, page flipping and a tap
// that reports what is under the pointer.
//
// usage: tzurat_hadaf_example [path/to/tzurat_hadaf.db] [--fonts=<folder with the font files>]
// Without a database it shows the package's test fixtures (../test/fixtures).
// With --bench=<out.json> it runs the performance harness instead (see bench.dart).
import 'dart:io';

// The example is a Material app for Flutter >= 3.44, where material_ui is not yet the replacement.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'bench.dart';

/// Database and font folder when none is given on the command line.
final defaultDb = Platform.environment['TZURAT_DB'] ?? 'tzurat_hadaf.db';
const defaultFonts = 'fonts';

/// Font files under the default family names of [DafFonts].
const fontFiles = {
  'OTVilna': ['OTVilna-Regular.otf', 'OTVilna-Bold.otf'],
  'RommTitle': ['RommVilna-Title.otf'],
  'MekorotRashi': ['Mekorot-Rashi.ttf'],
  'RommVilna': ['RommVilna-Regular.ttf'],
  'FrankRuhl': ['FrankRuhlLibre.ttf'],
};

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  String? dbPath, fontsDir, benchOut;
  final benchOpts = <String, String>{};
  for (final a in args) {
    if (a.startsWith('--fonts=')) {
      fontsDir = a.substring(8);
    } else if (a.startsWith('--bench=')) {
      benchOut = a.substring(8);
    } else if (a.startsWith('--') && a.contains('=')) {
      final i = a.indexOf('=');
      benchOpts[a.substring(2, i)] = a.substring(i + 1);
    } else {
      dbPath = a;
    }
  }
  fontsDir ??= Platform.environment['TZURAT_FONTS'] ?? defaultFonts;
  await loadFontsFrom(fontsDir);
  if (benchOut != null) {
    final db = DafDatabase.open(dbPath ?? defaultDb);
    runApp(
      Directionality(
        textDirection: TextDirection.rtl,
        child: BenchApp(db: db, refs: db.allPages(), opt: BenchOptions(benchOut, benchOpts)),
      ),
    );
    return;
  }
  final source = await PageSource.open(dbPath ?? defaultDb);
  runApp(ExampleApp(source: source));
}

/// The host registers the fonts; here at run time from a folder, so nothing is bundled.
Future<void> loadFontsFrom(String dir) async {
  for (final e in fontFiles.entries) {
    final files = e.value.map((f) => File('$dir/$f')).where((f) => f.existsSync()).toList();
    if (files.isEmpty) continue;
    final l = FontLoader(e.key);
    for (final f in files) {
      l.addFont(f.readAsBytes().then(ByteData.sublistView));
    }
    await l.load();
  }
}

/// Pages from a database, or from the fixture JSON files when there is no database.
class PageSource {
  PageSource._(this.labels, this.loader, this.description, [this.db]);

  static Future<PageSource> open(String dbPath) async {
    if (File(dbPath).existsSync()) {
      final db = DafDatabase.open(dbPath);
      final refs = db.allPages();
      return PageSource._(
        [for (final r in refs) '${r.tract} ${r.page}'],
        (i) => db.load(refs[i]),
        '${refs.length} pages from $dbPath',
        db,
      );
    }
    final dir = _findFixtures();
    final files = dir == null
        ? <File>[]
        : (dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList()
            ..sort((a, b) => a.path.compareTo(b.path)));
    return PageSource._(
      [for (final f in files) f.uri.pathSegments.last.replaceAll('.json', '').replaceAll('__', ' ')],
      (i) async => DafPage.fromJsonBytes(await files[i].readAsBytes()),
      'no database at $dbPath; ${files.length} fixture pages',
    );
  }

  static Directory? _findFixtures() {
    for (final start in [Directory.current, File(Platform.resolvedExecutable).parent]) {
      Directory? d = start;
      for (var k = 0; k < 10 && d != null; k++) {
        final f = Directory('${d.path}/test/fixtures');
        if (f.existsSync() && File('${d.path}/pubspec.yaml').existsSync()) return f;
        final up = d.parent;
        d = up.path == d.path ? null : up;
      }
    }
    return null;
  }

  final List<String> labels;
  final DafPageLoader loader;
  final String description;
  final DafDatabase? db;
}

class ExampleApp extends StatefulWidget {
  const ExampleApp({super.key, required this.source});
  final PageSource source;

  @override
  State<ExampleApp> createState() => _ExampleAppState();
}

class _ExampleAppState extends State<ExampleApp> {
  late final DafPageCache cache = DafPageCache(
    length: widget.source.labels.length,
    loader: widget.source.loader,
    radius: 2,
  );
  final viewer = TransformationController();
  // tells the page view what is on screen, so it paints only that when zoomed in
  late final viewport = DafViewport(controller: viewer);
  final focus = FocusNode();
  var index = 0;
  var dark = false;
  String status = '';

  /// The tapped word on page [tappedPage], underlined with a decoration.
  List<DafDecoration> tapped = const [];
  int? tappedPage;

  @override
  void initState() {
    super.initState();
    status = widget.source.description;
    if (cache.length > 0) cache.focus(0);
  }

  @override
  void dispose() {
    cache.dispose();
    viewport.dispose();
    viewer.dispose();
    focus.dispose();
    widget.source.db?.close();
    super.dispose();
  }

  void go(int delta) {
    final n = (index + delta).clamp(0, cache.length - 1);
    if (n == index) return;
    setState(() {
      index = n;
      tapped = const [];
    });
    cache.focus(n);
    viewer.value = Matrix4.identity();
  }

  void toggleDark() {
    setState(() => dark = !dark);
    cache.style = dark ? DafStyle.dark : const DafStyle();
  }

  KeyEventResult onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    // Hebrew books open to the left: the left arrow is the next page
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.pageDown) {
      go(1);
    } else if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.pageUp) {
      go(-1);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// `TZURAT_EXAMPLE_SMOKE=file`: write what the first frame showed, then quit
  /// (lets a script check that the built app runs). With `TZURAT_EXAMPLE_SMOKE_PAGES=n`
  /// it first flips through n pages.
  var _smokeDone = false;
  void _smoke(DafPreparedPage page) {
    final out = Platform.environment['TZURAT_EXAMPLE_SMOKE'];
    if (out == null || _smokeDone) return;
    final flips = int.tryParse(Platform.environment['TZURAT_EXAMPLE_SMOKE_PAGES'] ?? '') ?? 0;
    if (index < flips && index < cache.length - 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) => go(1));
      return;
    }
    _smokeDone = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final els = page.drawnElements.toList();
      final h = els.isEmpty ? null : page.hitTest(page.elementRect(els.first)!.center);
      File(out).writeAsStringSync(
        '${widget.source.description}\n'
        'shown page ${index + 1}: ${page.paragraphCount} paragraphs, decide ${page.decideMicros} us, '
        'build ${page.buildMicros} us, first hit $h\n',
      );
      exit(0);
    });
  }

  void onTap(DafPreparedPage page, Offset local, Size size) {
    final h = page.hitTest(page.toPage(local, size));
    final text = h == null ? '' : page.page.elements[h.element].text;
    var a = h?.offset ?? 0, b = a;
    while (a > 0 && text[a - 1] != ' ') {
      a--;
    }
    while (b < text.length && text[b] != ' ') {
      b++;
    }
    setState(() {
      status = h == null ? 'nothing here' : h.toString();
      tappedPage = index;
      tapped = h == null || !h.isOverText
          ? const []
          : [
              DafDecoration(
                range: DafTextRange(h.element, a, b),
                color: Colors.red,
                style: DafDecorationStyle.underline,
              ),
            ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final n = cache.length;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light, useMaterial3: true),
      home: Focus(
        focusNode: focus,
        autofocus: true,
        onKeyEvent: onKey,
        child: Scaffold(
          appBar: AppBar(
            title: Text(n == 0 ? 'no pages' : '${widget.source.labels[index]}  (${index + 1}/$n)'),
            actions: [
              IconButton(tooltip: 'previous', icon: const Icon(Icons.chevron_right), onPressed: () => go(-1)),
              IconButton(tooltip: 'next', icon: const Icon(Icons.chevron_left), onPressed: () => go(1)),
              IconButton(
                tooltip: 'dark mode',
                icon: Icon(dark ? Icons.light_mode : Icons.dark_mode),
                onPressed: toggleDark,
              ),
            ],
          ),
          body: n == 0
              ? Center(child: Text(status))
              : ListenableBuilder(
                  listenable: cache,
                  builder: (context, _) {
                    final page = cache.peek(index);
                    final err = cache.errors[index];
                    if (err != null) return Center(child: Text('$err'));
                    if (page == null) return const Center(child: CircularProgressIndicator());
                    _smoke(page);
                    return LayoutBuilder(
                      builder: (context, c) {
                        final w = c.maxWidth;
                        viewport.viewportSize = c.biggest;
                        final size = Size(w, w * page.size.height / page.size.width);
                        return InteractiveViewer(
                          transformationController: viewer,
                          constrained: false,
                          minScale: 1,
                          maxScale: 10,
                          child: GestureDetector(
                            onTapUp: (d) => onTap(page, d.localPosition, size),
                            child: SizedBox.fromSize(
                              size: size,
                              child: DafPageView(
                                page: page,
                                viewport: viewport,
                                decorations: tappedPage == index ? tapped : const [],
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
          bottomNavigationBar: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(status, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ),
      ),
    );
  }
}
