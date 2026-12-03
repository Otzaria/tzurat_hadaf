import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Navigation for a vertically scrolling sequence of equal-height pages.
class DafContinuousController extends ChangeNotifier {
  _DafContinuousViewState? _state;

  bool get isAttached => _state?._scroll.hasClients ?? false;
  double get offset => isAttached ? _state!._scroll.offset : 0;
  bool get isPinching => _state?._pinchDistance != null;
  double pageOffset(int index) => _state?._metrics.start(index) ?? 0;

  /// Keeps the content at [viewportOffset] stationary during the next resize.
  void anchorResizeAt(double viewportOffset) {
    _state?._resizeAnchor = viewportOffset;
  }

  void jumpToPage(int index) => _state?._jumpToPage(index);

  void scrollBy(double distance) => _state?._scrollBy(distance);

  void _changed() => notifyListeners();
}

/// Lazily lays out pages in one vertical scroll view, retaining the reading
/// position when the viewport or page scale changes.
class DafContinuousView extends StatefulWidget {
  const DafContinuousView({
    super.key,
    required this.controller,
    required this.pageCount,
    required this.pageExtent,
    required this.pageBuilder,
    this.pageExtents,
    this.initialPage = 0,
    this.onPageChanged,
    this.onVisiblePagesChanged,
    this.onPinchUpdate,
  }) : assert(pageCount > 0),
       assert(pageExtent > 0),
       assert(initialPage >= 0 && initialPage < pageCount);

  final DafContinuousController controller;
  final int pageCount;
  final double pageExtent;

  /// Optional heights for individual pages, independent of the current page.
  final List<double>? pageExtents;
  final IndexedWidgetBuilder pageBuilder;
  final int initialPage;
  final ValueChanged<int>? onPageChanged;
  final ValueChanged<List<int>>? onVisiblePagesChanged;
  final void Function(Offset focalPoint, double factor)? onPinchUpdate;

  @override
  State<DafContinuousView> createState() => _DafContinuousViewState();
}

class _DafContinuousViewState extends State<DafContinuousView> {
  late _PageMetrics _metrics = _PageMetrics(widget);
  late final ScrollController _scroll = ScrollController(initialScrollOffset: _metrics.start(widget.initialPage))
    ..addListener(_onScroll);
  int? _reportedPage;
  String? _reportedRange;
  bool _reportScheduled = false;
  int _resizeRevision = 0;
  double? _pendingOffset;
  final _touches = <int, Offset>{};
  double? _pinchDistance, _resizeAnchor;

  void _touch(PointerEvent event, {bool remove = false}) {
    if (event.kind != PointerDeviceKind.touch || widget.onPinchUpdate == null) {
      return;
    }
    final wasPinching = _pinchDistance != null;
    if (remove) {
      _touches.remove(event.pointer);
    } else {
      _touches[event.pointer] = event.localPosition;
    }
    if (_touches.length >= 2) {
      final points = _touches.values.take(2).toList();
      final distance = (points[0] - points[1]).distance;
      final previous = _pinchDistance;
      _pinchDistance = distance;
      if (previous != null && previous > 0 && event is PointerMoveEvent) {
        widget.onPinchUpdate?.call((points[0] + points[1]) / 2, distance / previous);
      }
    } else {
      _pinchDistance = null;
    }
    if (wasPinching != (_pinchDistance != null)) setState(() {});
  }

  void _onScroll() {
    widget.controller._changed();
    _report();
  }

  @override
  void initState() {
    super.initState();
    widget.controller._state = this;
    _report();
  }

  @override
  void didUpdateWidget(DafContinuousView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      if (oldWidget.controller._state == this) {
        oldWidget.controller._state = null;
      }
      widget.controller._state = this;
    }
    final nextMetrics = _PageMetrics(widget);
    if (!_metrics.sameAs(nextMetrics) && _scroll.hasClients) {
      final pivot = _resizeAnchor ?? 0;
      _resizeAnchor = null;
      final anchor = _metrics.anchor((_pendingOffset ?? _scroll.offset) + pivot);
      final offset = nextMetrics.position(anchor) - pivot;
      _pendingOffset = offset;
      final revision = ++_resizeRevision;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || revision != _resizeRevision) return;
        _pendingOffset = null;
        _jumpToOffset(offset);
      });
    }
    _metrics = nextMetrics;
    _report();
  }

  void _jumpToOffset(double offset) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    _scroll.jumpTo(offset.clamp(position.minScrollExtent, position.maxScrollExtent));
    _report();
  }

  void _jumpToPage(int page) {
    final offset = _metrics.start(page.clamp(0, widget.pageCount - 1));
    final defer = _pendingOffset != null || !_scroll.hasClients;
    _pendingOffset = defer ? offset : null;
    final revision = ++_resizeRevision;
    if (!defer) {
      _jumpToOffset(offset);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && revision == _resizeRevision) {
          _pendingOffset = null;
          _jumpToOffset(offset);
        }
      });
    }
  }

  void _scrollBy(double distance) {
    if (!_scroll.hasClients) return;
    final offset = (_pendingOffset ?? _scroll.offset) + distance;
    final deferred = _pendingOffset != null;
    _pendingOffset = deferred ? offset : null;
    final revision = ++_resizeRevision;
    if (!deferred) {
      _jumpToOffset(offset);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || revision != _resizeRevision) return;
        _pendingOffset = null;
        _jumpToOffset(offset);
      });
    }
  }

  void _report() {
    if (_reportScheduled) return;
    _reportScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reportScheduled = false;
      if (!mounted || !_scroll.hasClients || _pendingOffset != null) return;
      final position = _scroll.position;
      if (!position.hasContentDimensions) return;
      final start = math.max(0.0, position.pixels);
      final end = math.min(_metrics.total, start + position.viewportDimension);
      final first = _metrics.pageAt(start);
      final last = _metrics.pageAt(math.max(start, end - 1e-6));
      final range = '$first:$last';
      if (_reportedRange != range) {
        _reportedRange = range;
        widget.onVisiblePagesChanged?.call([for (var i = first; i <= last; i++) i]);
      }
      var page = first;
      var largest = 0.0;
      for (var i = first; i <= last; i++) {
        final visible = math.min(end, _metrics.start(i + 1)) - math.max(start, _metrics.start(i));
        if (visible > largest) {
          page = i;
          largest = visible;
        }
      }
      if (_reportedPage != page) {
        _reportedPage = page;
        widget.onPageChanged?.call(page);
      }
    });
  }

  @override
  void dispose() {
    if (widget.controller._state == this) widget.controller._state = null;
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollMetricsNotification>(
    onNotification: (_) {
      _report();
      return false;
    },
    child: Listener(
      onPointerDown: _touch,
      onPointerMove: _touch,
      onPointerUp: (event) => _touch(event, remove: true),
      onPointerCancel: (event) => _touch(event, remove: true),
      child: ListView.builder(
        controller: _scroll,
        physics: _pinchDistance == null ? null : const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        itemCount: widget.pageCount,
        itemExtent: widget.pageExtents == null ? widget.pageExtent : null,
        itemExtentBuilder: widget.pageExtents == null ? null : (index, _) => _metrics.extent(index),
        itemBuilder: widget.pageBuilder,
      ),
    ),
  );
}

class _PageMetrics {
  _PageMetrics(DafContinuousView view) {
    final extents = view.pageExtents;
    assert(extents == null || extents.length == view.pageCount);
    for (var i = 0; i < view.pageCount; i++) {
      final height = extents?[i] ?? view.pageExtent;
      assert(height.isFinite && height > 0);
      _starts.add(_starts.last + height);
    }
  }
  final _starts = <double>[0];
  double get total => _starts.last;
  double start(int index) => _starts[index];
  double extent(int index) => start(index + 1) - start(index);
  bool sameAs(_PageMetrics other) {
    if (_starts.length != other._starts.length) return false;
    for (var i = 0; i < _starts.length; i++) {
      if ((_starts[i] - other._starts[i]).abs() > 1e-6) return false;
    }
    return true;
  }

  int pageAt(double offset) {
    var lo = 0, hi = _starts.length - 2;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (start(mid) <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  double anchor(double offset) {
    final page = pageAt(offset);
    return page + (offset - start(page)) / extent(page);
  }

  double position(double anchor) {
    final page = anchor.floor().clamp(0, _starts.length - 2);
    return start(page) + (anchor - page) * extent(page);
  }
}
