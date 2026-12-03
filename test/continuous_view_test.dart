import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

void main() {
  late DafContinuousController controller;
  late List<int> visible;
  late int? page;

  setUp(() {
    controller = DafContinuousController();
    visible = [];
    page = null;
  });
  tearDown(() => controller.dispose());

  Widget view({double extent = 200, void Function(Offset, double)? onPinch}) => Directionality(
    textDirection: TextDirection.rtl,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(600, 400)),
      child: DafContinuousView(
        controller: controller,
        pageCount: 100,
        initialPage: 3,
        pageExtent: extent,
        onPageChanged: (value) => page = value,
        onVisiblePagesChanged: (value) => visible = value,
        onPinchUpdate: onPinch,
        pageBuilder: (_, index) => Text('page $index'),
      ),
    ),
  );

  void size(WidgetTester tester) {
    tester.view.physicalSize = const Size(600, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('initial position and navigation use the vertical sequence', (tester) async {
    size(tester);
    await tester.pumpWidget(view());
    await tester.pumpAndSettle();
    expect(controller.offset, 600);
    expect(visible, [3, 4]);
    expect(page, 3);
    expect(find.text('page 0'), findsNothing);

    controller.scrollBy(250);
    await tester.pumpAndSettle();
    expect(visible, [4, 5, 6]);
    expect(page, 5);

    controller.jumpToPage(10);
    await tester.pumpAndSettle();
    expect(controller.offset, 2000);
    expect(page, 10);
  });

  testWidgets('ordinary mouse wheel scrolls without a page-turn gesture', (tester) async {
    size(tester);
    await tester.pumpWidget(view());
    await tester.pumpAndSettle();
    await tester.sendEventToBinding(const PointerScrollEvent(position: Offset(300, 200), scrollDelta: Offset(0, 180)));
    await tester.pumpAndSettle();
    expect(controller.offset, 780);
  });

  testWidgets('resize retains position and zoom can retain its focal point', (tester) async {
    size(tester);
    await tester.pumpWidget(view());
    await tester.pumpAndSettle();
    controller.scrollBy(100);
    await tester.pumpAndSettle();
    controller.anchorResizeAt(300);
    await tester.pumpWidget(view(extent: 400));
    await tester.pumpAndSettle();
    expect(controller.offset, 1700);
    expect((controller.offset + 300) / 400, (700 + 300) / 200);

    await tester.pumpWidget(view(extent: 100));
    await tester.pumpAndSettle();
    expect(controller.offset, 425);
  });

  testWidgets('individual page heights keep later pages at their own offsets', (tester) async {
    size(tester);
    Widget mixed(List<double> heights) => Directionality(
      textDirection: TextDirection.rtl,
      child: DafContinuousView(
        controller: controller,
        pageCount: heights.length,
        pageExtent: 200,
        pageExtents: heights,
        initialPage: 3,
        onPageChanged: (value) => page = value,
        pageBuilder: (_, index) => Text('page $index'),
      ),
    );
    await tester.pumpWidget(mixed([200, 400, 200, 400, 200, 400]));
    await tester.pumpAndSettle();
    expect(controller.offset, 800);
    expect(controller.pageOffset(4), 1200);
    controller.jumpToPage(4);
    await tester.pumpAndSettle();
    expect(controller.offset, 1200);
    await tester.pumpWidget(mixed([400, 400, 200, 400, 200, 400]));
    await tester.pumpAndSettle();
    expect(controller.offset, 1400, reason: 'retain page and fraction when an earlier height becomes known');
    expect(controller.pageOffset(4), 1400);
  });

  for (final jump in [true, false]) {
    testWidgets('resize followed by ${jump ? 'jump' : 'scroll'} keeps latest navigation', (tester) async {
      size(tester);
      var resized = false, sent = false;
      Widget build() => Directionality(
        textDirection: TextDirection.rtl,
        child: DafContinuousView(
          controller: controller,
          pageCount: 100,
          initialPage: 3,
          pageExtent: resized ? 400 : 200,
          pageBuilder: (_, index) => LayoutBuilder(
            builder: (_, constraints) {
              if (resized && !sent) {
                sent = true;
                if (jump) {
                  controller.jumpToPage(10);
                } else {
                  controller.scrollBy(75);
                }
              }
              return Text('page $index');
            },
          ),
        ),
      );
      await tester.pumpWidget(build());
      await tester.pumpAndSettle();
      resized = true;
      await tester.pumpWidget(build());
      await tester.pumpAndSettle();
      expect(sent, isTrue);
      expect(controller.offset, jump ? 4000 : 1275);
      final offset = controller.offset;
      await tester.pump(const Duration(seconds: 2));
      expect(controller.offset, offset);
    });
  }

  testWidgets('two touch pointers report pinch scale and release scrolling', (tester) async {
    size(tester);
    final factors = <double>[];
    await tester.pumpWidget(view(onPinch: (_, factor) => factors.add(factor)));
    await tester.pumpAndSettle();
    final first = await tester.createGesture(pointer: 1, kind: PointerDeviceKind.touch);
    final second = await tester.createGesture(pointer: 2, kind: PointerDeviceKind.touch);
    await first.down(const Offset(100, 100));
    await second.down(const Offset(300, 100));
    await tester.pump();
    expect(controller.isPinching, isTrue);
    await second.moveTo(const Offset(400, 100));
    await tester.pump();
    expect(factors.last, closeTo(1.5, .001));
    await second.up();
    await first.up();
    await tester.pumpAndSettle();
    expect(controller.isPinching, isFalse);
  });
}
