// F5 (0.12.2): ACCEPTANCE.md is re-dated, every test it cites still
// exists, and its summary matches its rows.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final doc = File('docs/ACCEPTANCE.md').readAsStringSync();
  test('F5: dated for 0.12.2', () {
    expect(doc.split('\n').first, contains('29 Nov 2026'));
    expect(doc, contains('0.12.2'));
  });
  test('F5: every cited test exists', () {
    final refs = RegExp(r'(\w+_test\.dart): "([^"]+)"').allMatches(doc);
    expect(refs.length, greaterThan(10));
    for (final r in refs) {
      final src = File('test/${r[1]}').readAsStringSync();
      expect(src, contains(r[2]!), reason: '${r[1]}: ${r[2]}');
    }
  });
  test('F5: summary counts match the rows', () {
    final rows = doc
        .split('\n')
        .where((l) => RegExp(r'^\| \d+ \|').hasMatch(l))
        .toList();
    expect(rows.length, 11);
    final status = rows.map((r) => r.split('|')[3].trim()).toList();
    final pass = status.where((s) => s.startsWith('PASS')).length;
    final notTested = status.where((s) => s.startsWith('NOT TESTED')).length;
    final fail = status.where((s) => s.startsWith('FAIL')).length;
    expect(
      doc,
      contains(
        'Summary: $pass PASS (automated or box-measured; none on devices), '
        '$fail FAIL, $notTested NOT TESTED.',
      ),
    );
  });
}
