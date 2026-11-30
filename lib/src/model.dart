import 'dart:convert';
import 'dart:typed_data';

/// The page JSON version this package reads (`v` in the page, `version` in `meta`).
const int kDafFormatVersion = 1;

/// Thrown when page data or a database does not follow format v1.
class DafFormatException implements Exception {
  DafFormatException(this.message);
  final String message;
  @override
  String toString() => 'DafFormatException: $message';
}

/// Thrown when the data declares a format version this package does not know.
class DafVersionException extends DafFormatException {
  DafVersionException(this.found) : super('unsupported format version: $found (supported: $kDafFormatVersion)');
  final Object? found;
  @override
  String toString() => 'DafVersionException: $message';
}

/// Where a run's words come from: index into [DafPage.sources] and the first word index.
class DafRunSource {
  const DafRunSource(this.sourceIndex, this.firstWord);
  final int sourceIndex;
  final int firstWord;
}

/// One inline run: text plus the stack of inline tags around it, outer to inner.
///
/// Known flags: `b`, `lead`, `small`, `mk`, `cap`. Unknown flags are kept and ignored
/// by the renderer.
class DafRun {
  const DafRun(this.text, this.flags, [this.source]);
  final String text;
  final List<String> flags;
  final DafRunSource? source;
}

/// One positioned element of the page (a line, heading or header).
///
/// Horizontal values are % of page width, vertical values % of page height,
/// [fontSize] is % of page width.
class DafElement {
  DafElement({
    required this.classes,
    this.right,
    this.left,
    this.top,
    this.width,
    this.height,
    this.fontSize,
    this.borderWidth,
    this.textAlign,
    this.justifyContent,
    this.dataW,
    this.dataF,
    this.ink,
    this.short,
    this.commentaryKind,
    this.marginBlock,
    required this.runs,
  }) : classSet = classes.toSet();

  /// All class tokens, in order.
  final List<String> classes;

  /// [classes] as a set, for lookups.
  final Set<String> classSet;
  final double? right, left, top, width, height, fontSize, borderWidth;
  final String? textAlign, justifyContent;

  /// `dw`: target width of the line, % of page width.
  final double? dataW;

  /// `df`: the expected squeeze of the line.
  final double? dataF;

  /// `ink`: ink width hint.
  final double? ink;

  /// `short`: short-line marker.
  final String? short;

  /// `dk`: margin lines, the commentary kind (`rc`, `to`, ...). Not drawn.
  final String? commentaryKind;

  /// `db`: margin lines, the number of the margin block on the page. Not drawn.
  final int? marginBlock;
  final List<DafRun> runs;

  bool get isLine => classSet.contains('line');
  bool get isHead => classSet.contains('head');
  bool get isHeader => classSet.contains('header');
  bool has(String cls) => classSet.contains(cls);

  /// `g` / `r` / `t` / `mg`, or null.
  String? get kind {
    for (final k in const ['g', 'r', 't', 'mg']) {
      if (classSet.contains(k)) return k;
    }
    return null;
  }

  /// The element's text: all runs concatenated. Character offsets in the hit-test API
  /// are UTF-16 offsets into this string.
  String get text => runs.map((r) => r.text).join();
}

/// One page in format v1.
class DafPage {
  DafPage({
    required this.tract,
    required this.page,
    required this.width,
    required this.height,
    required this.boldEm,
    required this.leadEm,
    required this.elements,
    this.sources = const [],
  });

  final String tract;

  /// Page name, e.g. `ב-א`.
  final String page;

  /// Page proportions; only the ratio matters.
  final double width, height;
  final double boldEm, leadEm;
  final List<DafElement> elements;

  /// Optional `srcs`: the Otzaria refs ([DafRunSource.sourceIndex] points here).
  final List<String> sources;

  /// height / width.
  double get aspect => height / width;

  /// Parses a page JSON object. Strict on `v`; unknown keys are ignored.
  factory DafPage.fromJson(Map<String, dynamic> j) {
    final v = j['v'];
    if (v is! int || v != kDafFormatVersion) throw DafVersionException(v);
    final els = j['els'];
    if (els is! List) throw DafFormatException('page: "els" must be an array');
    final srcs = j['srcs'];
    final w = _num(j, 'w', 'page'), h = _num(j, 'h', 'page');
    if (!(w > 0) || !(h > 0) || !w.isFinite || !h.isFinite) {
      throw DafFormatException('page: "w" and "h" must be positive');
    }
    return DafPage(
      tract: _str(j, 'tract', 'page'),
      page: _str(j, 'page', 'page'),
      width: w,
      height: h,
      boldEm: _num(j, 'boldEm', 'page'),
      leadEm: _num(j, 'leadEm', 'page'),
      elements: [for (var i = 0; i < els.length; i++) _element(els[i], i)],
      sources: srcs is List
          ? [for (final s in srcs) (s is Map && s['ref'] is String) ? s['ref'] as String : '']
          : const [],
    );
  }

  /// Parses UTF-8 page JSON bytes. A pure function: safe to run in any isolate.
  static DafPage fromJsonBytes(Uint8List bytes) {
    final Object? j;
    try {
      j = jsonDecode(utf8.decode(bytes));
    } on FormatException catch (e) {
      throw DafFormatException('page JSON: ${e.message}');
    }
    if (j is! Map<String, dynamic>) throw DafFormatException('page JSON must be an object');
    return DafPage.fromJson(j);
  }

  static DafElement _element(Object? e, int i) {
    if (e is! Map<String, dynamic>) throw DafFormatException('els[$i] must be an object');
    final where = 'els[$i]';
    final c = e['c'];
    if (c is! List || c.any((x) => x is! String)) throw DafFormatException('$where: "c" must be an array of strings');
    final runs = e['runs'] ?? const [];
    if (runs is! List) throw DafFormatException('$where: "runs" must be an array');
    return DafElement(
      classes: c.cast<String>(),
      right: _optNum(e, 'r', where),
      left: _optNum(e, 'l', where),
      top: _optNum(e, 't', where),
      width: _optNum(e, 'w', where),
      height: _optNum(e, 'h', where),
      fontSize: _optNum(e, 'fs', where),
      borderWidth: _optNum(e, 'bw', where),
      textAlign: _optStr(e, 'ta', where),
      justifyContent: _optStr(e, 'jc', where),
      dataW: _optNum(e, 'dw', where),
      dataF: _optNum(e, 'df', where),
      ink: _optNum(e, 'ink', where),
      short: _optStr(e, 'short', where),
      commentaryKind: _optStr(e, 'dk', where),
      marginBlock: _optInt(e, 'db', where),
      runs: [for (var k = 0; k < runs.length; k++) _run(runs[k], '$where.runs[$k]')],
    );
  }

  static DafRun _run(Object? r, String where) {
    if (r is! List || r.length < 2 || r[0] is! String || r[1] is! List) {
      throw DafFormatException('$where: a run is [text, flags] or [text, flags, src]');
    }
    final flags = r[1] as List;
    if (flags.any((x) => x is! String)) throw DafFormatException('$where: flags must be strings');
    DafRunSource? src;
    if (r.length > 2 && r[2] is List) {
      final s = r[2] as List;
      if (s.length >= 2 && s[0] is int && s[1] is int) src = DafRunSource(s[0] as int, s[1] as int);
    }
    return DafRun(r[0] as String, List.unmodifiable(flags.cast<String>()), src);
  }

  static String _str(Map<String, dynamic> j, String k, String where) {
    final v = j[k];
    if (v is! String) throw DafFormatException('$where: "$k" must be a string');
    return v;
  }

  static double _num(Map<String, dynamic> j, String k, String where) {
    final v = j[k];
    if (v is! num) throw DafFormatException('$where: "$k" must be a number');
    return v.toDouble();
  }

  static double? _optNum(Map<String, dynamic> j, String k, String where) {
    final v = j[k];
    if (v == null) return null;
    if (v is! num) throw DafFormatException('$where: "$k" must be a number');
    return v.toDouble();
  }

  static int? _optInt(Map<String, dynamic> j, String k, String where) {
    final v = j[k];
    if (v == null) return null;
    if (v is! int) throw DafFormatException('$where: "$k" must be an integer');
    return v;
  }

  static String? _optStr(Map<String, dynamic> j, String k, String where) {
    final v = j[k];
    if (v == null) return null;
    if (v is! String) throw DafFormatException('$where: "$k" must be a string');
    return v;
  }
}
