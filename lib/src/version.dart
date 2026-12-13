import 'model.dart';

/// The version of this renderer, the same as the package version.
///
/// A content generator records in an edition the oldest renderer that draws it as intended (for example
/// because it uses an optional key added in that version). A host compares it with [dafRendererSupports]
/// and refuses, or warns about, an edition this renderer would draw differently.
const String kDafRendererVersion = '0.10.0';

/// The highest page payload version (`v`) this renderer reads ([kDafDiagramFormatVersion]).
const int kDafMaxPageFormatVersion = kDafDiagramFormatVersion;

/// Whether this renderer is at least [minimum], a version `major.minor.patch` (a pre-release or build
/// suffix is ignored). A malformed [minimum] gives false, so the host refuses what it cannot read.
bool dafRendererSupports(String minimum) {
  final want = _parse(minimum);
  if (want == null) return false;
  final have = _parse(kDafRendererVersion)!;
  for (var i = 0; i < 3; i++) {
    if (have[i] != want[i]) return have[i] > want[i];
  }
  return true;
}

List<int>? _parse(String v) {
  final m = RegExp(r'^\s*(\d+)\.(\d+)\.(\d+)(?:[-+].*)?\s*$').firstMatch(v);
  if (m == null) return null;
  final parts = [for (var i = 1; i <= 3; i++) int.tryParse(m.group(i)!)];
  return parts.contains(null) ? null : parts.cast<int>();
}
