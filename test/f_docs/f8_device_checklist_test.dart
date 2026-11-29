// F8 (0.12.2): one-page device test checklist for 2 Android phones + 1
// Windows PC, every row with a result column, starting as NOT TESTED.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final f = File('docs/DEVICE_TEST_CHECKLIST.md');
  test('F8: the checklist exists with a result and a notes column', () {
    final doc = f.readAsStringSync();
    expect(doc, contains('| Result (PASS / FAIL / NOT TESTED) | Notes |'));
    expect(doc, contains('0.12.2'));
  });
  test('F8: covers every step from the plan', () {
    final doc = f.readAsStringSync().toLowerCase();
    for (final w in [
      'find',
      'pair',
      '10 mb',
      '1 gb',
      'folder',
      'pause',
      'kill',
      'resume',
      'revoke',
      'block',
      'share sheet',
      'screen off',
      'backup',
      'windows',
    ]) {
      expect(doc, contains(w), reason: w);
    }
    // English only: no language checks.
    expect(doc, isNot(contains('language')));
    expect(doc, isNot(contains('hindi')));
    expect(doc, isNot(contains('kannada')));
  });
  test('F8: every row starts as NOT TESTED (filled in by the owner)', () {
    final rows = f
        .readAsStringSync()
        .split('\n')
        .where((l) => RegExp(r'^\| \d+ \|').hasMatch(l))
        .toList();
    expect(rows.length, greaterThanOrEqualTo(14));
    for (final r in rows) {
      final cells = r.split('|');
      expect(cells[cells.length - 3].trim(), 'NOT TESTED', reason: r);
    }
  });
}
