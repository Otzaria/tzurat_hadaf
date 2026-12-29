import 'dart:math' as math;
import 'dart:ui' as ui;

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

/// The baselines of a one-line paragraph, from its top: the one the boxes of its text stand on, and the one its glyphs
/// are painted on.
typedef _Baselines = ({double boxes, double glyphs});

/// The paragraph of a run drawn apart from its line's ([Piece.apart]): a raised mark, or text with a rise or a
/// horizontal scale of its own.
class _Own {
  _Own(this.para, this.base, this.dx, this.dy, this.scaleX);
  final ui.Paragraph para;
  final _Baselines base;
  final double dx, dy; // relative to the paragraph origin
  final double scaleX; // around dx

  /// The whole text, relative to the row's paragraph.
  Rect get box => toRow(Rect.fromLTRB(para.width - para.maxIntrinsicWidth, 0, para.width, para.height));

  Rect toRow(Rect r) => Rect.fromLTRB(dx + r.left * scaleX, r.top + dy, dx + r.right * scaleX, r.bottom + dy);

  Offset fromRow(Offset p) => Offset((p.dx - dx) / scaleX, p.dy - dy);

  /// The boxes of the characters [start, end) of the run, relative to the row's paragraph.
  Iterable<Rect> boxes(int start, int end) => para.getBoxesForRange(start, end).map((b) => toRow(b.toRect()));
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
  const _Seg(this.piece, this.paraStart, this.paraLen, this.own);
  final Piece piece;
  final int paraStart, paraLen; // a run drawn apart is one placeholder
  final _Own? own; // null: drawn in the row's paragraph

  int get run => piece.run;
  int get elStart => piece.start;
  int get elLen => piece.text.length;
  bool get mark => piece.mark;
}

/// One row of an element's text: a single-line paragraph with its raised marks and other runs drawn apart.
class _Row {
  _Row(this.item, this.row, this.para, this.base, this.offset, this.segs);
  final Item item;
  final ItemRow row;
  final ui.Paragraph para;
  final _Baselines base;
  final Offset offset; // paragraph origin relative to (anchorRight, 0), before scaleX, for its boxes
  final List<_Seg> segs;

  Iterable<_Own> get owns => segs.map((s) => s.own).nonNulls;

  /// The laid-out text's boxes, one per run of one style (page coords); text may leave the element's box when
  /// the host's fonts are wider.
  late final List<Rect> textBoxes = segs.any((s) => s.own != null && !s.mark)
      ? [
          for (final s in segs)
            if (s.own case final own? when !s.mark)
              for (final b in own.boxes(0, s.elLen)) fromPara(b)
            else
              for (final b in para.getBoxesForRange(s.paraStart, s.paraStart + s.paraLen)) fromPara(b.toRect()),
        ]
      : [
          for (final b in para.getBoxesForRange(0, segs.isEmpty ? 0 : segs.last.paraStart + segs.last.paraLen))
            fromPara(b.toRect()),
        ];

  /// The raised marks and their drawn boxes (page coords).
  late final List<(_Seg, Rect)> markRects = [
    for (final s in segs)
      if (s.own case final own? when s.mark) (s, fromPara(own.box)),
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
  /// text wider than the box, runs and marks a style raises).
  late final Rect ink = [
    if (!textRect.isEmpty) textRect,
    for (final r in rows)
      for (final (_, box) in r.markRects) box,
  ].fold(bounds.inflate(inkPad), (a, b) => a.expandToInclude(b));

  /// The union of the rows' text boxes, a fast reject for [onText].
  late final Rect textRect =
      [for (final r in rows) ...r.textBoxes].fold(null, (Rect? a, b) => a?.expandToInclude(b) ?? b) ?? Rect.zero;

  /// How directly [p] is on this element: 2 on a raised mark, 1 on the glyph boxes of one of its runs, else 0.
  int onText(Offset p) {
    if (!ink.contains(p)) return 0;
    if (rows.any((r) => r.markRects.any((m) => m.$2.contains(p)))) return 2;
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

  /// Number of `ui.Paragraph` objects held, including the raised reference marks and other runs drawn apart.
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
    _drawn.add(d);
  }

  /// The engine rounds a paragraph to whole px in two ways, each up to half a px off its exact `alphabeticBaseline`: it
  /// paints the glyphs on the nearest whole px, and it stands the boxes in a line of a whole height. Drawn larger than
  /// it was laid out, the difference shows between the runs of a line. A page without run styles keeps both, and is
  /// drawn as it always was.
  _Baselines _baselines(ui.Paragraph para) {
    final exact = para.alphabeticBaseline;
    if (page.runStyles.isEmpty) return (boxes: exact, glyphs: exact);
    return (boxes: para.getLineMetricsAt(0)?.baseline ?? exact, glyphs: (exact + 0.5).floorToDouble());
  }

  _Row _buildRow(Item it, ItemRow row) {
    final color = style.ink;
    var w = row.contentW + 2;
    // the engine's measuring paragraph is this one, shaped already: only its width changes
    var measured = it.track == 0 ? row.takeMeasured(color) : null;
    final fills = measured != null && row.measuredJustifies;
    if (measured != null) {
      if (fills) w = row.contentW;
      measured.layout(ui.ParagraphConstraints(width: w));
      // the text on the first line and the box after it on the second, unless the width was too narrow for the text
      if (fills && measured.numberOfLines != 2) {
        measured.dispose();
        measured = null;
        w = row.contentW + 2;
      }
    }
    final para =
        measured ??
        buildLineParagraph(
          row.pieces,
          row.wordSpacing,
          width: w,
          track: it.track,
          gaps: row.gaps,
          spaces: row.spaces,
          color: color,
        );
    if (measured == null || !fills) w = keepOneLine(para, w);
    final dx = it.rightOffset(row.contentW) - w;
    final base = _baselines(para);
    final dy = row.baseline - base.boxes;

    final segs = <_Seg>[];
    final boxes = row.pieces.any((p) => p.apart) ? para.getBoxesForPlaceholders() : const <ui.TextBox>[];
    final tracked = boxes.isNotEmpty && it.track > 0 ? trackSegments(row.pieces) : null;
    var pa = 0, owns = 0;
    var hung = 0.0; // the width of the hanging marks since the last text; the marks after them stand beside them
    for (final (i, p) in row.pieces.indexed) {
      if (!p.mark) hung = 0;
      _Own? own;
      if (p.apart && owns < boxes.length) {
        final b = boxes[owns++];
        final op = apartParagraph(
          p,
          p.mark ? 0 : row.wordSpacing,
          track: p.mark ? 0 : it.track,
          segs: p.mark ? null : tracked?[i],
          gaps: row.gaps,
          spaces: row.spaces,
          color: color,
        );
        // glyph sits at the right of its box (margin-left is on its left); its baseline is raised by [Piece.raise]
        final boxBaseline = p.hang || page.runStyles.isNotEmpty ? base.boxes : b.top + p.fontSize * 0.8;
        final x = b.right - hung - op.width * p.scaleX;
        final ownBase = _baselines(op);
        own = _Own(op, ownBase, x, boxBaseline - p.raise - ownBase.boxes, p.scaleX);
        if (p.hang) hung += op.maxIntrinsicWidth * p.scaleX + p.gapLeft;
      }
      final pl = p.apart ? 1 : p.text.length;
      segs.add(_Seg(p, pa, pl, own));
      pa += pl;
    }
    _paragraphs += 1 + owns;
    return _Row(it, row, para, base, Offset(dx, dy), segs);
  }

  void _drawElement(Canvas canvas, _Drawn d) {
    final it = d.item;
    canvas.save();
    canvas.translate(it.anchorRight, 0);
    if (it.scaleX != 1) canvas.scale(it.scaleX, 1);
    // from where the boxes of a paragraph are to where its glyphs go, which are painted on another baseline
    Offset glyphs(Offset boxes, _Baselines base) => boxes.translate(0, base.boxes - base.glyphs);
    for (final r in d.rows) {
      canvas.drawParagraph(r.para, glyphs(r.offset, r.base));
      for (final o in r.owns) {
        final at = glyphs(r.offset + Offset(o.dx, o.dy), o.base);
        if (o.scaleX == 1) {
          canvas.drawParagraph(o.para, at);
          continue;
        }
        canvas.save();
        canvas.translate(at.dx, at.dy);
        canvas.scale(o.scaleX, 1);
        canvas.drawParagraph(o.para, Offset.zero);
        canvas.restore();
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
  /// on its line, and on a page with run styles one bar for all of the range on the line, under the lowest baseline
  /// in it; for [DafDecorationStyle.outline] the box of each stretch, to stroke. Empty if the element is not
  /// drawn. Computed once per decoration.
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
      if (decoration.style == DafDecorationStyle.outline) {
        out.addAll(_mergeBoxes(boxes));
        continue;
      }
      // run styles raise and lower runs, often slightly, and set the room between them: there the bar is one, and
      // passes under the lowest run
      final spans = page.runStyles.isEmpty ? _mergeBoxes(boxes) : [boxes.reduce((a, b) => a.expandToInclude(b))];
      final lowest = row.segs
          .where((s) => s.elStart < r.end && s.elStart + s.elLen > r.start)
          .fold(0.0, (n, s) => math.min(n, s.piece.rise ?? 0));
      final em = row.item.baseSize;
      final t = math.max(0.5, _underlineEm * em);
      final y = row.row.baseline - lowest + _underlineOffsetEm * em;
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
      for (final s in row.segs) {
        if (probe < s.elStart || probe >= s.elStart + s.elLen) continue;
        final own = s.own;
        final at = probe - s.elStart;
        final glyph = own == null ? row.para.getGlyphInfoAt(s.paraStart + at) : own.para.getGlyphInfoAt(at);
        if (glyph == null) return null;
        final bounds = glyph.graphemeClusterLayoutBounds;
        final r = own == null ? bounds : own.toRow(bounds);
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
    for (final (s, rect) in d.rows.expand((r) => r.markRects)) {
      if (rect.contains(p)) return hit(s, 0, true);
    }

    final row = d.rowAt(p);
    if (row.segs.isEmpty) return null;
    int closest(ui.Paragraph para, Offset at) =>
        para.getClosestGlyphInfoForOffset(at)?.graphemeClusterCodeUnitRange.start ?? 0;
    final at = row.toPara(p);
    // on the text's own line: a paragraph that fills it has a second one
    final po = closest(row.para, Offset(at.dx, 0));
    final over = bestOn > 0;
    int inOwn(_Own own) => closest(own.para, own.fromRow(at));
    (_Seg, int)? found;
    for (final s in row.segs) {
      if (po >= s.paraStart && po < s.paraStart + s.paraLen) {
        final own = s.own;
        found = (s, s.mark ? 0 : (own == null ? po - s.paraStart : inOwn(own)));
        break;
      }
    }
    // a run with a negative gap is drawn over what follows it: of the characters at the point, the one whose
    // middle is nearest
    double middle(_Seg s, int offset) => _segBoxes(
      row,
      s,
      s.elStart + offset,
      s.elStart + offset + 1,
    ).where((b) => b.contains(p)).fold(double.infinity, (n, b) => math.min(n, (b.center - p).distance));
    for (final s in row.segs) {
      if (s.own case final own? when !s.mark && s.piece.gapLeft < 0) {
        final offset = inOwn(own);
        if (found == null || middle(s, offset) < middle(found.$1, found.$2)) found = (s, offset);
      }
    }
    if (found case (final s, final offset)) return hit(s, offset, over);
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

  static List<Rect> _rowBoxes(_Row row, int start, int end) => [
    for (final s in row.segs) ..._segBoxes(row, s, start, end),
  ];

  /// The boxes (page coordinates) of the characters of [s] in [start, end), offsets in the element's text.
  static Iterable<Rect> _segBoxes(_Row row, _Seg s, int start, int end) {
    final a = math.max(start, s.elStart) - s.elStart;
    final b = math.min(end, s.elStart + s.elLen) - s.elStart;
    if (a >= b) return const [];
    // a mark is selected whole
    if (s.own case final own?) return (s.mark ? [own.box] : own.boxes(a, b)).map(row.fromPara);
    if (s.mark) return const [];
    return row.para.getBoxesForRange(s.paraStart + a, s.paraStart + b).map((tb) => row.fromPara(tb.toRect()));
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
    final gaps = d.row.gaps, spaces = d.row.spaces, wordSpacing = d.row.wordSpacing;
    final tracked = it.track > 0 ? trackSegments(d.row.pieces) : null;
    final runs = <DafExportRun>[];
    for (final (i, s) in d.segs.indexed) {
      final p = s.piece, own = s.own;
      // the space a row breaks at is laid out as a joiner; the text keeps it
      final text = p.endsRow ? '${p.text.substring(0, p.text.length - 1)} ' : p.text;
      // the boxes of the run's characters [a, b) (run offsets), page coordinates
      Rect box(int a, int b) {
        final Iterable<Rect> boxes;
        if (own != null) {
          boxes = own.boxes(a, b);
        } else {
          final (from, to) = p.apart ? (0, s.paraLen) : (a, b);
          boxes = d.para.getBoxesForRange(s.paraStart + from, s.paraStart + to).map((tb) => tb.toRect());
        }
        Rect? r;
        for (final x in boxes.map(d.fromPara)) {
          r = r == null ? x : r.expandToInclude(x);
        }
        return r ?? d.fromPara(own?.toRow(Rect.zero) ?? Rect.zero);
      }

      final letter = tracked == null || s.mark ? 0.0 : it.track * p.emSize;
      var spaced = gaps == null && !s.mark;
      final clusters = <DafExportBox>[];
      var at = 0;
      for (final (g, extra) in spacedText(
        p,
        s.mark ? 0 : wordSpacing / p.scaleX,
        track: it.track / p.scaleX,
        segs: s.mark ? null : tracked?[i],
        gaps: gaps,
        spaces: spaces,
      )) {
        final end = at + g.length;
        if (g == ' ' && !s.mark && p.isGap(at, gaps)) spaced = true;
        clusters.add(
          DafExportBox(text.substring(at, end), s.elStart + at, s.elStart + end, box(at, end), extra * p.scaleX),
        );
        at = end;
      }
      final words = <DafExportBox>[];
      for (final (a, b) in wordRanges(text)) {
        var e = 0.0;
        for (final c in clusters) {
          if (c.start >= s.elStart + a && c.end <= s.elStart + b) e += c.spacing;
        }
        words.add(DafExportBox(text.substring(a, b), s.elStart + a, s.elStart + b, box(a, b), e));
      }
      final rise = own != null ? d.row.baseline - (d.offset.dy + own.dy + own.base.boxes) : 0.0;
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
          scaleX: p.scaleX,
          letterSpacing: letter + p.letter * p.scaleX,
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
      for (final o in r.owns) {
        o.para.dispose();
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
