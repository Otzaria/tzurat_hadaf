import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';

import 'decoration.dart';
import 'page_view.dart';
import 'prepared_page.dart';
import 'selection.dart';

/// Page painting plus a transient selection layer. The host owns gestures/navigation.
class DafSelectablePage extends StatelessWidget {
  const DafSelectablePage({
    super.key,
    required this.page,
    required this.index,
    required this.selection,
    this.viewport,
    this.onHandleDrag,
    this.onHandleEnd,
    this.screenScale = 1,
    this.semanticsLabel,
    this.anchorHandleLabel = 'תחילת הבחירה',
    this.extentHandleLabel = 'סוף הבחירה',
    this.decorations = const [],
    this.color,
  });
  final DafPreparedPage page;
  final int index;
  final DafSelectionController selection;
  final DafViewport? viewport;
  final void Function(Offset global, bool anchor)? onHandleDrag;
  final VoidCallback? onHandleEnd;
  final double screenScale;

  /// The label screen readers announce for the page, e.g. the tractate and page name
  /// ([DafPageView.semanticsLabel]).
  final String? semanticsLabel;

  /// The screen-reader labels of the selection handles at [DafSelectionController.anchor] and
  /// [DafSelectionController.extent].
  final String anchorHandleLabel, extentHandleLabel;

  /// The host's marks on the page's text (search hits, anchors), independent of the selection
  /// ([DafPageView.decorations]).
  final List<DafDecoration> decorations;

  /// The color of the selection handles; the selection is painted in it at 28% of its alpha. Null: the
  /// ambient [DefaultSelectionStyle.cursorColor] (under a MaterialApp, the theme's text cursor color, by
  /// default its primary color; a nested Theme that changes only its primary color does not change it).
  final Color? color;

  static const _fallbackColor = Color(0xFF1A73E8);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = constraints.maxWidth / page.layoutWidth;
      final color = this.color ?? DefaultSelectionStyle.of(context).cursorColor ?? _fallbackColor;
      // only the selection layer and the handles follow the selection; the page is not rebuilt
      return Stack(
        clipBehavior: Clip.none,
        children: [
          DafPageView(
            page: page,
            viewport: viewport,
            semanticsLabel: semanticsLabel,
            semanticsIncludeText: true,
            decorations: decorations,
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: _SelectionLayer(page, index, selection, scale, color.withValues(alpha: color.a * .28)),
            ),
          ),
          if (onHandleDrag != null)
            Positioned.fill(
              child: ListenableBuilder(
                listenable: selection,
                builder: (context, _) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ?_handle(selection.anchor, true, scale, color),
                    ?_handle(selection.extent, false, scale, color),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );

  Widget? _handle(DafTextPosition? pos, bool anchor, double scale, Color color) {
    // a whole-page selection spans every stream: there is no single end to drag
    if (pos == null ||
        pos.page != index ||
        !selection.hasSelection ||
        onHandleDrag == null ||
        selection.selectedPage != null) {
      return null;
    }
    final ends = selection.ordered;
    final isStart = ends != null && identical(pos, ends.$1);
    final r = page.caretRect(
      pos.element,
      pos.offset,
      affinity: isStart ? TextAffinity.downstream : TextAffinity.upstream,
    );
    if (r == null) return null;
    final x = r.left * scale;
    return Positioned(
      left: x - 12 / screenScale,
      top: r.bottom * scale - 2 / screenScale,
      child: Semantics(
        label: anchor ? anchorHandleLabel : extentHandleLabel,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (d) => onHandleDrag!(d.globalPosition, anchor),
          onPanEnd: (_) => onHandleEnd?.call(),
          child: SizedBox(
            width: 24 / screenScale,
            height: 28 / screenScale,
            child: Align(
              alignment: Alignment.topCenter,
              child: Container(
                width: 12 / screenScale,
                height: 16 / screenScale,
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The selection's boxes on one page. Rebuilt on every selection change; the boxes of a range are
/// measured once per prepared page, so a drag measures only the line whose range changed.
class _SelectionLayer extends StatefulWidget {
  const _SelectionLayer(this.page, this.index, this.selection, this.scale, this.color);
  final DafPreparedPage page;
  final int index;
  final DafSelectionController selection;
  final double scale;
  final Color color;

  @override
  State<_SelectionLayer> createState() => _SelectionLayerState();
}

class _SelectionLayerState extends State<_SelectionLayer> {
  DafPreparedPage? _page;
  final _boxes = <(int, int, int), List<Rect>>{};

  List<Rect> _boxesFor(int element, int start, int end) {
    if (!identical(_page, widget.page)) {
      _page = widget.page;
      _boxes.clear();
    }
    if (_boxes.length > 512) _boxes.clear();
    return _boxes.putIfAbsent((element, start, end), () => widget.page.boxesForRange(element, start, end));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.selection,
    builder: (context, _) {
      final ranges = widget.selection.ranges(widget.index);
      final rects = [for (final MapEntry(key: e, value: (a, b)) in ranges.entries) ..._boxesFor(e, a, b)];
      return CustomPaint(painter: _SelectionPainter(rects, widget.scale, widget.color));
    },
  );
}

class _SelectionPainter extends CustomPainter {
  _SelectionPainter(this.rects, this.scale, this.color);

  /// Page coordinates.
  final List<Rect> rects;
  final double scale;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (rects.isEmpty) return;
    final paint = Paint()..color = color;
    for (final r in rects) {
      canvas.drawRect(Rect.fromLTRB(r.left * scale, r.top * scale, r.right * scale, r.bottom * scale), paint);
    }
  }

  @override
  bool shouldRepaint(_SelectionPainter old) =>
      old.scale != scale || old.color != color || !listEquals(old.rects, rects);
}
