import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'package:tzurat_hadaf/src/book_turn_geometry.dart';
import 'package:tzurat_hadaf/src/book_turn_painter.dart';

void main() {
  test('rapid requests retain only the latest absolute target', () async {
    final controller = DafBookTurnController();
    final gate = Completer<void>();
    final updates = <int>[];
    final first = controller.turn(
      forward: true,
      update: () async {
        updates.add(0);
        await gate.future;
      },
    );
    final requests = [first];
    for (var target = 1; target <= 40; target++) {
      final index = target;
      requests.add(controller.turn(forward: true, update: () => updates.add(index)));
    }
    requests.add(controller.turn(forward: false, update: () => updates.add(17)));
    gate.complete();
    await Future.wait(requests);
    expect(updates, [0, 17]);
    await controller.turn(forward: true, update: () => updates.add(18));
    expect(updates, [0, 17, 18]);
  });

  testWidgets('a spread inside margins animates in one coordinate system', (tester) async {
    Future<ui.Image> frame(Color color) async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 800, 600), Paint()..color = color);
      final picture = recorder.endRecording();
      final image = await picture.toImage(800, 600);
      picture.dispose();
      return image;
    }

    final frames = (await tester.runAsync(
      () async => [await frame(const Color(0xff334455)), await frame(const Color(0xffddeeff))],
    ))!;
    final controller = DafBookTurnController();
    var captures = 0, updates = 0;
    var bounds = const Rect.fromLTWH(150, 50, 500, 450);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.rtl,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: DafBookTurn(
            controller: controller,
            paper: const Color(0xffffffff),
            shadow: const Color(0xff000000),
            edge: const Color(0xff777777),
            spreadBounds: () => bounds,
            debugCapture: () async => frames[captures++],
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    final turn = controller.turn(
      forward: true,
      update: () {
        updates++;
        bounds = const Rect.fromLTWH(150, 50, 500, 455);
      },
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(captures, 2);
    expect(find.byType(CustomPaint), findsNWidgets(2));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    await turn;
    expect(updates, 1);
    expect(find.byType(CustomPaint), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('bounds changing during initial capture skip the stale curl', (tester) async {
    final image = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 1, 1), Paint()..color = const Color(0xff334455));
      final picture = recorder.endRecording();
      final result = await picture.toImage(1, 1);
      picture.dispose();
      return result;
    }))!;
    final controller = DafBookTurnController();
    final initialCapture = Completer<ui.Image?>();
    var bounds = const Rect.fromLTWH(150, 50, 500, 450);
    var captures = 0, updates = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.rtl,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: DafBookTurn(
            controller: controller,
            paper: const Color(0xffffffff),
            shadow: const Color(0xff000000),
            edge: const Color(0xff777777),
            spreadBounds: () => bounds,
            debugCapture: () {
              captures++;
              return captures == 1 ? initialCapture.future : Future.value(image.clone());
            },
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    var completed = false;
    Object? failure;
    final turn = controller
        .turn(forward: true, update: () => updates++)
        .then<void>(
          (_) => completed = true,
          onError: (Object error, StackTrace stack) {
            failure = error;
            completed = true;
          },
        );
    await tester.pump();
    expect(captures, 1);
    expect(updates, 0);
    expect(initialCapture.isCompleted, isFalse);
    expect(completed, isFalse);
    expect(image.debugDisposed, isFalse);

    bounds = const Rect.fromLTWH(100, 50, 600, 450);
    initialCapture.complete(image);
    await tester.pump();
    expect(completed, isTrue);
    await turn;
    expect(failure, isNull);
    expect(updates, 1);
    expect(captures, 1);
    expect(find.byType(CustomPaint), findsNothing);
    expect(image.debugDisposed, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('bounds changing during target capture cancel the stale curl', (tester) async {
    Future<ui.Image> frame() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 1, 1), Paint()..color = const Color(0xff334455));
      final picture = recorder.endRecording();
      final image = await picture.toImage(1, 1);
      picture.dispose();
      return image;
    }

    final frames = (await tester.runAsync(() async => [await frame(), await frame()]))!;
    final controller = DafBookTurnController();
    final targetCapture = Completer<ui.Image?>();
    var bounds = const Rect.fromLTWH(150, 50, 500, 450);
    var captures = 0, updates = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.rtl,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: DafBookTurn(
            controller: controller,
            paper: const Color(0xffffffff),
            shadow: const Color(0xff000000),
            edge: const Color(0xff777777),
            spreadBounds: () => bounds,
            debugCapture: () {
              captures++;
              return captures == 1 ? Future.value(frames.first) : targetCapture.future;
            },
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    var completed = false;
    Object? failure;
    final turn = controller
        .turn(forward: true, update: () => updates++)
        .then<void>(
          (_) => completed = true,
          onError: (Object error, StackTrace stack) {
            failure = error;
            completed = true;
          },
        );
    await tester.pump();
    expect(captures, 2);
    expect(updates, 1);
    expect(completed, isFalse);
    expect(targetCapture.isCompleted, isFalse);
    expect(frames.map((image) => image.debugDisposed), [false, false]);

    // The update kept its bounds; the coordinate system changes during capture.
    bounds = const Rect.fromLTWH(100, 50, 600, 450);
    targetCapture.complete(frames.last);
    await tester.pump();
    expect(completed, isTrue);
    await turn;
    expect(failure, isNull);
    expect(updates, 1);
    expect(find.byType(CustomPaint), findsNothing);
    expect(frames.map((image) => image.debugDisposed), [true, true]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a snapshot failure still changes the live spread exactly once', (tester) async {
    final controller = DafBookTurnController();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.rtl,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: DafBookTurn(
            controller: controller,
            paper: const Color(0xffffffff),
            shadow: const Color(0xff000000),
            edge: const Color(0xff777777),
            debugCapture: () => Future.error(StateError('snapshot failed')),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    var updates = 0;
    final turn = controller.turn(
      forward: true,
      update: () {
        updates++;
      },
    );
    await tester.pump();
    await turn;
    expect(updates, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  test('book curl lands at the opposite edge in both directions', () {
    for (final left in [true, false]) {
      final first = PageTurnGeometry.compute(spineX: 300, pageWidth: 300, height: 400, progress: 0, turnLeftPage: left);
      final last = PageTurnGeometry.compute(spineX: 300, pageWidth: 300, height: 400, progress: 1, turnLeftPage: left);
      expect(first.freeEdgeX, closeTo(left ? 0 : 600, .001));
      expect(last.freeEdgeX, closeTo(left ? 600 : 0, .001));
      expect(first.shadeStrength, 0);
      expect(last.shadeStrength, closeTo(0, .001));
    }
  });

  testWidgets('turns serialize updates and respect reduced motion', (tester) async {
    final controller = DafBookTurnController();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.rtl,
        child: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: DafBookTurn(
            controller: controller,
            paper: const Color(0xffffffff),
            shadow: const Color(0xff000000),
            edge: const Color(0xff777777),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    final updates = <int>[];
    final gate = Completer<void>();
    final first = controller.turn(
      forward: true,
      update: () async {
        updates.add(1);
        await gate.future;
      },
    );
    final second = controller.turn(forward: true, update: () => updates.add(2));
    await tester.pump();
    expect(updates, [1]);
    gate.complete();
    await tester.pump();
    await Future.wait([first, second]);
    expect(updates, [1, 2]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  group('a turn in progress', () {
    late DafBookTurnController controller;
    late List<ui.Image> images;
    late List<int> updates;
    late int shown;
    late StateSetter rebuild;
    Completer<void>? holdCapture;

    Future<ui.Image> frame() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 80, 60), Paint());
      final picture = recorder.endRecording();
      final image = await picture.toImage(80, 60);
      picture.dispose();
      return image;
    }

    Future<void> pump(
      WidgetTester tester, {
      bool enabled = true,
      Size size = const Size(800, 600),
      int snapshots = 24,
      Curve curve = Curves.easeOutCubic,
    }) async {
      final spare = (await tester.runAsync(() async => [for (var i = 0; i < snapshots; i++) await frame()]))!;
      addTearDown(() {
        for (final image in spare) {
          image.dispose();
        }
      });
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.rtl,
          child: Center(
            child: SizedBox.fromSize(
              size: size,
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return DafBookTurn(
                    controller: controller,
                    enabled: enabled,
                    duration: const Duration(milliseconds: 800),
                    curve: curve,
                    paper: const Color(0xffffffff),
                    shadow: const Color(0xff000000),
                    edge: const Color(0xff777777),
                    debugCapture: () async {
                      await holdCapture?.future;
                      final image = spare.removeLast();
                      images.add(image);
                      return image;
                    },
                    child: const SizedBox.expand(),
                  );
                },
              ),
            ),
          ),
        ),
      );
    }

    setUp(() {
      controller = DafBookTurnController();
      images = [];
      updates = [];
      shown = 0;
      holdCapture = null;
    });

    void Function() to(int target) => () {
      updates.add(target);
      shown = target;
    };

    Finder curl() => find.descendant(of: find.byType(DafBookTurn), matching: find.byType(CustomPaint));

    Future<void> start(WidgetTester tester) async {
      await tester.pump();
      await tester.pump();
      expect(controller.isAnimating, isTrue);
    }

    void expectSettled(WidgetTester tester) {
      expect(controller.isTurning, isFalse);
      expect(controller.isAnimating, isFalse);
      expect(curl(), findsNothing);
      expect(images.every((image) => image.debugDisposed), isTrue, reason: 'every snapshot is released');
      expect(tester.takeException(), isNull);
    }

    testWidgets('an interrupting request lands it and gets a full turn', (tester) async {
      await pump(tester);
      final first = controller.turn(forward: true, update: to(1));
      await start(tester);
      await tester.pump(const Duration(milliseconds: 200));
      final second = controller.turn(forward: true, update: to(2), interrupt: true);
      expect(controller.isAnimating, isFalse, reason: 'landed at once');
      await start(tester);
      expect(updates, [1, 2]);
      await tester.pump(const Duration(milliseconds: 780));
      expect(controller.isAnimating, isTrue, reason: 'the second turn runs its whole length');
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump();
      await Future.wait([first, second]);
      expect(shown, 2);
      expectSettled(tester);
    });

    testWidgets('a chain of interruptions changes every spread once, in order', (tester) async {
      await pump(tester);
      final all = [controller.turn(forward: true, update: to(1))];
      for (var target = 2; target <= 6; target++) {
        await start(tester);
        await tester.pump(const Duration(milliseconds: 60));
        all.add(controller.turn(forward: target.isEven, update: to(target), interrupt: true));
      }
      await start(tester);
      await tester.pump(const Duration(milliseconds: 820));
      await tester.pump();
      await Future.wait(all);
      expect(updates, [1, 2, 3, 4, 5, 6]);
      expectSettled(tester);
    });

    testWidgets('without interrupt the request waits and has no turn of its own', (tester) async {
      await pump(tester);
      final first = controller.turn(forward: true, update: to(1));
      await start(tester);
      final second = controller.turn(forward: true, update: to(2));
      expect(controller.isAnimating, isTrue);
      await tester.pump(const Duration(milliseconds: 820));
      await tester.pump();
      await Future.wait([first, second]);
      expect(updates, [1, 2]);
      expect(images, hasLength(2), reason: 'one turn, two snapshots');
      expectSettled(tester);
    });

    testWidgets('a request while it is prepared makes one turn to the latest target', (tester) async {
      await pump(tester);
      final gate = Completer<void>();
      final first = controller.turn(
        forward: true,
        update: () async {
          updates.add(1);
          await gate.future;
        },
      );
      await tester.pump();
      expect(controller.isTurning, isTrue);
      expect(controller.isAnimating, isFalse);
      controller.turn(forward: true, update: to(2), interrupt: true);
      final last = controller.turn(forward: false, update: to(3), interrupt: true);
      gate.complete();
      await start(tester);
      await tester.pump(const Duration(milliseconds: 820));
      await tester.pump();
      await Future.wait([first, last]);
      expect(updates, [1, 3]);
      expect(images, hasLength(2), reason: 'one turn, two snapshots');
      expectSettled(tester);
    });

    for (final second in [false, true]) {
      testWidgets('a request during the ${second ? 'second' : 'first'} snapshot joins the turn', (tester) async {
        await pump(tester);
        final gate = Completer<void>();
        if (!second) holdCapture = gate;
        final first = controller.turn(
          forward: true,
          update: () {
            to(1)();
            if (second) holdCapture = gate;
          },
        );
        await tester.pump();
        await tester.pump();
        expect(controller.isAnimating, isFalse);
        final last = controller.turn(forward: true, update: to(2), interrupt: true);
        holdCapture = null;
        gate.complete();
        await start(tester);
        await tester.pump(const Duration(milliseconds: 820));
        await tester.pump();
        await Future.wait([first, last]);
        expect(updates, [1, 2]);
        expect(images, hasLength(second ? 3 : 2), reason: 'a snapshot of a spread already left is taken again');
        expectSettled(tester);
      });
    }

    testWidgets('a failed target that was replaced does not drop its replacement', (tester) async {
      await pump(tester);
      final gate = Completer<void>();
      final turn = controller.turn(forward: true, update: () => gate.future);
      await tester.pump();
      controller.turn(forward: true, update: to(2));
      gate.completeError(StateError('page 1'));
      await start(tester);
      await tester.pump(const Duration(milliseconds: 820));
      await tester.pump();
      await turn;
      expect(updates, [2]);
      expectSettled(tester);
    });

    testWidgets('a failure of the last target reaches the caller and ends the turn', (tester) async {
      await pump(tester);
      final turn = controller.turn(forward: true, update: () => throw StateError('page 1'));
      final failed = expectLater(turn, throwsStateError);
      await tester.pump();
      await tester.pump();
      await failed;
      expectSettled(tester);
    });

    testWidgets('its own duration survives a rebuild during the update', (tester) async {
      await pump(tester);
      final turn = controller.turn(
        forward: true,
        duration: const Duration(milliseconds: 300),
        // The reader rebuilds inside every update.
        update: () => rebuild(() {}),
      );
      await start(tester);
      await tester.pump(const Duration(milliseconds: 280));
      expect(controller.isAnimating, isTrue);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump();
      await turn;
      expectSettled(tester);
    });

    testWidgets('finish lands it, and while it is prepared leaves out the animation', (tester) async {
      await pump(tester);
      final moving = controller.turn(forward: true, update: to(1));
      await start(tester);
      controller.finish();
      await tester.pump();
      await moving;
      expectSettled(tester);
      final prepared = controller.turn(forward: true, update: to(2));
      controller.finish();
      await tester.pump();
      await tester.pump();
      await prepared;
      expect(shown, 2);
      expectSettled(tester);
      final next = controller.turn(forward: true, update: to(3));
      await start(tester);
      controller.finish();
      await tester.pump();
      await next;
      expectSettled(tester);
    });

    testWidgets('disabling or resizing the reader ends it', (tester) async {
      await pump(tester);
      var turn = controller.turn(forward: true, update: to(1));
      await start(tester);
      await pump(tester, enabled: false);
      await tester.pump();
      await turn;
      expectSettled(tester);
      await pump(tester);
      turn = controller.turn(forward: true, update: to(2));
      await start(tester);
      await pump(tester, size: const Size(600, 600));
      await tester.pump();
      await turn;
      expectSettled(tester);
    });

    for (final interrupt in [false, true]) {
      testWidgets('requests faster than the preparation do not freeze the old spread '
          '(${interrupt ? 'interrupting' : 'waiting'})', (tester) async {
        await pump(tester, snapshots: 100);
        const loading = 50, every = 33;
        final all = <Future<void>>[];
        var requested = 0, covered = 0, longest = 0;
        ui.Image? cover;
        for (var ms = 0; ms < 2000; ms++) {
          if (ms % every == 0) {
            final target = ++requested;
            all.add(
              controller.turn(
                forward: true,
                update: () async {
                  await Future<void>.delayed(const Duration(milliseconds: loading));
                  to(target)();
                },
                interrupt: interrupt,
              ),
            );
          }
          await tester.pump(const Duration(milliseconds: 1));
          final previous = cover;
          cover = null;
          if (tester.any(curl()) && !controller.isAnimating) {
            cover = (tester.widget<CustomPaint>(curl().first).painter! as DafBookPageTurnBackgroundPainter).snapshot;
          }
          covered = cover != null && identical(cover, previous) ? covered + 1 : 0;
          if (covered > longest) longest = covered;
        }
        expect(longest, lessThan(4 * loading), reason: 'the spreads that were reached are shown');
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        await Future.wait(all);
        expect(shown, requested);
        expectSettled(tester);
      });
    }

    testWidgets('the turn has the direction of the latest target and the chosen curve', (tester) async {
      await pump(tester, curve: Curves.linear);
      final gate = Completer<void>();
      final turn = controller.turn(forward: true, update: () => gate.future);
      await tester.pump();
      controller.turn(forward: false, update: to(2));
      gate.complete();
      await start(tester);
      await tester.pump(const Duration(milliseconds: 200));
      final painter = tester.widget<CustomPaint>(curl().first).painter! as DafBookPageTurnBackgroundPainter;
      expect(painter.direction, DafPageTurnDirection.previous);
      expect(painter.progress, closeTo(.25, .03));
      await tester.pumpAndSettle();
      await turn;
      expectSettled(tester);
    });

    testWidgets('a failed target does not fail the request that was made while it was shown', (tester) async {
      await pump(tester, enabled: false);
      final gate = Completer<void>();
      final turn = controller.turn(forward: true, update: () => gate.future);
      controller.turn(forward: true, update: to(2));
      gate.completeError(StateError('page 1'));
      await tester.pump();
      await turn;
      expect(shown, 2);
      expectSettled(tester);
    });

    testWidgets('a request after finish gets its turn, and one before it does not', (tester) async {
      await pump(tester);
      for (final after in [false, true]) {
        final gate = Completer<void>();
        final prepared = controller.turn(forward: true, update: () => gate.future);
        await tester.pump();
        if (after) controller.finish();
        final last = controller.turn(forward: true, update: to(after ? 2 : 1), interrupt: true);
        if (!after) controller.finish();
        gate.complete();
        if (after) {
          await start(tester);
          await tester.pump(const Duration(milliseconds: 820));
        } else {
          await tester.pump();
          expect(controller.isAnimating, isFalse);
        }
        await tester.pump();
        await Future.wait([prepared, last]);
        expect(shown, after ? 2 : 1);
        expectSettled(tester);
      }
    });

    testWidgets('resizing during the first snapshot leaves out the animation', (tester) async {
      await pump(tester);
      final gate = holdCapture = Completer<void>();
      final turn = controller.turn(forward: true, update: to(1));
      await tester.pump();
      await pump(tester, size: const Size(600, 600));
      holdCapture = null;
      gate.complete();
      for (var i = 0; i < 4; i++) {
        await tester.pump();
        expect(controller.isAnimating, isFalse);
      }
      await turn;
      expect(shown, 1);
      expectSettled(tester);
    });

    testWidgets('closing the reader releases it in every stage', (tester) async {
      for (final animating in [false, true]) {
        await pump(tester);
        final gate = Completer<void>();
        final turn = controller.turn(
          forward: true,
          update: () async {
            if (!animating) await gate.future;
          },
        );
        await tester.pump();
        await tester.pump();
        expect(controller.isAnimating, animating);
        await tester.pumpWidget(const SizedBox());
        gate.complete();
        await tester.pump();
        await turn;
        expectSettled(tester);
      }
    });
  });
}
