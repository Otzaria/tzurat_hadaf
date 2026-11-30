// The database layer on the web: SQLite through FFI and package:zstandard are not
// available, so opening a database is unsupported. Everything else of the package
// (model, layout, painting, the cache with your own loader) works.
import 'dart:typed_data';

import 'database_common.dart';
import 'model.dart';

export 'database_common.dart';

/// Decodes one `page.data` blob: zstd frame -> UTF-8 JSON -> [DafPage]. On the web a
/// [decompressor] is required (there is no default zstd binding).
Future<DafPage> decodePageBlob(Uint8List frame, {DafDecompressor? decompressor}) async {
  if (decompressor == null) {
    throw UnsupportedError('tzurat_hadaf: no default zstd decompressor on the web; pass one');
  }
  return DafPage.fromJsonBytes(await decompressor(frame));
}

/// Read-only access to a `tzurat_hadaf.db` file: not supported on the web ([open]
/// throws [UnsupportedError]). Load pages another way and give [DafPageCache] a
/// loader.
class DafDatabase {
  /// Throws [UnsupportedError] on the web.
  static DafDatabase open(String path, {DafDecompressor? decompressor}) =>
      throw UnsupportedError('tzurat_hadaf: DafDatabase (SQLite through FFI) is not available on the web');

  Never get _unsupported => throw UnsupportedError('tzurat_hadaf: DafDatabase is not available on the web');

  Map<String, String> get meta => _unsupported;
  DafDecompressor get decompressor => _unsupported;
  List<DafTract> get tracts => _unsupported;
  List<DafPageRef> pages(String tract) => _unsupported;
  List<DafPageRef> allPages() => _unsupported;
  Uint8List? pageBlob(String tract, String page) => _unsupported;
  Future<DafPage> loadPage(String tract, String page) => _unsupported;
  Future<DafPage> load(DafPageRef ref) => _unsupported;
  void close() {}
}
