import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'decoration.dart';
import 'prepared_page.dart';

/// What a [DafPageView] shows while the zoom changes (a pinch, a wheel zoom, an
/// animated zoom), as reported by its [DafViewport].
enum DafScaleSnapshot {
  /// [always] under Impeller, [never] under Skia.
  auto,

  /// While the scale changes, show a snapshot image of the visible part (taken at up
  /// to twice the screen resolution, retaken when the zoom passes it or the view leaves
  /// it), and repaint sharp vector text once the scale has been still for
  /// [DafViewport.scaleSettleDelay].
  always,

  /// Always paint vector text (the default). With the page's drawing recorded ahead
  /// (as [DafPageCache] does), a continuous zoom is cheap enough under both renderers,
  /// and snapshots cost a few hundred MB of transient GPU memory (see the README).
  never,
}

/// Tells a [DafPageView] which part of it is on screen, at which scale, and whether
/// the scale is changing. Optional: without it the page view paints everything.
///
/// Inside an [InteractiveViewer] with `constrained: false` whose child is the page view
/// (at [childOffset] in the scene), pass the viewer's [TransformationController] and set
/// [viewportSize] to the viewer's size (e.g. from a [LayoutBuilder] around it). Other
/// hosts call [update] themselves.
///
/// The viewport notices a scale change by itself (pinch, wheel, animated zoom):
/// [scaling] turns true when the scale changes and false after [scaleSettleDelay]
/// without a change.
class DafViewport extends ChangeNotifier {
  // A public named parameter initializes the private offset.
  DafViewport({
    this.controller,
    Offset childOffset = Offset.zero,
    this.scaleSettleDelay = const Duration(milliseconds: 200),
    // ignore: prefer_initializing_formals
  }) : _childOffset = childOffset {
    controller?.addListener(_sync);
  }

  /// The transformation of the [InteractiveViewer] that shows the page view.
  final TransformationController? controller;

  /// How long the scale must stay still before [scaling] turns false.
  final Duration scaleSettleDelay;

  Offset _childOffset;
  Size? _viewportSize;
  Rect? _visible;
  double _scale = 1;
  bool _scaling = false;
  Timer? _settle;
  bool _disposed = false;

  /// The visible part of the page view, in its local coordinates (null: unknown, all).
  Rect? get visibleRect => _visible;

  /// Screen logical pixels per local logical pixel of the page view.
  double get scale => _scale;

  /// Whether the scale is changing (see [scaleSettleDelay]).
  bool get scaling => _scaling;

  /// Number of scale changes since [scaling] turned true (0 when not scaling). A single
  /// jump (e.g. a reset on page flip) is 1; a gesture or an animation gives many.
  int get scaleChangeCount => _scaling ? _changes : 0;
  int _changes = 0;

  /// The size of the viewer showing the page view.
  Size? get viewportSize => _viewportSize;
  set viewportSize(Size? s) {
    if (s == _viewportSize) return;
    _viewportSize = s;
    _sync();
  }

  /// Where the page view sits in the viewer's scene (its child coordinates).
  Offset get childOffset => _childOffset;
  set childOffset(Offset o) {
    if (o == _childOffset) return;
    _childOffset = o;
    _sync();
  }

  void _sync() {
    final c = controller, vs = _viewportSize;
    if (c == null || vs == null || _disposed) return;
    final m = c.value;
    update(
      visibleRect: MatrixUtils.inverseTransformRect(m, Offset.zero & vs).shift(-_childOffset),
      scale: math.sqrt(m.storage[0] * m.storage[0] + m.storage[1] * m.storage[1]),
    );
  }

  /// Sets the visible part (local coordinates of the page view) and the scale (screen
  /// logical px per local px) directly.
  void update({required Rect? visibleRect, double scale = 1}) {
    if (_disposed) return;
    final scaleChanged = _visible != null && (scale - _scale).abs() > 1e-6 * _scale;
    if (visibleRect == _visible && !scaleChanged) return;
    _visible = visibleRect;
    _scale = scale;
    if (scaleChanged) {
      _changes = _scaling ? _changes + 1 : 1;
      _scaling = true;
      _settle?.cancel();
      _settle = Timer(scaleSettleDelay, _settled);
    }
    notifyListeners();
  }

  void _settled() {
    if (_disposed || !_scaling) return;
    _scaling = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _settle?.cancel();
    controller?.removeListener(_sync);
    super.dispose();
  }
}

/// Shows a [DafPreparedPage], scaled to the available width (and fitted into the
/// available height when that is bounded). The page is vector text painted by one
/// render object, so it stays sharp under any transform (e.g. inside an
/// [InteractiveViewer]).
///
/// With a [viewport], the page view paints only what is on screen (plus a margin)
/// when zoomed in, and follows [scaleSnapshot] while the zoom changes.
///
/// The widget does not own [page]; whoever prepared it disposes it (see [DafPageCache]).
class DafPageView extends LeafRenderObjectWidget {
  /// Display-only paper gap outside the content; leaves text coordinates unchanged.
  static double borderPaddingFor(double contentWidth) => contentWidth * .015;

  const DafPageView({
    super.key,
    required this.page,
    this.viewport,
    this.scaleSnapshot = DafScaleSnapshot.never,
    this.semanticsLabel,
    this.semanticsIncludeText = false,
    this.decorations = const [],
  });

  final DafPreparedPage page;

  /// Marks on the page's text, painted under or over it ([DafDecoration]). A new list with the same
  /// decorations does not repaint; a changed one repaints the page (replaying its recorded drawing).
  final List<DafDecoration> decorations;

  /// The visible part and the scale; null paints the whole page.
  final DafViewport? viewport;

  /// What to show while the scale changes (needs [viewport]).
  final DafScaleSnapshot scaleSnapshot;

  /// The label screen readers announce for the page (e.g. the tractate and page
  /// name). Without it, and without [semanticsIncludeText], the page view adds no
  /// semantics.
  final String? semanticsLabel;

  /// Also expose the page text to screen readers, one line per element in the page
  /// data's order ([DafPreparedPage.semanticsText]).
  final bool semanticsIncludeText;

  static double _dpr(BuildContext context) =>
      MediaQuery.maybeDevicePixelRatioOf(context) ?? View.maybeOf(context)?.devicePixelRatio ?? 1.0;

  @override
  RenderDafPage createRenderObject(BuildContext context) => RenderDafPage(
    page,
    viewport: viewport,
    scaleSnapshot: scaleSnapshot,
    devicePixelRatio: viewport == null ? 1.0 : _dpr(context),
    semanticsLabel: semanticsLabel,
    semanticsIncludeText: semanticsIncludeText,
    decorations: decorations,
  );

  @override
  void updateRenderObject(BuildContext context, RenderDafPage renderObject) => renderObject
    ..page = page
    ..viewport = viewport
    ..scaleSnapshot = scaleSnapshot
    ..devicePixelRatio = viewport == null ? 1.0 : _dpr(context)
    ..semanticsLabel = semanticsLabel
    ..semanticsIncludeText = semanticsIncludeText
    ..decorations = decorations;
}

/// The render object behind [DafPageView].
class RenderDafPage extends RenderBox {
  RenderDafPage(
    this._page, {
    DafViewport? viewport,
    DafScaleSnapshot scaleSnapshot = DafScaleSnapshot.never,
    this.devicePixelRatio = 1.0,
    String? semanticsLabel,
    bool semanticsIncludeText = false,
    List<DafDecoration> decorations = const [],
  }) : _decorations = decorations, // ignore: prefer_initializing_formals
       _semanticsLabel = semanticsLabel, // ignore: prefer_initializing_formals
       _semanticsIncludeText = semanticsIncludeText, // ignore: prefer_initializing_formals
       _viewport = viewport, // ignore: prefer_initializing_formals
       _scaleSnapshot = scaleSnapshot; // ignore: prefer_initializing_formals

  /// Snapshot resolution relative to the screen at the moment it is taken.
  static double snapshotOversample = 2.0;

  /// Upper bound on a snapshot's pixels (4 bytes each).
  static int snapshotMaxPixels = 8 << 20;

  /// Upper bound on a snapshot's side, in pixels (a safe texture size on phones).
  static int snapshotMaxSide = 4096;

  /// Above this zoom (from the [viewport]; always without a viewport) the page's layer
  /// is marked as changing ([PaintingContext.setWillChangeHint]), so Skia's raster cache
  /// keeps no bitmap of the page. Those bitmaps were what drove the memory peaks under
  /// Skia: about 70 MB while flipping at fit-to-width and 300–400 MB more while zoomed
  /// (a whole page rasterized at 8×). Without them the raster time did not change
  /// measurably (the culled picture is cheap to replay). The default 0 always gives the
  /// hint; set e.g. 1.5 to let Skia cache the page at fit-to-width, or
  /// [double.infinity] for the old behaviour. Impeller has no raster cache.
  static double rasterCacheMaxScale = 0;

  bool _paintedZoomed = false;

  bool get _zoomed {
    final vp = _viewport;
    return vp == null || vp.scale > rasterCacheMaxScale;
  }

  /// Zoomed in this many times (in area) beyond the part the current picture was cut
  /// for, the page is repainted for the smaller visible part.
  static const double _recullArea = 16;

  DafPreparedPage _page;
  DafPreparedPage get page => _page;
  set page(DafPreparedPage p) {
    if (identical(p, _page)) return;
    final relayout = p.size.aspectRatio != _page.size.aspectRatio;
    _page = p;
    _dropSnapshot();
    if (_semanticsIncludeText) markNeedsSemanticsUpdate();
    relayout ? markNeedsLayout() : markNeedsPaint();
  }

  List<DafDecoration> _decorations;

  /// See [DafPageView.decorations].
  List<DafDecoration> get decorations => _decorations;
  set decorations(List<DafDecoration> d) {
    if (identical(d, _decorations) || listEquals(d, _decorations)) return;
    _decorations = d;
    _dropSnapshot();
    markNeedsPaint();
  }

  String? _semanticsLabel;
  String? get semanticsLabel => _semanticsLabel;
  set semanticsLabel(String? l) {
    if (l == _semanticsLabel) return;
    _semanticsLabel = l;
    markNeedsSemanticsUpdate();
  }

  bool _semanticsIncludeText;
  bool get semanticsIncludeText => _semanticsIncludeText;
  set semanticsIncludeText(bool v) {
    if (v == _semanticsIncludeText) return;
    _semanticsIncludeText = v;
    markNeedsSemanticsUpdate();
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final label = _semanticsLabel;
    if (label == null && !_semanticsIncludeText) return;
    config.isSemanticBoundary = true;
    config.textDirection = TextDirection.rtl;
    if (label != null) config.label = label;
    if (_semanticsIncludeText) config.explicitChildNodes = true;
  }

  /// One node per block of [DafPreparedPage.semanticsBlocks], kept while the page and the size stay.
  List<SemanticsNode>? _textNodes;
  DafPreparedPage? _textNodesPage;
  Size? _textNodesSize;

  @override
  void assembleSemanticsNode(SemanticsNode node, SemanticsConfiguration config, Iterable<SemanticsNode> children) {
    if (!_semanticsIncludeText) return super.assembleSemanticsNode(node, config, children);
    var nodes = _textNodes;
    if (nodes == null || !identical(_textNodesPage, _page) || _textNodesSize != size) {
      final k = size.width / _page.layoutWidth;
      final blocks = _page.semanticsBlocks;
      final old = nodes ?? const <SemanticsNode>[];
      nodes = [
        for (var i = 0; i < blocks.length; i++)
          (i < old.length ? old[i] : SemanticsNode())
            ..rect = Rect.fromLTRB(
              blocks[i].rect.left * k,
              blocks[i].rect.top * k,
              blocks[i].rect.right * k,
              blocks[i].rect.bottom * k,
            )
            ..updateWith(
              config: SemanticsConfiguration()
                ..label = blocks[i].text
                ..textDirection = TextDirection.rtl
                ..sortKey = OrdinalSortKey(i.toDouble()),
            ),
      ];
      _textNodes = nodes;
      _textNodesPage = _page;
      _textNodesSize = size;
    }
    node.updateWith(config: config, childrenInInversePaintOrder: [...nodes, ...children]);
  }

  @override
  void clearSemantics() {
    super.clearSemantics();
    _textNodes = null;
    _textNodesPage = null;
  }

  DafViewport? _viewport;
  DafViewport? get viewport => _viewport;
  set viewport(DafViewport? v) {
    if (identical(v, _viewport)) return;
    if (attached) _viewport?.removeListener(_onViewport);
    _viewport = v;
    if (attached) _viewport?.addListener(_onViewport);
    _dropSnapshot();
    markNeedsPaint();
  }

  DafScaleSnapshot _scaleSnapshot;
  DafScaleSnapshot get scaleSnapshot => _scaleSnapshot;
  set scaleSnapshot(DafScaleSnapshot s) {
    if (s == _scaleSnapshot) return;
    _scaleSnapshot = s;
    if (!_snapshotsOn && _snap != null) {
      _dropSnapshot();
      markNeedsPaint();
    }
  }

  /// Device pixels per logical pixel (sets the snapshot resolution).
  double devicePixelRatio;

  bool get _snapshotsOn => switch (_scaleSnapshot) {
    DafScaleSnapshot.always => true,
    DafScaleSnapshot.never => false,
    DafScaleSnapshot.auto => ui.ImageFilter.isShaderFilterSupported, // true only under Impeller
  };

  /// The part of the page (local coordinates) the current picture covers; null: all.
  Rect? _cut;

  bool _wantSnapshot = false;
  ui.Image? _snap;
  Rect _snapRect = Rect.zero;
  double _snapScale = 0;

  /// Number of snapshots taken (for measurements and tests).
  int snapshotCount = 0;

  /// Whether a snapshot is shown in place of the vector page.
  bool get showsSnapshot => _snap != null;

  /// The part of the page (local coordinates) the last vector paint covered; null: all.
  Rect? get paintedRect => _cut;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _viewport?.addListener(_onViewport);
  }

  @override
  void detach() {
    _viewport?.removeListener(_onViewport);
    _dropSnapshot();
    super.detach();
  }

  @override
  void dispose() {
    _dropSnapshot();
    super.dispose();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  void performResize() {
    final before = hasSize ? size : null;
    super.performResize();
    if (_semanticsIncludeText && before != size) markNeedsSemanticsUpdate();
  }

  Size get _pageSize => Size(size.width, size.width * _page.size.height / _page.size.width);

  Rect _pageFrame(Rect content) =>
      _page.style.showPageBorder ? content.inflate(DafPageView.borderPaddingFor(content.width)) : content;

  @override
  Rect get paintBounds =>
      hasSize ? super.paintBounds.expandToInclude(_pageFrame(Offset.zero & _pageSize)) : super.paintBounds;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final c = constraints;
    final aspect = _page.size.height / _page.size.width;
    var w = c.hasBoundedWidth ? c.maxWidth : _page.layoutWidth;
    var h = w * aspect;
    if (c.hasBoundedHeight && h > c.maxHeight) {
      h = c.maxHeight;
      w = h / aspect;
    }
    return c.constrain(Size(w, h));
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;
  @override
  double computeMaxIntrinsicWidth(double height) =>
      height.isFinite ? height * _page.size.width / _page.size.height : _page.layoutWidth;
  @override
  double computeMinIntrinsicHeight(double width) => width * _page.size.height / _page.size.width;
  @override
  double computeMaxIntrinsicHeight(double width) => computeMinIntrinsicHeight(width);

  @override
  bool hitTestSelf(Offset position) => true;

  /// Converts a local position of this render object to page coordinates.
  Offset toPage(Offset local) => _page.toPage(local, size);

  static double _area(Rect r) => r.width <= 0 || r.height <= 0 ? 0 : r.width * r.height;

  static bool _contains(Rect outer, Rect inner) =>
      outer.left <= inner.left + 0.5 &&
      outer.top <= inner.top + 0.5 &&
      outer.right >= inner.right - 0.5 &&
      outer.bottom >= inner.bottom - 0.5;

  /// The visible part clamped to the page, or null when unknown.
  Rect? _visibleOnPage() {
    final v = _viewport?.visibleRect;
    if (v == null || !hasSize) return null;
    return v.intersect(Offset.zero & _pageSize);
  }

  /// The part to paint for the visible part [v]: [v] grown by half its size on each
  /// side, or null (all) when that covers the page.
  Rect? _cutFor(Rect v) {
    final page = Offset.zero & _pageSize;
    final r = Rect.fromLTRB(v.left - v.width / 2, v.top - v.height / 2, v.right + v.width / 2, v.bottom + v.height / 2);
    if (_contains(r, page)) return null;
    return r.intersect(page);
  }

  void _onViewport() {
    if (!attached || !hasSize) return;
    final vp = _viewport!;
    final v = _visibleOnPage();
    if (v == null || _area(v) <= 0) return; // off screen: keep what we have
    if (_zoomed != _paintedZoomed && !vp.scaling) markNeedsPaint(); // raster-cache hint changes
    // a single jump of the scale (a reset on page flip) is not worth a snapshot
    if (vp.scaling && vp.scaleChangeCount >= 2 && _snapshotsOn) {
      final screenScale = vp.scale * devicePixelRatio;
      if (_snap == null || !_contains(_snapRect, v) || screenScale > _snapScale * 1.0001) {
        _wantSnapshot = true; // taken in paint, with the page shown by then
        markNeedsPaint();
      }
      return;
    }
    _wantSnapshot = false;
    if (_snap != null) {
      _dropSnapshot();
      markNeedsPaint();
      return;
    }
    final cut = _cut;
    if (cut == null) {
      // the whole page is painted: repaint only when zoomed in far enough to gain
      if (_area(Offset.zero & _pageSize) > _recullArea * _area(v)) markNeedsPaint();
      return;
    }
    if (!_contains(cut, v) || _area(cut) > _recullArea * _area(v)) markNeedsPaint();
  }

  void _takeSnapshot(Rect v, double screenScale) {
    _dropSnapshot();
    final r = _cutFor(v) ?? (Offset.zero & _pageSize);
    var s = screenScale * snapshotOversample;
    s = math.min(s, math.sqrt(snapshotMaxPixels / _area(r)));
    s = math.min(s, math.min(snapshotMaxSide / r.width, snapshotMaxSide / r.height));
    final w = math.max(1, (r.width * s).ceil()), h = math.max(1, (r.height * s).ceil());
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.scale(s, s);
    c.translate(-r.left, -r.top);
    _page.paintPage(c, Offset.zero & _pageSize, visible: r, decorations: _decorations);
    final pic = rec.endRecording();
    _snap = pic.toImageSync(w, h);
    pic.dispose();
    _snapRect = Rect.fromLTWH(r.left, r.top, w / s, h / s);
    _snapScale = s;
    snapshotCount++;
  }

  void _dropSnapshot() {
    _wantSnapshot = false;
    _snap?.dispose();
    _snap = null;
    _snapScale = 0;
    _snapRect = Rect.zero;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final full = offset & _pageSize;
    context.canvas.drawRect(_pageFrame(full), Paint()..color = _page.style.paper);
    _paintedZoomed = _zoomed;
    if (_paintedZoomed) context.setWillChangeHint();
    if (_wantSnapshot) {
      _wantSnapshot = false;
      final v = _visibleOnPage();
      final vp = _viewport;
      if (v != null && _area(v) > 0 && vp != null && vp.scaling && _snapshotsOn) {
        _takeSnapshot(v, vp.scale * devicePixelRatio);
      }
    }
    final snap = _snap;
    if (snap != null) {
      context.canvas.drawRect(full, Paint()..color = _page.style.paper);
      context.canvas.drawImageRect(
        snap,
        Rect.fromLTWH(0, 0, snap.width.toDouble(), snap.height.toDouble()),
        _snapRect.shift(offset),
        Paint()..filterQuality = FilterQuality.low,
      );
      _paintPageBorder(context.canvas, full);
      return;
    }
    final v = _visibleOnPage();
    final cut = v == null || _area(v) <= 0 ? null : _cutFor(v);
    _cut = cut;
    _page.paintPage(context.canvas, full, visible: cut?.shift(offset), decorations: _decorations);
    _paintPageBorder(context.canvas, full);
  }

  void _paintPageBorder(Canvas canvas, Rect full) {
    if (!_page.style.showPageBorder || full.shortestSide <= 1) return;
    const width = 0.75;
    canvas.drawRect(
      _pageFrame(full).deflate(width / 2),
      Paint()
        ..color = _page.style.ink.withValues(alpha: 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = width,
    );
  }
}
