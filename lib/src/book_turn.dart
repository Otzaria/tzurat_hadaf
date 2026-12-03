import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'book_turn_geometry.dart';
import 'book_turn_painter.dart';

/// Keeps one animation active and collapses rapid requests to their latest target.
class DafBookTurnController {
  _DafBookTurnState? _state;
  Future<void>? _active;
  FutureOr<void> Function()? _latestUpdate;
  bool get isTurning => _active != null;

  Future<void> turn({required bool forward, required FutureOr<void> Function() update}) {
    final active = _active;
    if (active != null) {
      _latestUpdate = update;
      return active;
    }
    final done = Completer<void>();
    _active = done.future;
    unawaited(() async {
      Object? failure;
      StackTrace? failureStack;
      try {
        final state = _state;
        if (state == null) {
          await update();
        } else {
          await state._turn(forward: forward, update: update);
        }
      } catch (error, stack) {
        failure = error;
        failureStack = stack;
      }
      try {
        // Finish a burst at its latest target without replaying more animations.
        while (_latestUpdate != null) {
          final latest = _latestUpdate!;
          _latestUpdate = null;
          await latest();
        }
      } catch (error, stack) {
        failure = error;
        failureStack = stack;
      } finally {
        _active = null;
        _latestUpdate = null;
      }
      if (failure == null) {
        done.complete();
      } else {
        done.completeError(failure, failureStack);
      }
    }());
    return done.future;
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
    this.spreadBounds,
    @visibleForTesting this.debugCapture,
  });

  final DafBookTurnController controller;
  final Widget child;
  final Color paper, shadow, edge;
  final bool enabled;
  final Duration duration;
  final Rect? Function()? spreadBounds;
  final Future<ui.Image?> Function()? debugCapture;

  @override
  State<DafBookTurn> createState() => _DafBookTurnState();
}

class _DafBookTurnState extends State<DafBookTurn> with SingleTickerProviderStateMixin {
  final _boundary = GlobalKey();
  late final AnimationController _animation = AnimationController(vsync: this, duration: widget.duration);
  ui.Image? _before, _after;
  bool _forward = true;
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
    _animation.duration = widget.duration;
  }

  Future<ui.Image?> _capture() async {
    try {
      final capture = widget.debugCapture;
      if (capture != null) return await capture();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return null;
      final boundary = _boundary.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary || boundary.size.isEmpty) {
        return null;
      }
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

  Future<void> _turn({required bool forward, required FutureOr<void> Function() update}) async {
    if (!mounted || !widget.enabled || MediaQuery.disableAnimationsOf(context)) {
      await update();
      return;
    }
    final beforeBounds = widget.spreadBounds?.call();
    final before = await _capture();
    if (!mounted) {
      before?.dispose();
      return;
    }
    if (!_sameCoordinateSystem(beforeBounds, widget.spreadBounds?.call())) {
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
        _forward = forward;
        _spreadRect = beforeBounds;
        _animation.value = 0;
      });
    }
    try {
      await update();
      if (!mounted || !widget.enabled || before == null) return;
      if (!_sameCoordinateSystem(_spreadRect, widget.spreadBounds?.call())) {
        return;
      }
      final after = await _capture();
      if (!mounted || !widget.enabled || !_sameCoordinateSystem(_spreadRect, widget.spreadBounds?.call())) {
        after?.dispose();
        return;
      }
      if (after == null) return;
      setState(() => _after = after);
      await _animation.forward(from: 0).orCancel;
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
              builder: (context, constraints) => AnimatedBuilder(
                animation: _animation,
                builder: (context, _) {
                  final before = _before!;
                  final rect = _spreadRect ?? Offset.zero & constraints.biggest;
                  final progress = Curves.easeOutCubic.transform(_animation.value);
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
              ),
            ),
          ),
        ),
    ],
  );
}
