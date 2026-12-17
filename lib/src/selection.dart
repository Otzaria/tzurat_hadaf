import 'dart:math' as math;

import 'package:characters/characters.dart';
import 'package:flutter/foundation.dart';

import 'model.dart';
import 'text_words.dart';

/// Stable logical address, independent of prepared pages and zoom.
class DafTextPosition implements Comparable<DafTextPosition> {
  const DafTextPosition(this.page, this.element, this.offset);
  final int page, element, offset;

  @override
  int compareTo(DafTextPosition other) {
    final p = page.compareTo(other.page);
    if (p != 0) return p;
    final e = element.compareTo(other.element);
    return e != 0 ? e : offset.compareTo(other.offset);
  }
}

class DafTextFragment {
  const DafTextFragment(this.element, this.text, this.stream, this.order, this.sources, {this.marks = const []});
  final int element, order;
  final String text, stream;
  final List<DafSourceSpan> sources;

  /// The reference marks (`mk` runs) of [text]: `[start, end)` each, in order.
  final List<(int, int)> marks;

  /// [text] from [start] to [end] without its reference marks; a stretch that is only marks stays as it is.
  String textWithoutMarks(int start, int end) {
    if (marks.isEmpty) return text.substring(start, end);
    final out = StringBuffer();
    var at = start;
    for (final (a, b) in marks) {
      if (b <= at || a >= end) continue;
      if (a > at) out.write(text.substring(at, a));
      at = math.max(at, math.min(b, end));
    }
    if (at < end) out.write(text.substring(at, end));
    return out.isEmpty ? text.substring(start, end) : out.toString();
  }
}

/// A run with a source in a fragment: [start, end) in the fragment's text, its source and first word.
class DafSourceSpan {
  const DafSourceSpan(this.source, this.start, this.end, this.firstWord, [this.sourceIndex = -1, this.wholeWords]);
  final DafTextSource source;
  final int start, end, firstWord;

  /// Index of [source] in [DafPage.sourceDetails] (-1 when built without it).
  final int sourceIndex;

  /// The number of source words the run stands for as a whole, when it differs from its source
  /// ([DafRunSource.differs]; 0: an insertion before [firstWord]). Null when its words match word by word.
  final int? wholeWords;
}

/// A character range of one element of a page: UTF-16 offsets [start, end) into [DafElement.text], the
/// coordinates of [DafTextPosition.offset], [DafHit.offset] and [DafPreparedPage.boxesForRange].
@immutable
class DafTextRange {
  /// The characters `[start, end)` of [element]'s text.
  const DafTextRange(this.element, this.start, this.end);

  /// Index of the element in [DafPage.elements].
  final int element;

  /// The first character's UTF-16 offset in [DafElement.text].
  final int start;

  /// The UTF-16 offset after the last character (exclusive).
  final int end;

  /// Whether the range holds no character (a caret when [start] == [end]).
  bool get isEmpty => end <= start;

  @override
  bool operator ==(Object other) =>
      other is DafTextRange && other.element == element && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(element, start, end);

  @override
  String toString() => 'DafTextRange($element, $start, $end)';
}

/// One match of [DafTextIndex.find]: its ranges in stream order, one per stretch of an element it touches
/// (a match can wrap from line to line, and a reference mark inside it splits its range, so the mark is
/// not covered).
@immutable
class DafTextMatch {
  /// A match of [DafTextIndex.find] in [stream].
  const DafTextMatch(this.stream, this.ranges);

  /// The selection stream the match is in.
  final String stream;

  /// The match's ranges in stream order; a reference mark inside the match is between two of them.
  final List<DafTextRange> ranges;

  @override
  String toString() => 'DafTextMatch($stream, $ranges)';
}

/// Words of one source that a page range covers ([DafTextIndex.sourcesForRange]): words
/// [wordStart, wordEnd) of [source], counted as [DafRunSource.firstWord] counts them. The range is empty,
/// with [wordStart] == [wordEnd], when only an insertion before that word is covered.
@immutable
class DafSourceRange {
  /// The words `[wordStart, wordEnd)` of [source] (`srcs[sourceIndex]`).
  const DafSourceRange(this.source, this.sourceIndex, this.wordStart, this.wordEnd);

  /// The source the words come from.
  final DafTextSource source;

  /// Index of [source] in [DafPage.sourceDetails].
  final int sourceIndex;

  /// The first word, counted as [DafRunSource.firstWord] counts them.
  final int wordStart;

  /// The word after the last one (exclusive).
  final int wordEnd;

  @override
  bool operator ==(Object other) =>
      other is DafSourceRange &&
      other.sourceIndex == sourceIndex &&
      other.wordStart == wordStart &&
      other.wordEnd == wordEnd &&
      other.source.ref == source.ref;

  @override
  int get hashCode => Object.hash(sourceIndex, wordStart, wordEnd, source.ref);

  @override
  String toString() => 'DafSourceRange(${source.ref} #$sourceIndex, $wordStart, $wordEnd)';
}

/// Small text-only index. It never retains paragraphs or pictures.
class DafTextIndex {
  DafTextIndex(this.page) {
    for (var i = 0; i < page.elements.length; i++) {
      final el = page.elements[i];
      final stream = streamFor(page, el);
      if (stream == null || el.text.isEmpty) continue;
      final spans = <DafSourceSpan>[];
      var offset = 0;
      for (final run in el.runs) {
        final src = run.source;
        if (src != null && src.sourceIndex >= 0 && src.sourceIndex < page.sourceDetails.length) {
          spans.add(
            DafSourceSpan(
              page.sourceDetails[src.sourceIndex],
              offset,
              offset + run.text.length,
              src.firstWord,
              src.sourceIndex,
              src.differs ? src.sourceWords : null,
            ),
          );
        }
        final target = run.target;
        if (target != null && target >= 0 && target < page.sourceDetails.length && run.text.isNotEmpty) {
          (_targets[i] ??= []).add((offset, offset + run.text.length, page.sourceDetails[target]));
        }
        if (run.flags.contains('mk') && run.text.isNotEmpty) {
          (_marks[i] ??= []).add((offset, offset + run.text.length));
        }
        offset += run.text.length;
      }
      final f = DafTextFragment(
        i,
        el.text,
        stream,
        el.streamOrder ?? (el.isHeader ? -1 : i),
        spans,
        marks: List.unmodifiable(_marks[i] ?? const <(int, int)>[]),
      );
      fragments[i] = f;
      streams.putIfAbsent(stream, () => []).add(f);
    }
    for (final fs in streams.values) {
      fs.sort((a, b) {
        final c = a.order.compareTo(b.order);
        return c != 0 ? c : a.element.compareTo(b.element);
      });
    }
  }

  /// The page the index was built from.
  final DafPage page;
  final fragments = <int, DafTextFragment>{};
  final streams = <String, List<DafTextFragment>>{};

  /// Reference marks (`mk` runs) per element: skipped by [find].
  final _marks = <int, List<(int, int)>>{};

  /// Runs with a [DafRun.target] per element: [start, end) and the text they refer to.
  final _targets = <int, List<(int, int, DafTextSource)>>{};

  static String? streamFor(DafPage page, DafElement element) {
    final stream = element.selectionStream;
    final localMargin = element.kind == 'mg' && element.streamId == null && element.commentaryKind == null;
    return stream != null && (stream == 'head' || stream.startsWith('head:') || localMargin)
        ? '${page.tract}/${page.page}:$stream'
        : stream;
  }

  int rank(int element) {
    final f = fragments[element];
    return f == null ? -1 : streams[f.stream]!.indexOf(f);
  }

  /// Snap UTF-16 offsets to whole grapheme clusters, including niqqud.
  static int boundary(String text, int offset, {bool after = false}) {
    final target = offset.clamp(0, text.length);
    var at = 0;
    for (final cluster in text.characters) {
      final next = at + cluster.length;
      if (target == at) return at;
      if (target < next) return after ? next : at;
      at = next;
    }
    return text.length;
  }

  /// The ranges from [start] to [end] (positions on this page, in one stream; the page numbers are
  /// ignored), one per element, in stream order. Empty if they are in different streams.
  List<DafTextRange> rangesBetween(DafTextPosition start, DafTextPosition end) {
    final fa = fragments[start.element], fb = fragments[end.element];
    if (fa == null || fb == null || fa.stream != fb.stream) return const [];
    var a = start, b = end;
    final ra = rank(a.element), rb = rank(b.element);
    if (ra > rb || (ra == rb && a.offset > b.offset)) (a, b) = (b, a);
    final out = <DafTextRange>[];
    final list = streams[fa.stream]!;
    for (var i = math.min(ra, rb); i <= math.max(ra, rb); i++) {
      final f = list[i];
      final lo = f.element == a.element ? a.offset.clamp(0, f.text.length) : 0;
      final hi = f.element == b.element ? b.offset.clamp(0, f.text.length) : f.text.length;
      if (hi > lo) out.add(DafTextRange(f.element, lo, hi));
    }
    return out;
  }

  /// Every occurrence of [query] in the page's streams (or only in [stream]), in stream order.
  ///
  /// The lines of a stream are searched as one text, joined by a space, so a match can wrap from line to
  /// line; runs of white space count as one space, and reference marks (`mk` runs) are skipped: a match
  /// around one gets a range on each side of it, none covering it. With
  /// [normalize], each grapheme cluster of the text and of the query is compared as `normalize(cluster)`:
  /// a host can drop nikud and ta'amim (return the letter), punctuation (return '') or fold final letters,
  /// the way its search does. It must depend only on its argument. A cluster normalized to white space
  /// counts as a space. Matches do not overlap.
  List<DafTextMatch> find(String query, {String Function(String cluster)? normalize, String? stream}) {
    final (q, _) = _normalized([(-1, query, const <(int, int)>[])], normalize);
    final needle = q.toString().trim();
    if (needle.isEmpty) return const [];
    final out = <DafTextMatch>[];
    for (final MapEntry(key: name, value: list) in streams.entries) {
      if (stream != null && name != stream) continue;
      final (hay, map) = _normalized([
        for (final f in list) (f.element, f.text, _marks[f.element] ?? const []),
      ], normalize);
      final text = hay.toString();
      var from = 0;
      while (true) {
        final at = text.indexOf(needle, from);
        if (at < 0) break;
        from = at + needle.length;
        final ranges = <DafTextRange>[];
        for (var k = at; k < from; k++) {
          final m = map[k];
          if (m == null) continue;
          final (el, a, b) = m;
          final last = ranges.isEmpty ? null : ranges.last;
          // a skipped mark between two pieces splits the range, so a decoration leaves it alone
          final marks = _marks[el] ?? const <(int, int)>[];
          if (last != null && last.element == el && !marks.any((m) => m.$1 >= last.end && m.$1 < a)) {
            ranges[ranges.length - 1] = DafTextRange(el, math.min(last.start, a), math.max(last.end, b));
          } else {
            ranges.add(DafTextRange(el, a, b));
          }
        }
        final trimmed = [for (final r in ranges) ?_trim(r)];
        if (trimmed.isNotEmpty) out.add(DafTextMatch(name, trimmed));
      }
    }
    return out;
  }

  /// [r] without white space at its ends, or null when nothing else is left.
  DafTextRange? _trim(DafTextRange r) {
    final (a, b) = trimSpace(fragments[r.element]!.text, r.start, r.end);
    return a < b ? DafTextRange(r.element, a, b) : null;
  }

  /// The normalized text of [parts] (element, text, mark ranges) joined by single spaces, and for each of
  /// its UTF-16 units the original cluster `(element, start, end)` (null for an inserted space).
  static (StringBuffer, List<(int, int, int)?>) _normalized(
    List<(int, String, List<(int, int)>)> parts,
    String Function(String)? normalize,
  ) {
    final out = StringBuffer();
    final map = <(int, int, int)?>[];
    var space = true; // nothing yet: drop leading white space
    void addSpace((int, int, int)? origin) {
      if (space) return;
      out.write(' ');
      map.add(origin);
      space = true;
    }

    for (final (element, text, marks) in parts) {
      addSpace(null);
      var at = 0;
      for (final cluster in text.characters) {
        final start = at;
        at += cluster.length;
        if (marks.any((m) => start >= m.$1 && start < m.$2)) continue;
        final n = normalize == null ? cluster : normalize(cluster);
        if (n.isEmpty) continue;
        if (n.codeUnits.every(isSpaceUnit)) {
          addSpace((element, start, at));
          continue;
        }
        out.write(n);
        for (var k = 0; k < n.length; k++) {
          map.add((element, start, at));
        }
        space = false;
      }
    }
    return (out, map);
  }

  /// The ranges of the page that show words [wordStart, wordEnd) of a source (all its words when they are
  /// null), in stream order, one per element and stretch. A source matches when it has every given
  /// property: [ref], [lineIndex], [title] or [sourceIndex] (index into [DafPage.sourceDetails]).
  ///
  /// Words are counted per run from [DafRunSource.firstWord]: the run's first word (the one its first
  /// letter belongs to) has that index, and each later word of the run one more. A run that differs from its
  /// source ([DafRunSource.differs]) matches as a whole when any of its source words is asked for; an
  /// insertion only when the asked words reach past both its sides ([wordStart] before its place and
  /// [wordEnd] after it; null is open).
  List<DafTextRange> rangesForSource({
    String? ref,
    int? lineIndex,
    String? title,
    int? sourceIndex,
    int? wordStart,
    int? wordEnd,
  }) {
    final out = <DafTextRange>[];
    for (final list in streams.values) {
      for (final f in list) {
        for (final span in f.sources) {
          if (ref != null && span.source.ref != ref) continue;
          if (lineIndex != null && span.source.lineIndex != lineIndex) continue;
          if (title != null && span.source.title != title) continue;
          if (sourceIndex != null && span.sourceIndex != sourceIndex) continue;
          for (final (a, b) in _matches(f.text, span, wordStart, wordEnd)) {
            final last = out.isEmpty ? null : out.last;
            // one range per stretch: words of the same element joined over the space between them
            if (last != null &&
                last.element == f.element &&
                last.end <= a &&
                f.text.substring(last.end, a).codeUnits.every(isSpaceUnit)) {
              out[out.length - 1] = DafTextRange(f.element, last.start, b);
            } else {
              out.add(DafTextRange(f.element, a, b));
            }
          }
        }
      }
    }
    return out;
  }

  /// The parts of [span] that stand for the source words [wordStart, wordEnd) (null: no bound).
  static Iterable<(int, int)> _matches(String text, DafSourceSpan span, int? wordStart, int? wordEnd) sync* {
    final words = wordRanges(text.substring(span.start, span.end));
    final whole = span.wholeWords, first = span.firstWord;
    if (whole == null) {
      for (var k = 0; k < words.length; k++) {
        final w = first + k;
        if ((wordStart != null && w < wordStart) || (wordEnd != null && w >= wordEnd)) continue;
        yield (span.start + words[k].$1, span.start + words[k].$2);
      }
      return;
    }
    final bool hit;
    if (whole == 0) {
      hit = (wordStart == null || wordStart < first) && (wordEnd == null || first < wordEnd);
    } else {
      hit = math.max(wordStart ?? first, first) < math.min(wordEnd ?? first + whole, first + whole);
    }
    if (hit && words.isNotEmpty) yield (span.start + words.first.$1, span.start + words.last.$2);
  }

  /// The source words [range] covers: per source, the words it touches, in the order they appear.
  /// Touching any of a run that differs from its source ([DafRunSource.differs]) covers all its source
  /// words; an insertion alone gives an empty range at its place.
  /// Text without a source is left out. An empty range is a caret on the character at its offset; at the
  /// end of the element, on the last character, as [DafPreparedPage.hitTest] answers there.
  List<DafSourceRange> sourcesForRange(DafTextRange range) {
    final f = fragments[range.element];
    return f == null ? const [] : _sourceRanges(f, range.start, range.end);
  }

  /// The texts that the runs [range] touches refer to ([DafRun.target]), in the order they appear, each entry
  /// of [DafPage.sourceDetails] once. Reference marks and runs without a source count too; a target that is
  /// not in [DafPage.sourceDetails] is left out. An empty range is a caret, as in [sourcesForRange].
  List<DafTextSource> targetsForRange(DafTextRange range) {
    final f = fragments[range.element];
    if (f == null) return const [];
    final out = <DafTextSource>[];
    for (final (a, b, source) in _targets[range.element] ?? const <(int, int, DafTextSource)>[]) {
      if (_touched(f.text, range.start, range.end, a, b) == null) continue;
      if (!out.any((s) => identical(s, source))) out.add(source);
    }
    return out;
  }
}

/// The characters of the run [runStart, runEnd) of [text] that [start, end) touches, or null: white space at
/// either end touches nothing, and an empty range is a caret on the character at its offset.
(int, int)? _touched(String text, int start, int end, int runStart, int runEnd) {
  if (start == end) {
    final at = caretChar(text, start);
    return runStart <= at && at < runEnd ? (at, at + 1) : null;
  }
  final (a, b) = trimSpace(text, math.max(start, runStart), math.min(end, runEnd));
  return a < b ? (a, b) : null;
}

/// [DafTextIndex.sourcesForRange] on the line [f].
List<DafSourceRange> _sourceRanges(DafTextFragment f, int start, int end) {
  final out = <DafSourceRange>[];
  for (final span in f.sources) {
    final touched = _touched(f.text, start, end, span.start, span.end);
    if (touched == null) continue;
    final int w0, w1;
    if (span.wholeWords case final whole?) {
      w0 = span.firstWord;
      w1 = w0 + whole;
    } else {
      final text = f.text.substring(span.start, span.end);
      w0 = span.firstWord + wordOrdinalAt(text, touched.$1 - span.start);
      w1 = span.firstWord + wordOrdinalAt(text, touched.$2 - 1 - span.start) + 1;
    }
    final i = out.indexWhere((r) => r.sourceIndex == span.sourceIndex);
    if (i < 0) {
      out.add(DafSourceRange(span.source, span.sourceIndex, w0, w1));
    } else {
      final r = out[i];
      out[i] = DafSourceRange(r.source, r.sourceIndex, math.min(r.wordStart, w0), math.max(r.wordEnd, w1));
    }
  }
  return out;
}

/// A selection as it stood when it was read: a page selection ([whole]) or [ends] in [stream]; [caret]
/// when it selects no character.
typedef _Sel = ({int? whole, (DafTextPosition, DafTextPosition)? ends, String? stream, bool caret});

/// How far [DafSelectionController.moveFocus] moves, in logical (reading) order.
enum DafTextGranularity {
  /// One grapheme cluster (with its nikud); from the end of a line to the start of the next.
  character,

  /// To the end of the next word (forward) or the start of the previous one (backward).
  word,

  /// To the next or previous line of the stream (the next fragment in stream order), at the same offset
  /// or its end. Logical, not visual: for Shift+Up/Down.
  line,

  /// To the end or the start of the current line (Shift+End/Home).
  lineBoundary,

  /// To the end or the start of the stream on the current page (Ctrl+Shift+End/Home).
  stream,
}

/// Selection across loaded and unloaded pages, locked to its initial stream.
class DafSelectionController extends ChangeNotifier {
  DafSelectionController({required this.length, required this.loader});
  final int length;
  final Future<DafPage> Function(int index) loader;
  final _indices = <int, DafTextIndex>{};
  final _loading = <int, Future<DafTextIndex>>{};
  DafTextPosition? anchor, extent;
  String? stream;
  bool _disposed = false;

  bool get hasSelection =>
      anchor != null &&
      extent != null &&
      (anchor!.page != extent!.page || anchor!.element != extent!.element || anchor!.offset != extent!.offset);

  /// The start of the selection in reading order (null without one).
  DafTextPosition? get start => ordered?.$1;

  /// The end of the selection in reading order (null without one).
  DafTextPosition? get end => ordered?.$2;

  /// The page selected with [selectPage], or null.
  int? get selectedPage => _wholePage;
  int? _wholePage;

  /// The text index of a registered page, or null.
  DafTextIndex? indexOf(int page) => _indices[page];

  /// Indexes [data] as page [page]. Registering the same [DafPage] again (e.g. on every build) does nothing.
  void register(int page, DafPage data) {
    if (identical(_indices[page]?.page, data)) return;
    _indices[page] = DafTextIndex(data);
    _trim(page);
  }

  void _trim(int page) {
    // Selected ranges are represented by endpoints; intermediate text is reloadable.
    if (_indices.length <= 12) return;
    _indices.removeWhere((p, _) => p != page && p != anchor?.page && p != extent?.page && (p - page).abs() > 2);
  }

  Future<DafTextIndex> _index(int page) async {
    final cached = _indices[page];
    if (cached != null) return cached;
    final pending = _loading[page];
    if (pending != null) return pending;
    final future = loader(page).then(DafTextIndex.new);
    _loading[page] = future;
    try {
      final result = await future;
      if (!_disposed) {
        _indices[page] = result;
        _trim(page);
      }
      return result;
    } finally {
      _loading.remove(page);
    }
  }

  void begin(int page, int element, int offset, {bool word = false}) {
    final f = _indices[page]?.fragments[element];
    if (f == null) return;
    _wholePage = null;
    stream = f.stream;
    var start = DafTextIndex.boundary(f.text, offset);
    var end = start;
    if (word) {
      while (start > 0 && !isSpaceUnit(f.text.codeUnitAt(start - 1))) {
        start = DafTextIndex.boundary(f.text, start - 1);
      }
      end = offset.clamp(0, f.text.length);
      while (end < f.text.length && !isSpaceUnit(f.text.codeUnitAt(end))) {
        end = DafTextIndex.boundary(f.text, end + 1, after: true);
      }
    }
    anchor = DafTextPosition(page, element, start);
    extent = DafTextPosition(page, element, end);
    notifyListeners();
  }

  int _compare(DafTextPosition a, DafTextPosition b) {
    if (a.page != b.page) return a.page.compareTo(b.page);
    final index = _indices[a.page]!;
    final c = index.rank(a.element).compareTo(index.rank(b.element));
    return c != 0 ? c : a.offset.compareTo(b.offset);
  }

  void extend(int page, int element, int offset, {bool moveAnchor = false}) {
    final f = _indices[page]?.fragments[element];
    if (anchor == null || f == null || f.stream != stream) return;
    final provisional = DafTextPosition(page, element, offset);
    final fixed = moveAnchor ? extent! : anchor!;
    final at = DafTextIndex.boundary(f.text, offset, after: _compare(provisional, fixed) >= 0);
    final pos = DafTextPosition(page, element, at);
    if (moveAnchor) {
      anchor = pos;
    } else {
      extent = pos;
    }
    notifyListeners();
  }

  /// Inclusive grapheme under the pointer, for a forward drag.
  void extendGlyph(int page, int element, int offset, {bool moveAnchor = false}) {
    final f = _indices[page]?.fragments[element];
    if (f == null || anchor == null) return;
    final p = DafTextPosition(page, element, offset);
    final fixed = moveAnchor ? extent! : anchor!;
    extend(page, element, _compare(p, fixed) >= 0 ? offset + 1 : offset, moveAnchor: moveAnchor);
  }

  (DafTextPosition, DafTextPosition)? get ordered {
    if (anchor == null || extent == null) return null;
    if (_wholePage != null) return (anchor!, extent!);
    return _compare(anchor!, extent!) <= 0 ? (anchor!, extent!) : (extent!, anchor!);
  }

  /// Element -> UTF-16 range for the currently visible page.
  Map<int, (int, int)> ranges(int page) {
    final out = <int, (int, int)>{};
    final ends = ordered;
    final index = _indices[page];
    if (ends == null || index == null) return out;
    if (_wholePage != null) {
      if (page != _wholePage) return out;
      for (final f in index.fragments.values) {
        if (f.text.isNotEmpty) out[f.element] = (0, f.text.length);
      }
      return out;
    }
    for (final (f, lo, hi) in _selectedOn(page, index, ends, stream)) {
      if (hi > lo) out[f.element] = (lo, hi);
    }
    return out;
  }

  /// The lines of [page] in the selection's stream between [ends], each with its selected `[lo, hi)` (empty
  /// at a caret or an end on a line's edge).
  List<(DafTextFragment, int, int)> _selectedOn(
    int page,
    DafTextIndex index,
    (DafTextPosition, DafTextPosition) ends,
    String? stream,
  ) {
    final (a, b) = ends;
    if (page < a.page || page > b.page) return const [];
    return [
      for (final f in index.streams[stream] ?? <DafTextFragment>[])
        if ((page != a.page || index.rank(f.element) >= index.rank(a.element)) &&
            (page != b.page || index.rank(f.element) <= index.rank(b.element)))
          (
            f,
            page == a.page && f.element == a.element ? a.offset : 0,
            page == b.page && f.element == b.element ? b.offset : f.text.length,
          ),
    ];
  }

  /// The selected lines, grouped by stream (a page selection has every stream of its page; another one, one
  /// stream), each with its selected `[lo, hi)`; null when one of the pages is not in [indexOf].
  List<List<(DafTextFragment, int, int)>>? _pieces(_Sel s, DafTextIndex? Function(int page) indexOf) {
    final whole = s.whole;
    if (whole != null) {
      final index = indexOf(whole);
      if (index == null) return null;
      return [
        for (final fs in index.streams.values) [for (final f in fs) (f, 0, f.text.length)],
      ];
    }
    final ends = s.ends;
    if (ends == null || s.stream == null) return const [];
    final out = <(DafTextFragment, int, int)>[];
    for (var p = ends.$1.page; p <= ends.$2.page; p++) {
      final index = indexOf(p);
      if (index == null) return null;
      out.addAll(_selectedOn(p, index, ends, s.stream));
    }
    return [out];
  }

  String? _text(_Sel s, DafTextIndex? Function(int page) indexOf, bool includeMarks) {
    final groups = _pieces(s, indexOf);
    if (groups == null) return null;
    return [
      for (final g in groups)
        [
          for (final (f, lo, hi) in g)
            if (hi > lo) includeMarks ? f.text.substring(lo, hi) : f.textWithoutMarks(lo, hi),
        ].join(' ').replaceAll(RegExp(r'\s+'), ' ').trim(),
    ].where((t) => t.isNotEmpty).join('\n');
  }

  List<DafTextSource>? _sources(_Sel s, DafTextIndex? Function(int page) indexOf) {
    final groups = _pieces(s, indexOf);
    if (groups == null) return null;
    final found = <String, DafTextSource>{};
    for (final g in groups) {
      for (final (f, lo, hi) in g) {
        // an end on a line's edge selects nothing there; only a caret stands on a character
        if (hi == lo && !s.caret) continue;
        for (final r in _sourceRanges(f, lo, hi)) {
          if (r.source.ref.isNotEmpty) found[r.source.ref] = r.source;
        }
      }
    }
    return found.values.toList();
  }

  _Sel get _sel => (whole: _wholePage, ends: ordered, stream: stream, caret: !hasSelection);

  /// Runs [core] on the selection as it is now, once its pages are loaded.
  Future<T> _loaded<T>(T? Function(_Sel s, DafTextIndex? Function(int page) indexOf) core) async {
    final s = _sel;
    final whole = s.whole, ends = s.ends;
    final loaded = <int, DafTextIndex>{};
    for (final p
        in whole != null
            ? [whole]
            : [
                if (ends != null)
                  for (var p = ends.$1.page; p <= ends.$2.page; p++) p,
              ]) {
      loaded[p] = await _index(p);
    }
    return core(s, (p) => loaded[p])!;
  }

  /// The selected text (lines joined by spaces, a page selection's streams on lines of their own), without
  /// reference marks unless [includeMarks]. Loads the pages it needs; answers for the selection at the call.
  Future<String> selectedText({bool includeMarks = false}) => _loaded((s, i) => _text(s, i, includeMarks));

  /// [selectedText] from the registered pages only, without loading: null when a page of the selection is
  /// not registered.
  String? selectedTextNow({bool includeMarks = false}) => _text(_sel, indexOf, includeMarks);

  /// Exact source segments touched by the selection (or the clicked caret).
  /// Loading errors are propagated; callers must not silently use partial scope. The answer is for the
  /// selection at the call.
  Future<List<DafTextSource>> selectedSources() => _loaded(_sources);

  /// [selectedSources] from the registered pages only, without loading: null when a page of the selection is
  /// not registered.
  List<DafTextSource>? selectedSourcesNow() => _sources(_sel, indexOf);

  void clear() {
    anchor = extent = null;
    stream = null;
    _wholePage = null;
    notifyListeners();
  }

  /// Selects the word at [offset] of [element] (a double click): [begin] with `word: true`.
  void selectWordAt(int page, int element, int offset) => begin(page, element, offset, word: true);

  /// Selects the whole line (element) [element] (a triple click on a line).
  void selectLineAt(int page, int element) {
    final f = _indices[page]?.fragments[element];
    if (f == null) return;
    _select(page, f.stream, (f.element, 0), (f.element, f.text.length));
  }

  /// Selects the paragraph at [offset] of [element] (a triple click): every run of the page's stream that
  /// comes from the same source as the run at [offset] (one segment of the source book), or the line when
  /// that run has no source.
  void selectParagraphAt(int page, int element, int offset) {
    final index = _indices[page];
    final f = index?.fragments[element];
    if (index == null || f == null) return;
    final o = caretChar(f.text, offset);
    DafSourceSpan? at;
    for (final span in f.sources) {
      if (span.start <= o && o < span.end) at = span;
    }
    if (at == null || at.sourceIndex < 0) return selectLineAt(page, element);
    (int, int)? first, last;
    for (final g in index.streams[f.stream]!) {
      for (final span in g.sources) {
        if (span.sourceIndex != at.sourceIndex) continue;
        first ??= (g.element, span.start);
        last = (g.element, span.end);
      }
    }
    _select(page, f.stream, first!, last!);
  }

  /// Selects all of [stream] on [page] (default: the selection's stream, else the page's first stream).
  void selectAll(int page, {String? stream}) {
    final index = _indices[page];
    if (index == null) return;
    final name = stream ?? (this.stream != null && index.streams.containsKey(this.stream) ? this.stream : null);
    final list = name != null ? index.streams[name] : index.streams.values.firstOrNull;
    if (list == null || list.isEmpty) return;
    _select(page, list.first.stream, (list.first.element, 0), (list.last.element, list.last.text.length));
  }

  /// Selects every stream of [page] (Ctrl+A on the page). [ranges] covers every line of the page,
  /// [selectedText] gives each stream on its own line (in the order the page data first shows them) and
  /// [selectedSources] every source. [stream] is null: it has no single end, so [extend], [extendGlyph]
  /// and [moveFocus] with `extend` leave it as it is and [DafSelectablePage] shows no handles for it;
  /// [moveFocus] without `extend` collapses it into the page's first stream, and [begin] starts a new
  /// selection.
  void selectPage(int page) {
    final index = _indices[page];
    if (index == null || index.fragments.isEmpty) return;
    final elements = index.fragments.keys.toList()..sort();
    _wholePage = page;
    stream = null;
    anchor = DafTextPosition(page, elements.first, 0);
    extent = DafTextPosition(page, elements.last, index.fragments[elements.last]!.text.length);
    notifyListeners();
  }

  void _select(int page, String stream, (int, int) from, (int, int) to) {
    _wholePage = null;
    this.stream = stream;
    anchor = DafTextPosition(page, from.$1, from.$2);
    extent = DafTextPosition(page, to.$1, to.$2);
    notifyListeners();
  }

  /// Moves the extent by [granularity] in reading order: [forward] toward the end of the stream (to the
  /// left in right-to-left text, so ArrowLeft is forward). With [extend] (Shift) the anchor stays; without
  /// it the selection collapses to the new position. A move crosses to the neighbouring page only when it
  /// is registered and has the same stream. A page selection ([selectPage]) is not extended; without
  /// [extend] it collapses to the end ([forward]) or the start of the page's first stream, its main
  /// text. Returns whether the selection changed.
  bool moveFocus(DafTextGranularity granularity, {required bool forward, bool extend = true}) {
    final whole = _wholePage;
    if (whole != null) {
      if (extend) return false;
      // the page's first stream (its main text, as selectAll picks)
      final list = _indices[whole]!.streams.values.first;
      final f = forward ? list.last : list.first;
      final o = forward ? f.text.length : 0;
      _select(whole, f.stream, (f.element, o), (f.element, o));
      return true;
    }
    final from = extent;
    final name = stream;
    if (from == null || name == null) return false;
    final to = _moved(from, name, granularity, forward);
    if (to == null || (to.page == from.page && to.element == from.element && to.offset == from.offset)) return false;
    extent = to;
    if (!extend) anchor = to;
    notifyListeners();
    return true;
  }

  /// The line before or after [f] in [name], possibly on a neighbouring registered page.
  (int, DafTextFragment)? _neighbour(int page, DafTextFragment f, String name, bool forward) {
    final list = _indices[page]!.streams[name]!;
    final i = list.indexOf(f) + (forward ? 1 : -1);
    if (i >= 0 && i < list.length) return (page, list[i]);
    final next = forward ? page + 1 : page - 1;
    final other = _indices[next]?.streams[name];
    if (other == null || other.isEmpty) return null;
    return (next, forward ? other.first : other.last);
  }

  DafTextPosition? _moved(DafTextPosition p, String name, DafTextGranularity g, bool forward) {
    final f = _indices[p.page]?.fragments[p.element];
    if (f == null || f.stream != name) return null;
    final text = f.text;
    final at = p.offset.clamp(0, text.length);
    DafTextPosition pos(int page, DafTextFragment f, int offset) => DafTextPosition(page, f.element, offset);
    bool space(int i) => isSpaceUnit(text.codeUnitAt(i));
    switch (g) {
      case DafTextGranularity.character:
        if (forward ? at < text.length : at > 0) {
          return pos(p.page, f, DafTextIndex.boundary(text, forward ? at + 1 : at - 1, after: forward));
        }
        final n = _neighbour(p.page, f, name, forward);
        return n == null ? null : pos(n.$1, n.$2, forward ? 0 : n.$2.text.length);
      case DafTextGranularity.word:
        if (forward ? at == text.length : at == 0) {
          final n = _neighbour(p.page, f, name, forward);
          if (n == null) return null;
          return _moved(pos(n.$1, n.$2, forward ? 0 : n.$2.text.length), name, g, forward);
        }
        var i = at;
        if (forward) {
          while (i < text.length && space(i)) {
            i++;
          }
          while (i < text.length && !space(i)) {
            i++;
          }
        } else {
          while (i > 0 && space(i - 1)) {
            i--;
          }
          while (i > 0 && !space(i - 1)) {
            i--;
          }
        }
        return pos(p.page, f, i);
      case DafTextGranularity.line:
        final n = _neighbour(p.page, f, name, forward);
        if (n == null) return pos(p.page, f, forward ? text.length : 0);
        return pos(n.$1, n.$2, DafTextIndex.boundary(n.$2.text, at));
      case DafTextGranularity.lineBoundary:
        return pos(p.page, f, forward ? text.length : 0);
      case DafTextGranularity.stream:
        final list = _indices[p.page]!.streams[name]!;
        return forward ? pos(p.page, list.last, list.last.text.length) : pos(p.page, list.first, 0);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _indices.clear();
    super.dispose();
  }
}
