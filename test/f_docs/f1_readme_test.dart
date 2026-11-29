// F1 (0.12.2): README status line names the current version, and the
// quick guide / limits no longer describe removed behaviour.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isekaidrop/ui/diag_report.dart' show kAppVersion;

void main() {
  final readme = File('README.md').readAsStringSync();
  final pubspec = File('pubspec.yaml').readAsStringSync();
  final version = RegExp(
    r'^version: (\d+\.\d+\.\d+)\+',
    multiLine: true,
  ).firstMatch(pubspec)![1]!;

  test('F1: pubspec, app and README status agree on the version', () {
    expect(version, '0.12.2');
    expect(kAppVersion, version);
    final status = readme
        .split('\n')
        .firstWhere((l) => l.startsWith('**Status:'));
    expect(status, contains(version));
  });

  test('F1: no outdated claims', () {
    expect(readme, isNot(contains('Status: Phase 7')));
    expect(readme, isNot(contains('Codes match'))); // one-tap since 0.9.1
    expect(readme, isNot(contains('signed with a test key')));
    expect(readme, isNot(contains('When the real release key arrives')));
    expect(readme, isNot(contains('(0.12.1)')));
  });

  test('F1: limits table has one row per platform', () {
    for (final p in [
      '| Android',
      '| iPhone',
      '| Windows',
      '| macOS',
      '| Linux',
    ]) {
      expect(readme, contains(p));
    }
  });
}
