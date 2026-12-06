import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/core/app_info.dart';

void main() {
  test('AppInfo matches pubspec version (shown in Settings/About)', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final m = RegExp(r'^version:\s*([0-9.]+)\+([0-9]+)', multiLine: true)
        .firstMatch(pubspec);
    expect(m, isNotNull);
    expect(AppInfo.version, m!.group(1));
    expect(AppInfo.buildNumber, int.parse(m.group(2)!));
  });
}
