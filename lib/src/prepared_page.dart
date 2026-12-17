import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:characters/characters.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/rendering.dart' show Matrix4;

import 'decoration.dart';
import 'engine.dart';
import 'frame_painter.dart';
import 'layout_export.dart';
import 'diagram_painter.dart';
import 'model.dart';
import 'rule_painter.dart';
import 'style.dart';
import 'selection.dart';
import 'text_words.dart';

/// The layout width the package lays pages out at by default (logical px). The page is
/// drawn scaled from this width to whatever size the widget gets.
const double kDafLayoutWidth = 1000;

class _Mark {
  _Mark(this.para, this.dx, this.dy);
  final ui.Paragraph para;
  final double dx, dy; // relative to the paragraph origin
}

/// A recorded picture of elements [start, end).
class _Chunk {
  _Chunk(this.picture, this.ink, this.start, this.end);
  final ui.Picture picture;
  final Rect ink;
  final int start, end;
}

/// One piece's span in the element text and in the paragraph text.
class _Seg {
  const _Seg(this.piece, this.paraStart, this.paraLen);
  final Piece piece;
  final int paraStart, paraLen;

  int get run => piece.run;
  int get elStart => piece.start;
  int get elLen => piece.text.length;
  bool get mark => piece.mark;
}

/// One row of an element's text: a single-line paragraph with its raised marks.
class _Row {
  _Row(this.item, this.row, this.para, this.offset, this.marks, this.segs);
  final Item item;
  final ItemRow row;
  final ui.Paragraph para;
  final Offset offset; // paragraph origin relative to (anchorRight, 0), before scaleX
  final List<_Mark> marks;
  final List<_Seg> segs;

  /// The laid-out text's boxes, one per run of one style (page coords); text may leave the element's box when
  /// the host's fonts are wider.
  late final List<Rect> textBoxes = [
    for (final b in para.getBoxesForRange(0, segs.isEmpty ? 0 : segs.last.paraStart + segs.last.paraLen))
      fromPara(b.toRect()),
  ];

  /// The raised marks' drawn boxes (page coords).
  late final List<Rect> markRects = [
    for (final m in marks) fromPara(Rect.fromLTWH(m.dx, m.dy, m.para.maxIntrinsicWidth, m.para.height)),
  ];

  Offset toPara(Offset p) => Offset((p.dx - item.anchorRight) / item.scaleX - offset.dx, p.dy - offset.dy);
  Rect fromPara(Rect r) {
    final x0 = item.anchorRight + (r.left + offset.dx) * item.scaleX;
    final x1 = item.anchorRight + (r.right + offset.dx) * item.scaleX;
    return Rect.fromLTRB(x0, r.top + offset.dy, x1, r.bottom + offset.dy);
  }
}

class _Drawn {
  _Drawn(this.item, this.rows, this.bounds, this.inkPad);
  final Item item;
  final List<_Row> rows;
  final Rect bounds; // page coords, for hit tests
  final double inkPad;

  /// Page coords, generous: everything this element may paint (raised marks, cap and lead runs, descenders,
  /// text wider than the box).
  late final Rect ink = textRect.isEmpty ? bounds.inflate(inkPad) : bounds.inflate(inkPad).expandToInclude(textRect);

  /// The union of the rows' text boxes, a fast reject for [onText].
  late final Rect textRect =
      [for (final r in rows) ...r.textBoxes].fold(null, (Rect? a, b) => a?.expandToInclude(b) ?? b) ?? Rect.zero;

  /// How directly [p] is on this element: 2 on a raised mark, 1 on the glyph boxes of one of its runs, else 0.
  int onText(Offset p) {
    if (!ink.contains(p)) return 0;
    if (rows.any((r) => r.markRects.any((m) => m.contains(p)))) return 2;
    return textRect.contains(p) && rows.any((r) => r.textBoxes.any((b) => b.contains(p))) ? 1 : 0;
  }

  /// The row [p] is on: one with text under it, then the nearest by height.
  _Row rowAt(Offset p) {
    if (rows.length == 1) return rows.single;
    final on = [
      for (final r in rows)
        if (r.textBoxes.any((b) => b.contains(p))) r,
    ];
    double distance(_Row r) => (r.row.baseline - 0.3 * item.baseSize - p.dy).abs();
    return (on.isEmpty ? rows : on).reduce((a, b) => distance(b) < distance(a) ? b : a);
  }
}

/// The result of [DafPreparedPage.hitTest].
class DafHit {
  const DafHit({
    required this.element,
    required this.run,
    required this.offset,
    required this.runOffset,
    required this.isMark,
    this.runText = '',
    this.runSource,
    this.source,
    this.sourceWord,
    this.sourceWordEnd,
    this.target,
    this.isOverText = false,
  });

  /// Index of the element in [DafPage.elements].
  final int element;

  /// Index of the run in [DafElement.runs].
  final int run;

  /// UTF-16 offset of the character in [DafElement.text].
  final int offset;

  /// UTF-16 offset of the character in the run's text.
  final int runOffset;

  /// The run is a reference mark (`mk`); offsets point at the run's first character.
  final bool isMark;

  /// The text of the run ([DafRun.text]); for a mark, the reference letter(s).
  final String runText;

  /// The run's `src` ([DafRun.source]): index into [DafPage.sourceDetails] and its first word.
  final DafRunSource? runSource;

  /// The source the run's words come from (`DafPage.sourceDetails[runSource.sourceIndex]`), or null.
  final DafTextSource? source;

  /// The index of the word at the point in [source]: [DafRunSource.firstWord] plus the words of the run
  /// before it (words are runs without white space; white space counts with the word before it). In a run
  /// that differs from its source ([DafRunSource.differs]) it is the first word of the run's source range.
  final int? sourceWord;

  /// The index after the source words at the point: [sourceWord] + 1, or in a run that differs from its source
  /// the end of its source range, which is [sourceWord] itself for an insertion.
  final int? sourceWordEnd;

  /// The text the run refers to ([DafRun.target]), or null when it has none or the page has no such source.
  final DafTextSource? target;

  /// The point is on a character's box (a glyph or a space between words, or a mark), not on empty room
  /// of the element's box, such as the margin of a short or centered line. A host can show a text cursor
  /// only then.
  final bool isOverText;

  @override
  String toString() =>
      'DafHit(element: $element, run: $run, offset: $offset, runOffset: $runOffset, mark: $isMark, '
      'overText: $isOverText, sourceWord: $sourceWord, sourceWordEnd: $sourceWordEnd, target: ${target?.ref})';
}

/// A page laid out and turned into paragraphs, ready to paint.
///
/// e.g. through [DafPageCache]. Call [dispose] when it is no longer shown.
///
/// Page coordinates are logical px at [layoutWidth]: x in 0..layoutWidth,
/// y in 0..layoutWidth * aspect.
class DafPreparedPage {
  DafPreparedPage._(this.page, this.style, this.layout) {
    _diagrams = DiagramPainter(page, size);
  }

  factory DafPreparedPage.prepare(
    DafPage page, {
    DafStyle style = const DafStyle(),
    double layoutWidth = kDafLayoutWidth,
  }) {
    final job = LayoutJob(page, style, layoutWidth);
    job.decideSome(null);
    return DafPreparedPage.fromLayout(job.layout);
  }

  factory DafPreparedPage.fromLayout(DafLayout layout) {
    final job = PrepareJob(layout);
    job.buildSome(null);
    return job.page;
  }

  final DafPage page;
  final DafStyle style;
  final PageLayout layout;
  final _drawn = <_Drawn>[];
  int _paragraphs = 0;
  late final FramePainter _frame = FramePainter(style.ink);
  late final DiagramPainter _diagrams;
  late final RulePainter _rules = RulePainter(page, size);
  bool _disposed = false;

  int buildMicros = 0;

  /// Microseconds spent in the layout decisions.
  int get decideMicros => (layout.stats['decideUs'] ?? 0).toInt();

  double get layoutWidth => layout.width;
  Size get size => Size(layout.width, layout.height);
  bool get isDisposed => _disposed;

  /// Number of drawn elements (one line paragraph each, or one per row of a heading with rows).
  int get paragraphCount => _drawn.length;

  /// Number of `ui.Paragraph` objects held, including the raised reference marks.
  int get heldParagraphCount => _paragraphs;

  /// Rough memory held by this page, in bytes: [paragraphCount] times
  /// [kDafBytesPerParagraph] (measured on Windows; about 6 MB for a typical page), the diagrams, and
  /// the kept [exportLayout] ([kDafBytesPerExportBox] per box; about 1.5 MB for a typical page) until
  /// [releaseLayoutExport]. 0 once disposed.
  int get estimatedBytes => _disposed
      ? 0
      : _drawn.fold<int>(0, (n, d) => n + d.rows.length) * kDafBytesPerParagraph +
            _exportBoxes * kDafBytesPerExportBox +
            page.elements.fold<int>(
              0,
              (n, e) => n + (e.diagram == null ? 0 : e.diagram!.bits.length + e.diagram!.spans * 64),
            );

  void _single(Item it) {
    final rows = [for (final row in it.rows) _buildRow(it, row)];
    final x0 = it.anchorRight - it.boxW * it.scaleX;
    final yTop = it.height > 0 ? it.top : it.baseline - it.baseSize;
    final yBot = it.height > 0 ? it.top + it.height : it.rows.last.baseline + 0.3 * it.baseSize;
    final bounds = Rect.fromLTRB(x0, yTop, it.anchorRight, yBot);
    final d = _Drawn(it, rows, bounds, 1.5 * it.baseSize);
    // measured here, not on the first hit test or partial paint
    d.ink;
    for (final r in rows) {
      r.markRects;
    }
    _drawn.add(d);
  }

  _Row _buildRow(Item it, ItemRow row) {
    final color = style.ink;
    final w = row.contentW + 2;
    // the engine's measuring paragraph is this one, shaped already: only its width changes
    final measured = row.wordSpacing == 0 && it.track == 0 ? row.takeMeasured(color) : null;
    final para = measured != null
        ? (measured..layout(ui.ParagraphConstraints(width: w)))
        : buildLineParagraph(row.pieces, row.wordSpacing, width: w, track: it.track, gaps: row.gaps, color: color);
    final dx = it.rightOffset(row.contentW) - w;
    final dy = row.baseline - para.alphabeticBaseline;

    final marks = <_Mark>[];
    final segs = <_Seg>[];
    final boxes = row.pieces.any((p) => p.mark) ? para.getBoxesForPlaceholders() : const <ui.TextBox>[];
    var pa = 0;
    var hung = 0.0; // the width of the hanging marks since the last text; the marks after them stand beside them
    for (final p in row.pieces) {
      final pl = p.mark ? 1 : p.text.length;
      segs.add(_Seg(p, pa, pl));
      pa += pl;
      if (!p.mark) hung = 0;
      if (!p.mark || marks.length >= boxes.length) continue;
      final mp = markParagraph(p, color: color);
      final b = boxes[marks.length];
      // glyph sits at the right of its box (margin-left is on its left); its baseline is raised by [Piece.raise]
      final boxBaseline = p.hang ? para.alphabeticBaseline : b.top + p.fontSize * 0.8;
      marks.add(_Mark(mp, b.right - hung - mp.maxIntrinsicWidth, boxBaseline - p.raise - mp.alphabeticBaseline));
      if (p.hang) hung += mp.maxIntrinsicWidth + p.gapLeft;
    }
    _paragraphs += 1 + marks.length;
    return _Row(it, row, para, Offset(dx, dy), marks, segs);
  }

  void _drawElement(Canvas canvas, _Drawn d) {
    final it = d.item;
    canvas.save();
    canvas.translate(it.anchorRight, 0);
    if (it.scaleX != 1) canvas.scale(it.scaleX, 1);
    for (final r in d.rows) {
      canvas.drawParagraph(r.para, r.offset);
      for (final m in r.marks) {
        canvas.drawParagraph(m.para, r.offset + Offset(m.dx, m.dy));
      }
    }
    canvas.restore();
  }

  // ---- recorded drawing: the page as a few pictures, recorded ahead of the frame ----

  static const _chunkElements = 48;
  final _chunks = <_Chunk>[];
  bool _recorded = false;

  /// Whether the drawing has been recorded ([recordSome] / [prepareDrawing]).
  bool get isDrawingPrepared => _recorded;

  /// Records the page's text ahead of time, as a few pictures in page coordinates,
  /// so that painting the page in a frame only replays them. Recording text is
  /// noticeably slower under Impeller than under Skia; [DafPageCache] does it in idle
  /// time. Does nothing if already recorded.
  void prepareDrawing() => recordSome(null);

  /// Like [prepareDrawing] in slices: records until [budgetMicros] is spent (null: to
  /// the end). Returns true when the whole page is recorded.
  bool recordSome(int? budgetMicros) {
    if (_recorded || _disposed) return true;
    final sw = Stopwatch()..start();
    var next = _chunks.isEmpty ? 0 : _chunks.last.end;
    while (next < _drawn.length || (_chunks.isEmpty && next == 0)) {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec);
      Rect? ink;
      final end = next + _chunkElements < _drawn.length ? next + _chunkElements : _drawn.length;
      for (var i = next; i < end; i++) {
        final d = _drawn[i];
        _drawElement(c, d);
        ink = ink == null ? d.ink : ink.expandToInclude(d.ink);
      }
      _chunks.add(_Chunk(rec.endRecording(), ink ?? Rect.zero, next, end));
      next = end;
      if (next >= _drawn.length) break;
      if (budgetMicros != null && sw.elapsedMicroseconds >= budgetMicros) break;
    }
    recordMicros += sw.elapsedMicroseconds;
    if (next >= _drawn.length) _recorded = true;
    return _recorded;
  }

  /// Whether painting may replay the recorded drawing (true by default; for
  /// measurements).
  static bool replayRecordedDrawing = true;

  /// Microseconds spent recording the drawing.
  int recordMicros = 0;

  /// Paints the page in page coordinates (no paper; see [paintPage]).
  ///
  /// With [visible] (page coordinates), elements that cannot paint inside it are
  /// skipped. Replays the recorded drawing when there is one ([prepareDrawing]) and
  /// most of the page is visible; otherwise draws the visible elements directly.
  void paintContent(Canvas canvas, {Rect? visible}) {
    if (_disposed) return;
    final pageArea = layout.width * layout.height;
    final useRecording =
        replayRecordedDrawing &&
        _recorded &&
        (visible == null || _area(visible.intersect(Offset.zero & size)) > 0.25 * pageArea);
    var n = 0;
    // the header frame is always drawn directly: replayed from a picture, its clipped
    // tiles anti-alias differently at some scales
    _frame.paintFrames(canvas, layout, visible: visible);
    _diagrams.paint(canvas, style.ink, visible: visible);
    _rules.paint(canvas, style.ink, visible: visible);
    if (useRecording) {
      for (final ch in _chunks) {
        if (visible != null && !ch.ink.overlaps(visible)) continue;
        canvas.drawPicture(ch.picture);
        n += ch.end - ch.start;
      }
    } else {
      for (final d in _drawn) {
        if (visible != null && !d.ink.overlaps(visible)) continue;
        n++;
        _drawElement(canvas, d);
      }
    }
    lastPaintedCount = n;
    lastPaintUsedRecording = useRecording;
  }

  static double _area(Rect r) => r.width <= 0 || r.height <= 0 ? 0 : r.width * r.height;

  /// Number of elements the last [paintContent] drew (for tests and measurements).
  int lastPaintedCount = 0;

  /// Whether the last [paintContent] replayed the recorded drawing.
  bool lastPaintUsedRecording = false;

  /// Paints paper and content into [dst], scaled from page coordinates.
  ///
  /// With [visible] (in the coordinates of [dst]), only the elements that can paint
  /// inside it are drawn, and the paper is drawn only there. [decorations] are painted
  /// under the text, or over it ([DafDecoration.aboveText]); without them nothing more is drawn.
  void paintPage(Canvas canvas, Rect dst, {Rect? visible, List<DafDecoration> decorations = const []}) {
    canvas.drawRect(visible == null ? dst : dst.intersect(visible), Paint()..color = style.paper);
    if (_disposed) return;
    canvas.save();
    canvas.translate(dst.left, dst.top);
    final k = dst.width / layout.width;
    if (k != 1) canvas.scale(k, k);
    final local = visible == null
        ? null
        : Rect.fromLTRB(
            (visible.left - dst.left) / k,
            (visible.top - dst.top) / k,
            (visible.right - dst.left) / k,
            (visible.bottom - dst.top) / k,
          );
    if (decorations.isNotEmpty) _paintDecorations(canvas, decorations, above: false, visible: local);
    paintContent(canvas, visible: local);
    if (decorations.isNotEmpty) _paintDecorations(canvas, decorations, above: true, visible: local);
    canvas.restore();
  }

  /// The transform [paintPage] applies to page coordinates for [dst]: a translation to
  /// `dst.topLeft` and a uniform scale of `dst.width / layoutWidth`.
  Matrix4 paintTransform(Rect dst) {
    final k = dst.width / layout.width;
    return Matrix4.translationValues(dst.left, dst.top, 0)..multiply(Matrix4.diagonal3Values(k, k, 1));
  }

  // ---- decorations ----

  final _decorationRects = <DafDecoration, List<Rect>>{};

  /// The rectangles (page coordinates) [decoration] paints: for [DafDecorationStyle.fill] the character
  /// boxes ([boxesForRange]); for [DafDecorationStyle.underline] a thin bar under each stretch of the range
  /// on its line; for [DafDecorationStyle.outline] the box of each stretch, to stroke. Empty if the
  /// element is not drawn. Computed once per decoration.
  List<Rect> decorationRects(DafDecoration decoration) {
    if (_disposed) return const [];
    final cached = _decorationRects[decoration];
    if (cached != null) return cached;
    final r = decoration.range;
    final out = <Rect>[];
    for (final row in _find(r.element)?.rows ?? const <_Row>[]) {
      final boxes = _rowBoxes(row, r.start, r.end);
      if (boxes.isEmpty || decoration.style == DafDecorationStyle.fill) {
        out.addAll(boxes);
        continue;
      }
      final spans = _mergeBoxes(boxes);
      if (decoration.style == DafDecorationStyle.outline) {
        out.addAll(spans);
        continue;
      }
      final em = row.item.baseSize;
      final t = math.max(0.5, _underlineEm * em);
      final y = row.row.baseline + _underlineOffsetEm * em;
      for (final b in spans) {
        out.add(Rect.fromLTRB(b.left, math.min(y, b.bottom - t), b.right, math.min(y, b.bottom - t) + t));
      }
    }
    if (_decorationRects.length >= 1024) _decorationRects.clear();
    return _decorationRects[decoration] = List.unmodifiable(out);
  }

  static const _underlineEm = 0.06, _underlineOffsetEm = 0.14, _outlineWidth = 1.0;

  /// Joins boxes that touch or overlap on the same line into one rectangle each.
  static List<Rect> _mergeBoxes(List<Rect> boxes) {
    final sorted = [...boxes]..sort((a, b) => a.left.compareTo(b.left));
    final out = <Rect>[];
    for (final b in sorted) {
      final last = out.isEmpty ? null : out.last;
      if (last != null && b.left <= last.right + 0.5 && b.top < last.bottom && b.bottom > last.top) {
        out[out.length - 1] = last.expandToInclude(b);
      } else {
        out.add(b);
      }
    }
    return out;
  }

  void _paintDecorations(Canvas canvas, List<DafDecoration> decorations, {required bool above, Rect? visible}) {
    for (final d in decorations) {
      if (d.aboveText != above) continue;
      final paint = Paint()..color = d.color;
      if (d.style == DafDecorationStyle.outline) {
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = _outlineWidth;
      }
      for (final r in decorationRects(d)) {
        if (visible != null && !r.overlaps(visible.inflate(_outlineWidth))) continue;
        canvas.drawRect(r, paint);
      }
    }
  }

  /// Converts a point in a widget of [widgetSize] showing this page to page coordinates.
  Offset toPage(Offset local, Size widgetSize) => local * (layout.width / widgetSize.width);

  /// Converts a point in page coordinates to a widget of [widgetSize].
  Offset fromPage(Offset page, Size widgetSize) => page * (widgetSize.width / layout.width);

  _Drawn? _find(int element) {
    for (final d in _drawn) {
      if (d.item.index == element) return d;
    }
    return null;
  }

  /// The box of element [element] in page coordinates, or null if it is not drawn.
  Rect? elementRect(int element) => _find(element)?.bounds;

  /// A logical text boundary in page coordinates. Affinity selects the adjoining
  /// cluster at a bidi boundary; the cluster's direction determines its edge.
  Rect? caretRect(int element, int offset, {ui.TextAffinity affinity = ui.TextAffinity.downstream}) {
    if (_disposed) return null;
    final d = _find(element);
    if (d == null || d.item.el.text.isEmpty) return null;
    final text = d.item.el.text;
    final at = DafTextIndex.boundary(text, offset);
    final trailing = at == text.length || (at > 0 && affinity == ui.TextAffinity.upstream);
    final probe = trailing ? DafTextIndex.boundary(text, at - 1) : at;
    for (final row in d.rows) {
      var mi = 0;
      for (final s in row.segs) {
        final markIndex = mi;
        if (s.mark) mi++;
        if (probe < s.elStart || probe >= s.elStart + s.elLen) continue;
        final paragraph = s.mark && markIndex < row.marks.length ? row.marks[markIndex].para : row.para;
        final po = s.mark ? probe - s.elStart : s.paraStart + probe - s.elStart;
        final glyph = paragraph.getGlyphInfoAt(po);
        if (glyph == null) return null;
        var r = glyph.graphemeClusterLayoutBounds;
        if (s.mark && markIndex < row.marks.length) {
          final m = row.marks[markIndex];
          r = r.shift(Offset(m.dx, m.dy));
        }
        final rtl = glyph.writingDirection == ui.TextDirection.rtl;
        final x = rtl ? (trailing ? r.left : r.right) : (trailing ? r.right : r.left);
        return row.fromPara(Rect.fromLTRB(x, r.top, x, r.bottom));
      }
    }
    return null;
  }

  /// The text of the drawn elements, one line each, in the page data's order (for
  /// screen readers; see [DafPageView.semanticsIncludeText]). Empty once disposed.
  String get semanticsText {
    if (_disposed) return '';
    final drawn = drawnElements.toSet();
    return [
      for (var i = 0; i < page.elements.length; i++)
        if (drawn.contains(i) || page.elements[i].diagram != null) page.elements[i].text,
    ].join('\n');
  }

  List<({String text, Rect rect})>? _semanticsBlocks;

  /// Screen-reader text per selection stream (and per element outside one), in page data order: the
  /// lines in stream order and the union of their boxes (page coordinates). Empty once disposed.
  List<({String text, Rect rect})> get semanticsBlocks {
    if (_disposed) return const [];
    final kept = _semanticsBlocks;
    if (kept != null) return kept;
    final drawn = {for (final d in _drawn) d.item.index: d.bounds};
    final blocks = <Object, List<(int, int)>>{}; // stream (or element) -> (order, element)
    for (var i = 0; i < page.elements.length; i++) {
      final el = page.elements[i];
      if (el.text.isEmpty || (!drawn.containsKey(i) && el.diagram == null)) continue;
      final stream = DafTextIndex.streamFor(page, el);
      (blocks[stream ?? i] ??= []).add((el.streamOrder ?? (el.isHeader ? -1 : i), i));
    }
    Rect rectOf(int i) {
      final el = page.elements[i];
      return drawn[i] ??
          Rect.fromLTWH(
            (el.left ?? 0) * size.width / 100,
            (el.top ?? 0) * size.height / 100,
            (el.width ?? 0) * size.width / 100,
            (el.height ?? 0) * size.height / 100,
          );
    }

    final out = <({String text, Rect rect})>[];
    for (final lines in blocks.values) {
      lines.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
      out.add((
        text: [for (final (_, i) in lines) page.elements[i].text].join(' '),
        rect: lines.map((l) => rectOf(l.$2)).reduce((a, b) => a.expandToInclude(b)),
      ));
    }
    return _semanticsBlocks = List.unmodifiable(out);
  }

  /// Indices of the drawn elements, in page order.
  Iterable<int> get drawnElements => _drawn.map((d) => d.item.index);

  /// The element, run and character at [p] (page coordinates), or null when [p] is neither in an element's
  /// box nor on one of its glyphs or raised marks. With [stream], only that selection stream's
  /// elements count; with [nearest], the element nearest to [p] answers even when no box contains it.
  ///
  /// A raised reference mark drawn under [p] wins (it may reach into the line above), then an element with
  /// a glyph under [p], over one whose box merely contains it; a glyph answers even where it overflows its
  /// element's box. Off the glyphs the choice is by the boxes alone. Among equals, the one whose box's vertical center is nearest wins (lines the data
  /// draws over each other stay ambiguous).
  ///
  /// The hit also tells the run's text and source, the source word at the point, whether the run is a
  /// reference mark and whether the point is over a character ([DafHit.isOverText]).
  DafHit? hitTest(Offset p, {String? stream, bool nearest = false}) {
    if (_disposed) return null;
    _Drawn? best;
    var bestDist = double.infinity;
    var bestOn = 0;
    for (final d in _drawn) {
      if (stream != null && DafTextIndex.streamFor(page, d.item.el) != stream) continue;
      // a point on a raised mark, then on an element's text, beats a point merely inside another box
      final on = d.onText(p);
      if (!nearest && on == 0 && !d.bounds.contains(p)) continue;
      if (on < bestOn) continue;
      final dx = p.dx < d.bounds.left ? d.bounds.left - p.dx : (p.dx > d.bounds.right ? p.dx - d.bounds.right : 0.0);
      final dy = p.dy < d.bounds.top ? d.bounds.top - p.dy : (p.dy > d.bounds.bottom ? p.dy - d.bounds.bottom : 0.0);
      final dist = nearest && on == 0 ? dy * dy + dx * dx : (d.bounds.center.dy - p.dy).abs();
      if (on > bestOn || dist < bestDist) {
        bestDist = dist;
        best = d;
        bestOn = on;
      }
    }
    if (best == null) return null;
    final d = best;
    DafHit hit(_Seg s, int pieceOffset, bool over) {
      final run = d.item.el.runs[s.run];
      final offset = s.elStart + pieceOffset;
      var runOffset = offset;
      for (var i = 0; i < s.run; i++) {
        runOffset -= d.item.el.runs[i].text.length;
      }
      final src = run.source;
      final details = page.sourceDetails;
      final known = src != null && src.sourceIndex >= 0 && src.sourceIndex < details.length;
      final word = known ? src.firstWord + (src.differs ? 0 : wordOrdinalAt(run.text, runOffset)) : null;
      final target = run.target;
      return DafHit(
        element: d.item.index,
        run: s.run,
        offset: offset,
        runOffset: runOffset,
        isMark: s.mark,
        runText: run.text,
        runSource: src,
        source: known ? details[src.sourceIndex] : null,
        sourceWord: word,
        sourceWordEnd: word == null ? null : word + (src!.differs ? src.sourceWords! : 1),
        target: target != null && target >= 0 && target < details.length ? details[target] : null,
        isOverText: over,
      );
    }

    // a raised mark is drawn outside its placeholder: test its own box first
    for (final row in d.rows) {
      var mi = 0;
      for (final s in row.segs) {
        if (!s.mark) continue;
        if (mi < row.markRects.length && row.markRects[mi].contains(p)) return hit(s, 0, true);
        mi++;
      }
    }

    final row = d.rowAt(p);
    if (row.segs.isEmpty) return null;
    final po = row.para.getClosestGlyphInfoForOffset(row.toPara(p))?.graphemeClusterCodeUnitRange.start ?? 0;
    final over = bestOn > 0;
    for (final s in row.segs) {
      if (po >= s.paraStart && po < s.paraStart + s.paraLen) {
        return hit(s, s.mark ? 0 : po - s.paraStart, over);
      }
    }
    final last = row.segs.last;
    return hit(last, last.elLen > 0 ? last.elLen - 1 : 0, false);
  }

  /// Boxes (page coordinates) covering the characters [start, end) of element
  /// [element]'s text ([DafElement.text], UTF-16 offsets). Empty if the element is not
  /// drawn or the range is empty.
  List<Rect> boxesForRange(int element, int start, int end) {
    if (_disposed || end <= start) return const [];
    final d = _find(element);
    if (d == null) return const [];
    return [for (final row in d.rows) ..._rowBoxes(row, start, end)];
  }

  static List<Rect> _rowBoxes(_Row row, int start, int end) {
    if (end <= start) return const [];
    final out = <Rect>[];
    var mi = 0;
    for (final s in row.segs) {
      final a = start < s.elStart ? s.elStart : start;
      final b = end > s.elStart + s.elLen ? s.elStart + s.elLen : end;
      if (s.mark) {
        if (a < b && mi < row.markRects.length) out.add(row.markRects[mi]);
        mi++;
        continue;
      }
      if (a >= b) continue;
      final pa = s.paraStart + (a - s.elStart);
      final pb = s.paraStart + (b - s.elStart);
      for (final tb in row.para.getBoxesForRange(pa, pb)) {
        out.add(row.fromPara(tb.toRect()));
      }
    }
    return out;
  }

  // ---- layout export ----

  DafLayoutExport? _export;
  int _exportBoxes = 0;

  /// Everything [paintContent] draws, for redrawing the page elsewhere (see [DafLayoutExport]): the
  /// lines with their runs, fonts, spacing and the boxes of each cluster and word as the painting
  /// paragraphs lay them out, the header frames and the diagrams. Computed on the first call and kept
  /// (counted in [estimatedBytes]) until [releaseLayoutExport] or [dispose]; throws a [StateError] once
  /// disposed.
  DafLayoutExport exportLayout() {
    if (_disposed) throw StateError('exportLayout() on a disposed DafPreparedPage');
    final kept = _export;
    if (kept != null) return kept;
    final export = _buildExport();
    _exportBoxes = 0;
    for (final l in export.lines) {
      for (final r in l.runs) {
        _exportBoxes += r.clusters.length + r.words.length;
      }
    }
    return _export = export;
  }

  /// Drops the kept [exportLayout] (a host that exported the page for a PDF need not keep it); the next
  /// call computes it again.
  void releaseLayoutExport() {
    _export = null;
    _exportBoxes = 0;
  }

  DafLayoutExport _buildExport() {
    return DafLayoutExport(
      size: size,
      paper: style.paper,
      ink: style.ink,
      frames: List.unmodifiable([
        for (final it in layout.items)
          if (it.frame != null)
            DafExportFrame(
              element: it.index,
              rect: it.frame!,
              borderWidth: (it.el.borderWidth ?? 0) / 100 * layout.width,
              tiles: List.unmodifiable(FramePainter.tiles(it.frame!, (it.el.borderWidth ?? 0) / 100 * layout.width)),
            ),
      ]),
      diagrams: List.unmodifiable([
        for (var i = 0; i < page.elements.length; i++)
          if (page.elements[i].diagram case final mask?)
            DafExportDiagram(
              element: i,
              rect: Rect.fromLTWH(
                page.elements[i].left! * size.width / 100,
                page.elements[i].top! * size.height / 100,
                page.elements[i].width! * size.width / 100,
                page.elements[i].height! * size.height / 100,
              ),
              mask: mask,
              altText: page.elements[i].text,
            ),
      ]),
      rules: List.unmodifiable([
        for (final (element, rect) in _rules.rects) DafExportRule(element: element, rect: rect),
      ]),
      lines: List.unmodifiable([
        for (final d in _drawn)
          for (var i = 0; i < d.rows.length; i++) _exportLine(d, i),
      ]),
    );
  }

  DafExportLine _exportLine(_Drawn element, int rowIndex) {
    final it = element.item;
    final d = element.rows[rowIndex];
    final gaps = d.row.gaps, wordSpacing = d.row.wordSpacing;
    final tracked = it.track > 0 ? trackSegments(d.row.pieces) : null;
    final runs = <DafExportRun>[];
    var mi = 0;
    for (final (i, s) in d.segs.indexed) {
      final p = s.piece;
      // the space a row breaks at is laid out as a joiner; the text keeps it
      final text = p.endsRow ? '${p.text.substring(0, p.text.length - 1)} ' : p.text;
      final mark = s.mark && mi < d.marks.length ? d.marks[mi] : null;
      if (s.mark) mi++;
      // the boxes of the run's characters [a, b) (run offsets), page coordinates
      Rect box(int a, int b) {
        final List<ui.TextBox> boxes;
        var shift = Offset.zero;
        if (mark != null) {
          boxes = mark.para.getBoxesForRange(a, b);
          shift = Offset(mark.dx, mark.dy);
        } else if (s.mark) {
          boxes = d.para.getBoxesForRange(s.paraStart, s.paraStart + s.paraLen);
        } else {
          boxes = d.para.getBoxesForRange(s.paraStart + a, s.paraStart + b);
        }
        Rect? r;
        for (final tb in boxes) {
          final x = d.fromPara(tb.toRect().shift(shift));
          r = r == null ? x : r.expandToInclude(x);
        }
        return r ?? d.fromPara(Rect.fromLTWH(0, 0, 0, 0).shift(shift));
      }

      final letter = tracked == null || s.mark ? 0.0 : it.track * p.emSize;
      final segs = tracked?[i];
      var spaced = gaps == null && !s.mark;
      final clusters = <DafExportBox>[];
      var at = 0, gi = 0;
      for (final g in text.characters) {
        var e = 0.0;
        if (segs != null && gi < segs.length && segs[gi].$2) {
          e = letter;
        } else if (g == ' ' && !s.mark && p.isGap(at, gaps)) {
          e = wordSpacing;
          spaced = true;
        }
        clusters.add(DafExportBox(g, s.elStart + at, s.elStart + at + g.length, box(at, at + g.length), e));
        at += g.length;
        gi++;
      }
      final words = <DafExportBox>[];
      for (final (a, b) in wordRanges(text)) {
        var e = 0.0;
        for (final c in clusters) {
          if (c.start >= s.elStart + a && c.end <= s.elStart + b) e += c.spacing;
        }
        words.add(DafExportBox(text.substring(a, b), s.elStart + a, s.elStart + b, box(a, b), e));
      }
      final rise = mark != null ? d.row.baseline - (d.offset.dy + mark.dy + mark.para.alphabeticBaseline) : 0.0;
      runs.add(
        DafExportRun(
          run: s.run,
          start: s.elStart,
          end: s.elStart + s.elLen,
          text: text,
          role: p.role,
          fontFamily: p.family,
          fontFamilyFallback: List.unmodifiable(p.fonts.fallback),
          fontFeatures: p.fonts.features(p.role),
          fontWeight: p.weight,
          fontSize: p.fontSize,
          emSize: p.emSize,
          letterSpacing: letter,
          wordSpacing: spaced ? wordSpacing : 0,
          isMark: s.mark,
          color: style.ink,
          baseline: d.row.baseline - rise,
          rise: rise,
          clusters: List.unmodifiable(clusters),
          words: List.unmodifiable(words),
        ),
      );
    }
    return DafExportLine(
      element: it.index,
      row: rowIndex,
      bounds: element.bounds,
      baseline: d.row.baseline,
      scaleX: it.scaleX,
      anchorRight: it.anchorRight,
      origin: d.offset,
      wordSpacing: wordSpacing,
      gaps: gaps == null ? const [] : List.unmodifiable(gaps),
      track: it.track,
      runs: List.unmodifiable(runs),
    );
  }

  /// Frees the paragraphs. Painting a disposed page draws only the paper.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _paragraphs = 0;
    _decorationRects.clear();
    _semanticsBlocks = null;
    releaseLayoutExport();
    layout.releaseMeasured();
    for (final ch in _chunks) {
      ch.picture.dispose();
    }
    _chunks.clear();
    _recorded = false;
    for (final r in _drawn.expand((d) => d.rows)) {
      r.para.dispose();
      for (final m in r.marks) {
        m.para.dispose();
      }
    }
    _drawn.clear();
  }
}

/// Memory retained per drawn line of a prepared page, in bytes, as measured on Windows:
/// RSS growth while 40 prepared pages (9,085 lines) were held, divided by their lines
/// (27.8 KB under Skia, 28.0 KB under Impeller; 6.2 MB per page). Used by
/// [DafPreparedPage.estimatedBytes].
const int kDafBytesPerParagraph = 28 * 1024;

/// Memory retained per box (cluster or word) of a kept [DafPreparedPage.exportLayout], in bytes: an
/// estimate of the box, its rectangle and its text on a 64-bit VM. Used by [DafPreparedPage.estimatedBytes].
const int kDafBytesPerExportBox = 128;

/// Decides a page's layout in short slices (package-internal; used by the cache).
class LayoutJob {
  LayoutJob(this.page, this.style, double layoutWidth)
    : _e = Engine.forStyle(page, layoutWidth, style, keepMeasured: true);
  final DafPage page;
  final DafStyle style;
  final Engine _e;

  /// Works until [budgetMicros] is spent (null: to the end); true when done.
  bool decideSome(int? budgetMicros) => _e.layoutSome(budgetMicros);

  /// Frees the measuring paragraphs of a job whose layout is not prepared.
  void dispose() => _e.releaseMeasured();

  DafLayout get layout => DafLayout._(page, style, _e.result);
}

class PrepareJob {
  PrepareJob(DafLayout layout) : page = DafPreparedPage._(layout.page, layout.style, layout._l);

  /// [old]'s page and layout drawn in [style], which lays it out the same ([dafSameLayout]).
  PrepareJob.restyle(DafPreparedPage old, DafStyle style) : page = DafPreparedPage._(old.page, style, old.layout);

  final DafPreparedPage page;
  int _next = 0;

  /// Works until [budgetMicros] is spent (null: to the end); true when done.
  bool buildSome(int? budgetMicros) {
    final sw = Stopwatch()..start();
    final items = page.layout.items;
    while (_next < items.length) {
      page._single(items[_next++]);
      if (budgetMicros != null && sw.elapsedMicroseconds >= budgetMicros) break;
    }
    page.buildMicros += sw.elapsedMicroseconds;
    return _next >= items.length;
  }
}

/// The layout decisions for a page (no paragraphs yet): the first half of preparing a
/// page, split out so it can run in its own idle slice.
class DafLayout {
  DafLayout._(this.page, this.style, this._l);

  factory DafLayout.decide(DafPage page, {DafStyle style = const DafStyle(), double layoutWidth = kDafLayoutWidth}) =>
      DafLayout._(page, style, Engine.forStyle(page, layoutWidth, style).layout());

  final DafPage page;
  final DafStyle style;
  final PageLayout _l;

  double get width => _l.width;
  double get height => _l.height;

  /// Counters: items, overflow (lines whose letters are squeezed to fit), mgLoose, narrowed (lines whose
  /// word spaces are narrowed first), stretched (justified lines whose letters are stretched, up to
  /// [kDafMaxLetterStretch]), belowFloor (the length of [squeezedLines]), decideUs.
  Map<String, num> get stats => Map.unmodifiable(_l.stats);

  /// The lines whose letters are squeezed below [kDafSqueezeFloor] of their usual width, in page
  /// order. They still fit their target width; a long list points at line breaks that need fixing.
  List<DafSqueezedLine> get squeezedLines => _l.squeezed;

  /// The `natural` lines and headings ([DafElement.natural]) wider than their place by more than a px, in page
  /// order. They are drawn at their full width, from the right edge of their place.
  List<DafOverflowLine> get overflowLines => _l.overflow;
}
