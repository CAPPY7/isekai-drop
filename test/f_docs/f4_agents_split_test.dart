// F4 (0.12.2): AGENTS.md is a short entry pointing to DECISIONS.md (rules
// that stay true) and CHANGELOG.md (per-phase notes).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final agents = File('AGENTS.md').readAsStringSync();
  test('F4: AGENTS.md is short and points to both files', () {
    expect(agents.split('\n').length, lessThan(60));
    expect(agents, contains('DECISIONS.md'));
    expect(agents, contains('CHANGELOG.md'));
    expect(File('DECISIONS.md').existsSync(), isTrue);
    expect(File('CHANGELOG.md').existsSync(), isTrue);
  });
  test('F4: no demo engine in the current rules', () {
    for (final f in ['AGENTS.md', 'DECISIONS.md']) {
      final s = File(f).readAsStringSync();
      expect(s, isNot(contains('demo_engine')), reason: f);
      expect(s, isNot(contains('DemoTransferEngine')), reason: f);
      expect(s, isNot(contains('iSujaykumar/Isekai-Drop')), reason: f);
    }
  });
  test('F4: the hard rules are in DECISIONS.md', () {
    final d = File('DECISIONS.md').readAsStringSync();
    for (final w in [
      'kMaxHandshakes',
      'kMaxSessions',
      'notBefore',
      '_flushOrClosed',
      'pair_hello',
      'TCP_NODELAY',
      'android.yml',
      'NOT TESTED',
      'THIRD_PARTY_NOTICES.md',
      'English only',
    ]) {
      expect(d, contains(w));
    }
  });
  test('F4: per-phase notes moved to CHANGELOG.md', () {
    final c = File('CHANGELOG.md').readAsStringSync();
    for (final h in [
      '## Phase 3 decisions',
      '## Phase 6 decisions',
      '## Phase A / 0.11.2',
      '## Phase E / 0.12.1',
    ]) {
      expect(c, contains(h));
    }
  });
}
