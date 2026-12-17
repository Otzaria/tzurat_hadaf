import 'dart:ui' show Color, FontFeature;

import 'package:flutter/foundation.dart';

import 'metrics.dart';
import 'model.dart';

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
    this.squareFeatures = const [],
    this.rashiFeatures = const [],
    this.titleFeatures = const [],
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

  /// OpenType features the role's text is measured and drawn with.
  final List<FontFeature> squareFeatures, rashiFeatures, titleFeatures;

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

  List<FontFeature> features(DafFontRole r) => switch (r) {
    DafFontRole.square => squareFeatures,
    DafFontRole.rashi => rashiFeatures,
    DafFontRole.title => titleFeatures,
  };

  /// These fonts with [face] in [role]: its family, baseline, size adjustment and features.
  DafFonts withFace(DafFontRole role, DafFace face) => switch (role) {
    DafFontRole.square => copyWith(
      square: face.family,
      squareBaseline: face.baseline,
      squareSizeAdjust: face.sizeAdjust,
      squareFeatures: face.features,
    ),
    DafFontRole.rashi => copyWith(
      rashi: face.family,
      rashiBaseline: face.baseline,
      rashiSizeAdjust: face.sizeAdjust,
      rashiFeatures: face.features,
    ),
    DafFontRole.title => copyWith(
      title: face.family,
      titleBaseline: face.baseline,
      titleSizeAdjust: face.sizeAdjust,
      titleFeatures: face.features,
    ),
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
    List<FontFeature>? squareFeatures,
    List<FontFeature>? rashiFeatures,
    List<FontFeature>? titleFeatures,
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
    squareFeatures: squareFeatures ?? this.squareFeatures,
    rashiFeatures: rashiFeatures ?? this.rashiFeatures,
    titleFeatures: titleFeatures ?? this.titleFeatures,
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
      other.titleSizeAdjust == titleSizeAdjust &&
      listEquals(other.squareFeatures, squareFeatures) &&
      listEquals(other.rashiFeatures, rashiFeatures) &&
      listEquals(other.titleFeatures, titleFeatures);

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
    Object.hashAll(squareFeatures),
    Object.hashAll(rashiFeatures),
    Object.hashAll(titleFeatures),
  );
}

/// A font the host has registered, under the name pages use for it in `fonts` ([DafPage.fonts]).
///
/// [baseline] is in em of the CSS font size, from the top of a `line-height: 1` box, with [sizeAdjust]
/// included; [DafFace.fromMetrics] derives it from the font file.
@immutable
class DafFace {
  const DafFace(this.family, {required this.baseline, this.sizeAdjust = 1.0, this.features = const []});

  /// The face of the registered [family] with the baseline of [metrics].
  factory DafFace.fromMetrics(
    String family,
    DafFontMetrics metrics, {
    double sizeAdjust = 1.0,
    List<FontFeature> features = const [],
  }) => DafFace(
    family,
    baseline: metrics.baseline(sizeAdjust: sizeAdjust),
    sizeAdjust: sizeAdjust,
    features: features,
  );

  /// The registered family; for the square role it needs weights 400 and 700.
  final String family;
  final double baseline;

  /// CSS `size-adjust` of the font.
  final double sizeAdjust;

  /// OpenType features the font is used with.
  final List<FontFeature> features;

  /// This font as a page's [face] uses it: the page's size replaces [sizeAdjust], with the baseline moved to
  /// it, and the page's features replace the same tags of [features].
  DafFace _forPage(DafPageFace face) {
    final size = face.size ?? sizeAdjust;
    return DafFace(
      family,
      // the baseline is (1 + (ascent - descent) * size) / 2, so its distance from 0.5 scales with the size
      baseline: size == sizeAdjust ? baseline : 0.5 + (baseline - 0.5) * size / sizeAdjust,
      sizeAdjust: size,
      features: face.features.isEmpty
          ? features
          : List.unmodifiable([
              for (final f in features)
                if (!face.features.containsKey(f.feature)) f,
              for (final MapEntry(:key, :value) in face.features.entries) FontFeature(key, value),
            ]),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DafFace &&
      other.family == family &&
      other.baseline == baseline &&
      other.sizeAdjust == sizeAdjust &&
      listEquals(other.features, features);

  @override
  int get hashCode => Object.hash(family, baseline, sizeAdjust, Object.hashAll(features));
}

/// How a page looks: fonts and colors. Use a dark [paper] and light [ink] for dark mode;
/// the page is vector text, so nothing is inverted.
@immutable
class DafStyle {
  const DafStyle({
    this.fonts = const DafFonts(),
    this.faces = const {},
    this.paper = const Color(0xFFF8F3E7),
    this.ink = const Color(0xFF111111),
    this.showPageBorder = true,
  });

  /// A dark preset.
  static const dark = DafStyle(paper: Color(0xFF1E1D1A), ink: Color(0xFFE6E1D3));

  final DafFonts fonts;

  /// The fonts the host has, by the name a page's `fonts` ([DafPage.fonts]) or `faces` ([DafPageFace.font])
  /// uses. A page that names one of them for a role is drawn with it; a role the page does not name, or names
  /// with a font missing here, uses [fonts].
  final Map<String, DafFace> faces;

  final Color paper;
  final Color ink;

  /// A subtle boundary around each displayed page; does not affect page geometry.
  final bool showPageBorder;

  /// The fonts [page] is drawn with: [fonts], with each role the page names in `fonts` replaced by
  /// that face of [faces] when the host has it. A name is looked up first in the page's own
  /// [DafPage.faces], whose font, size and features then apply. A page without `fonts` gets [fonts] itself.
  ///
  /// With [element], the element's own `fonts` ([DafElement.fonts]) then replace the page's, role by role,
  /// under the same rule; an element without `fonts` gets the page's fonts.
  DafFonts fontsFor(DafPage page, [DafElement? element]) {
    var result = fonts;
    for (final role in DafFontRole.values) {
      final face = _face(page, page.fonts[role.name]);
      if (face != null) result = result.withFace(role, face);
    }
    if (element == null) return result;
    for (final role in DafFontRole.values) {
      final face = _face(page, element.fonts[role.name]);
      if (face != null) result = result.withFace(role, face);
    }
    return result;
  }

  /// The host's face for [name] in [page], or null when the host lacks the font.
  DafFace? _face(DafPage page, String? name) {
    final own = page.faces[name];
    return own == null ? faces[name] : faces[own.font]?._forPage(own);
  }

  /// The font names [page] and its elements ask for, directly or through the page's `faces`
  /// ([DafPageFace.font]), that [faces] does not have. Those roles are drawn with the page's or the host's
  /// fonts, so the lines may not keep their measured widths; a host can decline such a page instead.
  Set<String> missingFaces(DafPage page) => {
    for (final names in [page.fonts.values, for (final element in page.elements) element.fonts.values])
      for (final name in names)
        if (page.faces[name]?.font ?? name case final font when !faces.containsKey(font)) font,
  };

  DafStyle copyWith({DafFonts? fonts, Map<String, DafFace>? faces, Color? paper, Color? ink, bool? showPageBorder}) =>
      DafStyle(
        fonts: fonts ?? this.fonts,
        faces: faces ?? this.faces,
        paper: paper ?? this.paper,
        ink: ink ?? this.ink,
        showPageBorder: showPageBorder ?? this.showPageBorder,
      );

  @override
  bool operator ==(Object other) =>
      other is DafStyle &&
      other.fonts == fonts &&
      mapEquals(other.faces, faces) &&
      other.paper == paper &&
      other.ink == ink &&
      other.showPageBorder == showPageBorder;

  @override
  int get hashCode => Object.hash(
    fonts,
    Object.hashAllUnordered(faces.entries.map((e) => Object.hash(e.key, e.value))),
    paper,
    ink,
    showPageBorder,
  );
}

/// Whether pages drawn in [a] and [b] are laid out alike: the two differ at most in their colors and
/// [DafStyle.showPageBorder].
bool dafSameLayout(DafStyle a, DafStyle b) => a.fonts == b.fonts && mapEquals(a.faces, b.faces);
