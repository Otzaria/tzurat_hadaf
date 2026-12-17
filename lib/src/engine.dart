// natural widths, per-kind squeeze, justification, loose margin lines, heading fit.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:characters/characters.dart';
import 'package:flutter/painting.dart';

import 'model.dart';
import 'style.dart';

const double _kMgGap = 1.25;

/// before its letters are squeezed, as a share of the font's space.
const double _kMinSpace = 0.6;

/// The cap of a page's `stretch` ([DafPage.stretch]): the most a justified line narrower than its
/// target stretches its letters before its word spaces take the rest.
const double kDafMaxLetterStretch = 1.05;

/// Lines whose letters are squeezed below this factor of their usual width are reported in
/// `DafLayout.squeezedLines`. It does not limit the squeeze: a line never overflows its target.
const double kDafSqueezeFloor = 0.92;

/// The smallest `rashiEm` the engine applies; a page's value is clamped to [kDafMinRashiEm, 1].
const double kDafMinRashiEm = 0.5;

/// The cap of a page's `track` ([DafPage.track]), in em: the most letter spacing a justified line adds
/// between the letters of a word.
const double kDafMaxTrack = 0.08;

/// The cap of an element's local tracking budget, in em.
const double kDafMaxElementTrack = 0.5;

/// A line whose letters were squeezed below [kDafSqueezeFloor] (see `DafLayout.squeezedLines`).
class DafSqueezedLine {
  const DafSqueezedLine(this.element, this.scaleX, this.squeeze);

  /// Index of the element in [DafPage.elements].
  final int element;

  /// The horizontal scale the line is drawn at.
  final double scaleX;

  /// [scaleX] relative to the line's usual scale (the per-kind squeeze of its `df`, else 1).
  final double squeeze;

  @override
  String toString() => 'DafSqueezedLine(element: $element, scaleX: $scaleX, squeeze: $squeeze)';
}

/// A `natural` line or heading wider than its place (see `DafLayout.overflowLines`).
class DafOverflowLine {
  const DafOverflowLine(this.element, this.width, this.target);

  /// Index of the element in [DafPage.elements].
  final int element;

  /// The width the text is drawn at (the widest row of a heading with rows), in px of the layout width.
  final double width;

  /// The width of its place, in the same units: the target width of a line, the inner width of a heading.
  final double target;

  @override
  String toString() => 'DafOverflowLine(element: $element, width: $width, target: $target)';
}

/// A piece of inline content (one run, or its part in one row of a heading) with its resolved style.
class Piece {
  Piece(
    this.text,
    this.role,
    this.weight,
    this.emSize,
    this.fonts, {
    this.mark = false,
    this.hang = false,
    this.lift = 0,
    this.joined = false,
    this.run = 0,
    this.start = 0,
    this.endsRow = false,
  });
  final String text;
  final DafFontRole role;
  final FontWeight weight;

  /// CSS font-size in px.
  final double emSize;
  final DafFonts fonts;

  /// Superscript reference letter (`sup.mk`), laid out as a placeholder.
  final bool mark;

  /// A mark that takes no width: it is drawn over what follows it.
  final bool hang;

  /// How much higher than a usual mark this one is, in px: a hanging mark centered in its box on its own.
  final double lift;

  /// A mark without [gapLeft]: it and the mark after it are one sign, of which one or both have a target.
  final bool joined;

  /// Index of the run in [DafElement.runs], and the piece's UTF-16 offset in [DafElement.text].
  final int run, start;

  /// The last character is the space a heading breaks at, held by a word joiner: no width.
  final bool endsRow;

  /// The part [from, to) of this piece; with [endsRow], its last character is the space of a row break.
  Piece part(int from, int to, {bool endsRow = false}) => Piece(
    endsRow ? '${text.substring(from, to - 1)}\u2060' : text.substring(from, to),
    role,
    weight,
    emSize,
    fonts,
    mark: mark,
    hang: hang,
    lift: lift,
    joined: joined,
    run: run,
    start: start + from,
    endsRow: endsRow,
  );

  String get family => fonts.family(role);
  double get fontSize => emSize * fonts.sizeAdjust(role);

  /// The height of a mark's baseline above the line's: .85em (own em), and [lift].
  double get raise => 0.85 * emSize + lift;

  /// margin-left: .08em.
  double get gapLeft => joined ? 0 : 0.08 * emSize;

  /// Whether the space at [i] of [text] takes the line's word spacing: every space, or only the [gaps]
  /// (offsets in the element's text).
  bool isGap(int i, Set<int>? gaps) => text.codeUnitAt(i) == 0x20 && (gaps == null || gaps.contains(start + i));

  /// [spaceExtra] is the justification added to every space. Flutter's wordSpacing drops
  /// spaces next to a font change, so the extra goes on runs that hold only spaces, as
  /// letterSpacing. Tracking uses the same letterSpacing on single letters.
  TextStyle style({double spaceExtra = 0, Color color = const Color(0xFF111111)}) => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fonts.fallback,
    fontSize: fontSize,
    fontWeight: weight,
    letterSpacing: spaceExtra == 0 ? null : spaceExtra,
    fontFeatures: fonts.features(role).isEmpty ? null : fonts.features(role),
    color: color,
  );

  /// The text split into runs of spaces and runs without spaces.
  Iterable<(String, bool)> spaceRuns() sync* {
    for (final x in _spaceRe.allMatches(text)) {
      final t = x.group(0)!;
      yield (t, t.codeUnitAt(0) == 0x20);
    }
  }

  static final _spaceRe = RegExp(r' +|[^ ]+');
}

/// The pieces' text cut for tracking: per piece, segments `(text, tracked)`. A tracked segment is a Hebrew
/// letter without marks that follows another one of the same word. In right-to-left text Flutter puts a
/// cluster's letterSpacing on its right, between the two letters, but spreads it over a cluster's glyphs, and
/// a font may join a letter and its marks into one cluster: letters with marks are never tracked.
/// An ASCII `"` or `'` between two Hebrew letters (רש"י) counts as gershayim or geresh.
List<List<(String, bool)>> trackSegments(List<Piece> ps) {
  final out = [for (final _ in ps) <(String, bool)>[]];
  // the graphemes in order, with null for a mark, which ends a word
  final gs = <(int, String)?>[];
  for (var i = 0; i < ps.length; i++) {
    if (ps[i].mark) {
      gs.add(null);
      continue;
    }
    for (final g in ps[i].text.characters) {
      gs.add((i, g));
    }
  }
  var prev = false;
  for (var j = 0; j < gs.length; j++) {
    final e = gs[j];
    if (e == null) {
      prev = false;
      continue;
    }
    final (i, g) = e;
    final c = g.runes.first;
    // a word joiner joins: it is not tracked and, unlike other format characters, does not end the word
    if (c == 0x2060) {
      out[i].add((g, false));
      continue;
    }
    final next = j + 1 < gs.length ? gs[j + 1] : null;
    final hebrew =
        _isHebrewLetter(c) ||
        ((c == 0x22 || c == 0x27) && g.length == 1 && prev && next != null && _isHebrewLetter(next.$2.runes.first));
    out[i].add((g, hebrew && prev && g.length == 1 && !_hasBuiltInMarks(c)));
    prev = hebrew;
  }
  return out;
}

/// Hebrew letters (with geresh and gershayim) and the Hebrew presentation letters. The maqaf is not one: it
/// ends the word, so a compound like תלמוד־תורה is not spaced across it.
bool _isHebrewLetter(int c) => (c >= 0x05D0 && c <= 0x05F4) || (c >= 0xFB20 && c <= 0xFB28) || _hasBuiltInMarks(c);

/// The presentation forms that carry marks a font may decompose: letters of the word, but never tracked.
bool _hasBuiltInMarks(int c) => (c == 0xFB1D || c == 0xFB1F) || (c >= 0xFB2A && c <= 0xFB4F);

/// The letter spacing [trackSegments] adds at 1 em of tracking: the sum of the tracked letters' em sizes.
double trackEm(List<Piece> ps) {
  final segs = trackSegments(ps);
  var em = 0.0;
  for (var i = 0; i < ps.length; i++) {
    for (final (_, tracked) in segs[i]) {
      if (tracked) em += ps[i].emSize;
    }
  }
  return em;
}

enum Place { right, center, left }

/// One row of an [Item]: its paragraph's content. A heading may have several, any other element has one.
class ItemRow {
  ItemRow(this.pieces, this.contentW, this.baseline, {this.wordSpacing = 0, this.gaps});
  final List<Piece> pieces;
  final double contentW, baseline;
  final double wordSpacing; // extra px per space

  /// The only spaces that take [wordSpacing] (offsets in the element's text), or null for all of them.
  final Set<int>? gaps;

  /// The paragraph the engine measured the row with, in [_measuredInk], when drawing it would build the same
  /// one (no word spacing, no tracking); the first [takeMeasured] owns it.
  ui.Paragraph? _measured;
  Color? _measuredInk;

  /// Whether the row holds a measured paragraph not taken yet.
  bool get hasMeasured => _measured != null;

  /// The measured paragraph if it was shaped in [ink], else null (and disposed). Taken once.
  ui.Paragraph? takeMeasured(Color ink) {
    final p = _measured;
    _measured = null;
    if (p != null && _measuredInk != ink) {
      p.dispose();
      return null;
    }
    return p;
  }

  /// Disposes the measured paragraph if nobody took it.
  void releaseMeasured() {
    _measured?.dispose();
    _measured = null;
  }
}

class Item {
  Item({
    required this.index,
    required this.el,
    required this.pieces,
    required this.baseRole,
    required this.baseSize,
    required this.anchorRight,
    required this.boxW,
    required this.contentW,
    required this.align,
    this.wordSpacing = 0,
    required this.scaleX,
    required this.baseline,
    required this.top,
    required this.height,
    this.track = 0,
    Set<int>? gaps,
    this.inset = 0,
    this.frame,
    List<ItemRow>? rows,
  }) : rows = rows ?? [ItemRow(pieces, contentW, baseline, wordSpacing: wordSpacing, gaps: gaps)];

  /// Index of the element in [DafPage.elements].
  final int index;
  final DafElement el;
  final List<Piece> pieces; // one per run

  /// The rows drawn, top to bottom; [contentW] is the widest and [baseline] the first.
  final List<ItemRow> rows;
  final DafFontRole baseRole;
  final double baseSize; // CSS px
  final double anchorRight; // x of the box's right edge (scale origin)
  final double boxW; // box width before scaleX
  final double contentW; // laid out content width incl. word spacing
  final Place align;
  final double wordSpacing; // extra px per space of a line; a heading's is in its [rows]
  final double inset; // the border at each side of the box that right and left aligned content stays out of

  /// Letter spacing in em of each piece's size, at each letter [trackSegments] marks.
  final double track;
  final double scaleX;
  final double baseline; // y of the alphabetic baseline
  final double top, height; // the element box, page px
  final Rect? frame; // header: the border-image frame rect

  /// x of the content's right edge, before scaling, relative to anchorRight (<= 0).
  double get contentRightOffset => rightOffset(contentW);

  /// [contentRightOffset] for a row [contentW] wide.
  double rightOffset(double contentW) => switch (align) {
    Place.right => 0 - inset, // 0, not -0.0, without an inset
    Place.center => -(boxW - contentW) / 2,
    Place.left => -(boxW - inset - contentW),
  };
}

class PageLayout {
  PageLayout(this.page, this.width, this.items, this.stats, [this.squeezed = const [], this.overflow = const []]);
  final DafPage page;
  final double width;
  final List<Item> items;
  final Map<String, num> stats;
  final List<DafSqueezedLine> squeezed;
  final List<DafOverflowLine> overflow;
  double get height => width * page.aspect;

  /// Disposes the measured paragraphs no prepared page took ([ItemRow.takeMeasured]).
  void releaseMeasured() {
    for (final it in items) {
      for (final r in it.rows) {
        r.releaseMeasured();
      }
    }
  }
}

/// Builds a single-line ui.Paragraph for [pieces]. Marks become placeholders. [track] is the letter
/// spacing in em ([Item.track]); with [gaps] only those spaces take [wordSpacing] ([ItemRow.gaps]).
ui.Paragraph buildLineParagraph(
  List<Piece> pieces,
  double wordSpacing, {
  required double width,
  double track = 0,
  Set<int>? gaps,
  Color color = const Color(0xFF111111),
}) {
  final b = ui.ParagraphBuilder(
    ui.ParagraphStyle(textDirection: TextDirection.rtl, textAlign: TextAlign.right, maxLines: null),
  );
  final segs = track > 0 ? trackSegments(pieces) : null;
  for (var i = 0; i < pieces.length; i++) {
    final p = pieces[i];
    if (p.mark) {
      final w = p.hang ? 0.0 : measurePiece(p) + p.gapLeft;
      b.addPlaceholder(
        w,
        p.fontSize,
        PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        baselineOffset: p.fontSize * 0.8,
      );
    } else if (segs != null) {
      _addTracked(b, p, segs[i], wordSpacing, track * p.emSize, color);
    } else if (wordSpacing == 0) {
      b.pushStyle(p.style(color: color).getTextStyle());
      b.addText(p.text);
      b.pop();
    } else if (gaps != null) {
      _addSpans(b, p, [for (var k = 0; k < p.text.length; k++) (p.text[k], p.isGap(k, gaps) ? wordSpacing : 0)], color);
    } else {
      for (final (t, sp) in p.spaceRuns()) {
        b.pushStyle(p.style(spaceExtra: sp ? wordSpacing : 0, color: color).getTextStyle());
        b.addText(t);
        b.pop();
      }
    }
  }
  final para = b.build();
  para.layout(ui.ParagraphConstraints(width: width));
  return para;
}

/// Adds [p] with [letter] px after its tracked letters and [wordSpacing] px after each space.
void _addTracked(
  ui.ParagraphBuilder b,
  Piece p,
  List<(String, bool)> segs,
  double wordSpacing,
  double letter,
  Color color,
) => _addSpans(b, p, [for (final (t, tracked) in segs) (t, tracked ? letter : (t == ' ' ? wordSpacing : 0.0))], color);

/// Adds the [spans] of [p], each with the px after its characters.
void _addSpans(ui.ParagraphBuilder b, Piece p, List<(String, double)> spans, Color color) {
  final text = StringBuffer();
  var extra = 0.0;
  void flush() {
    if (text.isEmpty) return;
    b.pushStyle(p.style(spaceExtra: extra, color: color).getTextStyle());
    b.addText(text.toString());
    b.pop();
    text.clear();
  }

  for (final (t, e) in spans) {
    if (e != extra) {
      flush();
      extra = e;
    }
    text.write(t);
  }
  flush();
}

final _markWidths = <String, double>{};

String _featureKey(DafFonts fonts, DafFontRole role) =>
    [for (final f in fonts.features(role)) '${f.feature}=${f.value}'].join(',');

/// Advance width of a single piece (used for marks).
double measurePiece(Piece p) {
  final key =
      '${p.text}|${p.family}|${p.fonts.fallback.join(',')}|${p.weight.value}|${p.fontSize}|${_featureKey(p.fonts, p.role)}';
  return _markWidths.putIfAbsent(key, () {
    final b = ui.ParagraphBuilder(ui.ParagraphStyle(textDirection: TextDirection.rtl))
      ..pushStyle(p.style().getTextStyle())
      ..addText(p.text);
    final para = b.build()..layout(const ui.ParagraphConstraints(width: double.infinity));
    final w = para.maxIntrinsicWidth;
    para.dispose();
    return w;
  });
}

/// Clears the measurement caches (call after the host swaps font files under the same names).
void clearMeasureCaches() {
  _markWidths.clear();
  _spaceEm.clear();
}

/// Single-line paragraph for a mark (sup.mk), drawn at its placeholder box.
ui.Paragraph markParagraph(Piece p, {Color color = const Color(0xFF111111)}) {
  final b = ui.ParagraphBuilder(ui.ParagraphStyle(textDirection: TextDirection.rtl))
    ..pushStyle(p.style(color: color).getTextStyle())
    ..addText(p.text);
  final paragraph = b.build()..layout(const ui.ParagraphConstraints(width: double.infinity));
  // RTL text needs a finite alignment edge when painted. Infinity is only for measuring.
  paragraph.layout(ui.ParagraphConstraints(width: paragraph.maxIntrinsicWidth));
  return paragraph;
}

final _spaceEm = <String, double>{};

class Engine {
  Engine(
    this.page,
    this.width,
    this.fonts, {
    this.elementFonts,
    this.ink = const Color(0xFF111111),
    this.keepMeasured = false,
  }) : maxStretch = page.stretch.clamp(1.0, kDafMaxLetterStretch),
       maxTrack = page.track.clamp(0.0, kDafMaxTrack),
       rashiScale = page.rashiEm.clamp(kDafMinRashiEm, 1.0);

  /// The engine for [page] drawn with [style]: the page's fonts, and each element's own `fonts`.
  factory Engine.forStyle(DafPage page, double width, DafStyle style, {bool keepMeasured = false}) => Engine(
    page,
    width,
    style.fontsFor(page),
    elementFonts: (el) => style.fontsFor(page, el),
    ink: style.ink,
    keepMeasured: keepMeasured,
  );
  final DafPage page;

  /// The color the measuring paragraphs are built in: a kept one ([keepMeasured]) is drawn as is.
  final Color ink;

  /// Keep each line's measuring paragraph on its row when drawing it would build the same one, so the
  /// prepared page lays it out again instead of shaping the text twice.
  final bool keepMeasured;

  /// The page's `rashiEm`, between [kDafMinRashiEm] and 1.
  final double rashiScale;

  /// The page's `stretch`, between 1 and [kDafMaxLetterStretch].
  final double maxStretch;

  /// The page's `track`, between 0 and [kDafMaxTrack].
  final double maxTrack;
  final double width;
  final DafFonts fonts;

  /// Resolves an element's own `fonts` (`DafStyle.fontsFor(page, el)`); null: elements use [fonts].
  final DafFonts Function(DafElement)? elementFonts;
  final stats = <String, num>{};

  /// The fonts [el] is measured and drawn with.
  DafFonts fontsOf(DafElement el) {
    final resolve = elementFonts;
    return el.fonts.isEmpty || resolve == null ? fonts : resolve(el);
  }

  double get pw => width;
  double get ph => width * page.aspect;

  (DafFontRole, FontWeight) baseFont(DafElement el) {
    if (el.isHeader || el.has('dropword')) return (DafFontRole.title, FontWeight.w400);
    if (el.has('special')) return (DafFontRole.square, FontWeight.w400);
    if (el.isHead) return (DafFontRole.square, FontWeight.w700);
    final k = el.kind;
    if (k == 'g' || (k == 'mg' && el.has('sq'))) return (DafFontRole.square, FontWeight.w400);
    return (DafFontRole.rashi, FontWeight.w400);
  }

  List<Piece> pieces(DafElement el, double cssFs) {
    final (role0, w0) = baseFont(el);
    final fonts = fontsOf(el);
    final k = el.kind;
    final special = el.has('special');
    final sq = el.has('sq');
    final hangs = el.isHeader || el.has('dropword');
    // in these the word and each hanging mark are centered separately, by their own line boxes
    final apart = el.isHeader || el.justifyContent == 'flex-start';
    final out = <Piece>[];
    var start = 0;
    for (final (i, r) in el.runs.indexed) {
      var role = role0;
      var w = w0;
      var size = cssFs;
      var mark = false;
      var gloss = false, ownSize = false, named = false;
      for (final f in r.flags) {
        switch (f) {
          case 'b':
            if (special) {
              w = FontWeight.w700;
            } else if (k == 'r' || k == 't') {
              role = DafFontRole.square;
              w = FontWeight.w700;
              size *= page.boldEm;
            } else if (k == 'mg') {
              role = DafFontRole.square;
              w = FontWeight.w700;
            } else {
              w = FontWeight.w700;
            }
          case 'lead':
            if (special) {
              w = FontWeight.w700;
            } else if (k == 'r' || k == 't') {
              role = DafFontRole.square;
              w = FontWeight.w700;
              size *= page.leadEm;
            } else if (k == 'mg') {
              role = DafFontRole.square;
              w = FontWeight.w700;
              size *= 1.3;
            } else {
              w = FontWeight.w700;
            }
          case 'small':
            ownSize = true;
            size *= k == 'g' ? 0.62 : 0.76;
            if (k == 'mg' && sq && !named) role = DafFontRole.rashi;
          case 'mk':
            ownSize = true;
            size *= 0.5;
            w = FontWeight.w400;
            mark = true;
          case 'cap':
            ownSize = true;
            role = DafFontRole.title;
            w = FontWeight.w400;
            size *= 1.45;
          case 'rashi':
            role = DafFontRole.rashi;
            gloss = k == 'g';
          case 'square' || 'title':
            role = f == 'square' ? DafFontRole.square : DafFontRole.title;
            w = FontWeight.w400;
            gloss = false;
            named = true;
        }
      }
      // Marks and small text inside the gloss keep their own size, as in the print.
      if (gloss && !ownSize) size *= rashiScale;
      final hang = mark && hangs && r.flags.contains('hang');
      final next = i + 1 < el.runs.length ? el.runs[i + 1] : null;
      out.add(
        Piece(
          mark ? r.text : r.text.replaceAll(_spaceBeforeJoiners, '\u2060'),
          role,
          w,
          size,
          fonts,
          mark: mark,
          hang: hang,
          lift: hang && apart ? (fonts.baseline(role0) - 0.5) * cssFs - (fonts.baseline(role) - 0.5) * size : 0,
          joined: mark && next != null && next.flags.contains('mk') && (r.target != null || next.target != null),
          run: i,
          start: start,
        ),
      );
      start += r.text.length;
    }
    return out;
  }

  /// The [offsets] that are a space of the text of [ps]. Others, left over when a host replaced the text, do
  /// not count.
  static Set<int> _spacesAt(List<Piece> ps, List<int> offsets) => {
    for (final p in ps)
      if (!p.mark)
        for (final at in offsets)
          if (at >= p.start && at < p.start + p.text.length && p.text.codeUnitAt(at - p.start) == 0x20) at,
  };

  /// The pieces of each row of a heading that breaks at [breaks]; each such space ends its row.
  static List<List<Piece>> _splitRows(List<Piece> ps, Set<int> breaks) {
    final rows = [<Piece>[]];
    for (final p in ps) {
      var from = 0;
      for (var i = 0; i < p.text.length; i++) {
        if (p.mark || !breaks.contains(p.start + i)) continue;
        rows.last.add(p.part(from, i + 1, endsRow: true));
        rows.add([]);
        from = i + 1;
      }
      if (from == 0) {
        rows.last.add(p);
      } else if (from < p.text.length) {
        rows.last.add(p.part(from, p.text.length));
      }
    }
    return rows;
  }

  /// A space before a word of word joiners only (text a host hid in place) is drawn as a joiner: no width and
  /// no justification. The length is kept, so offsets do not move.
  static final _spaceBeforeJoiners = RegExp(' (?=\u2060+(?: |\$))');

  double spaceEm(DafFontRole role, [DafFonts? elementFonts]) {
    final fonts = elementFonts ?? this.fonts;
    final fam = fonts.family(role);
    return _spaceEm.putIfAbsent('$fam|${fonts.sizeAdjust(role)}|${_featureKey(fonts, role)}', () {
      double m(String s) {
        final p = Piece(s, role, FontWeight.w400, 100, fonts);
        final b = ui.ParagraphBuilder(ui.ParagraphStyle(textDirection: TextDirection.rtl))
          ..pushStyle(p.style().getTextStyle())
          ..addText(s);
        final para = b.build()..layout(const ui.ParagraphConstraints(width: double.infinity));
        final w = para.maxIntrinsicWidth;
        para.dispose();
        return w;
      }

      return (m('א א') - m('אא')) / 100;
    });
  }

  double natural(List<Piece> ps) {
    final para = buildLineParagraph(ps, 0, width: double.infinity, color: ink);
    final w = para.maxIntrinsicWidth;
    if (keepMeasured) {
      _measuring[ps]?.dispose();
      _measuring[ps] = para;
    } else {
      para.dispose();
    }
    return w;
  }

  /// The paragraphs [natural] built for the element being laid out, by the identity of their pieces.
  final _measuring = Map<List<Piece>, ui.Paragraph>.identity();

  /// Hands the measuring paragraphs of [_element] to the rows of its item that draw the same paragraph, and
  /// disposes the rest.
  void _keepMeasured(Item? it) {
    if (it != null && it.track == 0) {
      for (final row in it.rows) {
        if (row.wordSpacing != 0 || row._measured != null) continue;
        final p = _measuring.remove(row.pieces);
        if (p == null) continue;
        row._measured = p;
        row._measuredInk = ink;
      }
    }
    for (final p in _measuring.values) {
      p.dispose();
    }
    _measuring.clear();
  }

  /// Disposes the measuring paragraphs of a layout that is dropped before a prepared page took them.
  void releaseMeasured() {
    for (final p in _measuring.values) {
      p.dispose();
    }
    _measuring.clear();
    for (final it in _items) {
      for (final r in it.rows) {
        r.releaseMeasured();
      }
    }
  }

  static int countSpaces(List<Piece> ps) {
    var n = 0;
    for (final p in ps) {
      if (p.mark) continue;
      for (final cu in p.text.codeUnits) {
        if (cu == 0x20) n++;
      }
    }
    return n;
  }

  /// The px that fill [ps], [nat] wide, up to [target]: added to each space, or to each of [gaps]. 0 without
  /// room to fill or a space that takes it.
  static double _fill(List<Piece> ps, double nat, double target, Set<int>? gaps) {
    final spaces = gaps?.length ?? countSpaces(ps);
    return target > nat && spaces > 0 ? (target - nat) / spaces : 0;
  }

  void _checkFloor(int index, double scaleX, double usual) {
    if (scaleX / usual < kDafSqueezeFloor) _squeezed.add(DafSqueezedLine(index, scaleX, scaleX / usual));
  }

  /// Lays out the whole page in one go.
  PageLayout layout() {
    while (!layoutSome(null)) {}
    return result;
  }

  Map<String, double>? _med;
  final _items = <Item>[];
  final _squeezed = <DafSqueezedLine>[];
  final _overflowing = <DafOverflowLine>[];
  var _next = 0, _overflow = 0, _loose = 0, _narrowed = 0, _stretched = 0, _tracked = 0, _us = 0;
  PageLayout? _result;

  /// The finished layout (after [layoutSome] returned true).
  PageLayout get result => _result!;

  /// Lays out elements until [budgetMicros] is spent (null: to the end). Returns true
  /// when the page is done. Lets a caller split the work into short slices.
  bool layoutSome(int? budgetMicros) {
    if (_result != null) return true;
    final sw = Stopwatch()..start();
    if (_med == null) {
      // med per kind: median of data-f over the lines of that kind carrying it, clamped .85-1.1
      final med = <String, double>{};
      for (final k in const ['g', 'r', 't', 'mg']) {
        final v = [
          for (final e in page.elements)
            if (e.isLine && !e.natural && e.kind == k && e.dataF != null) e.dataF!,
        ]..sort();
        med[k] = v.isEmpty ? 1.0 : v[v.length >> 1].clamp(0.85, 1.1);
      }
      _med = med;
    }
    while (_next < page.elements.length) {
      final before = _items.length;
      _element(_next++);
      if (_measuring.isNotEmpty) _keepMeasured(_items.length > before ? _items.last : null);
      if (budgetMicros != null && sw.elapsedMicroseconds >= budgetMicros) break;
    }
    _us += sw.elapsedMicroseconds;
    if (_next < page.elements.length) return false;
    stats['items'] = _items.length;
    stats['overflow'] = _overflow;
    stats['mgLoose'] = _loose;
    stats['narrowed'] = _narrowed;
    stats['stretched'] = _stretched;
    stats['tracked'] = _tracked;
    stats['belowFloor'] = _squeezed.length;
    stats['decideUs'] = _us;
    _result = PageLayout(page, width, _items, stats, List.unmodifiable(_squeezed), List.unmodifiable(_overflowing));
    return true;
  }

  void _element(int index) {
    final med = _med!;
    final items = _items;
    final el = page.elements[index];
    if (el.runs.isEmpty || el.isRule) return;
    final cssFs = (el.fontSize ?? 0) / 100 * pw;
    final (role, _) = baseFont(el);
    final fonts = fontsOf(el);
    final top = (el.top ?? 0) / 100 * ph;
    final h = (el.height ?? 0) / 100 * ph;
    if (el.isLine) {
      final ps = pieces(el, cssFs);
      final target = (el.dataW ?? 0) / 100 * pw;
      final right = pw - (el.right ?? 0) / 100 * pw;
      final spaces = countSpaces(ps);
      final nat = natural(ps);
      final dropword = el.has('dropword');
      final baseline = dropword
          ? top + (h - cssFs) / 2 + fonts.baseline(role) * cssFs
          : top + fonts.baseline(role) * cssFs;
      Item mk({
        required double boxW,
        required double contentW,
        required Place align,
        double ws = 0,
        double sx = 1,
        double tr = 0,
        Set<int>? gaps,
      }) => Item(
        index: index,
        el: el,
        pieces: ps,
        baseRole: role,
        baseSize: cssFs,
        anchorRight: right,
        boxW: boxW,
        contentW: contentW,
        align: align,
        wordSpacing: ws,
        scaleX: sx,
        baseline: baseline,
        top: top,
        height: h,
        track: tr,
        gaps: gaps,
      );
      final explicitAlign = switch (el.textAlign) {
        'left' => Place.left,
        'right' => Place.right,
        'center' => Place.center,
        _ => null,
      };
      final explicitJustify = el.textAlign == 'justify';
      if (el.natural) {
        // its place is the target width, or the box when it has none
        final place = target > 0 ? target : (el.width ?? 0) / 100 * pw;
        if (place > 0 && nat > place + 1) _overflowing.add(DafOverflowLine(index, nat, place));
        final listed = _spacesAt(ps, el.gaps);
        final gaps = listed.isEmpty ? null : listed;
        final ws = explicitJustify ? _fill(ps, nat, target, gaps) : 0.0;
        items.add(
          mk(
            boxW: math.max(place, nat),
            contentW: ws > 0 ? target : nat,
            align: explicitAlign ?? Place.right,
            ws: ws,
            gaps: ws > 0 ? gaps : null,
          ),
        );
        return;
      }
      if (!(target > 0)) {
        // no data-w: the box keeps its CSS width
        final w = (el.width ?? 0) / 100 * pw;
        items.add(mk(boxW: w, contentW: nat, align: explicitAlign ?? (el.has('center') ? Place.center : Place.right)));
        return;
      }
      final center =
          !explicitJustify &&
          (explicitAlign == Place.center ||
              (explicitAlign == null && (el.has('center') || (dropword && el.justifyContent != 'flex-start'))));
      final free =
          !explicitJustify && (explicitAlign != null || center || dropword || el.has('single') || el.has('ragged'));
      if (free) {
        if (nat > target + 1) {
          _overflow++;
          _checkFloor(index, target / nat, 1);
          items.add(mk(boxW: nat, contentW: nat, align: Place.right, sx: target / nat));
        } else {
          items.add(mk(boxW: target, contentW: nat, align: explicitAlign ?? (center ? Place.center : Place.right)));
        }
        return;
      }
      final kind = el.kind;
      if (kind == 'mg' && !explicitJustify) {
        // mgLoose
        var handled = false;
        if (el.short != null && el.ink != null) {
          final ink = el.ink! / 100 * pw;
          if (nat <= 1.1 * ink) {
            items.add(mk(boxW: target, contentW: nat, align: el.short == 'c' ? Place.center : Place.right));
            handled = true;
          }
        }
        if (!handled && el.commentaryKind != 'to' && spaces > 0 && nat < target) {
          final sp = spaceEm(role, fonts);
          if ((target - nat) / spaces > (_kMgGap - sp) * cssFs) {
            final ws = (_kMgGap - sp) * cssFs;
            items.add(mk(boxW: target, contentW: nat + ws * spaces, align: Place.right, ws: ws));
            handled = true;
          }
        }
        if (handled) {
          _loose++;
          return;
        }
      }
      final f0 = (kind != null && el.dataF != null) ? med[kind]! : 1.0;
      var f = f0;
      var filled = false;
      var filledW = nat, tr = 0.0;
      var fits = !(nat * f > target);
      if (!fits && kind != null && kind != 'g' && !el.has('sq') && spaces > 0) {
        // narrows its word spaces, down to MIN_SPACE of the font's space (cut = min(natural - target/f,
        // gaps * (1 - MIN_SPACE) * spaceEm * fontSize)), and only then squeezes the letters.
        final room = spaces * (1 - _kMinSpace) * spaceEm(role, fonts) * cssFs;
        _narrowed++;
        if (nat - target / f <= room) {
          fits = true; // the narrowed spaces make it fit: box target / f
        } else {
          f = target / (nat - room);
          _overflow++;
        }
      } else if (!fits) {
        f = target / nat;
        _overflow++;
      } else if (spaces > 0 && nat * f < target) {
        // tracking up to the element's or page's budget, then stretch, then word spaces
        final budget = el.track?.clamp(0.0, kDafMaxElementTrack) ?? maxTrack;
        final em = budget > 0 ? trackEm(ps) : 0.0;
        if (em > 0) {
          final need = (target / f - nat) / em;
          tr = math.min(budget, need);
          filled = tr == need;
          filledW = nat + tr * em;
          _tracked++;
        }
        // scaleX never exceeds max(f0, stretch), so a line whose df is already above 1 is not stretched further
        final cap = math.min(f * maxStretch, math.max(f0, maxStretch));
        final g = math.min(cap, target / filledW);
        if (!filled && g > f * (1 + 1e-3)) {
          f = g;
          filled = g == target / filledW;
          _stretched++;
        }
      }
      if (f < f0) _checkFloor(index, f, f0);
      final boxW = target / f;
      final ws = spaces > 0 && !filled ? (boxW - filledW) / spaces : 0.0;
      items.add(mk(boxW: boxW, contentW: spaces > 0 ? boxW : nat, align: Place.right, ws: ws, sx: f, tr: tr));
    } else if (el.isHead || el.isHeader) {
      var fs = cssFs;
      var ps = pieces(el, fs);
      final breaks = el.rows.isEmpty
          ? const <int>{}
          : _spacesAt(ps, el.rows).difference({0, el.text.length - 1}); // no empty first or last row
      var rows = _splitRows(ps, breaks);
      var widths = [for (final row in rows) natural(row)];
      final nat0 = widths.reduce(math.max);
      var nat = nat0;
      final w = el.width != null ? el.width! / 100 * pw : null;
      final bw = el.borderWidth != null ? el.borderWidth! / 100 * pw : 0.0;
      final fit = el.isHeader || el.has('fit');
      if (el.natural) {
        if (w != null && nat > w - 2 * bw + 1) _overflowing.add(DafOverflowLine(index, nat, w - 2 * bw));
      } else if (fit && w != null) {
        final client = w - 2 * bw;
        final pad = el.isHeader ? 0.2 : 0.0;
        for (var k = 0; k < 20 && nat + pad * fs > client + 1; k++) {
          fs *= 0.97;
          nat = nat0 * fs / cssFs;
        }
        if (fs != cssFs) {
          ps = pieces(el, fs);
          rows = _splitRows(ps, breaks);
          widths = [for (final row in rows) natural(row)];
          nat = widths.reduce(math.max);
        }
      }
      final place = w ?? nat;
      final inset = el.natural ? bw : 0.0;
      final boxW = el.natural ? math.max(place, nat + 2 * bw) : place;
      final double right = el.right != null ? pw - el.right! / 100 * pw : (el.left ?? 0) / 100 * pw + place;
      final ta = el.textAlign ?? (el.has('daf') || el.natural ? 'right' : 'center');
      final align = switch (ta) {
        'right' => Place.right,
        'left' => Place.left,
        'justify' when el.natural => Place.right,
        _ => Place.center,
      };
      // the width a natural justified heading fills; 0: none
      final target = ta == 'justify' && el.natural && w != null ? w - 2 * bw : 0.0;
      // when the heading lists gaps, a row without any of them is not filled
      final listed = target > 0 && _spacesAt(ps, el.gaps).isNotEmpty;
      ItemRow itemRow(int i, double baseline) {
        final row = rows[i];
        final gaps = listed ? _spacesAt(row, el.gaps) : null;
        final ws = _fill(row, widths[i], target, gaps);
        return ItemRow(row, ws > 0 ? target : widths[i], baseline, wordSpacing: ws, gaps: gaps);
      }

      final baseline = el.isHeader ? top + (h - fs) / 2 + fonts.baseline(role) * fs : top + fonts.baseline(role) * fs;
      items.add(
        Item(
          index: index,
          el: el,
          pieces: ps,
          baseRole: role,
          baseSize: fs,
          anchorRight: right,
          boxW: boxW,
          contentW: nat,
          align: align,
          scaleX: 1,
          baseline: baseline,
          top: top,
          height: h,
          inset: inset,
          rows: [for (var i = 0; i < rows.length; i++) itemRow(i, baseline + i * (el.pitch ?? kDafTitlePitch) * fs)],
          frame: el.isHeader ? Rect.fromLTWH(right - place, top, place, h) : null,
        ),
      );
    }
  }
}
