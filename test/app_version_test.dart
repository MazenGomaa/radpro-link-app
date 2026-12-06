import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/app_version.dart';

void main() {
  test('appVersion matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final m = RegExp(r'^version:\s*(\S+)', multiLine: true).firstMatch(pubspec);
    expect(m?.group(1), appVersion);
  });
}
