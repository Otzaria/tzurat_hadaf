/// Word arithmetic shared by the hit test and the text index (package-internal).
library;

/// White space as RegExp `\s` matches it.
bool isSpaceUnit(int cu) =>
    cu == 0x20 ||
    (cu >= 0x09 && cu <= 0x0D) ||
    cu == 0x85 ||
    cu == 0xA0 ||
    cu == 0x1680 ||
    (cu >= 0x2000 && cu <= 0x200A) ||
    cu == 0x2028 ||
    cu == 0x2029 ||
    cu == 0x202F ||
    cu == 0x205F ||
    cu == 0x3000 ||
    cu == 0xFEFF;

/// The ordinal of the word at [offset] among the words of [text] (maximal runs without white space), counted
/// from 0. White space before the first word belongs to word 0; other white space to the word before it.
int wordOrdinalAt(String text, int offset) {
  var n = -1;
  var inWord = false;
  final end = offset.clamp(0, text.length);
  for (var i = 0; i <= end && i < text.length; i++) {
    final space = isSpaceUnit(text.codeUnitAt(i));
    if (!space && !inWord) n++;
    inWord = !space;
  }
  return n < 0 ? 0 : n;
}

/// The words of [text] as `(start, end)` UTF-16 ranges, in order.
List<(int, int)> wordRanges(String text) {
  final out = <(int, int)>[];
  var start = -1;
  for (var i = 0; i <= text.length; i++) {
    final space = i == text.length || isSpaceUnit(text.codeUnitAt(i));
    if (!space && start < 0) start = i;
    if (space && start >= 0) {
      out.add((start, i));
      start = -1;
    }
  }
  return out;
}
