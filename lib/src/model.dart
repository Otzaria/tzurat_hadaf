import 'dart:convert';
import 'dart:typed_data';

/// The page JSON version this package reads (`v` in the page, `version` in `meta`).
const int kDafFormatVersion = 1;

/// Version 2 adds source-backed monochrome diagrams. Version 1 remains readable.
const int kDafDiagramFormatVersion = 2;

/// The distance between the rows of a heading ([DafElement.rows]) without its own [DafElement.pitch], in
/// units of the letter size.
const double kDafTitlePitch = 1.15;

/// Thrown when page data or a database does not follow the page format.
class DafFormatException implements Exception {
  DafFormatException(this.message);
  final String message;
  @override
  String toString() => 'DafFormatException: $message';
}

/// Thrown when the data declares a format version this package does not know.
class DafVersionException extends DafFormatException {
  DafVersionException(this.found)
    : super('unsupported format version: $found (supported: $kDafFormatVersion–$kDafDiagramFormatVersion)');
  final Object? found;
  @override
  String toString() => 'DafVersionException: $message';
}

/// Where a run's words come from: index into [DafPage.sourceDetails] and the first word index.
class DafRunSource {
  const DafRunSource(this.sourceIndex, this.firstWord, {this.sourceWords, this.textWords});
  final int sourceIndex;
  final int firstWord;

  /// The number of source words the run stands for, when the data gives it. 0 (only with [textWords]): the
  /// printed words are an addition before [firstWord].
  final int? sourceWords;

  /// The number of printed words that stand for the [sourceWords] source words, when the print [differs].
  /// Ignored without [sourceWords].
  final int? textWords;

  /// Whether the print differs from the source here: there is then no word-to-word match inside the run.
  bool get differs => sourceWords != null && textWords != null;

  /// The anchor [DafPage.fromJson] reads: `[srcIndex, firstWord]`, with the counts that are set.
  List<int> toJson() => [sourceIndex, firstWord, ?sourceWords, if (sourceWords != null) ?textWords];

  @override
  bool operator ==(Object other) =>
      other is DafRunSource &&
      other.sourceIndex == sourceIndex &&
      other.firstWord == firstWord &&
      other.sourceWords == sourceWords &&
      other.textWords == textWords;

  @override
  int get hashCode => Object.hash(sourceIndex, firstWord, sourceWords, textWords);
}

/// One entry of [DafPage.faces]: a font with its own scale and OpenType features.
class DafPageFace {
  const DafPageFace({required this.font, this.size, this.features = const {}});

  /// The font's name, as [DafPage.fonts] names a font.
  final String font;

  /// The font's full scale (0.5–2). It replaces the host's scale for the font; null keeps the host's.
  final double? size;

  /// OpenType feature values by four-character tag.
  final Map<String, int> features;

  /// The `faces` entry [DafPage.fromJson] reads.
  Map<String, dynamic> toJson() => {'font': font, 'size': ?size, if (features.isNotEmpty) 'features': features};

  @override
  bool operator ==(Object other) =>
      other is DafPageFace &&
      other.font == font &&
      other.size == size &&
      other.features.length == features.length &&
      features.entries.every((f) => other.features[f.key] == f.value);

  @override
  int get hashCode =>
      Object.hash(font, size, Object.hashAllUnordered([for (final f in features.entries) Object.hash(f.key, f.value)]));
}

/// Public text address. [lineIndex] is zero-based in the source book.
class DafTextSource {
  const DafTextSource({required this.ref, this.title, this.lineIndex});
  final String ref;
  final String? title;
  final int? lineIndex;

  /// The `srcs` entry [DafPage.fromJson] reads.
  Map<String, dynamic> toJson() => {'ref': ref, 'title': ?title, 'lineIndex': ?lineIndex};
}

/// One inline run: text plus the stack of inline tags around it, outer to inner.
///
/// Known flags: `b`, `lead`, `small`, `mk`, `cap`, `rashi`, `square` (the square font at regular weight and
/// unchanged size), `title` (the title font, likewise) and `hang` (with `mk`, in a header or an enlarged word:
/// the mark takes no width). Unknown flags are kept and ignored by the renderer.
class DafRun {
  const DafRun(this.text, this.flags, [this.source]) : unsourced = false, target = null;

  /// A run with any of the optional fields. A run without a [source] that has a [target] is [unsourced].
  const DafRun.anchored(this.text, this.flags, {this.source, bool unsourced = false, this.target})
    : unsourced = source == null && (unsourced || target != null);

  final String text;
  final List<String> flags;
  final DafRunSource? source;

  /// Whether the data states that the run has no source (a null anchor), rather than leaving it out.
  final bool unsourced;

  /// What the run refers to, such as the note of a reference mark: an index into [DafPage.sourceDetails]. Not
  /// checked against its length.
  final int? target;

  /// A copy with the given fields replaced (a field cannot be cleared to null this way, except that
  /// [unsourced] true without a [source] drops the source).
  DafRun copyWith({String? text, List<String>? flags, DafRunSource? source, bool? unsourced, int? target}) =>
      DafRun.anchored(
        text ?? this.text,
        flags ?? this.flags,
        source: source ?? (unsourced == true ? null : this.source),
        unsourced: unsourced ?? this.unsourced,
        target: target ?? this.target,
      );

  /// The run as [DafPage.fromJson] reads it: `[text, flags]`, `[text, flags, anchor]` or
  /// `[text, flags, anchor, target]`, where the anchor is [DafRunSource.toJson] or null ([unsourced]).
  List<Object?> toJson() => [text, flags, if (source != null || unsourced) source?.toJson(), ?target];
}

/// A bounded row-major 1-bit ink mask, most-significant bit first, each row byte-aligned.
/// Zero bits are transparent; the reader supplies the ink colour.
class DafDiagram {
  DafDiagram._(this.width, this.height, this.bits, this.source, this.spans);
  final int width, height, spans;
  final Uint8List bits;

  /// Public scan reference identifying the original figure.
  final String source;

  /// The `diagram` object [DafPage.fromJson] reads.
  Map<String, dynamic> toJson() => {'w': width, 'h': height, 'bits': base64Encode(bits), 'source': source};

  static final _blankText = RegExp(
    r'^[\u0009-\u000D\u0020\u0085\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF]*$',
    unicode: true,
  );

  static final _unpairedSurrogate = RegExp(r'[\uD800-\uDFFF]', unicode: true);

  static DafDiagram parse(Object? value, String where) {
    if (value is! Map<String, dynamic>) throw DafFormatException('$where: invalid diagram');
    final w = value['w'], h = value['h'], encoded = value['bits'], source = value['source'];
    if (w is! int || h is! int || w < 1 || h < 1 || w > 1024 || h > 1024 || w * h > 262144) {
      throw DafFormatException('$where: invalid diagram dimensions');
    }
    final length = ((w + 7) ~/ 8) * h;
    if (encoded is! String ||
        encoded.length != ((length + 2) ~/ 3) * 4 ||
        source is! String ||
        _blankText.hasMatch(source) ||
        _unpairedSurrogate.hasMatch(source) ||
        source.length > 2048) {
      throw DafFormatException('$where: invalid diagram data or source');
    }
    late Uint8List bits;
    try {
      bits = base64Decode(encoded);
    } on FormatException {
      throw DafFormatException('$where: invalid diagram base64');
    }
    if (bits.length != length || base64Encode(bits) != encoded) {
      throw DafFormatException('$where: invalid diagram byte length');
    }
    final padding = (8 - w % 8) % 8;
    if (padding != 0) {
      for (var y = 0; y < h; y++) {
        if (bits[(y + 1) * ((w + 7) ~/ 8) - 1] & ((1 << padding) - 1) != 0) {
          throw DafFormatException('$where: nonzero diagram row padding');
        }
      }
    }
    var spans = 0;
    for (var y = 0; y < h; y++) {
      var previous = false;
      for (var x = 0; x < w; x++) {
        final ink = (bits[y * ((w + 7) ~/ 8) + x ~/ 8] & (128 >> (x % 8))) != 0;
        if (ink && !previous) spans++;
        previous = ink;
      }
    }
    if (spans > 8192) throw DafFormatException('$where: diagram span budget exceeded');
    return DafDiagram._(w, h, bits.asUnmodifiableView(), source, spans);
  }
}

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
    this.track,
    this.ink,
    this.short,
    this.commentaryKind,
    this.marginBlock,
    this.streamId,
    this.streamOrder,
    this.fonts = const {},
    this.natural = false,
    this.gaps = const [],
    this.rows = const [],
    this.pitch,
    this.diagram,
    required this.runs,
  }) : classSet = classes.toSet();

  final List<String> classes;

  /// [classes] as a set, for lookups.
  final Set<String> classSet;
  final double? right, left, top, width, height, fontSize, borderWidth;
  final String? textAlign, justifyContent;

  /// `data-w`: target width of the line, % of page width.
  final double? dataW;

  final double? dataF;

  /// Optional justified-line tracking budget in em; null inherits the page's budget.
  /// Clamped to 0–`kDafMaxElementTrack`; zero disables tracking for this element.
  final double? track;

  /// `data-ink`.
  final double? ink;

  /// `data-short`.
  final String? short;

  /// `dk` (`data-k`): margin lines, the commentary kind (`rc`, `to`, ...). Not drawn.
  final String? commentaryKind;

  /// `db` (`data-b`): margin lines, the number of the margin block on the page. Not drawn.
  final int? marginBlock;
  final String? streamId;
  final int? streamOrder;

  /// Optional `fonts`: like [DafPage.fonts], for this element's runs only. A role it names replaces the
  /// page's font for that role; a role it leaves out, or names with a font the host lacks, keeps the page's.
  final Map<String, String> fonts;

  /// Optional `natural`: the letters keep their natural width (no squeeze, stretch, tracking or smaller font).
  final bool natural;

  /// Optional `gaps`: the only spaces that widen in a [natural] justified line or heading, as offsets into
  /// [text]. A host that replaces [runs] with text of other lengths must replace these and [rows] too.
  final List<int> gaps;

  /// Optional `rows`: the spaces where a heading breaks into another row, as offsets into [text].
  final List<int> rows;

  /// Optional `pitch`: the distance between the [rows], in units of the letter size; null is [kDafTitlePitch].
  final double? pitch;

  /// Logical text stream; older files use the element's commentary kind.
  String? get selectionStream {
    if (diagram != null || isRule || has('catch')) return null;
    if (streamId != null) return streamId;
    if (isHeader) return 'g';
    if (!isLine) return null;
    return kind == 'mg' ? 'mg:${commentaryKind ?? marginBlock ?? "unknown"}' : kind;
  }

  final DafDiagram? diagram;
  final List<DafRun> runs;

  bool get isLine => classSet.contains('line');
  bool get isHead => classSet.contains('head');
  bool get isHeader => classSet.contains('header');

  /// A separator line: the element's box filled with ink. It has no runs.
  bool get isRule => classSet.contains('rule');
  bool has(String cls) => classSet.contains(cls);

  /// `g` / `r` / `t` / `mg`, or null.
  String? get kind {
    for (final k in const ['g', 'r', 't', 'mg']) {
      if (classSet.contains(k)) return k;
    }
    return null;
  }

  /// The element's text: all runs concatenated. Character offsets in the hit-test API
  /// are UTF-16 offsets into this string. Computed once: replace runs with [copyWith], not in place.
  late final String text = runs.map((r) => r.text).join();

  /// A copy with the given fields replaced, for hosts that transform the text (e.g. replace [runs]) and
  /// keep everything else, including fields added later. A field cannot be cleared to null this way.
  DafElement copyWith({
    List<String>? classes,
    double? right,
    double? left,
    double? top,
    double? width,
    double? height,
    double? fontSize,
    double? borderWidth,
    String? textAlign,
    String? justifyContent,
    double? dataW,
    double? dataF,
    double? track,
    double? ink,
    String? short,
    String? commentaryKind,
    int? marginBlock,
    String? streamId,
    int? streamOrder,
    Map<String, String>? fonts,
    bool? natural,
    List<int>? gaps,
    List<int>? rows,
    double? pitch,
    DafDiagram? diagram,
    List<DafRun>? runs,
  }) => DafElement(
    classes: classes ?? this.classes,
    right: right ?? this.right,
    left: left ?? this.left,
    top: top ?? this.top,
    width: width ?? this.width,
    height: height ?? this.height,
    fontSize: fontSize ?? this.fontSize,
    borderWidth: borderWidth ?? this.borderWidth,
    textAlign: textAlign ?? this.textAlign,
    justifyContent: justifyContent ?? this.justifyContent,
    dataW: dataW ?? this.dataW,
    dataF: dataF ?? this.dataF,
    track: track ?? this.track,
    ink: ink ?? this.ink,
    short: short ?? this.short,
    commentaryKind: commentaryKind ?? this.commentaryKind,
    marginBlock: marginBlock ?? this.marginBlock,
    streamId: streamId ?? this.streamId,
    streamOrder: streamOrder ?? this.streamOrder,
    fonts: fonts ?? this.fonts,
    natural: natural ?? this.natural,
    gaps: gaps ?? this.gaps,
    rows: rows ?? this.rows,
    pitch: pitch ?? this.pitch,
    diagram: diagram ?? this.diagram,
    runs: runs ?? this.runs,
  );

  /// The element object [DafPage.fromJson] reads (keys of the fields that are set).
  Map<String, dynamic> toJson() => {
    'c': classes,
    'r': ?right,
    'l': ?left,
    't': ?top,
    'w': ?width,
    'h': ?height,
    'fs': ?fontSize,
    'bw': ?borderWidth,
    'ta': ?textAlign,
    'jc': ?justifyContent,
    'dw': ?dataW,
    'df': ?dataF,
    'track': ?track,
    'ink': ?ink,
    'short': ?short,
    'dk': ?commentaryKind,
    'db': ?marginBlock,
    'si': ?streamId,
    'so': ?streamOrder,
    if (fonts.isNotEmpty) 'fonts': fonts,
    if (natural) 'natural': true,
    if (gaps.isNotEmpty) 'gaps': gaps,
    if (rows.isNotEmpty) 'rows': rows,
    'pitch': ?pitch,
    'diagram': ?diagram?.toJson(),
    'runs': [for (final r in runs) r.toJson()],
  };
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
    this.stretch = 1,
    this.rashiEm = 1,
    this.track = 0,
    this.fonts = const {},
    this.faces = const {},
    List<String> sources = const [],
    List<DafTextSource> sourceDetails = const [],
  }) : sourceDetails = sourceDetails.isNotEmpty || sources.isEmpty
           ? sourceDetails
           : List.unmodifiable([for (final ref in sources) DafTextSource(ref: ref)]);

  /// The role names a page's `fonts` may name: `square`, `rashi` and `title` (see `DafFontRole`).
  static const fontRoles = {'square', 'rashi', 'title'};

  final String tract;

  final String page;

  /// Page dimensions; only their ratio matters.
  final double width, height;
  final double boldEm, leadEm;
  final List<DafElement> elements;

  /// Optional `stretch`: the most a justified line narrower than its target may stretch its letters
  /// before its word spaces widen (1: never, the default). Capped at `kDafMaxLetterStretch`.
  final double stretch;

  /// Optional `rashiEm`: the font-size multiplier of Rashi-script runs (`rashi`) inside a square-script (`g`)
  /// line, such as the Rema's gloss in a Shulchan Arukh line (1: the line's size, the default). Clamped to
  /// `kDafMinRashiEm`–1.
  final double rashiEm;

  /// Optional `track`: the most letter spacing, in em of a run's font size, a justified line narrower than its
  /// target may add between the letters of a word before its letters stretch and its word spaces widen
  /// (0: never, the default). Clamped to 0–`kDafMaxTrack`.
  final double track;

  /// Optional `fonts`: the font the page was laid out with for a role, by role name (`square`, `rashi`,
  /// `title`) to a name in [faces] or else a font name. A role it leaves out uses the host's font. The host
  /// draws a named font only when it has it (`DafStyle.faces`); a page whose font the host lacks is drawn with
  /// the host's font.
  final Map<String, String> fonts;

  /// Optional `faces`: fonts with their own scale and features, by the name that [fonts] and
  /// [DafElement.fonts] use for them.
  final Map<String, DafPageFace> faces;

  /// The refs of [sourceDetails]. A page built with `sources` alone gets a [sourceDetails] entry per ref.
  late final List<String> sources = List.unmodifiable([for (final s in sourceDetails) s.ref]);

  /// Optional `srcs`: the Otzaria sources ([DafRunSource.sourceIndex] points here).
  final List<DafTextSource> sourceDetails;

  /// height / width.
  double get aspect => height / width;

  /// A copy with the given fields replaced, for hosts that transform the text (e.g. replace [elements]) and
  /// keep everything else, including fields added later.
  DafPage copyWith({
    String? tract,
    String? page,
    double? width,
    double? height,
    double? boldEm,
    double? leadEm,
    List<DafElement>? elements,
    double? stretch,
    double? rashiEm,
    double? track,
    Map<String, String>? fonts,
    Map<String, DafPageFace>? faces,
    List<DafTextSource>? sourceDetails,
  }) => DafPage(
    tract: tract ?? this.tract,
    page: page ?? this.page,
    width: width ?? this.width,
    height: height ?? this.height,
    boldEm: boldEm ?? this.boldEm,
    leadEm: leadEm ?? this.leadEm,
    elements: elements ?? this.elements,
    stretch: stretch ?? this.stretch,
    rashiEm: rashiEm ?? this.rashiEm,
    track: track ?? this.track,
    fonts: fonts ?? this.fonts,
    faces: faces ?? this.faces,
    sourceDetails: sourceDetails ?? this.sourceDetails,
  );

  /// The page JSON [DafPage.fromJson] reads back: version 2 when an element has a diagram, else 1; the
  /// optional keys only when they differ from their defaults. `srcs` comes from [sourceDetails]. Elements are
  /// written in full: the `styles` a page was read with are not kept.
  Map<String, dynamic> toJson() => {
    'v': elements.any((e) => e.diagram != null) ? kDafDiagramFormatVersion : kDafFormatVersion,
    'tract': tract,
    'page': page,
    'w': width,
    'h': height,
    'boldEm': boldEm,
    'leadEm': leadEm,
    if (stretch != 1) 'stretch': stretch,
    if (rashiEm != 1) 'rashiEm': rashiEm,
    if (track != 0) 'track': track,
    if (fonts.isNotEmpty) 'fonts': fonts,
    if (faces.isNotEmpty) 'faces': {for (final f in faces.entries) f.key: f.value.toJson()},
    if (sourceDetails.isNotEmpty) 'srcs': [for (final s in sourceDetails) s.toJson()],
    'els': [for (final e in elements) e.toJson()],
  };

  /// Parses a page JSON object. Strict on `v`; unknown keys are ignored.
  factory DafPage.fromJson(Map<String, dynamic> j) {
    final v = j['v'];
    if (v is! int || (v != kDafFormatVersion && v != kDafDiagramFormatVersion)) throw DafVersionException(v);
    final els = j['els'];
    if (els is! List) throw DafFormatException('page: "els" must be an array');
    final srcs = j['srcs'];
    final stretch = _optNum(j, 'stretch', 'page') ?? 1;
    if (!stretch.isFinite) throw DafFormatException('page: "stretch" must be finite');
    final rashiEm = _optNum(j, 'rashiEm', 'page') ?? 1;
    if (!rashiEm.isFinite) throw DafFormatException('page: "rashiEm" must be finite');
    final track = _optNum(j, 'track', 'page') ?? 0;
    if (!track.isFinite) throw DafFormatException('page: "track" must be finite');
    final w = _num(j, 'w', 'page'), h = _num(j, 'h', 'page');
    if (!(w > 0) || !(h > 0) || !w.isFinite || !h.isFinite) {
      throw DafFormatException('page: "w" and "h" must be positive');
    }
    final styles = _styles(j['styles']);
    final elements = <DafElement>[];
    var diagramCount = 0, diagramPixels = 0, diagramSpans = 0;
    for (var i = 0; i < els.length; i++) {
      final element = _element(els[i], i, styles);
      elements.add(element);
      final diagram = element.diagram;
      if (diagram == null) continue;
      if (v != kDafDiagramFormatVersion) throw DafFormatException('diagrams require page version 2');
      diagramCount++;
      diagramPixels += diagram.width * diagram.height;
      diagramSpans += diagram.spans;
      if (diagramCount > 16 || diagramPixels > 1048576 || diagramSpans > 32768) {
        throw DafFormatException('page diagram budget exceeded');
      }
    }
    return DafPage(
      tract: _str(j, 'tract', 'page'),
      page: _str(j, 'page', 'page'),
      width: w,
      height: h,
      boldEm: _num(j, 'boldEm', 'page'),
      leadEm: _num(j, 'leadEm', 'page'),
      elements: elements,
      stretch: stretch,
      rashiEm: rashiEm,
      track: track,
      fonts: _fonts(j['fonts'], 'page'),
      faces: _faces(j['faces']),
      sourceDetails: srcs is List
          ? [
              for (final s in srcs)
                DafTextSource(
                  ref: s is Map && s['ref'] is String ? s['ref'] as String : '',
                  title: s is Map && s['title'] is String ? s['title'] as String : null,
                  lineIndex: s is Map && s['lineIndex'] is int ? s['lineIndex'] as int : null,
                ),
            ]
          : const [],
    );
  }

  /// Parses UTF-8 page JSON bytes. A pure function: safe to run in any isolate.
  static final _jsonBytes = utf8.decoder.fuse(json.decoder);

  static DafPage fromJsonBytes(Uint8List bytes) {
    final Object? j;
    try {
      j = _jsonBytes.convert(bytes); // no intermediate String
    } on FormatException catch (e) {
      throw DafFormatException('page JSON: ${e.message}');
    }
    if (j is! Map<String, dynamic>) {
      throw DafFormatException('page JSON must be an object');
    }
    return DafPage.fromJson(j);
  }

  /// Role names it does not know are skipped, like unknown page keys: an older reader draws such a role
  /// with the host's font.
  static Map<String, String> _fonts(Object? f, String where) {
    if (f == null) return const {};
    if (f is! Map<String, dynamic>) throw DafFormatException('$where: "fonts" must be an object');
    final fonts = <String, String>{};
    for (final MapEntry(:key, :value) in f.entries) {
      if (value is! String || value.isEmpty) {
        throw DafFormatException('$where: fonts["$key"] must be a non-empty string');
      }
      if (fontRoles.contains(key)) fonts[key] = value;
    }
    return Map.unmodifiable(fonts);
  }

  static Map<String, DafPageFace> _faces(Object? f) {
    if (f == null) return const {};
    if (f is! Map<String, dynamic>) throw DafFormatException('page: "faces" must be an object');
    return Map.unmodifiable({for (final MapEntry(:key, :value) in f.entries) key: _face(value, 'faces["$key"]')});
  }

  static final _featureTag = RegExp(r'^[ -~]{4}$');

  static DafPageFace _face(Object? f, String where) {
    if (f is! Map<String, dynamic>) throw DafFormatException('$where must be an object');
    final font = _str(f, 'font', where);
    if (font.isEmpty) throw DafFormatException('$where: "font" must not be empty');
    final size = _optNum(f, 'size', where);
    if (size != null && !(size >= 0.5 && size <= 2)) throw DafFormatException('$where: "size" must be 0.5 to 2');
    final features = f['features'] ?? const <String, dynamic>{};
    if (features is! Map<String, dynamic>) throw DafFormatException('$where: "features" must be an object');
    for (final MapEntry(:key, :value) in features.entries) {
      if (!_featureTag.hasMatch(key) || value is! int || value < 0) {
        throw DafFormatException('$where: features["$key"] must be a four-character tag with an integer from 0');
      }
    }
    return DafPageFace(font: font, size: size, features: Map.unmodifiable(features.cast<String, int>()));
  }

  /// The element keys a style may not carry: they belong to one element.
  static const _ownKeys = ['r', 'l', 't', 'so', 'ink', 'short', 'gaps', 'rows', 'runs', 'diagram', 's'];

  /// The `styles` table: element keys that elements share by index (`s`). Unknown keys are ignored.
  static List<Map<String, dynamic>> _styles(Object? styles) {
    if (styles == null) return const [];
    if (styles is! List) throw DafFormatException('page: "styles" must be an array');
    return [
      for (final (i, style) in styles.indexed)
        if (style is! Map<String, dynamic>)
          throw DafFormatException('styles[$i] must be an object')
        else if (_ownKeys.where(style.containsKey).firstOrNull case final key?)
          throw DafFormatException('styles[$i]: "$key" is not allowed in a style')
        else
          style,
    ];
  }

  /// The `gaps` or `rows` of an element: increasing offsets of spaces in its text, outside reference marks.
  static List<int> _spaces(Map<String, dynamic> e, String k, List<DafRun> runs, String where) {
    final offsets = e[k];
    if (offsets == null) return const [];
    if (offsets is! List || offsets.any((x) => x is! int)) {
      throw DafFormatException('$where: "$k" must be an array of integers');
    }
    if (offsets.isEmpty) return const [];
    final out = List<int>.unmodifiable(offsets);
    var previous = -1, run = 0, start = 0;
    for (final at in out) {
      if (at <= previous) throw DafFormatException('$where: "$k" must increase from 0');
      previous = at;
      while (run < runs.length && at >= start + runs[run].text.length) {
        start += runs[run++].text.length;
      }
      if (run == runs.length || runs[run].text.codeUnitAt(at - start) != 0x20 || runs[run].flags.contains('mk')) {
        throw DafFormatException('$where: $k offset $at is not a space of the text');
      }
    }
    return out;
  }

  static void _checkRule(Map<String, dynamic> e, List<Object?> classes, List<Object?> runs, String where) {
    if (runs.isNotEmpty || classes.any((c) => const ['line', 'head', 'header', 'diagram'].contains(c))) {
      throw DafFormatException('$where: a rule has its own class and no runs');
    }
    final t = _num(e, 't', where), w = _num(e, 'w', where), h = _num(e, 'h', where);
    final x = _optNum(e, 'r', where) ?? _num(e, 'l', where);
    if (!t.isFinite || !x.isFinite || !w.isFinite || !h.isFinite || w <= 0 || h <= 0) {
      throw DafFormatException('$where: invalid rule placement');
    }
  }

  static DafElement _element(Object? json, int i, List<Map<String, dynamic>> styles) {
    if (json is! Map<String, dynamic>) {
      throw DafFormatException('els[$i] must be an object');
    }
    final where = 'els[$i]';
    final s = _optInt(json, 's', where);
    if (s != null && (s < 0 || s >= styles.length)) throw DafFormatException('$where: no style $s');
    // the element's own keys override its style's
    final e = s == null ? json : {...styles[s], ...json};
    final track = _optNum(e, 'track', where);
    if (track != null && !track.isFinite) throw DafFormatException('$where: "track" must be finite');
    final c = e['c'];
    if (c is! List || c.any((x) => x is! String)) {
      throw DafFormatException('$where: "c" must be an array of strings');
    }
    final runs = e['runs'] ?? const [];
    if (runs is! List) {
      throw DafFormatException('$where: "runs" must be an array');
    }
    DafDiagram? diagram;
    if (c.contains('diagram') || e.containsKey('diagram')) {
      if (!c.contains('diagram') ||
          c.any((v) => const ['line', 'head', 'header'].contains(v)) ||
          runs.isEmpty ||
          runs.every(
            (r) => r is List && r.isNotEmpty && r[0] is String && DafDiagram._blankText.hasMatch(r[0] as String),
          )) {
        throw DafFormatException('$where: a diagram requires its own class and alternative text');
      }
      for (final k in const ['l', 't', 'w', 'h']) {
        final value = _num(e, k, where);
        if (!value.isFinite || value < 0 || value > 100 || ((k == 'w' || k == 'h') && value == 0)) {
          throw DafFormatException('$where: invalid diagram placement');
        }
      }
      if ((e['l'] as num) + (e['w'] as num) > 100 || (e['t'] as num) + (e['h'] as num) > 100) {
        throw DafFormatException('$where: diagram leaves the page');
      }
      diagram = DafDiagram.parse(e['diagram'], where);
    }
    if (c.contains('rule')) _checkRule(e, c, runs, where);
    final parsedRuns = [for (var k = 0; k < runs.length; k++) _run(runs[k], '$where.runs[$k]')];
    final natural = _optBool(e, 'natural', where) ?? false;
    final textAlign = _optStr(e, 'ta', where);
    final gaps = _spaces(e, 'gaps', parsedRuns, where);
    if (gaps.isNotEmpty &&
        !(natural && textAlign == 'justify' && c.any((x) => const ['line', 'head', 'header'].contains(x)))) {
      throw DafFormatException('$where: "gaps" requires a natural justified line or heading');
    }
    final rows = _spaces(e, 'rows', parsedRuns, where);
    if (rows.isNotEmpty &&
        (!c.contains('head') ||
            rows.first == 0 ||
            rows.last == parsedRuns.fold(0, (length, r) => length + r.text.length) - 1)) {
      throw DafFormatException('$where: "rows" requires a heading with text in its first and last row');
    }
    final pitch = _optNum(e, 'pitch', where);
    if (pitch != null && !(pitch > 0 && pitch.isFinite)) {
      throw DafFormatException('$where: "pitch" must be positive and finite');
    }
    return DafElement(
      diagram: diagram,
      classes: c.cast<String>(),
      right: _optNum(e, 'r', where),
      left: _optNum(e, 'l', where),
      top: _optNum(e, 't', where),
      width: _optNum(e, 'w', where),
      height: _optNum(e, 'h', where),
      fontSize: _optNum(e, 'fs', where),
      borderWidth: _optNum(e, 'bw', where),
      textAlign: textAlign,
      justifyContent: _optStr(e, 'jc', where),
      dataW: _optNum(e, 'dw', where),
      dataF: _optNum(e, 'df', where),
      track: track,
      ink: _optNum(e, 'ink', where),
      short: _optStr(e, 'short', where),
      commentaryKind: _optStr(e, 'dk', where),
      marginBlock: _optInt(e, 'db', where),
      streamId: _optStr(e, 'si', where),
      streamOrder: _optInt(e, 'so', where),
      fonts: _fonts(e['fonts'], where),
      natural: natural,
      gaps: gaps,
      rows: rows,
      pitch: pitch,
      runs: parsedRuns,
    );
  }

  static DafRun _run(Object? r, String where) {
    if (r is! List || r.length < 2 || r[0] is! String || r[1] is! List) {
      throw DafFormatException('$where: a run is [text, flags], with an optional source and target');
    }
    final flags = r[1] as List;
    if (flags.any((x) => x is! String)) {
      throw DafFormatException('$where: flags must be strings');
    }
    // an anchor, count or target of another type is ignored
    DafRunSource? src;
    if (r.length > 2 && r[2] is List) {
      final s = r[2] as List;
      if (s.length >= 2 && s[0] is int && s[1] is int) {
        final sourceWords = _count(s, 2, 0);
        src = DafRunSource(
          s[0] as int,
          s[1] as int,
          sourceWords: sourceWords,
          textWords: sourceWords == null ? null : _count(s, 3, 1),
        );
      }
    }
    return DafRun.anchored(
      r[0] as String,
      List.unmodifiable(flags.cast<String>()),
      source: src,
      unsourced: r.length > 2 && r[2] == null,
      target: _count(r, 3, 0),
    );
  }

  /// `list[i]` when it is an integer of at least [min], else null.
  static int? _count(List<Object?> list, int i, int min) {
    final v = i < list.length ? list[i] : null;
    return v is int && v >= min ? v : null;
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

  static bool? _optBool(Map<String, dynamic> j, String k, String where) {
    final v = j[k];
    if (v == null) return null;
    if (v is! bool) throw DafFormatException('$where: "$k" must be true or false');
    return v;
  }

  static String? _optStr(Map<String, dynamic> j, String k, String where) {
    final v = j[k];
    if (v == null) return null;
    if (v is! String) throw DafFormatException('$where: "$k" must be a string');
    return v;
  }
}
