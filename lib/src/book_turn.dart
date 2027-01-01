import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'book_turn_geometry.dart';
import 'book_turn_painter.dart';

class _TurnRequest {
  const _TurnRequest(this.forward, this.update, this.duration, {required this.animate});

  final bool forward, animate;
  final FutureOr<void> Function() update;
  final Duration? duration;
}

/// Keeps one animation active and collapses rapid requests to their latest target.
class DafBookTurnController {
  _DafBookTurnState? _state;
  Future<void>? _active;
  _TurnRequest? _latest;

  /// A turn is being prepared or animated.
  bool get isTurning => _active != null;

  /// The page is visibly moving. False while the turn is still being prepared.
  bool get isAnimating => _state?._animation.isAnimating ?? false;

  /// Turns to the spread that [update] shows.
  ///
  /// A request made while another turn is being prepared replaces its target, and the page turns once, to the latest
  /// one. A request made while the page is moving is applied after it lands, without an animation of its own; with
  /// [interrupt] the moving page lands at once and the request gets a full turn.
  ///
  /// When requests keep coming faster than a turn can be prepared, the preparation is given up and the spread that was
  /// reached is shown. The next request is then handled like one made while the page was moving.
  ///
  /// [duration] overrides [DafBookTurn.duration] for this turn.
  Future<void> turn({
    required bool forward,
    required FutureOr<void> Function() update,
    Duration? duration,
    bool interrupt = false,
  }) {
    final active = _active;
    if (active != null) {
      if (interrupt && isAnimating) finish();
      _latest = _TurnRequest(forward, update, duration, animate: interrupt);
      return active;
    }
    final done = Completer<void>();
    _active = done.future;
    unawaited(_run(_TurnRequest(forward, update, duration, animate: true), done));
    return done.future;
  }

  /// Lands the page at once. A turn that is still being prepared changes the spread without an animation, and so does a
  /// request already waiting for it. A later request with `interrupt` still gets its turn.
  void finish() {
    final waiting = _latest;
    if (waiting != null) _latest = _TurnRequest(waiting.forward, waiting.update, waiting.duration, animate: false);
    _state?._finish();
  }

  Future<void> _run(_TurnRequest first, Completer<void> done) async {
    Object? failure;
    StackTrace? failureStack;
    for (_TurnRequest? request = first; request != null; request = _takeLatest()) {
      // A failed target that was already replaced must not drop the one that replaced it.
      failure = failureStack = null;
      try {
        final state = _state;
        if (state == null || !request.animate) {
          await request.update();
        } else {
          await state._turn(request);
        }
      } catch (error, stack) {
        failure = error;
        failureStack = stack;
      }
    }
    _active = null;
    if (failure == null) {
      done.complete();
    } else {
      done.completeError(failure, failureStack);
    }
  }

  _TurnRequest? _takeLatest() {
    final latest = _latest;
    _latest = null;
    return latest;
  }
}

/// Animates a spread with the page-curl geometry used by the host PDF reader.
class DafBookTurn extends StatefulWidget {
  const DafBookTurn({
    super.key,
    required this.controller,
    required this.child,
    required this.paper,
    required this.shadow,
    required this.edge,
    this.enabled = true,
    this.duration = const Duration(milliseconds: 500),
    this.curve = Curves.easeOutCubic,
    this.spreadBounds,
    @visibleForTesting this.debugCapture,
  });

  final DafBookTurnController controller;
  final Widget child;
  final Color paper, shadow, edge;
  final bool enabled;
  final Duration duration;
  final Curve curve;
  final Rect? Function()? spreadBounds;
  final Future<ui.Image?> Function()? debugCapture;

  @override
  State<DafBookTurn> createState() => _DafBookTurnState();
}

class _DafBookTurnState extends State<DafBookTurn> with SingleTickerProviderStateMixin {
  /// The old snapshot covers the reader while a turn is prepared, and every request that joins prepares it again.
  /// Without a limit, a held key would keep the old spread on the screen until it is released.
  static const _maxJoined = 2;

  final _boundary = GlobalKey();
  late final AnimationController _animation = AnimationController(vsync: this);
  ui.Image? _before, _after;
  bool _forward = true, _skipAnimation = false;

  /// The size of the reader in the snapshots of this turn.
  Size? _viewport;
  Rect? _spreadRect;

  @override
  void initState() {
    super.initState();
    widget.controller._state = this;
  }

  @override
  void didUpdateWidget(DafBookTurn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      if (oldWidget.controller._state == this) {
        oldWidget.controller._state = null;
      }
      widget.controller._state = this;
    }
    if (!widget.enabled) _finish();
  }

  void _finish() {
    _skipAnimation = true;
    _animation.stop(canceled: false);
  }

  Future<ui.Image?> _capture() async {
    try {
      final capture = widget.debugCapture;
      if (capture == null) await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return null;
      final boundary = _boundary.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary || boundary.size.isEmpty) {
        return null;
      }
      _viewport ??= boundary.size;
      if (capture != null) return await capture();
      return await boundary.toImage(pixelRatio: math.min(View.of(context).devicePixelRatio, 1.5));
    } catch (error) {
      debugPrint('Page-turn snapshot unavailable: $error');
      return null;
    }
  }

  bool _sameCoordinateSystem(Rect? previous, Rect? current) {
    if (current?.isEmpty ?? false) return false;
    if (previous == null || current == null) return previous == current;
    return (previous.left - current.left).abs() < .5 &&
        (previous.top - current.top).abs() < .5 &&
        (previous.width - current.width).abs() < .5;
  }

  Future<void> _turn(_TurnRequest request) async {
    final update = request.update;
    // Read once: the reader can close while the target loads.
    final controller = widget.controller;
    if (!mounted || !widget.enabled || MediaQuery.disableAnimationsOf(context)) {
      await update();
      return;
    }
    _skipAnimation = false;
    _viewport = null;
    final beforeBounds = widget.spreadBounds?.call();
    final before = await _capture();
    if (!mounted) {
      before?.dispose();
      return;
    }
    if (_resized || !_sameCoordinateSystem(beforeBounds, widget.spreadBounds?.call())) {
      try {
        await update();
      } finally {
        before?.dispose();
      }
      return;
    }
    if (before != null) {
      setState(() {
        _before = before;
        _forward = request.forward;
        _spreadRect = beforeBounds;
        _animation.value = 0;
      });
    }
    try {
      var target = request;
      ui.Image? after;
      for (var joined = 0; ; joined++) {
        Object? failure;
        StackTrace? failureStack;
        try {
          await target.update();
        } catch (error, stack) {
          failure = error;
          failureStack = stack;
        }
        if (controller._latest == null) {
          if (failure != null) Error.throwWithStackTrace(failure, failureStack!);
          if (!_canAnimate(before)) return;
          after = await _capture();
          if (controller._latest == null) break;
          after?.dispose();
        }
        // Left to the controller, which runs it after the cover is removed.
        if (_skipAnimation || joined == _maxJoined) return;
        // The covered spread moves on to the latest target, so the page turns once and not to a spread already left.
        target = controller._takeLatest()!;
      }
      if (after == null) return;
      if (!_canAnimate(before)) {
        after.dispose();
        return;
      }
      setState(() {
        _after = after;
        _forward = target.forward;
      });
      _animation.value = 0;
      await _animation.animateTo(1, duration: target.duration ?? widget.duration).orCancel;
    } on TickerCanceled {
      // The reader closed while its spread was turning.
    } finally {
      if (mounted) {
        setState(() {
          _before = null;
          _after?.dispose();
          _after = null;
        });
        before?.dispose();
      }
    }
  }

  bool _canAnimate(ui.Image? before) =>
      mounted &&
      widget.enabled &&
      before != null &&
      !_skipAnimation &&
      !_resized &&
      _sameCoordinateSystem(_spreadRect, widget.spreadBounds?.call());

  bool get _resized {
    final boundary = _boundary.currentContext?.findRenderObject();
    return _viewport != null && boundary is RenderBox && boundary.size != _viewport;
  }

  /// The snapshots fit only the viewport they were taken in.
  void _checkViewport(Size size) {
    if (_viewport == size) return;
    _viewport = size;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _finish();
    });
  }

  @override
  void dispose() {
    if (widget.controller._state == this) widget.controller._state = null;
    _animation.dispose();
    _before?.dispose();
    _after?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      RepaintBoundary(key: _boundary, child: widget.child),
      if (widget.enabled && _before != null)
        Positioned.fill(
          child: IgnorePointer(
            child: LayoutBuilder(
              builder: (context, constraints) {
                _checkViewport(constraints.biggest);
                return AnimatedBuilder(
                  animation: _animation,
                  builder: (context, _) {
                    final before = _before!;
                    final rect = _spreadRect ?? Offset.zero & constraints.biggest;
                    final progress = widget.curve.transform(_animation.value);
                    final direction = _forward ? DafPageTurnDirection.next : DafPageTurnDirection.previous;
                    return Stack(
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: DafBookPageTurnBackgroundPainter(
                              snapshot: before,
                              targetSnapshot: _after,
                              spreadRect: rect,
                              progress: progress,
                              direction: direction,
                              shadowColor: widget.shadow,
                              edgeColor: widget.edge,
                            ),
                          ),
                        ),
                        Positioned.fromRect(
                          rect: rect,
                          child: CustomPaint(
                            painter: DafBookPageTurnPainter(
                              snapshot: before,
                              targetSnapshot: _after,
                              snapshotViewportRect: rect,
                              viewportLogicalSize: constraints.biggest,
                              progress: progress,
                              direction: direction,
                              pageBackColor: widget.paper,
                              shadowColor: widget.shadow,
                              edgeColor: widget.edge,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
    ],
  );
}
