// A coarse time budget for deciding and building the fixture pages: catches an order-of-magnitude
// regression (a quadratic loop, shaping every line twice over), not small drifts.
import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

/// The budget per page for decide + build, in ms. `flutter test` runs unoptimized (JIT, asserts) on
/// shared CI machines, so it is far above a release build's ~15 ms.
const _budgetMs = 400;

void main() {
  testWidgets('deciding and building a fixture page stays within the budget', (tester) async {
    await tester.runAsync(loadFonts);
    final pages = [for (final stem in fixtureStems()) fixture(stem)];
    // warm up the JIT and the measurement caches
    for (final page in pages) {
      DafPreparedPage.prepare(page).dispose();
    }
    final decide = <int>[], build = <int>[];
    for (var round = 0; round < 3; round++) {
      for (final page in pages) {
        final p = DafPreparedPage.prepare(page);
        decide.add(p.decideMicros);
        build.add(p.buildMicros);
        p.dispose();
      }
    }
    int median(List<int> v) => (v.toList()..sort())[v.length >> 1];
    final total = [for (var i = 0; i < decide.length; i++) decide[i] + build[i]];
    // ignore: avoid_print
    print(
      'perf: decide median ${median(decide)} us, build median ${median(build)} us, '
      'total median ${median(total)} us, max ${total.reduce((a, b) => a > b ? a : b)} us',
    );
    expect(median(total), lessThan(_budgetMs * 1000));
  }, skip: !fontsAvailable);
}
