import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';

import 'metrics.dart';

/// The three typefaces of a Vilna page.
enum DafFontRole {
  /// Square letters: Gemara, headings, bold words in the commentaries.
  square,

  /// Rashi script: Rashi, Tosafot and most margin commentaries.
  rashi,

  /// Display face: page header, drop words and `cap` runs.
  title,
}

/// Font family names and metrics. The package bundles no fonts: the host registers them
/// (pubspec `fonts:` or `FontLoader`) and passes the family names here.
///
/// The metric defaults belong to the fonts the format was measured with (OT Vilna,
/// Romm Vilna Title, Mekorot Rashi). If you use other fonts or other versions of them,
/// derive the baselines from the fonts you load with [withMetrics] and
/// [DafFontMetrics.fromFontData] (or [DafFontMetrics.probe]), or pass them directly:
/// the baseline is `(1 - (ascent + descent)) / 2 + ascent` in em, as Chrome places it in a
/// `line-height: 1` box (typo metrics when USE_TYPO_METRICS is set, else hhea).
@immutable
class DafFonts {
  const DafFonts({
    this.square = 'OTVilna',
    this.rashi = 'MekorotRashi',
    this.title = 'RommTitle',
    this.fallback = const ['RommVilna', 'FrankRuhl'],
    this.squareSizeAdjust = 0.862,
    this.squareBaseline = 0.8017,
    this.rashiBaseline = 0.8175,
    this.titleBaseline = 0.758333,
    this.rashiSizeAdjust = 1.0,
    this.titleSizeAdjust = 1.0,
  });

  /// Family of the square font; needs weights 400 and 700.
  final String square;
  final String rashi;
  final String title;

  /// Fallback families for characters missing in the main fonts.
  final List<String> fallback;

  final double squareSizeAdjust;

  /// CSS `size-adjust` of the Rashi and title fonts (1.0 in the format's pages; for a
  /// host font whose letters run larger or smaller than the reference font's).
  final double rashiSizeAdjust, titleSizeAdjust;

  /// Baselines from the top of a `line-height: 1` box, in em of the CSS font size
  /// (including the font's size adjustment).
  final double squareBaseline, rashiBaseline, titleBaseline;

  String family(DafFontRole r) => switch (r) {
    DafFontRole.square => square,
    DafFontRole.rashi => rashi,
    DafFontRole.title => title,
  };

  double baseline(DafFontRole r) => switch (r) {
    DafFontRole.square => squareBaseline,
    DafFontRole.rashi => rashiBaseline,
    DafFontRole.title => titleBaseline,
  };

  double sizeAdjust(DafFontRole r) => switch (r) {
    DafFontRole.square => squareSizeAdjust,
    DafFontRole.rashi => rashiSizeAdjust,
    DafFontRole.title => titleSizeAdjust,
  };

  DafFonts copyWith({
    String? square,
    String? rashi,
    String? title,
    List<String>? fallback,
    double? squareSizeAdjust,
    double? squareBaseline,
    double? rashiBaseline,
    double? titleBaseline,
    double? rashiSizeAdjust,
    double? titleSizeAdjust,
  }) => DafFonts(
    square: square ?? this.square,
    rashi: rashi ?? this.rashi,
    title: title ?? this.title,
    fallback: fallback ?? this.fallback,
    squareSizeAdjust: squareSizeAdjust ?? this.squareSizeAdjust,
    squareBaseline: squareBaseline ?? this.squareBaseline,
    rashiBaseline: rashiBaseline ?? this.rashiBaseline,
    titleBaseline: titleBaseline ?? this.titleBaseline,
    rashiSizeAdjust: rashiSizeAdjust ?? this.rashiSizeAdjust,
    titleSizeAdjust: titleSizeAdjust ?? this.titleSizeAdjust,
  );

  /// These fonts with baselines derived from the given metrics, each with its role's
  /// size adjustment; a role without metrics keeps its baseline.
  ///
  /// ```dart
  /// final fonts = const DafFonts().withMetrics(
  ///   square: DafFontMetrics.fromFontData(otVilnaRegularBytes),
  ///   rashi: DafFontMetrics.fromFontData(rashiBytes),
  ///   title: DafFontMetrics.fromFontData(titleBytes),
  /// );
  /// ```
  DafFonts withMetrics({DafFontMetrics? square, DafFontMetrics? rashi, DafFontMetrics? title}) => copyWith(
    squareBaseline: square?.baseline(sizeAdjust: squareSizeAdjust),
    rashiBaseline: rashi?.baseline(sizeAdjust: rashiSizeAdjust),
    titleBaseline: title?.baseline(sizeAdjust: titleSizeAdjust),
  );

  /// These fonts with baselines measured from the families registered with the engine
  /// ([DafFontMetrics.probe]). Call after the fonts are loaded.
  DafFonts withProbedMetrics() => withMetrics(
    square: DafFontMetrics.probe(square),
    rashi: DafFontMetrics.probe(rashi),
    title: DafFontMetrics.probe(title),
  );

  @override
  bool operator ==(Object other) =>
      other is DafFonts &&
      other.square == square &&
      other.rashi == rashi &&
      other.title == title &&
      listEquals(other.fallback, fallback) &&
      other.squareSizeAdjust == squareSizeAdjust &&
      other.squareBaseline == squareBaseline &&
      other.rashiBaseline == rashiBaseline &&
      other.titleBaseline == titleBaseline &&
      other.rashiSizeAdjust == rashiSizeAdjust &&
      other.titleSizeAdjust == titleSizeAdjust;

  @override
  int get hashCode => Object.hash(
    square,
    rashi,
    title,
    Object.hashAll(fallback),
    squareSizeAdjust,
    squareBaseline,
    rashiBaseline,
    titleBaseline,
    rashiSizeAdjust,
    titleSizeAdjust,
  );
}

/// How a page looks: fonts and colors. Use a dark [paper] and light [ink] for dark mode;
/// the page is vector text, so nothing is inverted.
@immutable
class DafStyle {
  const DafStyle({
    this.fonts = const DafFonts(),
    this.paper = const Color(0xFFF8F3E7),
    this.ink = const Color(0xFF111111),
    this.showPageBorder = true,
  });

  /// A dark preset.
  static const dark = DafStyle(paper: Color(0xFF1E1D1A), ink: Color(0xFFE6E1D3));

  final DafFonts fonts;
  final Color paper;
  final Color ink;

  /// A subtle boundary around each displayed page; does not affect page geometry.
  final bool showPageBorder;

  DafStyle copyWith({DafFonts? fonts, Color? paper, Color? ink, bool? showPageBorder}) => DafStyle(
    fonts: fonts ?? this.fonts,
    paper: paper ?? this.paper,
    ink: ink ?? this.ink,
    showPageBorder: showPageBorder ?? this.showPageBorder,
  );

  @override
  bool operator ==(Object other) =>
      other is DafStyle &&
      other.fonts == fonts &&
      other.paper == paper &&
      other.ink == ink &&
      other.showPageBorder == showPageBorder;

  @override
  int get hashCode => Object.hash(fonts, paper, ink, showPageBorder);
}
