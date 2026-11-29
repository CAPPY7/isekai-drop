// F6 (0.12.2): THIRD_PARTY_NOTICES.md lists exactly the shipped packages
// (`flutter pub deps --no-dev`) with the right versions and count.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final doc = File('THIRD_PARTY_NOTICES.md').readAsStringSync();
  final shipped = doc.substring(
    doc.indexOf('## Shipped inside the app'),
    doc.indexOf('## Used only to build/test'),
  );
  Map<String, String> table() => {
    for (final m in RegExp(
      r'^\| ([a-z_0-9]+) \| ([0-9][^ |]*) \|',
      multiLine: true,
    ).allMatches(shipped))
      m[1]!: m[2]!,
  };
  const sdk = {'flutter', 'flutter_web_plugins', 'sky_engine'};

  test('F6: versions match pubspec.lock', () {
    final lock = File('pubspec.lock').readAsStringSync();
    table().forEach((name, version) {
      final m = RegExp(
        '^  $name:\\n(?:    .*\\n)*?    version: "([^"]+)"',
        multiLine: true,
      ).firstMatch(lock);
      expect(m, isNotNull, reason: '$name not in pubspec.lock');
      expect(m![1], version, reason: name);
    });
  });

  test('F6: the stated count matches the table', () {
    final n = table().length + sdk.length;
    expect(shipped, contains('`flutter pub deps --no-dev`: $n packages'));
    for (final s in sdk) {
      expect(shipped, contains(s));
    }
  });

  test('F6: same packages as flutter pub deps --no-dev', () async {
    final ProcessResult r;
    try {
      r = await Process.run('flutter', [
        'pub',
        'deps',
        '--no-dev',
        '--style=compact',
      ], runInShell: Platform.isWindows);
    } on ProcessException {
      markTestSkipped('flutter not on PATH');
      return;
    }
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final deps = {
      for (final m in RegExp(
        r'^- ([a-z_0-9]+) ',
        multiLine: true,
      ).allMatches('${r.stdout}'))
        m[1]!,
    };
    final listed = table().keys.toSet();
    expect(deps.difference(sdk).difference(listed), isEmpty);
    expect(listed.difference(deps), isEmpty);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
