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
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: selection,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final scale = constraints.maxWidth / page.layoutWidth;
        final rects = <Rect>[];
        for (final entry in selection.ranges(index).entries) {
          for (final r in page.boxesForRange(entry.key, entry.value.$1, entry.value.$2)) {
            rects.add(Rect.fromLTRB(r.left * scale, r.top * scale, r.right * scale, r.bottom * scale));
          }
        }
        final color = this.color ?? DefaultSelectionStyle.of(context).cursorColor ?? _fallbackColor;
        Widget? handle(DafTextPosition? pos, bool anchor) {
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

        final a = handle(selection.anchor, true), b = handle(selection.extent, false);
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
                child: CustomPaint(painter: _SelectionPainter(rects, color.withValues(alpha: color.a * .28))),
              ),
            ),
            ?a,
            ?b,
          ],
        );
      },
    ),
  );
}

class _SelectionPainter extends CustomPainter {
  _SelectionPainter(this.rects, this.color);
  final List<Rect> rects;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (final r in rects) {
      canvas.drawRect(r, paint);
    }
  }

  @override
  bool shouldRepaint(_SelectionPainter old) => true;
}
