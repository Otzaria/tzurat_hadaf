import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

void main() {
  DafPage page(int index) =>
      DafPage(tract: 'test', page: '$index', width: 1000, height: 1500, boldEm: 1, leadEm: 1, elements: []);

  testWidgets('visible pages survive navigation and a theme rebuild', (tester) async {
    final cache = DafPageCache(
      length: 100,
      loader: (index) async => page(index),
      radius: 1,
      maxPages: 5,
      recordDrawing: false,
    );
    addTearDown(cache.dispose);
    await tester.runAsync(() async {
      cache.focusRange(10, 12, current: 11);
      await Future.wait([for (var i = 10; i <= 12; i++) cache.get(i)]);
    });
    final retained = cache.peek(11);
    expect(retained, isNotNull);
    await tester.runAsync(() async {
      cache.focusRange(11, 13, current: 12);
      await Future.wait([for (var i = 11; i <= 13; i++) cache.get(i)]);
    });
    expect(cache.peek(11), same(retained));
    expect(cache.peek(9), isNull);

    await tester.runAsync(() async {
      cache.style = const DafStyle(ink: Color(0xff445566));
      await Future.wait([for (var i = 11; i <= 13; i++) cache.get(i)]);
    });
    for (var i = 11; i <= 13; i++) {
      expect(cache.peek(i), isNotNull);
      expect(cache.isStale(i), isFalse);
    }
    expect(cache.preparedCount, lessThanOrEqualTo(5));
    await tester.pump();
  });

  test('an excessive visible range is rejected before replacing the window', () {
    final cache = DafPageCache(length: 100, loader: (index) async => page(index), maxPages: 3, recordDrawing: false);
    addTearDown(cache.dispose);
    expect(() => cache.focusRange(10, 13), throwsArgumentError);
    expect(cache.current, 0);
    expect(cache.preparedCount, 0);
  });
}
