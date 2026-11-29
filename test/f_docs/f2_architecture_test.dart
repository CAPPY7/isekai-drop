// F2 (0.12.2): ARCHITECTURE.md describes the real engine and storage.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final doc = File('docs/ARCHITECTURE.md').readAsStringSync();
  test('F2: no DEMO history, no imaginary database', () {
    expect(doc, isNot(contains('DEMO')));
    expect(doc, isNot(contains('Local database')));
  });
  test('F2: names the real storage files and engine folder', () {
    for (final s in [
      'lib/engine/core/',
      'trusted_devices.json',
      'history.json',
      'blocked_devices.json',
      'shared_preferences',
    ]) {
      expect(doc, contains(s));
    }
  });
  test('F2: pairing is one tap with an optional code check', () {
    expect(doc, contains('one tap'));
  });
}
