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

/// A piece of inline content (one run) with its resolved style.
class Piece {
  Piece(this.text, this.role, this.weight, this.emSize, this.fonts, {this.mark = false});
  final String text;
  final DafFontRole role;
  final FontWeight weight;

  /// CSS font-size in px.
  final double emSize;
  final DafFonts fonts;

  /// Superscript reference letter (`sup.mk`), laid out as a placeholder.
  final bool mark;

  String get family => fonts.family(role);
  double get fontSize => emSize * fonts.sizeAdjust(role);

  /// vertical-align: .85em (own em).
  double get raise => 0.85 * emSize;

  /// margin-left: .08em.
  double get gapLeft => 0.08 * emSize;

  /// [spaceExtra] is the justification added to every space. Flutter's wordSpacing drops
  /// spaces next to a font change, so the extra goes on runs that hold only spaces, as
  /// letterSpacing. Tracking uses the same letterSpacing on single letters.
  TextStyle style({double spaceExtra = 0, Color color = const Color(0xFF111111)}) => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fonts.fallback,
    fontSize: fontSize,
    fontWeight: weight,
    letterSpacing: spaceExtra == 0 ? null : spaceExtra,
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
    required this.wordSpacing,
    required this.scaleX,
    required this.baseline,
    required this.top,
    required this.height,
    this.track = 0,
    this.frame,
  });

  /// Index of the element in [DafPage.elements].
  final int index;
  final DafElement el;
  final List<Piece> pieces;
  final DafFontRole baseRole;
  final double baseSize; // CSS px
  final double anchorRight; // x of the box's right edge (scale origin)
  final double boxW; // box width before scaleX
  final double contentW; // laid out content width incl. word spacing
  final Place align;
  final double wordSpacing; // extra px per space

  /// Letter spacing in em of each piece's size, at each letter [trackSegments] marks.
  final double track;
  final double scaleX;
  final double baseline; // y of the alphabetic baseline
  final double top, height; // the element box, page px
  final Rect? frame; // header: the border-image frame rect

  /// x of the content's right edge, before scaling, relative to anchorRight (<= 0).
  double get contentRightOffset => switch (align) {
    Place.right => 0,
    Place.center => -(boxW - contentW) / 2,
    Place.left => -(boxW - contentW),
  };
}

class PageLayout {
  PageLayout(this.page, this.width, this.items, this.stats, [this.squeezed = const []]);
  final DafPage page;
  final double width;
  final List<Item> items;
  final Map<String, num> stats;
  final List<DafSqueezedLine> squeezed;
  double get height => width * page.aspect;
}

/// Builds a single-line ui.Paragraph for [pieces]. Marks become placeholders. [track] is the letter
/// spacing in em ([Item.track]).
ui.Paragraph buildLineParagraph(
  List<Piece> pieces,
  double wordSpacing, {
  required double width,
  double track = 0,
  Color color = const Color(0xFF111111),
}) {
  final b = ui.ParagraphBuilder(
    ui.ParagraphStyle(textDirection: TextDirection.rtl, textAlign: TextAlign.right, maxLines: null),
  );
  final segs = track > 0 ? trackSegments(pieces) : null;
  for (var i = 0; i < pieces.length; i++) {
    final p = pieces[i];
    if (p.mark) {
      final w = measurePiece(p) + p.gapLeft;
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
) {
  final text = StringBuffer();
  var extra = 0.0;
  void flush() {
    if (text.isEmpty) return;
    b.pushStyle(p.style(spaceExtra: extra, color: color).getTextStyle());
    b.addText(text.toString());
    b.pop();
    text.clear();
  }

  for (final (t, tracked) in segs) {
    final e = tracked ? letter : (t == ' ' ? wordSpacing : 0.0);
    if (e != extra) {
      flush();
      extra = e;
    }
    text.write(t);
  }
  flush();
}

final _markWidths = <String, double>{};

/// Advance width of a single piece (used for marks).
double measurePiece(Piece p) {
  final key = '${p.text}|${p.family}|${p.fonts.fallback.join(',')}|${p.weight.value}|${p.fontSize}';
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
  Engine(this.page, this.width, this.fonts, {this.elementFonts})
    : maxStretch = page.stretch.clamp(1.0, kDafMaxLetterStretch),
      maxTrack = page.track.clamp(0.0, kDafMaxTrack),
      rashiScale = page.rashiEm.clamp(kDafMinRashiEm, 1.0);

  /// The engine for [page] drawn with [style]: the page's fonts, and each element's own `fonts`.
  factory Engine.forStyle(DafPage page, double width, DafStyle style) =>
      Engine(page, width, style.fontsFor(page), elementFonts: (el) => style.fontsFor(page, el));
  final DafPage page;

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
    final out = <Piece>[];
    for (final r in el.runs) {
      var role = role0;
      var w = w0;
      var size = cssFs;
      var mark = false;
      var gloss = false, ownSize = false;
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
            if (k == 'mg' && sq) role = DafFontRole.rashi;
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
        }
      }
      // Marks and small text inside the gloss keep their own size, as in the print.
      if (gloss && !ownSize) size *= rashiScale;
      out.add(
        Piece(mark ? r.text : r.text.replaceAll(_spaceBeforeJoiners, '\u2060'), role, w, size, fonts, mark: mark),
      );
    }
    return out;
  }

  /// A space before a word of word joiners only (text a host hid in place) is drawn as a joiner: no width and
  /// no justification. The length is kept, so offsets do not move.
  static final _spaceBeforeJoiners = RegExp(' (?=\u2060+(?: |\$))');

  double spaceEm(DafFontRole role, [DafFonts? elementFonts]) {
    final fonts = elementFonts ?? this.fonts;
    final fam = fonts.family(role);
    return _spaceEm.putIfAbsent('$fam|${fonts.sizeAdjust(role)}', () {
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
    final para = buildLineParagraph(ps, 0, width: double.infinity);
    final w = para.maxIntrinsicWidth;
    para.dispose();
    return w;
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
            if (e.isLine && e.kind == k && e.dataF != null) e.dataF!,
        ]..sort();
        med[k] = v.isEmpty ? 1.0 : v[v.length >> 1].clamp(0.85, 1.1);
      }
      _med = med;
    }
    while (_next < page.elements.length) {
      _element(_next++);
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
    _result = PageLayout(page, width, _items, stats, List.unmodifiable(_squeezed));
    return true;
  }

  void _element(int index) {
    final med = _med!;
    final items = _items;
    final el = page.elements[index];
    if (el.runs.isEmpty) return;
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
      );
      final explicitAlign = switch (el.textAlign) {
        'left' => Place.left,
        'right' => Place.right,
        'center' => Place.center,
        _ => null,
      };
      final explicitJustify = el.textAlign == 'justify';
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
      final nat0 = natural(ps);
      var nat = nat0;
      final w = el.width != null ? el.width! / 100 * pw : null;
      final bw = el.borderWidth != null ? el.borderWidth! / 100 * pw : 0.0;
      final fit = el.isHeader || el.has('fit');
      if (fit && w != null) {
        final client = w - 2 * bw;
        final pad = el.isHeader ? 0.2 : 0.0;
        for (var k = 0; k < 20 && nat + pad * fs > client + 1; k++) {
          fs *= 0.97;
          nat = nat0 * fs / cssFs;
        }
        if (fs != cssFs) {
          ps = pieces(el, fs);
          nat = natural(ps);
        }
      }
      final boxW = w ?? nat;
      final double right = el.right != null ? pw - el.right! / 100 * pw : (el.left ?? 0) / 100 * pw + boxW;
      final ta = el.textAlign ?? (el.has('daf') ? 'right' : 'center');
      final align = switch (ta) {
        'right' => Place.right,
        'left' => Place.left,
        _ => Place.center,
      };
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
          wordSpacing: 0,
          scaleX: 1,
          baseline: baseline,
          top: top,
          height: h,
          frame: el.isHeader ? Rect.fromLTWH(right - boxW, top, boxW, h) : null,
        ),
      );
    }
  }
}
