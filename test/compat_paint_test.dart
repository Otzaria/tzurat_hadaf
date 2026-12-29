// A page without run styles, listed spaces or a scaled natural line is painted as renderer 0.12.1 painted it, up to
// the rounding of a few glyphs ([kFilledLinePixels]). The painter of that version is kept here in short, and draws
// the same layout for a comparison of the pixels. That the layout is the one of 0.12.1 too is for
// compat_layout_test.dart to check.

import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/src/engine.dart';
import 'package:tzurat_hadaf/src/frame_painter.dart';
import 'package:tzurat_hadaf/src/rule_painter.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'compat_page.dart';
import 'helpers.dart';

const _ink = Color(0xFF111111);

/// 0.12.1's text style of [p] with [extra] px after each character.
TextStyle _text(Piece p, double extra) => TextStyle(
  fontFamily: p.family,
  fontFamilyFallback: p.fonts.fallback,
  fontSize: p.fontSize,
  fontWeight: p.weight,
  letterSpacing: extra == 0 ? null : extra,
  fontFeatures: p.fonts.features(p.role).isEmpty ? null : p.fonts.features(p.role),
  color: _ink,
);

ui.Paragraph _markParagraph(Piece p) {
  final b = ui.ParagraphBuilder(ui.ParagraphStyle(textDirection: TextDirection.rtl))
    ..pushStyle(_text(p, 0).getTextStyle())
    ..addText(p.text);
  final paragraph = b.build()..layout(const ui.ParagraphConstraints(width: double.infinity));
  return paragraph..layout(ui.ParagraphConstraints(width: paragraph.maxIntrinsicWidth));
}

double _markGap(Piece p) => p.joined ? 0 : 0.08 * p.emSize;

void _paintRow(Canvas canvas, Item it, ItemRow row) {
  final b = ui.ParagraphBuilder(ui.ParagraphStyle(textDirection: TextDirection.rtl, textAlign: TextAlign.right));
  final tracked = it.track > 0 ? trackSegments(row.pieces) : null;
  final marks = <(Piece, ui.Paragraph)>[];
  void add(Piece p, String text, double extra) {
    b.pushStyle(_text(p, extra).getTextStyle());
    b.addText(text);
    b.pop();
  }

  for (final (i, p) in row.pieces.indexed) {
    if (p.mark) {
      final mark = _markParagraph(p);
      marks.add((p, mark));
      b.addPlaceholder(
        p.hang ? 0 : mark.maxIntrinsicWidth + _markGap(p),
        p.fontSize,
        PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        baselineOffset: p.fontSize * 0.8,
      );
      continue;
    }
    // stretches of one spacing
    final spans = tracked != null
        ? [for (final (t, spaced) in tracked[i]) (t, spaced ? it.track * p.emSize : (t == ' ' ? row.wordSpacing : 0.0))]
        : [for (var k = 0; k < p.text.length; k++) (p.text[k], p.isGap(k, row.gaps) ? row.wordSpacing : 0.0)];
    var text = '', extra = 0.0;
    for (final (t, e) in spans) {
      if (e != extra && text.isNotEmpty) {
        add(p, text, extra);
        text = '';
      }
      extra = e;
      text += t;
    }
    if (text.isNotEmpty) add(p, text, extra);
  }
  final width = row.contentW + 2;
  final para = b.build()..layout(ui.ParagraphConstraints(width: width));
  final origin = Offset(it.rightOffset(row.contentW) - width, row.baseline - para.alphabeticBaseline);
  canvas.drawParagraph(para, origin);
  final boxes = marks.isEmpty ? const <ui.TextBox>[] : para.getBoxesForPlaceholders();
  var hung = 0.0, next = 0;
  for (final p in row.pieces) {
    if (!p.mark) {
      hung = 0;
      continue;
    }
    final (_, mark) = marks[next];
    final box = boxes[next++];
    final baseline = p.hang ? para.alphabeticBaseline : box.top + p.fontSize * 0.8;
    final raise = 0.85 * p.emSize + p.lift;
    canvas.drawParagraph(
      mark,
      origin + Offset(box.right - hung - mark.maxIntrinsicWidth, baseline - raise - mark.alphabeticBaseline),
    );
    if (p.hang) hung += mark.maxIntrinsicWidth + _markGap(p);
    mark.dispose();
  }
  para.dispose();
}

void _paint(Canvas canvas, DafPreparedPage page) {
  canvas.drawRect(Offset.zero & page.size, Paint()..color = page.style.paper);
  FramePainter(_ink).paintFrames(canvas, page.layout);
  RulePainter(page.page, page.size).paint(canvas, _ink);
  for (final it in page.layout.items) {
    canvas.save();
    canvas.translate(it.anchorRight, 0);
    if (it.scaleX != 1) canvas.scale(it.scaleX, 1);
    for (final row in it.rows) {
      _paintRow(canvas, it, row);
    }
    canvas.restore();
  }
}

void main() {
  final pages = <String, DafPage Function()>{
    'synthetic': compatPage,
    for (final stem in fixtureStems()) stem: () => fixture(stem),
  };
  for (final MapEntry(key: name, value: page) in pages.entries) {
    testWidgets('$name: painted as in 0.12.1', (tester) async {
      await tester.runAsync(loadFonts);
      final p = DafPreparedPage.prepare(page());
      addTearDown(p.dispose);
      final w = p.size.width.ceil(), h = p.size.height.ceil();
      final before = await pixels(tester, w, h, (c) => _paint(c, p));
      expect(before.any((v) => v < 100), isTrue);
      final after = await pixels(tester, w, h, (c) => p.paintPage(c, Offset.zero & p.size));
      expect(diffCount(before, after), lessThanOrEqualTo(kFilledLinePixels));
    }, skip: !fontsAvailable);

    testWidgets('$name: run styles no run uses only take away the rounding of the baselines', (tester) async {
      await tester.runAsync(loadFonts);
      final p = DafPreparedPage.prepare(page());
      final styled = DafPreparedPage.prepare(
        page().copyWith(runStyles: const {'unused': DafRunStyle(size: 3, rise: 1)}),
      );
      addTearDown(p.dispose);
      addTearDown(styled.dispose);
      expect(styled.drawnElements, p.drawnElements);
      for (final i in p.drawnElements) {
        final length = p.page.elements[i].text.length;
        final before = p.boxesForRange(i, 0, length), after = styled.boxesForRange(i, 0, length);
        expect(after, hasLength(before.length));
        for (final (k, b) in before.indexed) {
          expect((after[k].left, after[k].right), (b.left, b.right), reason: 'element $i');
          expect(after[k].top, closeTo(b.top, 1.01), reason: 'element $i');
        }
      }
    }, skip: !fontsAvailable);
  }
}
