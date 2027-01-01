import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tzurat_hadaf/tzurat_hadaf.dart';

import 'helpers.dart';

void main() {
  test('the renderer version is the package version', () {
    final pubspec = File('$pkgDir/pubspec.yaml').readAsStringSync();
    final version = RegExp(r'^version:\s*(\S+)\s*$', multiLine: true).firstMatch(pubspec)!.group(1);
    expect(kDafRendererVersion, version);
    expect(kDafMaxPageFormatVersion, kDafDiagramFormatVersion);
  });

  test('dafRendererSupports compares major, minor and patch', () {
    expect(dafRendererSupports(kDafRendererVersion), isTrue);
    expect(dafRendererSupports('0.9.0'), isTrue);
    expect(dafRendererSupports('0.9.12'), isTrue);
    expect(dafRendererSupports('0.10.0-dev.1'), isTrue);
    expect(dafRendererSupports('0.10.1'), isTrue);
    expect(dafRendererSupports('0.11.0'), isTrue);
    expect(dafRendererSupports('0.11.1'), isTrue);
    expect(dafRendererSupports('0.12.0'), isTrue);
    expect(dafRendererSupports('0.12.1'), isTrue);
    expect(dafRendererSupports('0.13.0'), isTrue);
    expect(dafRendererSupports('0.13.1'), isTrue);
    expect(dafRendererSupports('0.13.2'), isTrue);
    expect(dafRendererSupports('0.13.3'), isFalse);
    expect(dafRendererSupports('0.14.0'), isFalse);
    expect(dafRendererSupports('1.0.0'), isFalse);
    expect(dafRendererSupports('0.10'), isFalse);
    expect(dafRendererSupports('latest'), isFalse);
    expect(dafRendererSupports('99999999999999999999.0.0'), isFalse);
    expect(dafRendererSupports('0.99999999999999999999.0'), isFalse);
  });
}
