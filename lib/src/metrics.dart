import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// The vertical metrics of a font, in em, that place the text in a line
/// box one em high (the layout's baselines, see [DafFonts]).
///
/// Use [DafFontMetrics.fromFontData] with the font file the host registers (the
/// exact route), or [DafFontMetrics.probe] with a family already registered with
/// the engine, then [DafFonts.withMetrics].
@immutable
class DafFontMetrics {
  const DafFontMetrics({required this.ascent, required this.descent});

  /// Ascent above the baseline, in em (positive).
  final double ascent;

  /// Descent below the baseline, in em (positive).
  final double descent;

  /// The baseline from the top of a line box one em high, in em of the font size,
  /// for a font with `size-adjust` [sizeAdjust]: the line box rule
  /// `(1 - (A + D)) / 2 + A`, with the metrics scaled by the size adjustment.
  double baseline({double sizeAdjust = 1}) {
    final a = ascent * sizeAdjust, d = descent * sizeAdjust;
    return (1 - (a + d)) / 2 + a;
  }

  /// Reads the metrics from an OpenType/TrueType font file (or the first font of a
  /// collection) by the usual rules: the OS/2 typo metrics when the font sets
  /// USE_TYPO_METRICS (fsSelection bit 7), otherwise hhea, and the OS/2 win metrics if
  /// hhea has none. Throws [FormatException] for data that is not a font.
  factory DafFontMetrics.fromFontData(Uint8List bytes) {
    try {
      return _parse(bytes);
    } on RangeError {
      // a table offset or count pointing past the end of the data
      throw const FormatException('truncated or malformed font file');
    }
  }

  static DafFontMetrics _parse(Uint8List bytes) {
    final b = ByteData.sublistView(bytes);
    if (b.lengthInBytes < 12) throw const FormatException('not a font file');
    var base = 0;
    if (b.getUint32(0) == 0x74746366) {
      // 'ttcf': the first font of the collection
      base = b.getUint32(12);
    }
    final tag = b.getUint32(base);
    if (tag != 0x00010000 && tag != 0x4F54544F && tag != 0x74727565) {
      throw const FormatException('not an OpenType or TrueType font');
    }
    final n = b.getUint16(base + 4);
    final tables = <String, (int, int)>{};
    for (var i = 0; i < n; i++) {
      final r = base + 12 + 16 * i;
      final name = String.fromCharCodes(bytes.sublist(r, r + 4));
      tables[name] = (b.getUint32(r + 8), b.getUint32(r + 12));
    }
    final head = tables['head'], hhea = tables['hhea'];
    if (head == null || hhea == null) throw const FormatException('font has no head or hhea table');
    final upm = b.getUint16(head.$1 + 18).toDouble();
    if (upm <= 0) throw const FormatException('font has no unitsPerEm');
    var asc = b.getInt16(hhea.$1 + 4).toDouble(), desc = -b.getInt16(hhea.$1 + 6).toDouble();
    final os2 = tables['OS/2'];
    if (os2 != null && os2.$2 >= 78) {
      final o = os2.$1;
      final useTypo = (b.getUint16(o + 62) & (1 << 7)) != 0;
      if (useTypo) {
        asc = b.getInt16(o + 68).toDouble();
        desc = -b.getInt16(o + 70).toDouble();
      } else if (asc == 0 && desc == 0) {
        asc = b.getUint16(o + 74).toDouble();
        desc = b.getUint16(o + 76).toDouble();
      }
    }
    return DafFontMetrics(ascent: asc / upm, descent: desc / upm);
  }

  /// Measures [family] as registered with the engine: the line metrics of a probe
  /// paragraph (a Hebrew letter at 1000 px, natural line height). This is what the
  /// engine's font backend reports, which can differ from the font tables for a font whose
  /// metric tables disagree (OT Vilna Regular: hhea and typo descents differ);
  /// prefer [DafFontMetrics.fromFontData] when you have the font file.
  static DafFontMetrics probe(String family, {FontWeight weight = FontWeight.w400}) {
    const size = 1000.0;
    final b = ui.ParagraphBuilder(ui.ParagraphStyle(textDirection: TextDirection.rtl))
      ..pushStyle(TextStyle(fontFamily: family, fontSize: size, fontWeight: weight).getTextStyle())
      ..addText('א');
    final p = b.build()..layout(const ui.ParagraphConstraints(width: 100000));
    final lm = p.computeLineMetrics();
    p.dispose();
    if (lm.isEmpty) throw StateError('no line metrics for $family');
    return DafFontMetrics(ascent: lm.first.ascent / size, descent: lm.first.descent / size);
  }

  @override
  bool operator ==(Object other) => other is DafFontMetrics && other.ascent == ascent && other.descent == descent;

  @override
  int get hashCode => Object.hash(ascent, descent);

  @override
  String toString() => 'DafFontMetrics(ascent: $ascent, descent: $descent)';
}
