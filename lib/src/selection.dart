import 'package:characters/characters.dart';
import 'package:flutter/foundation.dart';

import 'model.dart';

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
  const DafTextFragment(this.element, this.text, this.stream, this.order, this.sources);
  final int element, order;
  final String text, stream;
  final List<DafSourceSpan> sources;
}

class DafSourceSpan {
  const DafSourceSpan(this.source, this.start, this.end, this.firstWord);
  final DafTextSource source;
  final int start, end, firstWord;
}

/// Small text-only index. It never retains paragraphs or pictures.
class DafTextIndex {
  DafTextIndex(DafPage page) {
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
            DafSourceSpan(page.sourceDetails[src.sourceIndex], offset, offset + run.text.length, src.firstWord),
          );
        }
        offset += run.text.length;
      }
      final f = DafTextFragment(i, el.text, stream, el.streamOrder ?? (el.isHeader ? -1 : i), spans);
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
  final fragments = <int, DafTextFragment>{};
  final streams = <String, List<DafTextFragment>>{};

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

  void register(int page, DafPage data) {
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
    stream = f.stream;
    var start = DafTextIndex.boundary(f.text, offset);
    var end = start;
    if (word) {
      while (start > 0 && !RegExp(r'\s').hasMatch(f.text.substring(start - 1, start))) {
        start = DafTextIndex.boundary(f.text, start - 1);
      }
      end = offset.clamp(0, f.text.length);
      while (end < f.text.length && !RegExp(r'\s').hasMatch(f.text.substring(end, end + 1))) {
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
    return _compare(anchor!, extent!) <= 0 ? (anchor!, extent!) : (extent!, anchor!);
  }

  /// Element -> UTF-16 range for the currently visible page.
  Map<int, (int, int)> ranges(int page) {
    final out = <int, (int, int)>{};
    final ends = ordered;
    final index = _indices[page];
    if (ends == null || index == null) return out;
    final (a, b) = ends;
    if (page < a.page || page > b.page) return out;
    for (final f in index.streams[stream] ?? <DafTextFragment>[]) {
      final start = DafTextPosition(page, f.element, 0);
      final end = DafTextPosition(page, f.element, f.text.length);
      if (_compare(end, a) <= 0 || _compare(start, b) >= 0) continue;
      final lo = page == a.page && f.element == a.element ? a.offset : 0;
      final hi = page == b.page && f.element == b.element ? b.offset : f.text.length;
      if (hi > lo) out[f.element] = (lo, hi);
    }
    return out;
  }

  Future<String> selectedText() async {
    final ends = ordered;
    final selectedStream = stream;
    if (ends == null || selectedStream == null) return '';
    final (a, b) = ends;
    final parts = <String>[];
    for (var p = a.page; p <= b.page; p++) {
      final index = await _index(p);
      for (final f in index.streams[selectedStream] ?? <DafTextFragment>[]) {
        if (p == a.page && index.rank(f.element) < index.rank(a.element)) {
          continue;
        }
        if (p == b.page && index.rank(f.element) > index.rank(b.element)) {
          continue;
        }
        final lo = p == a.page && f.element == a.element ? a.offset : 0;
        final hi = p == b.page && f.element == b.element ? b.offset : f.text.length;
        if (hi > lo) parts.add(f.text.substring(lo, hi));
      }
    }
    return parts.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Exact source segments touched by the selection (or the clicked caret).
  /// Loading errors are propagated; callers must not silently use partial scope.
  Future<List<DafTextSource>> selectedSources() async {
    final ends = ordered;
    final selectedStream = stream;
    if (ends == null || selectedStream == null) return const [];
    final (a, b) = ends;
    final found = <String, DafTextSource>{};
    for (var p = a.page; p <= b.page; p++) {
      final index = await _index(p);
      for (final f in index.streams[selectedStream] ?? <DafTextFragment>[]) {
        if (p == a.page && index.rank(f.element) < index.rank(a.element)) {
          continue;
        }
        if (p == b.page && index.rank(f.element) > index.rank(b.element)) {
          continue;
        }
        final lo = p == a.page && f.element == a.element ? a.offset : 0;
        final hi = p == b.page && f.element == b.element ? b.offset : f.text.length;
        for (final span in f.sources) {
          final intersects = hi == lo ? span.start <= lo && lo < span.end : span.start < hi && lo < span.end;
          if (intersects && span.source.ref.isNotEmpty) {
            found[span.source.ref] = span.source;
          }
        }
      }
    }
    return found.values.toList();
  }

  void clear() {
    anchor = extent = null;
    stream = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _indices.clear();
    super.dispose();
  }
}
