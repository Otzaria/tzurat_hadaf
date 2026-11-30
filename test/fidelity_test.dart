// Renders every fixture headless to PNG for visual comparison.
// Opt-in: set TZURAT_FID_OUT to the output folder (and TZURAT_FONTS to the font folder). DAF_WIDTH sets the width (default 1000). The page is drawn
// from its recorded drawing, as the cache shows it. DAF_FID_METRICS=file takes the
// baselines from the font files (DafFontMetrics.fromFontData) instead of the defaults.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

void main() {
  final out = Platform.environment['TZURAT_FID_OUT'];
  final width = double.parse(Platform.environment['DAF_WIDTH'] ?? '1000');
  final fromFiles = Platform.environment['DAF_FID_METRICS'] == 'file';

  testWidgets('render fixtures to PNG', (tester) async {
    await tester.runAsync(loadFonts);
    final dir = Directory(out!)..createSync(recursive: true);
    final stats = StringBuffer('page\titems\toverflow\tmgLoose\tparagraphs\n');
    var style = const DafStyle();
    if (fromFiles) {
      DafFontMetrics m(String f) => DafFontMetrics.fromFontData(File('$fontsDir/$f').readAsBytesSync());
      style = DafStyle(
        fonts: const DafFonts().withMetrics(
          square: m('OTVilna-Regular.otf'),
          rashi: m('Mekorot-Rashi.ttf'),
          title: m('RommVilna-Title.otf'),
        ),
      );
    }
    for (final stem in fixtureStems()) {
      final page = fixture(stem);
      final h = (width * page.aspect).ceilToDouble();
      await tester.binding.setSurfaceSize(Size(width, h));
      tester.view.physicalSize = Size(width, h);
      tester.view.devicePixelRatio = 1;
      final layout = DafLayout.decide(page, style: style, layoutWidth: width);
      final pp = DafPreparedPage.fromLayout(layout)..prepareDrawing();
      final key = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.rtl,
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: width,
                height: h,
                child: DafPageView(page: pp),
              ),
            ),
          ),
        ),
      );
      final ro = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = await tester.runAsync(() async {
        final img = await ro.toImage(pixelRatio: 1);
        final bd = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        return bd!.buffer.asUint8List();
      });
      File('${dir.path}/$stem.png').writeAsBytesSync(bytes!);
      final s = layout.stats;
      stats.writeln('$stem\t${s['items']}\t${s['overflow']}\t${s['mgLoose']}\t${pp.paragraphCount}');
      pp.dispose();
    }
    File('${dir.path}/stats.tsv').writeAsStringSync(stats.toString());
    tester.view.reset();
    await tester.binding.setSurfaceSize(null);
  }, skip: out == null || !fontsAvailable);
}
