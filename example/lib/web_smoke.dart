// Web compile check: `flutter build web -t lib/web_smoke.dart`. The package must
// compile for the web; its database layer (SQLite through FFI) is unsupported there,
// so pages come from the host (here: an empty page from JSON).
import 'dart:convert';

// The example is a Material app for Flutter >= 3.44, where material_ui is not yet the replacement.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

void main() {
  String dbStatus;
  try {
    DafDatabase.open('tzurat_hadaf.db');
    dbStatus = 'database opened';
  } on UnsupportedError catch (e) {
    dbStatus = '$e';
  }
  final page = DafPage.fromJsonBytes(
    utf8.encode('{"v":1,"tract":"t","page":"p","w":3751,"h":5543,"boldEm":1.3,"leadEm":1.82,"els":[]}'),
  );
  final cache = DafPageCache(length: 1, loader: (_) async => page);
  cache.focus(0);
  runApp(
    MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            Text(dbStatus),
            Expanded(
              child: ListenableBuilder(
                listenable: cache,
                builder: (context, _) {
                  final p = cache.peek(0);
                  return p == null ? const SizedBox() : DafPageView(page: p, semanticsLabel: 'page');
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
