import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';

import 'selection.dart';

/// How a [DafDecoration] marks its text.
enum DafDecorationStyle {
  /// A filled box behind (or over) each character box, like a highlighter.
  fill,

  /// A line under the text, a little below the baseline.
  underline,

  /// A box drawn around each stretch of the range on a line.
  outline,
}

/// A host's mark on a range of a page's text: a search hit, a commentary anchor, a note. Independent of
/// the user's selection. Given to [DafPageView.decorations] or [DafSelectablePage.decorations], or to
/// [DafPreparedPage.paintPage].
///
/// [range] uses the selection's text coordinates (element and UTF-16 offsets into [DafElement.text]);
/// [DafTextIndex.find], [DafTextIndex.rangesForSource] and [DafTextIndex.rangesBetween] make them.
@immutable
class DafDecoration {
  /// Marks [range] in [color] with [style], under the text unless [aboveText].
  const DafDecoration({
    required this.range,
    required this.color,
    this.style = DafDecorationStyle.fill,
    this.aboveText = false,
  });

  /// The characters marked, in one element.
  final DafTextRange range;

  /// The color of the fill, line or outline, painted as given (use a translucent one over the text).
  final Color color;

  /// How the range is marked.
  final DafDecorationStyle style;

  /// Painted over the text instead of under it (between the paper and the ink). Under the text, an opaque
  /// [color] keeps the letters readable; over it, use a translucent one.
  final bool aboveText;

  @override
  bool operator ==(Object other) =>
      other is DafDecoration &&
      other.range == range &&
      other.color == color &&
      other.style == style &&
      other.aboveText == aboveText;

  @override
  int get hashCode => Object.hash(range, color, style, aboveText);

  @override
  String toString() => 'DafDecoration($range, $color, ${style.name}${aboveText ? ', above' : ''})';
}
