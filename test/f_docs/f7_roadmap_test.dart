// F7 (0.12.2): ROADMAP has no separate "Phase 8", done items are ticked and
// every open item says why it is open (NOT TESTED / NOT DONE / OPEN).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final doc = File('ROADMAP.md').readAsStringSync();
  test('F7: Phase 8 merged, Phase F present', () {
    expect(doc, isNot(contains('## Phase 8')));
    expect(doc, contains('## Phase F (0.12.2)'));
    expect(doc, isNot(contains('- [ ] Next: Phase F')));
  });
  test('F7: items done later are ticked', () {
    for (final s in [
      '- [ ] QR pairing',
      '- [ ] Owner picks a signing option',
      '- [ ] "Always allow this device"',
      '- [ ] Open / Show in folder on Android',
    ]) {
      expect(doc, isNot(contains(s)), reason: s);
    }
  });
  test('F7: every open item is labelled', () {
    final open = doc.split('\n').where((l) => l.startsWith('- [ ]'));
    expect(open, isNotEmpty);
    for (final l in open) {
      expect(
        l.contains('NOT TESTED') ||
            l.contains('NOT DONE') ||
            l.contains('OPEN'),
        isTrue,
        reason: l,
      );
    }
  });
}
