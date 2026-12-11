import 'dart:isolate';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart' as sq;
import 'package:zstandard/zstandard.dart';

import 'database_common.dart';
import 'model.dart';

export 'database_common.dart';

Future<Uint8List> _defaultDecompress(Uint8List frame) async {
  final out = await Zstandard().decompress(frame);
  if (out == null) throw DafFormatException('page data is not a valid zstd frame');
  return out;
}

/// Decodes one `page.data` blob: zstd frame -> UTF-8 JSON -> [DafPage].
/// The JSON parse runs in a background isolate.
Future<DafPage> decodePageBlob(Uint8List frame, {DafDecompressor? decompressor}) async {
  final json = await (decompressor ?? _defaultDecompress)(frame);
  return Isolate.run(() => DafPage.fromJsonBytes(json));
}

/// Read-only access to a `tzurat_hadaf.db` file (format v1).
///
/// All reads are synchronous SQLite calls and take well under a millisecond; page
/// decompression and JSON parsing run off the calling isolate ([loadPage]).
class DafDatabase {
  DafDatabase._(this._db, this.meta, this.decompressor) {
    _blob = _db.prepare('SELECT data FROM page WHERE tract = ? AND page = ?');
  }

  /// Opens [path] read-only and checks `meta`: `format` must be [kDafFormatName],
  /// `version` must be [kDafFormatVersion] or [kDafDiagramFormatVersion], `compression` must be `zstd`.
  /// Throws [DafVersionException] for an unknown version, [DafFormatException] otherwise.
  static DafDatabase open(String path, {DafDecompressor? decompressor}) {
    final sq.Database db;
    try {
      db = sq.sqlite3.open(path, mode: sq.OpenMode.readOnly);
    } on sq.SqliteException catch (e) {
      throw DafFormatException('cannot open "$path" (${e.message})');
    }
    try {
      final meta = <String, String>{};
      try {
        for (final r in db.select('SELECT key, value FROM meta')) {
          meta[r['key'] as String] = r['value'] as String;
        }
      } on sq.SqliteException catch (e) {
        throw DafFormatException('not a tzurat-hadaf database (${e.message})');
      }
      if (meta['format'] != kDafFormatName) {
        throw DafFormatException('meta.format is "${meta['format']}", expected "$kDafFormatName"');
      }
      if (meta['version'] != '$kDafFormatVersion' && meta['version'] != '$kDafDiagramFormatVersion') {
        throw DafVersionException(meta['version']);
      }
      final comp = meta['compression'];
      if (comp != 'zstd') throw DafFormatException('unsupported or missing compression "$comp"');
      try {
        return DafDatabase._(db, Map.unmodifiable(meta), decompressor ?? _defaultDecompress);
      } on sq.SqliteException catch (e) {
        throw DafFormatException('not a tzurat-hadaf database (${e.message})');
      }
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  final sq.Database _db;
  late final sq.PreparedStatement _blob;

  /// The `meta` table.
  final Map<String, String> meta;
  final DafDecompressor decompressor;
  List<DafTract>? _tracts;
  bool _closed = false;

  /// All tractates, in `ord` order.
  List<DafTract> get tracts => _tracts ??= List.unmodifiable([
    for (final r in _db.select('SELECT name, ord, pages FROM tract ORDER BY ord'))
      DafTract(r['name'] as String, r['ord'] as int, r['pages'] as int),
  ]);

  /// The pages of [tract], in order.
  List<DafPageRef> pages(String tract) => [
    for (final r in _db.select('SELECT page, ord FROM page WHERE tract = ? ORDER BY ord', [tract]))
      DafPageRef(tract, r['page'] as String, r['ord'] as int),
  ];

  /// Every page of the database: tractates in order, pages in order inside each.
  List<DafPageRef> allPages() => [
    for (final r in _db.select(
      'SELECT p.tract, p.page, p.ord FROM page p JOIN tract t ON t.name = p.tract ORDER BY t.ord, p.ord',
    ))
      DafPageRef(r['tract'] as String, r['page'] as String, r['ord'] as int),
  ];

  /// The raw `page.data` blob (a zstd frame), or null if there is no such page.
  Uint8List? pageBlob(String tract, String page) {
    final rs = _blob.select([tract, page]);
    if (rs.isEmpty) return null;
    return rs.first['data'] as Uint8List;
  }

  /// Loads and decodes a page. Throws [ArgumentError] if it does not exist.
  Future<DafPage> loadPage(String tract, String page) {
    final b = pageBlob(tract, page);
    if (b == null) throw ArgumentError('no such page');
    return decodePageBlob(b, decompressor: decompressor);
  }

  /// Loads the page of [ref].
  Future<DafPage> load(DafPageRef ref) => loadPage(ref.tract, ref.page);

  void close() {
    if (_closed) return;
    _closed = true;
    _blob.close();
    _db.close();
  }
}
