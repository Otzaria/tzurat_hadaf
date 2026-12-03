import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'package:tzurat_hadaf/src/book_turn_geometry.dart';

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
}
