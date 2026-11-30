import 'dart:typed_data';

/// `meta.format` of a tzurat-hadaf page database.
const String kDafFormatName = 'tzurat-hadaf-page';

/// Decompresses one zstd frame. The default uses package:zstandard, which already runs
/// off the calling isolate.
typedef DafDecompressor = Future<Uint8List> Function(Uint8List frame);

/// A tractate in the database.
class DafTract {
  const DafTract(this.name, this.ord, this.pages);
  final String name;
  final int ord;

  /// Number of pages.
  final int pages;
  @override
  String toString() => 'DafTract($ord, $pages pages)';
}

/// A page key: tractate name and page stem, with its order inside the tractate.
class DafPageRef {
  const DafPageRef(this.tract, this.page, [this.ord = 0]);
  final String tract;
  final String page;
  final int ord;

  @override
  bool operator ==(Object other) => other is DafPageRef && other.tract == tract && other.page == page;
  @override
  int get hashCode => Object.hash(tract, page);
  @override
  String toString() => 'DafPageRef(#$ord)';
}
