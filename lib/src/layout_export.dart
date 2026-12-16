import 'dart:ui' show Color, FontFeature, FontWeight, Offset, Path, Rect, Size;

import 'package:flutter/foundation.dart';

import 'model.dart';
import 'style.dart';

/// Everything [DafPreparedPage.paintContent] draws, read-only, for redrawing a page elsewhere (a vector
/// PDF with the host's own shaper and embedded fonts). From [DafPreparedPage.exportLayout].
///
/// All coordinates are page coordinates: logical px at the page's layout width, x from the left, y from
/// the top, the space [DafPreparedPage.paintPage] maps to its destination with
/// [DafPreparedPage.paintTransform]. Draw [frames], then [diagrams], [rules] and [lines], in [ink] on [paper].
@immutable
class DafLayoutExport {
  /// Built by [DafPreparedPage.exportLayout].
  const DafLayoutExport({
    required this.size,
    required this.paper,
    required this.ink,
    required this.frames,
    required this.diagrams,
    this.rules = const [],
    required this.lines,
  });

  /// The page size in page coordinates (layout width × layout width × aspect).
  final Size size;

  /// The paper color ([DafStyle.paper]), under everything.
  final Color paper;

  /// The ink color ([DafStyle.ink]) of the frames, diagrams and text.
  final Color ink;

  /// The ornamental frames around tractate-opening headers.
  final List<DafExportFrame> frames;

  /// The monochrome diagrams (page format v2).
  final List<DafExportDiagram> diagrams;

  /// The separator lines (the class `rule`).
  final List<DafExportRule> rules;

  /// The drawn text elements (lines, headings, the header), in drawing order. A heading with rows
  /// ([DafElement.rows]) has one line per row, with the same [DafExportLine.element].
  final List<DafExportLine> lines;
}

/// A separator line: [rect] filled with the ink color.
@immutable
class DafExportRule {
  /// Built by [DafPreparedPage.exportLayout].
  const DafExportRule({required this.element, required this.rect});

  /// Index of the element in [DafPage.elements].
  final int element;

  /// The filled rectangle.
  final Rect rect;
}

/// One drawn text element, or one row of a heading: a single-line paragraph, scaled horizontally by [scaleX] around [anchorRight].
///
/// A point of the paragraph (its own coordinates, before the scale) maps to the page with [toPage]. The
/// boxes of [runs] are already in page coordinates.
@immutable
class DafExportLine {
  /// Built by [DafPreparedPage.exportLayout].
  const DafExportLine({
    required this.element,
    this.row = 0,
    required this.bounds,
    required this.baseline,
    required this.scaleX,
    required this.anchorRight,
    required this.origin,
    required this.wordSpacing,
    this.gaps = const [],
    required this.track,
    required this.runs,
  });

  /// Index of the element in [DafPage.elements].
  final int element;

  /// The row of a heading with rows ([DafElement.rows]), from 0 at the top; 0 for any other element.
  final int row;

  /// The element's box ([DafPreparedPage.elementRect]), the same for all rows of a heading.
  final Rect bounds;

  /// y of the alphabetic baseline of the line's text.
  final double baseline;

  /// The horizontal scale the line is drawn at (its squeeze or stretch; 1 for most lines). Glyph advances,
  /// letter and word spacing are multiplied by it; heights are not.
  final double scaleX;

  /// x of the line box's right edge, the origin of [scaleX].
  final double anchorRight;

  /// The paragraph's origin relative to (anchorRight, 0), before [scaleX].
  final Offset origin;

  /// The px added after each space (before [scaleX]), or only after the spaces in [gaps]; 0 for most lines. Each
  /// row of a justified heading has its own.
  final double wordSpacing;

  /// The only spaces that take [wordSpacing], as offsets in [DafElement.text] (those of this [row]); empty: every
  /// space does.
  final List<int> gaps;

  /// The letter spacing of tracked letters in em of each run's [DafExportRun.emSize] (`track`).
  final double track;

  /// The line's runs in element order: one per [DafElement.runs] entry. A row of a heading has only the runs
  /// with text in it; a run that goes on in the next row is in both, each with its part, and the space the row
  /// breaks at ends the row, without width.
  final List<DafExportRun> runs;

  /// Maps a point of the paragraph to page coordinates.
  Offset toPage(Offset paragraphPoint) =>
      Offset(anchorRight + (paragraphPoint.dx + origin.dx) * scaleX, paragraphPoint.dy + origin.dy);
}

/// One run as drawn: its text, resolved font, spacing and laid-out boxes.
@immutable
class DafExportRun {
  /// Built by [DafPreparedPage.exportLayout].
  const DafExportRun({
    required this.run,
    required this.start,
    required this.end,
    required this.text,
    required this.role,
    required this.fontFamily,
    required this.fontFamilyFallback,
    this.fontFeatures = const [],
    required this.fontWeight,
    required this.fontSize,
    required this.emSize,
    required this.letterSpacing,
    required this.wordSpacing,
    required this.isMark,
    required this.color,
    required this.baseline,
    this.rise = 0,
    required this.clusters,
    required this.words,
  });

  /// Index of the run in [DafElement.runs].
  final int run;

  /// The UTF-16 range [start, end) of [text] in [DafElement.text].
  final int start, end;

  /// The text drawn: the run's text, unchanged (its part in this row of a heading with rows).
  final String text;

  /// The run's typeface role (square, Rashi script or title), which [fontFamily] resolves.
  final DafFontRole role;

  /// The family the run is drawn in (the page's, element's or host's font for [role]), and the fallback
  /// families for characters it lacks. The engine picks a fallback per character; the export does not
  /// say which one it picked.
  final String fontFamily;

  /// The fallback families, in order ([DafFonts.fallback]).
  final List<String> fontFamilyFallback;

  /// The OpenType features the run is shaped with.
  final List<FontFeature> fontFeatures;

  /// The weight drawn: 400, or 700 for bold runs and headings.
  final FontWeight fontWeight;

  /// The font size drawn, in px: [emSize] times the font's size adjustment.
  final double fontSize;

  /// The CSS font size of the run, in px: after `small`, `mk`, `cap`, `b`/`lead` sizes and `rashiEm`,
  /// before the size adjustment.
  final double emSize;

  /// The px added after each tracked letter (before the line's scaleX); see [DafExportBox.spacing].
  final double letterSpacing;

  /// The px added after each space (before the line's scaleX), or only after those in the line's
  /// [DafExportLine.gaps]; [DafExportBox.spacing] tells it per space.
  final double wordSpacing;

  /// A raised reference mark (`mk`), drawn in its own paragraph above the line's baseline.
  final bool isMark;

  /// The ink color the run is drawn in.
  final Color color;

  /// y of this run's baseline: the line's, or the raised baseline of a mark.
  final double baseline;

  /// How far this run's baseline is raised above the line's ([DafExportLine.baseline]), in page
  /// coordinates (positive up): 0 for ordinary runs, the raise of a reference mark. A PDF can draw a mark
  /// on its line with a text rise (`Ts`) of this value times the page scale, so text extraction keeps it
  /// in the line.
  final double rise;

  /// One box per grapheme cluster (a letter with its nikud and ta'amim), in text order.
  final List<DafExportBox> clusters;

  /// One box per word (a run of the text without white space), in text order.
  final List<DafExportBox> words;

  /// Whether the run is drawn bold ([fontWeight] 600 or more).
  bool get bold => fontWeight.value >= FontWeight.w600.value;
}

/// A piece of a run as laid out by the paragraph that paints it.
@immutable
class DafExportBox {
  /// Built by [DafPreparedPage.exportLayout].
  const DafExportBox(this.text, this.start, this.end, this.rect, this.spacing);

  /// The text of the box: one grapheme cluster, or one word.
  final String text;

  /// UTF-16 range [start, end) in [DafElement.text].
  final int start, end;

  /// Page coordinates, after the line's scaleX: horizontally the advance of the text with its spacing;
  /// vertically the paragraph's box for that text (its font's ascent to descent), not the line's box, which
  /// is [DafExportLine.bounds]. Place glyphs on the run's [DafExportRun.baseline], not at a box edge.
  final Rect rect;

  /// The spacing the paragraph added inside [rect], in px before the line's scaleX: the letter spacing of a
  /// tracked letter or the word spacing of a space (0 when none; for a word, the sum over its letters). In
  /// right-to-left text the engine puts a letter's spacing at its right, so the glyph itself starts at
  /// `rect.left` and spans `rect.width - spacing * scaleX`.
  final double spacing;
}

/// A monochrome diagram: [mask] scaled into [rect].
@immutable
class DafExportDiagram {
  /// Built by [DafPreparedPage.exportLayout].
  const DafExportDiagram({required this.element, required this.rect, required this.mask, required this.altText});

  /// Index of the element in [DafPage.elements].
  final int element;

  /// Where the mask is drawn, scaled to fill it.
  final Rect rect;

  /// The 1-bit ink mask (row-major, most significant bit first, rows byte-aligned; 1 = ink), its pixel size
  /// and its source scan reference. A PDF image mask (`/ImageMask true /Decode [1 0]`) takes [DafDiagram.bits]
  /// as it is.
  final DafDiagram mask;

  /// The diagram's alternative text (the element's runs), for the PDF's accessibility tags.
  final String altText;

  /// The mask as 8-bit alpha, one byte per pixel (255 = ink, 0 = transparent), row-major.
  Uint8List alphaMask() {
    final w = mask.width, h = mask.height, stride = (w + 7) ~/ 8;
    final out = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (mask.bits[y * stride + x ~/ 8] & (128 >> (x % 8)) != 0) out[y * w + x] = 255;
      }
    }
    return out;
  }
}

/// The ornamental frame of a tractate-opening header: the art ([art], [artSize] units square) drawn as a
/// 9-slice, tile by tile.
@immutable
class DafExportFrame {
  /// Built by [DafPreparedPage.exportLayout].
  const DafExportFrame({required this.element, required this.rect, required this.borderWidth, required this.tiles});

  /// Index of the header element in [DafPage.elements].
  final int element;

  /// The frame's outer rectangle.
  final Rect rect;

  /// The width of the frame's border (a corner tile's side), in page coordinates.
  final double borderWidth;

  /// The tiles in drawing order.
  final List<DafFrameTile> tiles;

  /// The side of the art's square, in art units.
  static const double artSize = 90;

  /// The frame art, in art units, in drawing order, in the ink color. Unmodifiable, down to the subpaths.
  static List<DafFrameShape> get art => kDafFrameArt;
}

/// Draw the art's region [source] (art units) scaled into [destination] (page coordinates), clipped to
/// [destination]. The scale may differ between x and y, and applies to stroke widths too.
@immutable
class DafFrameTile {
  /// The art's [source] region drawn into [destination].
  const DafFrameTile(this.destination, this.source);

  /// The tile's rectangle on the page, which also clips it.
  final Rect destination;

  /// The region of the art drawn into [destination], in art units (0–[DafExportFrame.artSize]).
  final Rect source;
}

/// A shape of the frame art: stroked with [strokeWidth], or filled when it is null.
@immutable
sealed class DafFrameShape {
  /// A shape stroked at [strokeWidth], or filled when it is null.
  const DafFrameShape(this.strokeWidth);

  /// The stroke width in art units, or null for a filled shape.
  final double? strokeWidth;
}

/// A rectangle, stroked.
final class DafFrameRect extends DafFrameShape {
  /// The rectangle [rect], stroked at [strokeWidth].
  const DafFrameRect(this.rect, double strokeWidth) : super(strokeWidth);

  /// The rectangle, in art units; the stroke is centered on its edges.
  final Rect rect;
}

/// A circle, stroked or filled.
final class DafFrameCircle extends DafFrameShape {
  /// The circle at [center] with [radius], stroked at [strokeWidth] or filled.
  const DafFrameCircle(this.center, this.radius, double? strokeWidth) : super(strokeWidth);

  /// The center, in art units.
  final Offset center;

  /// The radius, in art units.
  final double radius;
}

/// Open subpaths of quadratic Bézier segments, stroked: each subpath is its start point followed by
/// (control point, end point) pairs.
final class DafFramePath extends DafFrameShape {
  /// The path of [subpaths], stroked at [strokeWidth].
  const DafFramePath(this.subpaths, double strokeWidth) : super(strokeWidth);

  /// The subpaths, in art units: each its start point, then (control point, end point) pairs.
  final List<List<Offset>> subpaths;

  /// The subpaths as a [Path] (`moveTo` and `quadraticBezierTo`).
  Path toPath() {
    final path = Path();
    for (final s in subpaths) {
      path.moveTo(s[0].dx, s[0].dy);
      for (var i = 1; i + 1 < s.length; i += 2) {
        path.quadraticBezierTo(s[i].dx, s[i].dy, s[i + 1].dx, s[i + 1].dy);
      }
    }
    return path;
  }
}

/// The frame art of a tractate-opening header, 90 units square (package-internal; see
/// [DafExportFrame.art]).
final List<DafFrameShape> kDafFrameArt = List.unmodifiable(_frameArt());

List<DafFrameShape> _frameArt() {
  final out = <DafFrameShape>[
    const DafFrameRect(Rect.fromLTWH(1.5, 1.5, 87, 87), 2.2),
    const DafFrameRect(Rect.fromLTWH(4.5, 4.5, 81, 81), .8),
    const DafFrameRect(Rect.fromLTWH(28.5, 28.5, 33, 33), 2.2),
  ];
  void band(bool horizontal, double cc) {
    Offset p(double u, double v) => horizontal ? Offset(u, v) : Offset(v, u);
    for (final amp in const [12.0, -12.0]) {
      final points = [p(30, cc)];
      for (var k = 0; k < 2; k++) {
        final u0 = 30 + 15.0 * k;
        points.addAll([p(u0 + 3.75, cc - amp), p(u0 + 7.5, cc), p(u0 + 11.25, cc + amp), p(u0 + 15, cc)]);
      }
      out.add(DafFramePath(List.unmodifiable([List<Offset>.unmodifiable(points)]), 2.2));
    }
    for (var k = 0; k < 2; k++) {
      for (final (u, dv) in [(33.75 + 15 * k, -5.5), (41.25 + 15 * k, 5.5)]) {
        out.add(DafFrameCircle(p(u, cc + dv), 2.6, 1.3));
      }
      out.add(DafFrameCircle(p(30 + 15.0 * k, cc), 1.1, null));
      out.add(DafFrameCircle(p(30 + 15.0 * k, cc), 1.1, 1));
    }
  }

  band(true, 15);
  band(true, 75);
  band(false, 15);
  band(false, 75);
  for (final (x, y) in const [(15.0, 15.0), (75.0, 15.0), (15.0, 75.0), (75.0, 75.0)]) {
    out.add(
      DafFramePath(
        List.unmodifiable([
          List<Offset>.unmodifiable([
            Offset(x - 9, y),
            Offset(x, y - 9),
            Offset(x + 9, y),
            Offset(x, y + 9),
            Offset(x - 9, y),
          ]),
          List<Offset>.unmodifiable([
            Offset(x, y - 9),
            Offset(x + 9, y),
            Offset(x, y + 9),
            Offset(x - 9, y),
            Offset(x, y - 9),
          ]),
        ]),
        1.4,
      ),
    );
    out.add(DafFrameCircle(Offset(x, y), 1.6, null));
    out.add(DafFrameCircle(Offset(x, y), 1.6, 1));
  }
  return out;
}
