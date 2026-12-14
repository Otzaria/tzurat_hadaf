import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

void main() {
  test('the public word rule: white space is the JavaScript \\s set, maqaf and nikud are word letters', () {
    for (final cu in [
      0x09,
      0x0D,
      0x20,
      0x85,
      0xA0,
      0x1680,
      0x2000,
      0x200A,
      0x2028,
      0x2029,
      0x202F,
      0x205F,
      0x3000,
      0xFEFF,
    ]) {
      expect(isSpaceUnit(cu), isTrue, reason: cu.toRadixString(16));
    }
    for (final cu in [0x05BE, 0x05B8, 0x200B, 0x180E, 0x2013, 0x41]) {
      expect(isSpaceUnit(cu), isFalse, reason: cu.toRadixString(16));
    }
    // Dart's RegExp \s does not match U+0085, so `\S+` would join these two words
    expect(RegExp(r'\s').hasMatch('\u0085'), isFalse);
    expect(wordRanges(' על־ידי\u0085בָּא – סוף  '), [(1, 7), (8, 12), (13, 14), (15, 18)]);
    expect(wordRanges(''), isEmpty);
    expect(wordRanges('   '), isEmpty);
  });
}
