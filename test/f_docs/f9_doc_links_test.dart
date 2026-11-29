// F9 (0.12.2): every link and file name in the docs points to something
// that exists. History documents (AUDIT, CHANGELOG, RELEASE_NOTES) are
// skipped: they name files as they were at the time.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Files the app creates at run time, or that are never in git on purpose.
const notInRepo = {
  'trusted_devices.json',
  'blocked_devices.json',
  'history.json',
  'pending_sends.json',
  'benchmarks.json',
  'route_stats.json',
  'identity_fallback.json',
  'isekai-release.jks', // the release key is never committed
  '.tools/kbuild.sh', // local helper, git-excluded
  '.tools/check.sh', // local helper, git-excluded
  'test.txt', // early capability check file, untracked on purpose
};

const history = {'docs/AUDIT.md', 'CHANGELOG.md', 'RELEASE_NOTES.md'};

void main() {
  final tracked = (Process.runSync('git', ['ls-files']).stdout as String)
      .split('\n')
      .where((l) => l.isNotEmpty)
      .toList();
  final trackedSet = tracked.toSet();
  final names = {for (final t in tracked) p.basename(t)};
  final docs = tracked
      .where(
        (t) =>
            t.endsWith('.md') &&
            (!t.contains('/') || t.startsWith('docs/')) &&
            !history.contains(t),
      )
      .toList();

  bool exists(String doc, String ref) {
    var r = ref.startsWith('./') ? ref.substring(2) : ref;
    r = r.split('#').first;
    if (r.isEmpty || notInRepo.contains(r)) return true;
    if (r.endsWith('/')) r = r.substring(0, r.length - 1);
    final rel = p.normalize(p.join(p.dirname(doc), r));
    // Only files in git count: an untracked file on one computer must not
    // make the test pass there and fail in CI.
    bool inGit(String x) =>
        trackedSet.contains(x) || tracked.any((t) => t.startsWith('$x/'));
    if (inGit(r) || inGit(rel)) return true;
    if (!r.contains('/')) return names.contains(r);
    // Short paths such as core/engine.dart or res/xml/file_paths.xml.
    return tracked.any((t) => t.endsWith('/$r'));
  }

  test('F9: the docs list is not empty', () {
    expect(docs, containsAll(['README.md', 'docs/PROTOCOL.md']));
  });

  test('F9: markdown links point to existing files', () {
    final link = RegExp(r'\]\(([^)\s]+)\)');
    final bad = <String>[];
    for (final d in docs) {
      for (final m in link.allMatches(File(d).readAsStringSync())) {
        final t = m[1]!;
        if (t.startsWith('http') || t.startsWith('mailto:')) continue;
        if (!exists(d, t)) bad.add('$d -> $t');
      }
    }
    expect(bad, isEmpty);
  });

  test('F9: file names mentioned in the docs exist', () {
    final file = RegExp(
      r'(?<![\w/.-])((?:\.?[\w-]+/)*[\w.-]+\.(?:md|dart|ya?ml|kt|swift|sh|iss|json|xml|plist|gradle|kts|ps1|jks|txt))\b',
    );
    final bad = <String>[];
    for (final d in docs) {
      for (final m in file.allMatches(File(d).readAsStringSync())) {
        if (!exists(d, m[1]!)) bad.add('$d mentions ${m[1]}');
      }
    }
    expect(bad, isEmpty);
  });
}
