import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import 'database.dart' if (dart.library.js_interop) 'database_web.dart';
import 'model.dart';
import 'prepared_page.dart';
import 'style.dart';

/// Loads page number [index] of a sequence (0-based).
typedef DafPageLoader = Future<DafPage> Function(int index);

/// Runs one slice of the cache's background work later on the UI isolate. The
/// returned future completes when the task has run. The default runs it as a plain
/// event-loop task (a zero-length timer): it makes progress during animations, a
/// slice is short (see [DafPageCache.sliceMicros]), and nothing spins while waiting.
/// Tests or hosts with their own scheduling can pass another runner.
typedef DafTaskRunner = Future<void> Function(void Function() task);

Future<void> _eventLoopRunner(void Function() task) => Future<void>(task);

class _Entry {
  _Entry(this.gen) {
    // errors reach whoever awaits get(); nobody listening is not an error
    completer.future.ignore();
  }
  final int gen;
  final completer = Completer<DafPreparedPage>();
  DafPreparedPage? page;
  bool urgent = false;

  /// Loaded: its layout or paragraphs are being worked on.
  bool working = false;
}

/// Prepares the pages around the current one ahead of time and frees the rest.
///
/// For each page in [focus] ± [radius]: load (off the UI isolate), decide the layout,
/// build the paragraphs and (under Impeller) record the drawing, on the UI isolate in
/// slices of at most about [sliceMicros] each, run by [taskRunner] after any frame
/// already scheduled, so flipping to a prepared page only paints it. Pages that leave
/// the window are disposed after the next frame. The cache notifies its listeners when
/// a page becomes ready.
///
/// A [style] change keeps showing the old pages ([peek]) until each new one is ready,
/// so a theme switch does not flicker.
///
/// Memory budget: at most `2 * radius + 1` pages are kept (fewer with [maxPages]).
/// A prepared page holds about 6 MB (measured: 28 KB per line, see
/// [DafPreparedPage.estimatedBytes]); [estimatedBytes] sums the cached pages. The
/// default radius 1 keeps 3 pages (about 19 MB).
class DafPageCache extends ChangeNotifier {
  DafPageCache({
    required this.length,
    required this.loader,
    DafStyle style = const DafStyle(),
    this.layoutWidth = kDafLayoutWidth,
    this.radius = 1,
    this.maxPages,
    this.sliceMicros = 4000,
    this.urgentSliceMicros = 8000,
    this.recordDrawing,
    DafTaskRunner? taskRunner,
  }) : assert(radius >= 0),
       taskRunner = taskRunner ?? _eventLoopRunner,
       assert(maxPages == null || maxPages >= 1),
       _style = style; // ignore: prefer_initializing_formals

  /// A cache over [refs] of [db].
  factory DafPageCache.forDatabase(
    DafDatabase db,
    List<DafPageRef> refs, {
    DafStyle style = const DafStyle(),
    double layoutWidth = kDafLayoutWidth,
    int radius = 1,
    int? maxPages,
    int sliceMicros = 4000,
    int urgentSliceMicros = 8000,
    bool? recordDrawing,
    DafTaskRunner? taskRunner,
  }) => DafPageCache(
    length: refs.length,
    loader: (i) => db.load(refs[i]),
    style: style,
    layoutWidth: layoutWidth,
    radius: radius,
    maxPages: maxPages,
    sliceMicros: sliceMicros,
    urgentSliceMicros: urgentSliceMicros,
    recordDrawing: recordDrawing,
    taskRunner: taskRunner,
  );

  /// Number of pages in the sequence.
  final int length;
  final DafPageLoader loader;
  final double layoutWidth;

  /// How many neighbours on each side are kept prepared.
  final int radius;

  /// The most pages kept prepared at once (null: `2 * radius + 1`). When the window
  /// around the current page (plus pages requested with [get]) would hold more, the
  /// pages farthest from the current one are freed (or not prefetched).
  final int? maxPages;

  /// The longest idle-time slice of preparation work, in microseconds (one element
  /// is never split, so a slice can run a little over).
  final int sliceMicros;

  /// The longest slice of work on a page asked for with [get] or [focus]: such slices run first, back
  /// to back, and a frame can run between two of them.
  final int urgentSliceMicros;

  /// Whether prepared pages also get their drawing recorded in idle time
  /// ([DafPreparedPage.prepareDrawing]); null: only under Impeller, where recording
  /// text in the frame is expensive. Under Skia, painting the paragraphs directly costs
  /// about half a millisecond more per flip frame and keeps less memory.
  final bool? recordDrawing;

  /// Runs the background slices (see [DafTaskRunner]).
  final DafTaskRunner taskRunner;

  bool get _record => recordDrawing ?? ui.ImageFilter.isShaderFilterSupported; // true only under Impeller

  /// The effective page budget.
  int get budget => maxPages ?? 2 * radius + 1;

  /// Number of pages currently prepared and held (including old-style pages still
  /// shown during a style change).
  int get preparedCount => _entries.values.where((e) => e.page != null).length + _stale.length;

  /// Estimated memory held by the prepared pages, in bytes.
  int get estimatedBytes =>
      _entries.values.fold(0, (a, e) => a + (e.page?.estimatedBytes ?? 0)) +
      _stale.values.fold(0, (a, p) => a + p.estimatedBytes);

  DafStyle _style;
  int _gen = 0;
  int _focus = 0;
  int _visibleFirst = 0, _visibleLast = 0;
  bool _disposed = false;
  final _entries = <int, _Entry>{};

  /// Pages of the previous style, shown until their replacement is ready.
  final _stale = <int, DafPreparedPage>{};

  /// Errors of the last attempt per page (cleared when the page is requested again).
  final errors = <int, Object>{};

  DafStyle get style => _style;

  /// Changing the style rebuilds every cached page; [peek] returns the old one until the new is ready.
  /// A change of colors or [DafStyle.showPageBorder] only keeps the layout and rebuilds the paragraphs.
  set style(DafStyle s) {
    if (s == _style || _disposed) return;
    _style = s;
    _gen++;
    final unfinished = <_Entry>[];
    final replaced = <DafPreparedPage>[];
    _entries.forEach((i, e) {
      final p = e.page;
      if (p == null) {
        unfinished.add(e);
      } else {
        final older = _stale[i];
        if (older != null) replaced.add(older);
        _stale[i] = p;
      }
    });
    _entries.clear();
    _disposeLater(unfinished);
    _disposePagesLater(replaced);
    _urgentMayBeDone();
    focusRange(_visibleFirst, _visibleLast, current: _focus);
    notifyListeners();
  }

  /// Whether [peek] at [index] returns a page of the previous style (a style change
  /// is still being applied there).
  bool isStale(int index) => _entries[index]?.page == null && _stale.containsKey(index);

  int get current => _focus;

  /// The prepared page at [index], or null if it is not ready yet. During a style
  /// change this can be the page in the previous style ([isStale]).
  DafPreparedPage? peek(int index) => _entries[index]?.page ?? _stale[index];

  /// Makes [index] the current page: it is prepared first, without waiting for idle
  /// time; its neighbours follow in idle time; pages outside the window are freed.
  void focus(int index) {
    focusRange(index, index, current: index);
  }

  /// Keeps every visible page prepared before prefetching its neighbours. A visible range larger
  /// than [budget] is cut to the [budget] pages around [current].
  void focusRange(int first, int last, {int? current}) {
    if (_disposed) return;
    if (length == 0) return;
    first = first.clamp(0, length - 1);
    last = last.clamp(first, length - 1);
    if (last - first + 1 > budget) {
      final at = (current ?? first).clamp(first, last);
      final lo = (at - (budget - 1) ~/ 2).clamp(first, last - budget + 1);
      first = lo;
      last = lo + budget - 1;
    }
    _visibleFirst = first;
    _visibleLast = last;
    _focus = (current ?? first).clamp(first, last);
    final lo = first - radius, hi = last + radius;
    final gone = <_Entry>[];
    _entries.removeWhere((i, e) {
      if (i >= lo && i <= hi) return false;
      gone.add(e);
      return true;
    });
    _disposeLater(gone);
    _urgentMayBeDone();
    final staleGone = <DafPreparedPage>[];
    _stale.removeWhere((i, p) {
      if (i >= lo && i <= hi) return false;
      staleGone.add(p);
      return true;
    });
    _disposePagesLater(staleGone);
    if (length == 0) return;
    get(_focus);
    for (var i = first; i <= last; i++) {
      if (i != _focus) get(i);
    }
    // nearest first; forward before backward
    for (var d = 1; d <= radius; d++) {
      for (final i in [last + d, first - d]) {
        if (i < 0 || i >= length) continue;
        if (!_entries.containsKey(i) && _entries.length >= budget) continue;
        _ensure(i, urgent: false);
      }
    }
  }

  /// Frees the entries farthest from the current page until the budget holds.
  void _trim(int protect) {
    if (_entries.length <= budget) return;
    final keys = _entries.keys.toList()..sort((a, b) => (b - _focus).abs().compareTo((a - _focus).abs()));
    final gone = <_Entry>[];
    for (final k in keys) {
      if (_entries.length <= budget) break;
      if (k == _focus || k == protect || (k >= _visibleFirst && k <= _visibleLast)) {
        continue;
      }
      gone.add(_entries.remove(k)!);
    }
    _disposeLater(gone);
    _urgentMayBeDone();
  }

  /// The prepared page at [index], preparing it now if needed (not in idle time).
  /// The page stays cached only while it is inside the window around [current].
  Future<DafPreparedPage> get(int index) {
    RangeError.checkValidIndex(index, this, 'index', length);
    final e = _ensure(index, urgent: true);
    return e.completer.future;
  }

  _Entry _ensure(int index, {required bool urgent}) {
    final have = _entries[index];
    if (have != null) {
      if (urgent && !have.urgent) {
        have.urgent = true;
        // it may be waiting behind the other urgent pages: it is one of them now
        _urgentMayBeDone(force: true);
      }
      return have;
    }
    errors.remove(index);
    final e = _Entry(_gen)..urgent = urgent;
    _entries[index] = e;
    _run(index, e);
    _trim(index);
    return e;
  }

  bool _alive(int index, _Entry e) => !_disposed && e.gen == _gen && identical(_entries[index], e);

  /// Runs [f] now for an urgent entry, else through [taskRunner]. With [afterFrame],
  /// a frame that is already scheduled (the flip that asked for this page) is let
  /// through first (waiting at most 100 ms for it).
  Future<T> _step<T>(_Entry e, T Function() f, {bool afterFrame = false}) async {
    if (e.urgent) return f();
    if (afterFrame && !_disposed) {
      final sb = SchedulerBinding.instance;
      if (sb.hasScheduledFrame) {
        final c = Completer<void>();
        void done([Object? _]) {
          if (!c.isCompleted) c.complete();
        }

        final t = Timer(const Duration(milliseconds: 100), done);
        sb.endOfFrame.then(done);
        await c.future;
        t.cancel();
      }
    }
    if (e.urgent || _disposed) return f();
    late T out;
    Object? err;
    StackTrace? st;
    await taskRunner(() {
      try {
        out = f();
      } catch (x, s) {
        err = x;
        st = s;
      }
    });
    if (err != null) Error.throwWithStackTrace(err!, st!);
    return out;
  }

  /// Runs [work] (true when done) in slices until done (true) or the entry dies (false). Urgent
  /// entries' slices run first; the others wait until no urgent page is being prepared.
  Future<bool> _slices(int index, _Entry e, bool Function(int? budget) work) async {
    var first = true;
    while (true) {
      final bool done;
      if (e.urgent) {
        // a frame may run between two slices, not inside one
        if (!first) await Future<void>(() {});
        if (!_alive(index, e)) return false;
        done = work(urgentSliceMicros);
      } else {
        await _urgentDone(e);
        if (!_alive(index, e)) return false;
        done = await _step(e, () => work(e.urgent ? urgentSliceMicros : sliceMicros), afterFrame: first);
      }
      first = false;
      if (!_alive(index, e)) return false;
      if (done) return true;
    }
  }

  /// Whether an urgent page (asked for with [get]) is being prepared; one still loading does not count.
  bool get _urgentBusy => _entries.values.any((e) => e.urgent && e.working && e.page == null && e.gen == _gen);
  Completer<void>? _urgentIdle;

  /// Completes when no urgent page is being prepared, or when [e] itself becomes urgent.
  Future<void> _urgentDone(_Entry e) async {
    while (!_disposed && !e.urgent && _urgentBusy) {
      await (_urgentIdle ??= Completer<void>()).future;
    }
  }

  /// Lets the waiting background work go on once the last urgent page is ready or gone ([force]: wakes
  /// the waiters to look again, e.g. when one of them became urgent).
  void _urgentMayBeDone({bool force = false}) {
    final c = _urgentIdle;
    if (c == null || (!force && !_disposed && _urgentBusy)) return;
    _urgentIdle = null;
    c.complete();
  }

  Future<void> _run(int index, _Entry e) async {
    final style = _style;
    // a page shown in the previous style keeps its layout when only the colors changed
    final restyled = _stale[index];
    DafPreparedPage? built;
    LayoutJob? lj;
    try {
      final PrepareJob pj;
      if (restyled != null && restyled.layoutWidth == layoutWidth && dafSameLayout(restyled.style, style)) {
        e.working = true;
        pj = PrepareJob.restyle(restyled, style);
      } else {
        final page = await loader(index);
        if (!_alive(index, e)) return _drop(e);
        e.working = true;
        final job = lj = LayoutJob(page, style, layoutWidth);
        if (!await _slices(index, e, job.decideSome)) {
          job.dispose();
          return _drop(e);
        }
        pj = PrepareJob(job.layout);
      }
      lj = null;
      final prepared = built = pj.page;
      if (!await _slices(index, e, pj.buildSome)) {
        prepared.dispose();
        return _drop(e);
      }
      // the current page is shown at once; its drawing is recorded in idle time
      if (_record && !e.urgent && !await _slices(index, e, prepared.recordSome)) {
        prepared.dispose();
        return _drop(e);
      }
      e.page = prepared;
      e.completer.complete(prepared);
      _urgentMayBeDone();
      final old = _stale.remove(index);
      if (old != null) _disposePagesLater([old]);
      notifyListeners();
      if (_record && e.urgent && !prepared.isDrawingPrepared) {
        e.urgent = false;
        await _slices(index, e, prepared.recordSome);
      }
    } catch (err, st) {
      lj?.dispose();
      if (built != null && e.page == null) built.dispose();
      if (_alive(index, e)) {
        _entries.remove(index);
        final old = _stale.remove(index);
        final shown = e.page;
        _disposePagesLater([?old, ?shown]);
        errors[index] = err;
        _urgentMayBeDone();
        if (!_disposed) notifyListeners();
      }
      if (!e.completer.isCompleted) e.completer.completeError(err, st);
    }
  }

  void _drop(_Entry e) {
    _urgentMayBeDone();
    if (!e.completer.isCompleted) {
      e.completer.completeError(StateError('page left the cache before it was ready'));
    }
  }

  void _disposeLater(List<_Entry> entries) {
    if (entries.isEmpty) return;
    void run() {
      for (final e in entries) {
        e.page?.dispose();
        _drop(e);
      }
    }

    if (_disposed) return run();
    SchedulerBinding.instance.addPostFrameCallback((_) => run());
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  void _disposePagesLater(List<DafPreparedPage> pages) {
    if (pages.isEmpty) return;
    void run() {
      for (final p in pages) {
        p.dispose();
      }
    }

    if (_disposed) return run();
    SchedulerBinding.instance.addPostFrameCallback((_) => run());
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _disposed = true;
    _urgentMayBeDone();
    for (final p in _stale.values) {
      p.dispose();
    }
    _stale.clear();
    for (final e in _entries.values) {
      e.page?.dispose();
      _drop(e);
    }
    _entries.clear();
    super.dispose();
  }
}
